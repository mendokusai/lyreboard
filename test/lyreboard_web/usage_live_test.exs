defmodule LyreboardWeb.UsageLiveTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.Companion.Usage

  test "the owner sees today's spend per task against its ceiling, and the last 30 days", %{
    conn: conn
  } do
    Lyreboard.Repo.insert!(%Usage.Call{
      agent: "think",
      model: "claude-sonnet-5-5",
      scope: "demo",
      cost_usd: 0.42,
      input_tokens: 9_000,
      output_tokens: 900
    })

    Lyreboard.Repo.insert!(%Usage.Call{
      agent: "spelling",
      model: "claude-haiku-5-5",
      scope: "owner",
      cost_usd: 0.0002
    })

    {:ok, view, _} = live(conn, ~p"/usage")
    assert has_element?(view, "#today-think", "$0.42")
    assert has_element?(view, "#today-think", "$2.00")
    assert has_element?(view, "#today-spelling", "< $0.01")
    assert has_element?(view, "#usage-owner", "$5.00")
  end

  test "the Agents page links to it for the owner", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/agents")
    assert has_element?(view, "#usage-link")
  end

  @tag space: "demo:visitor-1"
  test "not for demo visitors", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/"}}} = live(conn, ~p"/usage")
  end
end
