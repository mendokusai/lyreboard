defmodule LyreboardWeb.UsageLive do
  @moduledoc """
  The owner's view of what the agents cost: today, per task, against each
  daily ceiling, and the last 30 days. Measured from every call's usage at
  list prices (Lyreboard.Companion.Usage).
  """
  use LyreboardWeb, :live_view

  alias Lyreboard.Companion.Usage
  alias Lyreboard.Space

  @tasks [
    {:notice, "Margin notices", "Haiku"},
    {:spelling, "Spelling", "Haiku"},
    {:think, "Q? and Ask", "Sonnet"},
    {:research, "Web lookups", "Sonnet"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    if Space.owner?(socket.assigns.space) do
      {:ok, socket |> assign(page_title: "Usage") |> load()}
    else
      {:ok, redirect(socket, to: ~p"/")}
    end
  end

  @impl true
  def handle_event("refresh", _params, socket), do: {:noreply, load(socket)}

  defp load(socket) do
    budget = Application.get_env(:lyreboard, Lyreboard.Budget, [])
    caps = Keyword.get(budget, :dollars, %{})

    today =
      for {agent, label, model} <- @tasks do
        %{
          agent: agent,
          label: label,
          model: model,
          visitors: Usage.spent_today(agent, :not_owner),
          owner: Usage.spent_today(agent, "owner"),
          cap: Map.get(caps, agent)
        }
      end

    daily = Usage.daily(30)

    days =
      daily
      |> Enum.group_by(& &1.day)
      |> Enum.map(fn {day, rows} ->
        %{day: day, rows: rows, total: Enum.sum(Enum.map(rows, & &1.cost_usd))}
      end)
      |> Enum.sort_by(& &1.day, :desc)

    assign(socket,
      today: today,
      owner_cap: Keyword.get(budget, :owner_dollars),
      owner_today: Usage.spent_today(:all, "owner"),
      days: days,
      month: days |> Enum.map(& &1.total) |> Enum.sum()
    )
  end

  defp usd(v) when is_number(v) and v < 0.01 and v > 0, do: "< $0.01"
  defp usd(v) when is_number(v), do: "$" <> :erlang.float_to_binary(v * 1.0, decimals: 2)
  defp usd(_), do: "—"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} space={@space}>
      <div class="max-w-[65ch]">
        <div class="flex items-baseline justify-between">
          <h1 class="text-[26px] font-bold tracking-[-0.01em]">Usage</h1>
          <button
            id="usage-refresh"
            type="button"
            phx-click="refresh"
            class="lyre-work-link text-[14px]"
          >
            Refresh
          </button>
        </div>
        <p class="mt-2 text-[15px] text-[var(--ink-muted)]">
          What the agents cost, measured from every call at Anthropic's list prices (UTC days).
        </p>

        <h2 class="lyre-board-heading mt-6">Today</h2>
        <table id="usage-today" class="tabular mt-2 w-full text-[15px]">
          <thead class="text-left text-[13px] text-[var(--ink-muted)]">
            <tr>
              <th class="py-1 font-normal">Task</th>
              <th class="font-normal">Visitors</th>
              <th class="font-normal">Their ceiling</th>
              <th class="font-normal">You</th>
            </tr>
          </thead>
          <tbody>
            <tr :for={t <- @today} id={"today-#{t.agent}"} class="border-t border-[var(--rule)]">
              <td class="py-2">
                {t.label} <span class="text-[13px] text-[var(--ink-muted)]">{t.model}</span>
              </td>
              <td>{usd(t.visitors)}</td>
              <td>{usd(t.cap)}</td>
              <td>{usd(t.owner)}</td>
            </tr>
          </tbody>
        </table>
        <p id="usage-owner" class="mt-2 text-[14px] text-[var(--ink-muted)]">
          Your seatbelt: {usd(@owner_today)} of {usd(@owner_cap)} today, across all tasks.
        </p>

        <h2 class="lyre-board-heading mt-8">Last 30 days · {usd(@month)}</h2>
        <p :if={@days == []} id="usage-empty" class="mt-2 text-[15px] text-[var(--ink-muted)]">
          No agent calls recorded yet.
        </p>
        <div :for={d <- @days} id={"day-#{d.day}"} class="mt-3">
          <p class="flex justify-between text-[15px] font-bold">
            <span>{d.day}</span><span class="tabular">{usd(d.total)}</span>
          </p>
          <ul class="tabular mt-1 space-y-0.5 text-[14px] text-[var(--ink-muted)]">
            <li :for={r <- d.rows} class="flex justify-between">
              <span>
                {r.agent} · {r.scope} · {r.calls} {if r.calls == 1, do: "call", else: "calls"} · {r.input_tokens} in / {r.output_tokens} out{if r.web_searches >
                                                                                                                                                  0,
                                                                                                                                                do:
                                                                                                                                                  " · #{r.web_searches} searches",
                                                                                                                                                else:
                                                                                                                                                  ""}
              </span>
              <span>{usd(r.cost_usd)}</span>
            </li>
          </ul>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
