defmodule LyreboardWeb.IssuesListTest do
  @moduledoc "Issues and to-dos are just notes: labelled in the list, which opens on plain notes and filters to the rest."
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.{Collab, Issues, Notes, Space}

  defp note_with_todo(space, title, text) do
    {:ok, note} = Notes.create_note(space, %{title: title})
    :ok = Issues.add_todo(space, note.id, text)
    {:ok, pid} = Collab.ensure_doc(note.id)
    :ok = Collab.flush(pid)
    note
  end

  test "no issues or to-dos: no filter", %{conn: conn} do
    {:ok, _} = Notes.create_note(Space.owner(), %{title: "Just a note"})
    {:ok, view, _} = live(conn, ~p"/")
    refute has_element?(view, "#note-filter")
  end

  test "issues and to-do notes get labels and sort like other notes; the filter narrows", %{
    conn: conn
  } do
    {:ok, plain} = Notes.create_note(Space.owner(), %{title: "Plain"})
    {:ok, bug} = Notes.create_note(Space.owner(), %{title: "Login bug"})
    {:ok, _} = Issues.set_status(Space.owner(), bug.id, "doing")
    trip = note_with_todo(Space.owner(), "Trip", "pack the esky")

    # A fresh load shows plain notes (with or without to-dos), not issues.
    {:ok, view, _} = live(conn, ~p"/")
    assert has_element?(view, "#filter-notes[aria-current=true]")
    refute has_element?(view, "#notes-#{bug.id}")
    refute has_element?(view, "#issue-filter")
    assert has_element?(view, "#notes-#{trip.id} .lyre-todo-count", "0/1")
    assert has_element?(view, "#notes-#{plain.id}")
    assert has_element?(view, "#filter-issues")
    assert has_element?(view, "#filter-todos")

    view |> element("#filter-issues") |> render_click()
    assert has_element?(view, "#notes-#{bug.id} .lyre-status.is-doing", "Doing")
    refute has_element?(view, "#notes-#{plain.id}")
    refute has_element?(view, "#notes-#{trip.id}")

    view |> element("#filter-todos") |> render_click()
    assert has_element?(view, "#notes-#{trip.id}")
    refute has_element?(view, "#notes-#{bug.id}")

    view |> element("#filter-all") |> render_click()
    assert has_element?(view, "#notes-#{plain.id}")
    assert has_element?(view, "#notes-#{bug.id}")
    assert has_element?(view, "#notes-#{trip.id}")
  end

  test "issues narrow by status; tapping the chosen status shows them all again", %{conn: conn} do
    [open, doing] =
      for status <- ["open", "doing"] do
        {:ok, note} = Notes.create_note(Space.owner(), %{title: "An issue"})
        {:ok, _} = Issues.set_status(Space.owner(), note.id, status)
        note
      end

    {:ok, view, _} = live(conn, ~p"/?filter=issues&status=doing")
    assert has_element?(view, "#issue-filter-doing[aria-current=true]")
    assert has_element?(view, "#notes-#{doing.id}")
    refute has_element?(view, "#notes-#{open.id}")

    view |> element("#issue-filter-open") |> render_click()
    assert has_element?(view, "#notes-#{open.id}")
    refute has_element?(view, "#notes-#{doing.id}")

    view |> element("#issue-filter-done") |> render_click()
    assert has_element?(view, "#none-shown")

    view |> element("#issue-filter-done") |> render_click()
    refute has_element?(view, "#none-shown")
    assert has_element?(view, "#notes-#{open.id}")
    assert has_element?(view, "#notes-#{doing.id}")
  end

  test "only issues: the plain list says so instead of looking empty", %{conn: conn} do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Login bug"})
    {:ok, _} = Issues.set_status(Space.owner(), note.id, "open")
    {:ok, view, _} = live(conn, ~p"/?filter=nonsense&status=open")
    assert has_element?(view, "#filter-notes[aria-current=true]")
    assert has_element?(view, "#none-shown")
  end

  test "back from an issue goes to the issues, where it's listed", %{conn: conn} do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Login bug"})
    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}")
    assert has_element?(view, "#back-link[href='/']")
    render_hook(view, "set_status", %{"status" => "open"})
    assert has_element?(view, "#back-link[href='/?filter=issues']")
  end

  test "status controls show on a note only once it's an issue", %{conn: conn} do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Login bug"})
    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}")
    refute has_element?(view, "#issue-controls")
    render_hook(view, "set_status", %{"status" => "open"})
    assert has_element?(view, "#status-open[aria-pressed=true]")
    view |> element("#status-done") |> render_click()
    assert Notes.get_note_internal(note.id).status == "done"
    view |> element("#not-issue") |> render_click()
    refute has_element?(view, "#issue-controls")
  end

  @tag space: "demo:visitor-1"
  test "a demo visitor's filter never surfaces the owner's issues or to-dos", %{conn: conn} do
    mine = note_with_todo(Space.owner(), "Private zanzibarquokka", "zanzibarquokka plan")
    {:ok, _} = Issues.set_status(Space.owner(), mine.id, "open")
    {:ok, view, _} = live(conn, ~p"/")
    refute has_element?(view, "#note-filter")
    {:ok, view, _} = live(conn, ~p"/?filter=issues")
    refute has_element?(view, "#notes-#{mine.id}")
  end
end
