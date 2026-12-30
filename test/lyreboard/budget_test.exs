defmodule Lyreboard.BudgetTest do
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Budget, Space}

  setup do
    previous = Application.get_env(:lyreboard, Budget)
    Application.put_env(:lyreboard, Budget, global: %{think: 3}, per_visitor: %{think: 2})
    on_exit(fn -> Application.put_env(:lyreboard, Budget, previous) end)
  end

  test "the owner is never limited" do
    for _ <- 1..10, do: assert(:ok = Budget.spend(Space.owner(), :think))
  end

  test "each visitor has a daily share, and all visitors share a daily cap" do
    a = Space.demo("a")
    b = Space.demo("b")
    assert :ok = Budget.spend(a, :think)
    assert :ok = Budget.spend(a, :think)
    assert {:error, :budget_exhausted} = Budget.spend(a, :think)

    assert :ok = Budget.spend(b, :think)
    # the global cap (3) is now reached, even though b has its own share left
    assert {:error, :budget_exhausted} = Budget.spend(b, :think)
  end

  test "counts reset each day" do
    a = Space.demo("a")
    yesterday = Date.add(Date.utc_today(), -1)
    assert :ok = Budget.spend(a, :think, yesterday)
    assert :ok = Budget.spend(a, :think, yesterday)
    assert {:error, :budget_exhausted} = Budget.spend(a, :think, yesterday)
    assert :ok = Budget.spend(a, :think)
  end

  # Counting under concurrency. (The SQL sandbox shares one connection, so this
  # can't reproduce SQLite lock contention; e2e demo-mode.spec covers that.)
  test "simultaneous spends all count" do
    Application.put_env(:lyreboard, Budget,
      global: %{spelling: 100},
      per_visitor: %{spelling: 100}
    )

    a = Space.demo("busy")

    results =
      1..12
      |> Task.async_stream(fn _ -> Budget.spend(a, :spelling) end,
        max_concurrency: 12,
        timeout: 10_000
      )
      |> Enum.map(fn {:ok, r} -> r end)

    assert Enum.all?(results, &(&1 == :ok))
    assert %{spelling: 88} = Budget.remaining(a)
  end

  test "what's left today, for the demo banner" do
    a = Space.demo("a")
    :ok = Budget.spend(a, :think)
    assert %{think: 1} = Budget.remaining(a)
  end

  test "agents with no cap configured are refused for visitors (fail closed)" do
    assert {:error, :budget_exhausted} = Budget.spend(Space.demo("a"), :research)
  end
end
