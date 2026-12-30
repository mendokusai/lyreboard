defmodule Lyreboard.Companion.UsageTest do
  use Lyreboard.DataCase, async: false

  alias Lyreboard.{Budget, Space}
  alias Lyreboard.Companion.{Anthropic, Response, Usage}

  defp call(agent, scope, cost),
    do: Repo.insert!(%Usage.Call{agent: agent, model: "m", scope: scope, cost_usd: cost})

  test "schema_enforcement_failed (Claude 5.6) is an error, not a parse attempt" do
    assert {:error, :schema_mismatch} =
             Response.json(%{
               "stop_reason" => "schema_enforcement_failed",
               "content" => []
             })
  end

  describe "pricing" do
    test "Haiku, Sonnet and web searches at list prices" do
      assert_in_delta Usage.cost("claude-haiku-5-5", %{
                        "input_tokens" => 1_000,
                        "output_tokens" => 100
                      }),
                      0.00015,
                      1.0e-9

      sonnet = %{
        "input_tokens" => 10_000,
        "output_tokens" => 1_000,
        "cache_read_input_tokens" => 2_000,
        "server_tool_use" => %{"web_search_requests" => 2}
      }

      # 0.02 input + 0.0002 cache hits + 0.01 output + 0.02 searches
      assert_in_delta Usage.cost("claude-sonnet-5-5", sonnet), 0.0502, 1.0e-9
    end
  end

  test "the Anthropic adapter records each agent call with its space's scope" do
    Req.Test.stub(Anthropic, fn conn ->
      Req.Test.json(conn, %{
        "content" => [],
        "usage" => %{"input_tokens" => 1_200, "output_tokens" => 80}
      })
    end)

    {:ok, _} =
      Anthropic.request(%{model: "claude-haiku-5-5", max_tokens: 10, messages: []},
        agent: :spelling,
        space: Space.demo("v1")
      )

    assert [
             %{
               agent: "spelling",
               scope: "demo",
               input_tokens: 1_200,
               output_tokens: 80,
               cost_usd: cost
             }
           ] =
             Repo.all(Usage.Call)

    assert_in_delta cost, 0.00016, 1.0e-9
  end

  describe "per-task dollar ceilings" do
    test "a task stops for visitors at its own daily ceiling; others carry on" do
      call("think", "demo", 2.05)
      assert {:error, :budget_exhausted} = Budget.spend(Space.demo("v1"), :think)
      assert :ok = Budget.spend(Space.demo("v1"), :spelling)
    end

    test "the owner's spending doesn't count against visitors' ceilings" do
      call("think", "owner", 3.0)
      assert :ok = Budget.spend(Space.demo("v1"), :think)
    end

    test "the owner has a whole-day seatbelt across tasks" do
      call("think", "owner", 3.0)
      assert :ok = Budget.spend(Space.owner(), :research)
      call("research", "owner", 2.1)
      assert {:error, :budget_exhausted} = Budget.spend(Space.owner(), :spelling)
    end

    test "yesterday's spending doesn't count" do
      Repo.insert!(%Usage.Call{
        agent: "think",
        model: "m",
        scope: "demo",
        cost_usd: 9.0,
        inserted_at: DateTime.add(DateTime.utc_now(), -1, :day)
      })

      assert :ok = Budget.spend(Space.demo("v1"), :think)
    end
  end
end
