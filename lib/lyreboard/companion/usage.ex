defmodule Lyreboard.Companion.Usage do
  @moduledoc """
  What the agents actually use and cost. Every model call records its token
  counts and web searches, priced at Anthropic's list prices (`@prices`,
  USD per million tokens, from platform.claude.com/docs/en/about-claude/pricing,
  checked 2026-12-29). `Lyreboard.Budget` caps each task in dollars from these
  rows, and the owner's Usage page reports them.
  """
  import Ecto.Query, only: [from: 2]

  alias Lyreboard.{Repo, Space}

  # model => {input, cache write (5 min), cache hit, output} per million tokens
  @prices %{
    "claude-haiku-5-5" => {0.10, 0.125, 0.01, 0.50},
    "claude-sonnet-5-5" => {2.0, 2.5, 0.10, 10.0},
    "claude-sonnet-5-6" => {2.0, 2.5, 0.10, 10.0}
  }
  @web_search_usd 0.01

  defmodule Call do
    @moduledoc false
    use Ecto.Schema

    schema "agent_calls" do
      field :agent, :string
      field :model, :string
      field :scope, :string
      field :input_tokens, :integer, default: 0
      field :output_tokens, :integer, default: 0
      field :cache_read_tokens, :integer, default: 0
      field :cache_write_tokens, :integer, default: 0
      field :web_searches, :integer, default: 0
      field :cost_usd, :float, default: 0.0
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end

  @doc "The kind of space, for caps and reports."
  def scope(space) do
    cond do
      is_nil(space) -> "unknown"
      Space.owner?(space) -> "owner"
      Space.demo?(space) -> "demo"
      Space.guest?(space) -> "guest"
      true -> "other"
    end
  end

  @doc "Dollar cost of one response's `usage` for `model`."
  def cost(model, usage) when is_map(usage) do
    {input, write, hit, output} =
      Map.get(@prices, model, Map.fetch!(@prices, "claude-sonnet-5-6"))

    (n(usage, "input_tokens") * input + n(usage, "cache_creation_input_tokens") * write +
       n(usage, "cache_read_input_tokens") * hit + n(usage, "output_tokens") * output) / 1_000_000 +
      searches(usage) * @web_search_usd
  end

  def cost(_model, _usage), do: 0.0

  @doc "Record one call (from the Anthropic adapter)."
  def record(agent, model, usage, space) when is_map(usage) do
    Repo.insert!(%Call{
      agent: to_string(agent),
      model: model,
      scope: scope(space),
      input_tokens: n(usage, "input_tokens"),
      output_tokens: n(usage, "output_tokens"),
      cache_read_tokens: n(usage, "cache_read_input_tokens"),
      cache_write_tokens: n(usage, "cache_creation_input_tokens"),
      web_searches: searches(usage),
      cost_usd: cost(model, usage)
    })

    :ok
  end

  def record(_agent, _model, _usage, _space), do: :ok

  @doc "Record a call billed by audio length (voice notes), already priced."
  def record_audio(agent, model, seconds, cost, space) when is_binary(space) do
    Repo.insert!(%Call{
      agent: to_string(agent),
      model: model,
      scope: scope(space),
      # seconds of audio, so the usage page has something to show
      input_tokens: round(seconds),
      cost_usd: cost
    })

    :ok
  end

  def record_audio(_agent, _model, _seconds, _cost, _space), do: :ok

  @doc "Dollars spent today (UTC) on `agent` (or all agents) by spaces of `scope` (or all but the owner)."
  def spent_today(agent, scope) do
    since = DateTime.new!(Date.utc_today(), ~T[00:00:00], "Etc/UTC")
    query = from c in Call, where: c.inserted_at >= ^since, select: coalesce(sum(c.cost_usd), 0.0)

    query =
      if agent == :all, do: query, else: from(c in query, where: c.agent == ^to_string(agent))

    query =
      case scope do
        :not_owner -> from(c in query, where: c.scope != "owner")
        scope -> from(c in query, where: c.scope == ^scope)
      end

    Repo.one(query) || 0.0
  end

  @doc "Per-day, per-agent totals for the last `days` days (newest first)."
  def daily(days \\ 30) do
    since = DateTime.add(DateTime.utc_now(), -days, :day)

    Repo.all(
      from c in Call,
        where: c.inserted_at >= ^since,
        group_by: [fragment("date(?)", c.inserted_at), c.agent, c.scope],
        order_by: [desc: fragment("date(?)", c.inserted_at), asc: c.agent],
        select: %{
          day: fragment("date(?)", c.inserted_at),
          agent: c.agent,
          scope: c.scope,
          calls: count(c.id),
          input_tokens: sum(c.input_tokens),
          output_tokens: sum(c.output_tokens),
          web_searches: sum(c.web_searches),
          cost_usd: sum(c.cost_usd)
        }
    )
  end

  defp n(usage, key), do: usage |> Map.get(key) |> int()

  defp searches(usage),
    do:
      usage
      |> Map.get("server_tool_use", %{})
      |> Kernel.||(%{})
      |> Map.get("web_search_requests")
      |> int()

  defp int(v) when is_integer(v), do: v
  defp int(_), do: 0
end
