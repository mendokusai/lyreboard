defmodule LyreboardWeb.NoteLiveTest do
  # SQLite: one writer at a time (see notes_test.exs).
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.Notes

  describe "note list (/)" do
    test "invites you to write when there are no notes", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")
      assert has_element?(view, "#empty-notes")
    end

    test "lists notes by display title, newest edit first", %{conn: conn} do
      {:ok, a} = Notes.create_note("owner", %{title: "Alpha"})
      {:ok, _b} = Notes.create_note("owner", %{body: "body-only note\nmore"})
      {:ok, _} = Notes.update_note(a, %{body: "edited"})

      {:ok, view, _html} = live(conn, ~p"/")

      titles =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#notes [data-role=note-title]")
        |> Enum.map(&(&1 |> LazyHTML.text() |> String.trim()))

      assert titles == ["Alpha", "body-only note"]
    end

    test "'New note' creates a note and opens it", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/")

      assert {:error, {:live_redirect, %{to: "/notes/" <> id}}} =
               view |> element("#new-note") |> render_click()

      assert Notes.get_note!("owner", id).title == ""
    end
  end

  describe "editor (/notes/:id)" do
    setup do
      {:ok, note} = Notes.create_note("owner", %{title: "Draft", body: "hello"})
      %{note: note}
    end

    test "shows the note's content", %{conn: conn, note: note} do
      {:ok, view, _html} = live(conn, ~p"/notes/#{note}")
      assert field_text(view, "#note-title") == "Draft"
      assert field_text(view, "#note-body") == "hello"
    end

    test "autosaves the title as you type", %{conn: conn, note: note} do
      {:ok, view, _html} = live(conn, ~p"/notes/#{note}")

      view |> form("#note-form", note: %{title: "Final"}) |> render_change()

      assert has_element?(view, "#save-status", "Saved")
      assert Notes.get_note!("owner", note.id).title == "Final"
    end

    test "a title change appears in the other open editors of the same note",
         %{conn: conn, note: note} do
      {:ok, a, _} = live(conn, ~p"/notes/#{note}")

      {:ok, b, _} =
        live(
          init_test_session(build_conn(), %{space: "owner", session_id: "test-session"}),
          ~p"/notes/#{note}"
        )

      a |> form("#note-form", note: %{title: "Shared title"}) |> render_change()

      assert field_text(b, "#note-title") == "Shared title"
      assert page_title(b) =~ "Shared title"
    end

    test "the body is never written through the form (it is collaborative)",
         %{conn: conn, note: note} do
      {:ok, view, _html} = live(conn, ~p"/notes/#{note}")

      render_hook(view, "save", %{"note" => %{"title" => "T", "body" => "overwrite!"}})

      assert Notes.get_note!("owner", note.id).body == "hello"
    end

    test "shows Saved when the editor reports its edits are saved", %{conn: conn, note: note} do
      {:ok, view, _html} = live(conn, ~p"/notes/#{note}")
      render_hook(view, "body_saved", %{})
      assert has_element?(view, "#save-status", "Saved")
    end

    test "shows the live word count the editor reports", %{conn: conn, note: note} do
      {:ok, view, _html} = live(conn, ~p"/notes/#{note}")
      render_hook(view, "word_count", %{"words" => 3})
      assert view |> element("#note-meta") |> render() =~ "3 words"
    end

    test "shows the validation error and does not save an over-long title",
         %{conn: conn, note: note} do
      {:ok, view, _html} = live(conn, ~p"/notes/#{note}")

      html =
        view
        |> form("#note-form", note: %{title: String.duplicate("x", 201)})
        |> render_change()

      assert html =~ "Titles can be up to 200 characters"
      assert Notes.get_note!("owner", note.id).title == "Draft"
    end

    test "unknown note ids 404", %{conn: conn} do
      assert_error_sent 404, fn -> get(conn, ~p"/notes/999999") end
    end
  end

  defp field_text(view, selector) do
    view
    |> element(selector)
    |> render()
    |> LazyHTML.from_fragment()
    |> LazyHTML.text()
    |> String.trim()
  end
end
