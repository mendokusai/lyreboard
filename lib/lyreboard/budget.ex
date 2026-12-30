defmodule Lyreboard.Budget do
  @moduledoc """
  The demo budget. Every agent run from a demo visitor spends one unit of
  that agent's daily allowance, both from the visitor's own share (counted
  per network address, see `Lyreboard.Space.demo_for/2`) and from the cap
  shared by all visitors. Creating a sandbox spends from `:sandbox`. The
  owner is never limited.

  Caps are per agent because costs differ a lot (web research is the most
  expensive; spelling and noticing are cheap). An agent with no cap
  configured is refused for visitors (fails closed). Counts live in SQLite,
  so restarting the app can't reset them.
  """
  import Ecto.Query, only: [from: 2]

  alias Lyreboard.Companion.Usage
  alias Lyreboard.{Repo, Space}

  # :sandbox counts demo sandboxes created (per address and overall).
  @agents [
    :notice,
    :spelling,
    :think,
    :research,
    :sandbox,
    :image,
    :mcp,
    :read_list,
    :describe,
    :voice
  ]

  @spec spend(Space.t(), atom(), Date.t()) :: :ok | {:error, :budget_exhausted}
  def spend(space, agent, day \\ Date.utc_today()) when agent in @agents do
    cond do
      # The owner has no per-task counts, only a whole-day seatbelt in dollars
      # (against a bug that loops, say).
      Space.owner?(space) ->
        within_dollars(:all, "owner", owner_dollars())

      # Guests of a shared note never run the agents (or add images).
      Space.guest?(space) ->
        {:error, :budget_exhausted}

      true ->
        with :ok <- within_dollars(agent, :not_owner, dollar_cap(agent)),
             do: spend_demo(space, agent, day)
    end
  end

  @doc """
  Why `space` can't run `agent` now: the owner's `:seatbelt`, the visitor's own
  share (`:yours`), or everyone's daily allowance (`:everyone`).
  """
  def why(space, agent, day \\ Date.utc_today()) do
    cond do
      Space.owner?(space) -> :seatbelt
      used(day, Space.visitor_scope(space), agent) >= cap(:per_visitor, agent) -> :yours
      true -> :everyone
    end
  end

  @visible [:spelling, :think, :research, :read_list, :describe, :voice]

  @doc """
  Which features `space` can't use right now, and why, for the "features
  reduced" banner: `%{everyone: [...], yours: [...], seatbelt: bool}`.
  Margin notices aren't listed (nobody asks for them).
  """
  def resting(space, day \\ Date.utc_today()) do
    cond do
      Space.owner?(space) ->
        cap = owner_dollars()

        %{
          everyone: [],
          yours: [],
          seatbelt: is_number(cap) and Usage.spent_today(:all, "owner") >= cap
        }

      Space.demo?(space) ->
        visitor = Space.visitor_scope(space)
        everyone = Enum.filter(@visible, &everyone_out?(&1, day))

        yours =
          Enum.filter(@visible -- everyone, &(used(day, visitor, &1) >= cap(:per_visitor, &1)))

        %{everyone: everyone, yours: yours, seatbelt: false}

      true ->
        %{everyone: [], yours: [], seatbelt: false}
    end
  end

  defp everyone_out?(agent, day) do
    used(day, "all", agent) >= cap(:global, agent) or
      (is_number(dollar_cap(agent)) and Usage.spent_today(agent, :not_owner) >= dollar_cap(agent))
  end

  @doc "Runs left today for a visitor, per agent (the smaller of their share and the shared cap)."
  def remaining(space, day \\ Date.utc_today()) do
    visitor = Space.visitor_scope(space)

    Map.new(@agents, fn agent ->
      {agent,
       max(
         min(
           cap(:per_visitor, agent) - used(day, visitor, agent),
           cap(:global, agent) - used(day, "all", agent)
         ),
         0
       )}
    end)
  end

  # Each task has its own daily dollar ceiling across everyone but the owner,
  # from measured costs (Lyreboard.Companion.Usage): a Sonnet task costs about
  # 150 times a Haiku one, so one pooled number would let one starve the rest.
  defp within_dollars(_agent, _scope, nil), do: :ok

  defp within_dollars(agent, scope, cap) do
    if Usage.spent_today(agent, scope) < cap,
      do: :ok,
      else: {:error, :budget_exhausted}
  end

  defp dollar_cap(agent), do: config() |> Keyword.get(:dollars, %{}) |> Map.get(agent)
  defp owner_dollars, do: Keyword.get(config(), :owner_dollars)
  defp config, do: Application.get_env(:lyreboard, __MODULE__, [])

  defp spend_demo(space, agent, day) do
    visitor = Space.visitor_scope(space)

    # :immediate takes SQLite's write lock up front. A read-then-write
    # transaction would otherwise fail at once (SQLITE_BUSY, no waiting) when
    # several spends run together, e.g. a note's lines spell-checked at once.
    Repo.transaction(
      fn ->
        if used(day, visitor, agent) < cap(:per_visitor, agent) and
             used(day, "all", agent) < cap(:global, agent) do
          bump(day, visitor, agent)
          bump(day, "all", agent)
          :ok
        else
          Repo.rollback(:budget_exhausted)
        end
      end,
      mode: :immediate
    )
    |> case do
      {:ok, :ok} -> :ok
      {:error, :budget_exhausted} -> {:error, :budget_exhausted}
    end
  end

  defp used(day, scope, agent) do
    Repo.one(
      from u in "agent_usage",
        where: u.day == ^day and u.scope == ^scope and u.agent == ^Atom.to_string(agent),
        select: u.count
    ) || 0
  end

  defp bump(day, scope, agent) do
    Repo.insert_all(
      "agent_usage",
      [%{day: day, scope: scope, agent: Atom.to_string(agent), count: 1}],
      on_conflict: [inc: [count: 1]],
      conflict_target: [:day, :scope, :agent]
    )
  end

  defp cap(kind, agent) do
    :lyreboard
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(kind, %{})
    |> Map.get(agent, 0)
  end
end
