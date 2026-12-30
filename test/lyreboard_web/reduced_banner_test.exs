defmodule LyreboardWeb.ReducedBannerTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.{Budget, Notes}
  alias Lyreboard.Companion.Usage

  setup do
    previous = Application.get_env(:lyreboard, Budget)
    on_exit(fn -> Application.put_env(:lyreboard, Budget, previous) end)
    %{previous: previous}
  end

  @tag space: "demo:visitor-1"
  test "no banner while everything's available", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/")
    refute has_element?(view, "#reduced-banner")
  end

  @tag space: "demo:visitor-1"
  test "when spelling's daily allowance is gone: 'Features reduced due to popularity'", %{
    conn: conn
  } do
    Lyreboard.Repo.insert!(%Usage.Call{
      agent: "spelling",
      model: "m",
      scope: "demo",
      cost_usd: 0.6
    })

    {:ok, note} = Notes.create_note("demo:visitor-1", %{title: "x"})

    for path <- [~p"/", ~p"/notes/#{note.id}"] do
      {:ok, view, _} = live(conn, path)
      assert has_element?(view, "#reduced-banner", "Features reduced due to popularity")
      assert has_element?(view, "#reduced-banner", "spelling resting for now")
      assert has_element?(view, "#reduced-banner", "back ")
    end
  end

  @tag space: "demo:visitor-1"
  test "a visitor who used their own share hears it's theirs", %{conn: conn, previous: previous} do
    Application.put_env(
      :lyreboard,
      Budget,
      Keyword.merge(previous, per_visitor: Map.put(previous[:per_visitor], :research, 0))
    )

    {:ok, view, _} = live(conn, ~p"/")
    assert has_element?(view, "#reduced-banner", "You've used today's share")
    assert has_element?(view, "#reduced-banner", "web lookups")
  end

  test "the owner sees it when their seatbelt is reached", %{conn: conn} do
    Lyreboard.Repo.insert!(%Usage.Call{agent: "think", model: "m", scope: "owner", cost_usd: 5.5})
    {:ok, view, _} = live(conn, ~p"/")
    assert has_element?(view, "#reduced-banner", "Agents paused")
  end

  @tag space: "demo:visitor-1"
  test "appears mid-note when the editor reports a limit", %{conn: conn} do
    {:ok, note} = Notes.create_note("demo:visitor-1", %{title: "x"})
    {:ok, view, _} = live(conn, ~p"/notes/#{note.id}")
    refute has_element?(view, "#reduced-banner")

    Lyreboard.Repo.insert!(%Usage.Call{
      agent: "spelling",
      model: "m",
      scope: "demo",
      cost_usd: 0.6
    })

    render_hook(view, "budget_changed", %{})
    assert has_element?(view, "#reduced-banner", "Features reduced due to popularity")
  end
end
