defmodule Lyreboard.BudgetMessageTest do
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Budget, Space}
  alias Lyreboard.Budget.Message
  alias Lyreboard.Companion.Usage

  setup do
    previous = Application.get_env(:lyreboard, Budget)
    on_exit(fn -> Application.put_env(:lyreboard, Budget, previous) end)
    :ok
  end

  test "says when limits come back (midnight UTC), not 'tomorrow'" do
    assert Message.back_in(~U[2026-12-29 13:10:00Z]) == "in about 11 hours"
    assert Message.back_in(~U[2026-12-29 22:50:00Z]) == "in about an hour"
    assert Message.back_in(~U[2026-12-29 23:45:00Z]) == "within the hour"
  end

  test "a visitor who used their own share is told it's theirs" do
    Application.put_env(
      :lyreboard,
      Budget,
      Keyword.merge(previous(), per_visitor: %{research: 1})
    )

    space = Space.demo("visitor-a")
    assert :ok = Budget.spend(space, :research)
    assert {:error, :budget_exhausted} = Budget.spend(space, :research)
    assert Message.for(space, :research) =~ "your share of web lookups"
  end

  test "when everyone's allowance is gone: 'Sorry friend, … too popular'" do
    Repo.insert!(%Usage.Call{agent: "think", model: "m", scope: "demo", cost_usd: 2.5})
    space = Space.demo("visitor-b")
    assert {:error, :budget_exhausted} = Budget.spend(space, :think)
    msg = Message.for(space, :think)
    assert msg =~ "Sorry friend"
    assert msg =~ "too popular to think that one through"
    assert msg =~ "try again"
  end

  test "the owner hears about their seatbelt" do
    assert Message.for(Space.owner(), :think) =~ "seatbelt"
  end

  defp previous, do: Application.get_env(:lyreboard, Budget)
end
