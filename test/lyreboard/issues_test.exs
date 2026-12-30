defmodule Lyreboard.IssuesTest do
  @moduledoc "Native issues and to-dos across notes, walled by space."
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Collab, Issues, Notes, Space}
  alias Lyreboard.Collab.Content
  alias Yex.{Doc, XmlElementPrelim, XmlFragment, XmlTextPrelim}

  defp todo(text, checked),
    do:
      XmlElementPrelim.new(
        "taskItem",
        [XmlElementPrelim.new("paragraph", [XmlTextPrelim.from(text)])],
        %{"checked" => checked}
      )

  # A note whose live document holds a paragraph and a checklist.
  defp note_with_todos(space, title, todos) do
    {:ok, note} = Notes.create_note(space, %{title: title})
    {:ok, pid} = Collab.ensure_doc(note.id)

    :ok =
      Collab.edit(pid, fn doc ->
        fragment = Doc.get_xml_fragment(doc, Content.field())

        XmlFragment.push(
          fragment,
          XmlElementPrelim.new("paragraph", [XmlTextPrelim.from("Some text")])
        )

        XmlFragment.push(
          fragment,
          XmlElementPrelim.new("taskList", Enum.map(todos, fn {t, c} -> todo(t, c) end))
        )
      end)

    :ok = Collab.flush(pid)
    Notes.get_note_internal(note.id)
  end

  describe "to-dos in a document" do
    test "are read from its checklists, in order, with their state" do
      note = note_with_todos(Space.owner(), "Trip", [{"book ferry", true}, {"buy prawns", false}])

      assert note.todos == [
               %{"text" => "book ferry", "done" => true},
               %{"text" => "buy prawns", "done" => false}
             ]
    end

    test "can be ticked from outside the editor, and the change is saved and broadcast" do
      note = note_with_todos(Space.owner(), "Trip", [{"book ferry", false}])
      LyreboardWeb.Endpoint.subscribe(Collab.topic(note.id))
      assert :ok = Issues.set_todo(Space.owner(), note.id, 0, true)
      assert [%{"done" => true}] = Notes.get_note_internal(note.id).todos
      assert_receive %Phoenix.Socket.Broadcast{event: "yjs"}, 1_000
    end

    test "can be added from outside the editor" do
      note = note_with_todos(Space.owner(), "Trip", [{"book ferry", false}])
      assert :ok = Issues.add_todo(Space.owner(), note.id, "pack the esky")

      assert [_, %{"text" => "pack the esky", "done" => false}] =
               Notes.get_note_internal(note.id).todos
    end
  end

  describe "issues" do
    test "a note becomes an issue with a status, and can stop being one" do
      {:ok, note} = Notes.create_note(Space.owner(), %{title: "Login bug"})
      assert {:ok, %{status: "open"}} = Issues.set_status(Space.owner(), note.id, "open")
      assert {:ok, %{status: "doing"}} = Issues.set_status(Space.owner(), note.id, "doing")
      assert {:error, _} = Issues.set_status(Space.owner(), note.id, "nonsense")
      assert {:ok, %{status: nil}} = Issues.set_status(Space.owner(), note.id, nil)
    end

    test "the board groups a space's issues by status, with to-do progress" do
      bug = note_with_todos(Space.owner(), "Login bug", [{"repro", true}, {"fix", false}])
      {:ok, _} = Issues.set_status(Space.owner(), bug.id, "doing")
      {:ok, _plain} = Notes.create_note(Space.owner(), %{title: "Just a note"})

      board = Issues.board(Space.owner())
      assert [%{title: "Login bug", done: 1, total: 2}] = board.doing
      assert board.open == [] and board.done == []
    end
  end

  describe "walls" do
    setup do
      mine = note_with_todos(Space.owner(), "Private", [{"zanzibarquokka plan", false}])
      {:ok, _} = Issues.set_status(Space.owner(), mine.id, "open")
      %{mine: mine}
    end

    test "a guest sees only the shared note's to-dos, and can't change its status", %{mine: mine} do
      other = note_with_todos(Space.owner(), "Shared", [{"bring scones", false}])
      {:ok, share} = Lyreboard.Sharing.create(Space.owner(), other.id)
      guest = Lyreboard.Sharing.space(share)

      assert guest |> Issues.todos() |> Enum.map(& &1.text) == ["bring scones"]
      refute guest |> Issues.todos() |> inspect() =~ "zanzibarquokka"
      assert {:error, :not_allowed} = Issues.set_status(guest, other.id, "done")
      assert {:error, :not_found} = Issues.set_todo(guest, mine.id, 0, true)
      # guests co-edit, so they may tick the shared note's own to-dos
      assert :ok = Issues.set_todo(guest, other.id, 0, true)
    end

    test "a demo visitor never sees the owner's to-dos or issues, and can't change them", %{
      mine: mine
    } do
      demo = Space.demo("v1")
      refute demo |> Issues.todos() |> inspect() =~ "zanzibarquokka"
      assert Issues.board(demo).open == []
      assert {:error, :not_found} = Issues.set_todo(demo, mine.id, 0, true)
      assert {:error, :not_found} = Issues.add_todo(demo, mine.id, "sneaky")
      assert {:error, :not_found} = Issues.set_status(demo, mine.id, "done")
    end
  end
end
