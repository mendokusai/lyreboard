defmodule LyreboardWeb.AgentsLiveTest do
  use LyreboardWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  alias Lyreboard.Agents

  test "create a token: shown once with the connect command; revoke it", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/agents")
    view |> form("#new-token", %{client: "Claude Code"}) |> render_submit()
    command = view |> element("#token-command") |> render()
    [_, token] = Regex.run(~r/Bearer (lb_[A-Za-z0-9_-]+)/, command)
    assert command =~ "claude mcp add --transport http lyreboard"
    assert {:ok, %{space: "owner", client_name: "Claude Code"}} = Agents.authenticate(token)

    [t] = Agents.list_tokens("owner")
    view |> element("#revoke-#{t.id}") |> render_click()
    assert Agents.authenticate(token) == :error

    # shown once: a fresh visit never shows it again
    {:ok, again, _} = live(conn, ~p"/agents")
    refute has_element?(again, "#token-once")
  end

  @tag space: "demo:visitor-1"
  test "a demo visitor's token works for their sandbox only, for a day", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/agents")
    assert render(view) =~ "this sandbox"
    view |> form("#new-token", %{client: "Claude Code"}) |> render_submit()
    [t] = Agents.list_tokens("demo:visitor-1")
    assert DateTime.diff(t.expires_at, DateTime.utc_now(), :hour) in 23..24
    assert Agents.list_tokens("owner") == []
  end
end
