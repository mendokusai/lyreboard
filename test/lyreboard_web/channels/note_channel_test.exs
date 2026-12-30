defmodule LyreboardWeb.NoteChannelTest do
  use LyreboardWeb.ChannelCase, async: false

  alias Lyreboard.Collab.Content
  alias Lyreboard.Companion.VocabularyServer
  alias Lyreboard.Notes
  alias Yex.Sync

  import Mox

  setup do
    {:ok, note} = Notes.create_note("owner", %{title: "Shared", body: "hello"})
    %{note: note}
  end

  defp join(note) do
    {:ok, _, socket} =
      LyreboardWeb.UserSocket
      |> socket("user", %{space: "owner"})
      |> subscribe_and_join(LyreboardWeb.NoteChannel, "note:#{note.id}")

    socket
  end

  # Run the Yjs sync handshake for a fresh client doc; returns the synced doc.
  defp sync_client(socket) do
    doc = Yex.Doc.new()
    {:ok, step1} = Sync.get_sync_step1(doc)
    {:ok, msg} = Sync.message_encode({:sync, step1})
    push(socket, "yjs_sync", {:binary, msg})
    drain_into(doc)
    doc
  end

  defp drain_into(doc) do
    receive do
      %Phoenix.Socket.Message{event: "yjs", payload: {:binary, msg}} ->
        _ =
          Sync.read_sync_message(elem(Sync.message_decode(msg), 1) |> unwrap_sync(), doc, :server)

        drain_into(doc)
    after
      200 -> :ok
    end
  end

  defp unwrap_sync({:sync, s}), do: s
  defp unwrap_sync(other), do: other

  defp local_edit(doc, fun) do
    {:ok, sv} = Yex.encode_state_vector(doc)
    fun.()
    {:ok, update} = Yex.encode_state_as_update(doc, sv)
    {:ok, msg} = Sync.message_encode({:sync, {:sync_update, update}})
    msg
  end

  test "joining sends the note's current content", %{note: note} do
    socket = join(note)
    doc = sync_client(socket)
    assert Content.to_text(doc) == "hello"
  end

  test "an edit from one client reaches the other, is acked, and is persisted", %{note: note} do
    a = join(note)
    doc_a = sync_client(a)

    b = join(note)
    doc_b = sync_client(b)

    [para] =
      doc_a
      |> Yex.Doc.get_xml_fragment(Content.field())
      |> Yex.XmlFragment.children()
      |> Enum.to_list()

    {:ok, text} = Yex.XmlElement.fetch(para, 0)
    msg = local_edit(doc_a, fn -> Yex.XmlText.insert(text, 5, " world") end)

    ref = push(a, "yjs", {:binary, msg})
    # the sender is told the server has its edit
    assert_push "synced", %{}
    _ = ref

    # the other client receives it (broadcast excludes the sender)
    drain_into(doc_b)
    assert Content.to_text(doc_b) == "hello world"

    # flush on request writes it to the database before replying
    flush_ref = push(a, "flush", %{})
    assert_reply flush_ref, :ok
    assert Notes.get_note!("owner", note.id).body == "hello world"
  end

  test "suggest replies with type-ahead from my vocabulary", %{note: note} do
    {:ok, _} = Notes.create_note("owner", %{body: "The lyrebird mimics. The lyrebird sings."})
    :ok = VocabularyServer.rebuild_now()
    socket = join(note)

    ref = push(socket, "suggest", %{"before" => "my lyreb"})
    assert_reply ref, :ok, %{text: "ird"}

    ref = push(socket, "suggest", %{"before" => "zzz"})
    assert_reply ref, :ok, %{text: nil}
  end

  describe "spellcheck" do
    setup :set_mox_from_context
    setup :verify_on_exit!

    test "replies, after the model answers, with corrections for that paragraph", %{note: note} do
      Mox.expect(Lyreboard.Companion.ProviderMock, :request, fn _req, _ ->
        {:ok,
         %{
           "content" => [
             %{
               "type" => "text",
               "text" => ~s({"corrections":[{"word":"teh","suggestion":"the"}]})
             }
           ]
         }}
      end)

      socket = join(note)
      ref = push(socket, "spellcheck", %{"text" => "fix teh roof"})

      assert_reply ref,
                   :ok,
                   %{text: "fix teh roof", corrections: [%{word: "teh", suggestion: "the"}]},
                   1_000
    end

    test "the same paragraph is checked once (cached)", %{note: note} do
      Mox.expect(Lyreboard.Companion.ProviderMock, :request, 1, fn _req, _ ->
        {:ok, %{"content" => [%{"type" => "text", "text" => ~s({"corrections":[]})}]}}
      end)

      socket = join(note)
      ref = push(socket, "spellcheck", %{"text" => "all good here"})
      assert_reply ref, :ok, %{corrections: []}, 1_000
      ref = push(socket, "spellcheck", %{"text" => "all good here"})
      assert_reply ref, :ok, %{corrections: []}, 1_000
    end

    test "a failing model means no corrections, never an error for the writer", %{note: note} do
      Mox.expect(Lyreboard.Companion.ProviderMock, :request, fn _, _ ->
        {:error, {:api, 529, %{}}}
      end)

      socket = join(note)
      ref = push(socket, "spellcheck", %{"text" => "Teh end"})
      assert_reply ref, :ok, %{corrections: []}, 1_000
    end
  end

  describe "margin" do
    setup :set_mox_from_context
    setup :verify_on_exit!

    test "lists open margin notes and pushes changes live", %{note: note} do
      {:ok, m} =
        Lyreboard.Margin.offer(
          note.id,
          "should look into WAL",
          "look into that?",
          "Look into WAL"
        )

      socket = join(note)

      ref = push(socket, "margin_list", %{})
      assert_reply ref, :ok, %{notes: [%{id: id, status: "offered"}]}
      assert id == m.id

      ref = push(socket, "margin_respond", %{"id" => m.id, "action" => "todo"})
      assert_reply ref, :ok, %{todo: "Look into WAL"}
      assert_push "margin", %{status: "todo"}
    end

    test "a card follows its line when the line is edited", %{note: note} do
      {:ok, m} = Lyreboard.Margin.offer(note.id, "look into WAL mdoe", "look?", "X")
      socket = join(note)
      ref = push(socket, "margin_reanchor", %{"id" => m.id, "text" => "look into WAL mode"})
      assert_reply ref, :ok, %{anchor: "look into WAL mode"}
    end

    test "margin events can't touch another note's margin notes", %{note: note} do
      {:ok, other} = Notes.create_note("owner", %{title: "Other"})
      {:ok, m} = Lyreboard.Margin.offer(other.id, "elsewhere line here", "look?", "X")
      socket = join(note)
      ref = push(socket, "margin_reanchor", %{"id" => m.id, "text" => "hijack"})
      assert_reply ref, :error, %{reason: "not_found"}
    end

    test "a finished line is passed to the notice agent", %{note: note} do
      Mox.expect(Lyreboard.Companion.ProviderMock, :request, fn _, _ ->
        {:ok,
         %{
           "content" => [
             %{
               "type" => "text",
               "text" => ~s({"worth":true,"note":"look into that?","todo":"Check it"})
             }
           ]
         }}
      end)

      socket = join(note)
      push(socket, "margin_line", %{"text" => "not sure if WAL is on", "context" => ""})
      assert_push "margin", %{status: "offered", prompt: "look into that?"}, 1_000
    end
  end

  test "joining a missing note is refused" do
    assert {:error, %{reason: "not_found"}} =
             LyreboardWeb.UserSocket
             |> socket("user", %{space: "owner"})
             |> subscribe_and_join(LyreboardWeb.NoteChannel, "note:999999")
  end
end
