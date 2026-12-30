defmodule LyreboardWeb.SoftDeleteLiveTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.{Notes, Space}

  test "delete from the note, find it under Deleted, restore it", %{conn: conn} do
    {:ok, note} = Notes.create_note(Space.owner(), %{title: "Old plan"})
    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}")

    assert {:error, {:live_redirect, %{to: "/"}}} =
             view |> element("#delete-note") |> render_click()

    {:ok, list, _} = live(conn, ~p"/")
    refute has_element?(list, "#notes-#{note.id}")
    assert has_element?(list, "#filter-deleted")

    {:ok, list, _} = live(conn, ~p"/?filter=deleted")
    assert has_element?(list, "#deleted-#{note.id}", "Old plan")
    list |> element("#restore-#{note.id}") |> render_click()
    refute has_element?(list, "#filter-deleted")
    assert has_element?(list, "#notes-#{note.id}")
  end

  test "nothing deleted: no Deleted filter", %{conn: conn} do
    {:ok, _} = Notes.create_note(Space.owner(), %{title: "Keep"})
    {:ok, view, _} = live(conn, ~p"/")
    refute has_element?(view, "#filter-deleted")
  end
end
