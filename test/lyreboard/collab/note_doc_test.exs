defmodule Lyreboard.Collab.NoteDocTest do
  # SQLite: one writer at a time (see notes_test.exs); the doc server writes too.
  use Lyreboard.DataCase, async: false

  alias Lyreboard.Collab
  alias Lyreboard.Collab.{Content, NoteDoc}
  alias Lyreboard.Notes

  setup do
    {:ok, note} = Notes.create_note("owner", %{title: "Trip", body: "pack boots\nbook ferry"})
    %{note: note}
  end

  test "an existing note's body is seeded into its document exactly once", %{note: note} do
    {:ok, pid} = Collab.ensure_doc(note.id)
    assert Collab.text(pid) == "pack boots\nbook ferry"

    # A second lookup reuses the same process rather than seeding again.
    assert {:ok, ^pid} = Collab.ensure_doc(note.id)
    assert Collab.text(pid) == "pack boots\nbook ferry"
  end

  test "flush persists the state and plain text; a fresh process restores it", %{note: note} do
    {:ok, pid} = Collab.ensure_doc(note.id)

    # Simulate a client edit: build an update in a separate Yjs doc.
    client = Yex.Doc.new()
    :ok = Yex.apply_update(client, Collab.state(pid))

    [first | _] =
      client
      |> Yex.Doc.get_xml_fragment(Content.field())
      |> Yex.XmlFragment.children()
      |> Enum.to_list()

    {:ok, text} = Yex.XmlElement.fetch(first, 0)
    Yex.XmlText.insert(text, 10, " and socks")
    {:ok, update} = Yex.encode_state_as_update(client)
    :ok = Collab.apply_update(pid, update)

    :ok = Collab.flush(pid)
    saved = Notes.get_note!("owner", note.id)
    assert saved.body == "pack boots and socks\nbook ferry"
    assert is_binary(saved.yjs_state)

    # Stop the process and reopen: content comes from yjs_state, not re-seeded.
    ref = Process.monitor(pid)
    GenServer.stop(pid)
    assert_receive {:DOWN, ^ref, _, _, _}

    {:ok, pid2} = Collab.ensure_doc(note.id)
    assert pid2 != pid
    assert Collab.text(pid2) == "pack boots and socks\nbook ferry"
  end

  test "when an editor's connection drops, its caret (presence) is removed for everyone", %{
    note: note
  } do
    {:ok, pid} = Collab.ensure_doc(note.id)
    LyreboardWeb.Endpoint.subscribe(Collab.topic(note.id))

    # an editor process joins and announces its presence (a caret)
    editor = spawn(fn -> receive do: (:stop -> :ok) end)
    :ok = NoteDoc.join(pid, editor)
    client = Yex.Doc.new()
    {:ok, awareness} = Yex.Awareness.new(client)
    Yex.Awareness.set_local_state(awareness, %{"user" => %{"name" => "Guest · Quoll"}})
    {:ok, update} = Yex.Awareness.encode_update(awareness)
    {:ok, message} = Yex.Sync.message_encode({:awareness, update})
    NoteDoc.process_message_v1(pid, message, editor)
    client_id = Yex.Awareness.client_id(awareness)

    assert eventually(fn ->
             client_id in Yex.Awareness.get_client_ids(:sys.get_state(pid).awareness)
           end)

    # the connection goes away (tab closed, phone locked, signal lost)
    send(editor, :stop)

    assert eventually(fn ->
             client_id not in Yex.Awareness.get_client_ids(:sys.get_state(pid).awareness)
           end)

    # and the removal is broadcast to the others (document updates may arrive too)
    assert awareness_broadcast?()
  end

  defp awareness_broadcast?(deadline \\ System.monotonic_time(:millisecond) + 1_000) do
    receive do
      %Phoenix.Socket.Broadcast{event: "yjs", payload: {:binary, out}} ->
        match?({:ok, {:awareness, _}}, Yex.Sync.message_decode(out)) or
          awareness_broadcast?(deadline)
    after
      max(deadline - System.monotonic_time(:millisecond), 0) -> false
    end
  end

  defp eventually(fun, tries \\ 50) do
    cond do
      fun.() -> true
      tries == 0 -> false
      true -> Process.sleep(10) && eventually(fun, tries - 1)
    end
  end
end
