defmodule LyreboardWeb.AgentsLive do
  @moduledoc """
  Connect an agent (an MCP client such as Claude Code) to your notes. You
  create a token here; it's shown once, acts only in your space, and can be
  revoked. Demo visitors can connect agents to their sandbox (tokens last a
  day). Share guests can't.
  """
  use LyreboardWeb, :live_view

  alias Lyreboard.{Agents, Space}

  @impl true
  def mount(_params, _session, socket) do
    if Agents.allowed?(socket.assigns.space) do
      {:ok,
       socket
       |> assign(page_title: "Agents", new_token: nil, client: "Claude Code")
       |> LyreboardWeb.DemoAssigns.assign_demo_left()
       |> load()}
    else
      {:ok, redirect(socket, to: ~p"/")}
    end
  end

  @impl true
  def handle_event("create", %{"client" => client}, socket) do
    client = if String.trim(client) == "", do: "Agent", else: String.trim(client)

    case Agents.create_token(socket.assigns.space, client) do
      {:ok, secret, _} ->
        {:noreply, socket |> assign(new_token: secret, client: client) |> load()}

      {:error, :too_many} ->
        {:noreply,
         put_flash(socket, :error, "That's plenty of tokens. Revoke one to make another.")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("disconnect", %{"id" => id}, socket) do
    with {id, ""} <- Integer.parse(id), do: Lyreboard.OAuth.revoke_grant(socket.assigns.space, id)
    {:noreply, load(socket)}
  end

  def handle_event("revoke", %{"id" => id}, socket) do
    with {id, ""} <- Integer.parse(id), do: Agents.revoke(socket.assigns.space, id)
    {:noreply, load(socket)}
  end

  defp load(socket) do
    space = socket.assigns.space
    assign(socket, tokens: Agents.list_tokens(space), grants: Lyreboard.OAuth.list_grants(space))
  end

  defp add_command,
    do: "claude mcp add --transport http lyreboard #{LyreboardWeb.Endpoint.url()}/mcp"

  defp command(token) do
    ~s(claude mcp add --transport http lyreboard #{LyreboardWeb.Endpoint.url()}/mcp \\\n  --header "Authorization: Bearer #{token}")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} space={@space} demo_left={@demo_left} reduced={@reduced}>
      <div class="max-w-[65ch]">
        <h1 class="text-[26px] font-bold tracking-[-0.01em]">Connect an agent</h1>
        <.link
          :if={Space.owner?(@space)}
          id="usage-link"
          navigate={~p"/usage"}
          class="lyre-work-link text-[14px]"
        >
          Usage and costs
        </.link>
        <p class="mt-2 text-[15px] leading-relaxed text-[var(--ink-muted)]">
          Let Claude Code (or any MCP client) read and work on your notes: search them, update issues,
          tick to-dos, add findings. It sees only {if Space.demo?(@space),
            do: "this sandbox",
            else: "your notes"},
          and anything it writes is labelled. Deleting is soft, so nothing is lost.
        </p>

        <ol class="mt-6 space-y-3 text-[15px]">
          <li>
            <span class="font-bold">1. Add Lyreboard to Claude Code:</span>
            <pre id="add-command" class="lyre-code mt-2 whitespace-pre-wrap break-all text-[13px]">{add_command()}</pre>
            <button
              id="copy-add-command"
              type="button"
              class="lyre-margin-btn mt-2"
              phx-click={JS.dispatch("lyreboard:copy", detail: %{from: "#add-command"})}
            >
              Copy
            </button>
          </li>
          <li>
            <span class="font-bold">2. Connect:</span>
            in Claude Code type <code>/mcp</code>, choose <span class="font-bold">lyreboard</span>, then <span class="font-bold">Authenticate</span>. Your browser opens here to approve it{if Space.demo?(
                                                                                                                                                                                                 @space
                                                                                                                                                                                               ),
                                                                                                                                                                                               do:
                                                                                                                                                                                                 " (on this sandbox, for a day)",
                                                                                                                                                                                               else:
                                                                                                                                                                                                 ""}.
          </li>
        </ol>

        <h2 :if={@grants != []} class="lyre-board-heading mt-8">Connected agents</h2>
        <ul id="grants" class="mt-2 space-y-2">
          <li :for={g <- @grants} id={"grant-#{g.id}"} class="lyre-issue">
            <span class="min-w-0 flex-1">
              <span class="block font-bold">{g.client_name}</span>
              <span class="text-[13px] text-[var(--ink-muted)]">
                connected {LyreboardWeb.RelativeTime.format(g.inserted_at)} · until {Calendar.strftime(
                  g.expires_at,
                  "%-d %b"
                )}
              </span>
            </span>
            <button
              id={"disconnect-#{g.id}"}
              type="button"
              class="lyre-margin-btn"
              phx-click="disconnect"
              phx-value-id={g.id}
            >
              Disconnect
            </button>
          </li>
        </ul>

        <details id="token-fallback" class="mt-8" open={@new_token != nil}>
          <summary class="cursor-pointer text-[14px] text-[var(--ink-muted)]">
            Agent without browser sign-in? Use a token instead
          </summary>
          <.form for={%{}} id="new-token" phx-submit="create" class="mt-3 flex gap-2">
            <input
              name="client"
              value={@client}
              aria-label="Agent name"
              class="min-w-0 flex-1 rounded-lg border border-[var(--rule)] bg-[var(--page)] px-3 py-2 text-[15px]"
            />
            <button type="submit" class="lyre-margin-btn is-primary">Create token</button>
          </.form>

          <div :if={@new_token} id="token-once" class="lyre-share-panel mt-4">
            <p class="text-[15px] font-bold">Your token (shown once)</p>
            <p class="mt-1 text-[14px] text-[var(--ink-muted)]">
              Run this in a terminal to connect Claude Code{if Space.demo?(@space),
                do: " (it works for a day)",
                else: ""}:
            </p>
            <pre id="token-command" class="lyre-code mt-2 whitespace-pre-wrap break-all text-[13px]">{command(@new_token)}</pre>
            <button
              id="copy-command"
              type="button"
              class="lyre-margin-btn mt-2"
              phx-click={JS.dispatch("lyreboard:copy", detail: %{from: "#token-command"})}
            >
              Copy
            </button>
          </div>
        </details>

        <h2 :if={@tokens != []} class="lyre-board-heading mt-8">Tokens</h2>
        <ul id="tokens" class="mt-2 space-y-2">
          <li :for={t <- @tokens} id={"token-#{t.id}"} class="lyre-issue">
            <span class="min-w-0 flex-1">
              <span class="block font-bold">{t.client_name}</span>
              <span class="text-[13px] text-[var(--ink-muted)]">
                {if t.last_used_at,
                  do: "last used #{LyreboardWeb.RelativeTime.format(t.last_used_at)}",
                  else: "not used yet"} · expires {Calendar.strftime(t.expires_at, "%-d %b")}
              </span>
            </span>
            <button
              id={"revoke-#{t.id}"}
              type="button"
              class="lyre-margin-btn"
              phx-click="revoke"
              phx-value-id={t.id}
            >
              Revoke
            </button>
          </li>
        </ul>
      </div>
    </Layouts.app>
    """
  end
end
