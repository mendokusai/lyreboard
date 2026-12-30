defmodule Lyreboard.Review35Test do
  @moduledoc "Fixes from the code review of PR #35."
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Collab, Demo, Notes, Sharing, Space}
  alias Lyreboard.Collab.Content
  alias Lyreboard.MCP.Tools
  alias Yex.{Doc, XmlElementPrelim, XmlFragment, XmlTextPrelim}

  describe "replace_text with formatting" do
    test "matches the visible text, not formatting markup" do
      doc = Doc.new()
      text = XmlTextPrelim.from("Note: meet at noon")

      XmlFragment.push(
        Doc.get_xml_fragment(doc, "default"),
        XmlElementPrelim.new("paragraph", [text])
      )

      [t] =
        doc
        |> Doc.get_xml_fragment("default")
        |> XmlFragment.tree_walker(&match?(%Yex.XmlText{}, &1))

      Yex.XmlText.format(t, 0, 5, %{"bold" => %{}})

      assert {:error, :not_found} = Content.replace_text(doc, "bold", "x")
      assert :ok = Content.replace_text(doc, "noon", "one")
      assert Content.to_text(doc) == "Note: meet at one"
      # a match across the formatting boundary works too
      assert :ok = Content.replace_text(doc, "Note: meet", "Plan: meet")
      assert Content.to_text(doc) == "Plan: meet at one"
    end
  end

  describe "bad agent arguments" do
    setup do
      {:ok, note} = Notes.create_note(Space.owner(), %{title: "T", body: "hello"})
      {:ok, pid} = Collab.ensure_doc(note.id)
      ref = Process.monitor(pid)
      %{note: note, pid: pid, ref: ref}
    end

    test "never crash the live note; they're tool errors", %{note: note, ref: ref} do
      ctx = %{space: Space.owner(), client_name: "x"}

      for {tool, args} <- [
            {"replace_in_note", %{"id" => note.id, "find" => "", "replace" => "x"}},
            {"replace_in_note", %{"id" => note.id, "find" => 1, "replace" => "x"}},
            {"append_to_note", %{"id" => note.id, "text" => 123}},
            {"complete_todo", %{"note_id" => note.id, "index" => "0"}},
            {"add_todo", %{"note_id" => note.id, "text" => nil}}
          ] do
        assert %{isError: true} = Tools.call(ctx, tool, args), "#{tool} #{inspect(args)}"
      end

      refute_received {:DOWN, ^ref, :process, _, _}
    end

    test "even a closure that raises inside the note doesn't take it down", %{pid: pid, ref: ref} do
      assert {:error, _} = Collab.edit(pid, fn _doc -> raise "boom" end)
      refute_received {:DOWN, ^ref, :process, _, _}
    end
  end

  test "the demo sweep erases a sandbox's deleted notes too" do
    space = Space.demo("gone")
    :ok = Demo.seed(space)
    [n | _] = Notes.list_notes(space)
    {:ok, _} = Notes.soft_delete(space, n.id)

    old = DateTime.add(DateTime.utc_now(), -2, :day)
    Repo.update_all(from(x in Notes.Note, where: x.space == ^space), set: [updated_at: old])
    Demo.sweep()
    assert Repo.aggregate(from(x in Notes.Note, where: x.space == ^space), :count) == 0
  end

  describe "deleting a note" do
    setup do
      {:ok, note} = Notes.create_note(Space.owner(), %{title: "Plans", body: "lunch"})
      {:ok, share} = Sharing.create(Space.owner(), note.id)
      %{note: note, share: share}
    end

    test "tells open editors and pages it's gone", %{note: note} do
      Phoenix.PubSub.subscribe(Lyreboard.PubSub, "note_title:#{note.id}")
      {:ok, _} = Notes.soft_delete(Space.owner(), note.id)
      assert_receive :deleted
    end

    test "edits can't keep landing on a deleted note", %{note: note} do
      {:ok, _} = Notes.soft_delete(Space.owner(), note.id)
      assert {:error, :deleted} = Notes.save_content(note.id, <<0>>, "late edit")
      assert Notes.get_note_internal(note.id).body == "lunch"
    end

    test "stops its share links, for good: restoring doesn't revive them", %{
      note: note,
      share: share
    } do
      {:ok, _} = Notes.soft_delete(Space.owner(), note.id)
      assert Sharing.find_active(share.token) == nil
      {:ok, _} = Notes.restore(Space.owner(), note.id)
      assert Sharing.find_active(share.token) == nil
    end
  end

  describe "second review" do
    test "search snippets never split a character" do
      # "target" starts at byte 120, so the old cut (60 bytes before) landed
      # on byte 60: the middle of "é" (bytes 59-60).
      body = String.duplicate("a", 59) <> "é" <> String.duplicate("b", 58) <> " target"
      {:ok, _} = Notes.create_note(Space.owner(), %{title: "Accents", body: body})
      [%{snippet: snippet}] = Notes.search(Space.owner(), "target")
      assert String.valid?(snippet)
      assert Jason.encode!(%{s: snippet})
    end

    test "deleting keeps edits still waiting to be saved; restore brings them back" do
      {:ok, note} = Notes.create_note(Space.owner(), %{title: "Typing"})
      {:ok, pid} = Collab.ensure_doc(note.id)

      :ok =
        Collab.edit(pid, fn doc ->
          XmlFragment.push(
            Doc.get_xml_fragment(doc, "default"),
            XmlElementPrelim.new("paragraph", [XmlTextPrelim.from("just typed")])
          )
        end)

      {:ok, _} = Notes.soft_delete(Space.owner(), note.id)
      {:ok, restored} = Notes.restore(Space.owner(), note.id)
      assert restored.body =~ "just typed"
    end

    test "a wiped sandbox's agent tokens stop working" do
      space = Space.demo("wiped")
      :ok = Demo.seed(space)
      {:ok, token, _} = Lyreboard.Agents.create_token(space, "x")
      old = DateTime.add(DateTime.utc_now(), -2, :day)
      Repo.update_all(from(x in Notes.Note, where: x.space == ^space), set: [updated_at: old])
      Demo.sweep()
      assert Lyreboard.Agents.authenticate(token) == :error
    end

    test "a space can hold only so many live tokens" do
      space = Space.demo("greedy")
      for _ <- 1..10, do: {:ok, _, _} = Lyreboard.Agents.create_token(space, "x")
      assert {:error, :too_many} = Lyreboard.Agents.create_token(space, "x")
    end
  end
end
