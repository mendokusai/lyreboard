defmodule Lyreboard.Review22Test do
  @moduledoc "Fixes from the code review of PR #22."
  use Lyreboard.DataCase, async: false

  import Mox
  alias Lyreboard.{Budget, Demo, Margin, Notes, Space}
  alias Lyreboard.Companion.{ProviderMock, Vocabulary}

  setup :set_mox_global
  setup :verify_on_exit!

  describe "the demo budget counts per network, not per cookie" do
    setup do
      previous = Application.get_env(:lyreboard, Budget)

      Application.put_env(:lyreboard, Budget,
        global: %{research: 100, sandbox: 100},
        per_visitor: %{research: 2, sandbox: 2}
      )

      on_exit(fn -> Application.put_env(:lyreboard, Budget, previous) end)
    end

    test "new sandboxes from the same address share one allowance" do
      a = Space.demo_for("203.0.113.7", "rand1")
      b = Space.demo_for("203.0.113.7", "rand2")
      other = Space.demo_for("198.51.100.9", "rand3")
      assert :ok = Budget.spend(a, :research)
      assert :ok = Budget.spend(b, :research)
      assert {:error, :budget_exhausted} = Budget.spend(b, :research)
      assert :ok = Budget.spend(other, :research)
    end

    test "creating sandboxes is itself limited per address" do
      assert :ok = Budget.spend(Space.demo_for("203.0.113.7", "x1"), :sandbox)
      assert :ok = Budget.spend(Space.demo_for("203.0.113.7", "x2"), :sandbox)

      assert {:error, :budget_exhausted} =
               Budget.spend(Space.demo_for("203.0.113.7", "x3"), :sandbox)
    end

    test "the address itself is never stored, only a keyed hash" do
      space = Space.demo_for("203.0.113.7", "rand1")
      refute space =~ "203.0.113.7"
      assert Space.valid?(space)
    end
  end

  test "a sandbox is wiped only when nothing in it was written for a day" do
    space = Space.demo("busy")
    :ok = Demo.seed(space)
    [fresh | stale] = Notes.list_notes(space)
    old = DateTime.add(DateTime.utc_now(), -2, :day)
    for n <- stale, do: Repo.update!(Ecto.Changeset.change(n, updated_at: old))
    assert Demo.sweep() == 0
    assert length(Notes.list_notes(space)) == length(stale) + 1

    Repo.update!(Ecto.Changeset.change(fresh, updated_at: old))
    assert Demo.sweep() == length(stale) + 1
  end

  test "a line that arrived while the notice budget was spent can be noticed later" do
    previous = Application.get_env(:lyreboard, Budget)
    Application.put_env(:lyreboard, Budget, global: %{}, per_visitor: %{})
    space = Space.demo("broke")
    {:ok, note} = Notes.create_note(space, %{body: "x"})
    :ok = Margin.notice(note.id, "not sure if this works at all", "")
    Application.put_env(:lyreboard, Budget, previous)

    expect(ProviderMock, :request, fn _, _ ->
      {:ok,
       %{"content" => [%{"type" => "text", "text" => ~s({"worth":false,"note":"","todo":""})}]}}
    end)

    :ok = Margin.notice(note.id, "not sure if this works at all", "")
  end

  test "one-off identifiers stay never-correct; one-off plain words don't" do
    v = Vocabulary.build(["useEffect once, kubectl_ctx once, a wierd typo, GenServer GenServer"])
    words = Vocabulary.top_words(v, 50, min_count: 2, keep_identifiers: true)
    assert "useEffect" in words
    assert "kubectl_ctx" in words
    assert "GenServer" in words
    refute "wierd" in words
  end
end
