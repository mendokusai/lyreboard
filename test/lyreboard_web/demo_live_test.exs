defmodule LyreboardWeb.DemoLiveTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.{Notes, Space}

  @tag :anonymous
  test "Try the demo gives a stranger their own seeded sandbox, with a banner", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/welcome")
    assert has_element?(view, "form#try-demo[action='/demo'][method=post]")

    conn = post(conn, ~p"/demo")
    assert redirected_to(conn) == "/"
    "demo:" <> _ = space = get_session(conn, :space)

    {:ok, view, _} = live(recycle(conn), ~p"/")
    assert has_element?(view, "#demo-banner")
    assert has_element?(view, "#leave-demo[data-method=delete]")
    assert has_element?(view, "#demo-research-left", "web lookups left today")
    assert view |> render() =~ "Weekend plans"
    assert length(Notes.list_notes(space)) == 3
    assert has_element?(view, "#note-filter")
  end

  @tag :anonymous
  test "coming back keeps the same sandbox", %{conn: conn} do
    conn = post(conn, ~p"/demo")
    space = get_session(conn, :space)
    conn = conn |> recycle() |> post(~p"/demo")
    assert redirected_to(conn) == "/"
    assert get_session(conn, :space) == space
  end

  test "the owner sees no demo banner, and /demo just goes home", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/")
    refute has_element?(view, "#demo-banner")
    conn = post(conn, ~p"/demo")
    assert redirected_to(conn) == "/"
    assert get_session(conn, :space) == Space.owner()
  end

  @tag :anonymous
  test "a crawler following links can't create sandboxes (GET does nothing)", %{conn: conn} do
    conn = get(conn, "/demo")
    assert conn.status == 404
  end

  @tag :anonymous
  test "the banner's lookups-left count follows the budget", %{conn: conn} do
    conn = post(conn, ~p"/demo")
    space = get_session(conn, :space)
    [note | _] = Notes.list_notes(space)
    {:ok, view, _} = live(recycle(conn), ~p"/notes/#{note.id}")
    assert has_element?(view, "#demo-research-left", "3 web lookups left today")
    :ok = Lyreboard.Budget.spend(space, :research)
    send(view.pid, {:margin, %{id: 0, status: "answered"}})
    assert has_element?(view, "#demo-research-left", "2 web lookups left today")
  end

  @tag :anonymous
  test "the welcome page shows how it works, below the demo", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/welcome")

    for id <- ~w(typeahead spelling margin ask issues todo picture) do
      assert has_element?(view, "#examples #example-#{id} figcaption")
      assert has_element?(view, "#example-#{id} .lyre-example-page[inert][aria-hidden=true]")
    end

    assert has_element?(view, "#example-spelling .lyre-spell-chip", "receive")
    assert has_element?(view, "#example-typeahead .lyre-ghost", "got")
    # everyday examples, not code
    refute render(view) =~ "GenServer"
  end
end
