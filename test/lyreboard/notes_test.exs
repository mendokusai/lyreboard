defmodule Lyreboard.NotesTest do
  # SQLite allows one writer at a time; sandboxed tests hold a write
  # transaction for their whole run, so writers must not run concurrently.
  use Lyreboard.DataCase, async: false

  alias Lyreboard.Notes
  alias Lyreboard.Notes.Note

  describe "create_note/1" do
    test "creates an untitled, empty note by default" do
      assert {:ok, %Note{title: "", body: ""}} = Notes.create_note("owner")
    end

    test "keeps the given title and body" do
      assert {:ok, note} = Notes.create_note("owner", %{title: "Groceries", body: "eggs"})
      assert note.title == "Groceries"
      assert note.body == "eggs"
    end

    test "rejects titles longer than 200 characters" do
      assert {:error, changeset} =
               Notes.create_note("owner", %{title: String.duplicate("a", 201)})

      assert %{title: [_]} = errors_on(changeset)
    end
  end

  describe "update_note/2" do
    test "persists edits so a fresh read sees them" do
      {:ok, note} = Notes.create_note("owner")
      assert {:ok, _} = Notes.update_note(note, %{title: "Ideas", body: "lyrebirds mimic"})

      reloaded = Notes.get_note!("owner", note.id)
      assert reloaded.title == "Ideas"
      assert reloaded.body == "lyrebirds mimic"
    end

    test "treats a nil body as empty text, not an error" do
      {:ok, note} = Notes.create_note("owner", %{body: "something"})
      assert {:ok, %Note{body: ""}} = Notes.update_note(note, %{body: nil})
    end
  end

  describe "list_notes/0" do
    test "returns the most recently edited note first" do
      {:ok, older} = Notes.create_note("owner", %{title: "older"})
      {:ok, newer} = Notes.create_note("owner", %{title: "newer"})

      # Editing the older note makes it the most recent.
      {:ok, _} = Notes.update_note(older, %{body: "touched"})

      assert [%{id: first}, %{id: second}] = Notes.list_notes("owner")
      assert {first, second} == {older.id, newer.id}
    end

    test "is empty when there are no notes" do
      assert Notes.list_notes("owner") == []
    end
  end

  describe "Note.display_title/1" do
    test "falls back to the first line of the body when the title is blank" do
      assert Note.display_title(%Note{title: "  ", body: "first line\nsecond"}) == "first line"
    end

    test "falls back to 'Untitled' when both are blank" do
      assert Note.display_title(%Note{title: "", body: ""}) == "Untitled"
    end

    test "prefers the title" do
      assert Note.display_title(%Note{title: "Trip", body: "packing"}) == "Trip"
    end
  end

  describe "Note.word_count/1" do
    test "counts words across the title-less body, ignoring extra whitespace" do
      assert Note.word_count(%Note{body: "  six days   to\nship  "}) == 4
    end

    test "is zero for an empty body" do
      assert Note.word_count(%Note{body: ""}) == 0
    end
  end

  describe "save_content/3" do
    test "stores the collaborative state and the plain-text body together" do
      {:ok, note} = Notes.create_note("owner", %{body: "old"})
      assert {:ok, saved} = Notes.save_content(note.id, <<1, 2, 3>>, "new text")
      assert saved.yjs_state == <<1, 2, 3>>
      assert Notes.get_note!("owner", note.id).body == "new text"
    end

    test "returns not_found for a deleted note" do
      assert Notes.save_content(-1, <<1>>, "x") == {:error, :not_found}
    end
  end

  describe "delete_note/1" do
    test "removes the note" do
      {:ok, note} = Notes.create_note("owner")
      assert {:ok, _} = Notes.delete_note(note)
      assert_raise Ecto.NoResultsError, fn -> Notes.get_note!("owner", note.id) end
    end
  end
end
