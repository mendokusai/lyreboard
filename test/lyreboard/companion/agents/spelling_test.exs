defmodule Lyreboard.Companion.Agents.SpellingTest do
  use ExUnit.Case, async: true

  import Mox
  alias Lyreboard.Companion.Agents.Spelling

  setup :verify_on_exit!

  defp reply(corrections) do
    {:ok,
     %{
       "stop_reason" => "end_turn",
       "content" => [
         %{"type" => "text", "text" => Jason.encode!(%{"corrections" => corrections})}
       ]
     }}
  end

  test "asks Haiku, at low effort, for JSON corrections of one paragraph" do
    expect(Lyreboard.Companion.ProviderMock, :request, fn req, _config ->
      assert req.model == "claude-haiku-5-5"
      assert req.output_config.effort == "low"
      assert req.output_config.format.type == "json_schema"
      [%{role: "user", content: content}] = req.messages
      assert content =~ "Teh lyrebird"
      reply([%{"word" => "Teh", "suggestion" => "The"}])
    end)

    assert {:ok, [%{word: "Teh", suggestion: "The"}]} = Spelling.check("Teh lyrebird sings.", [])
  end

  test "my vocabulary is sent as words never to correct, and never flagged even if the model does" do
    expect(Lyreboard.Companion.ProviderMock, :request, fn req, _config ->
      [%{content: content}] = req.messages
      assert content =~ "kubectl"

      reply([
        %{"word" => "kubectl", "suggestion" => "kubect"},
        %{"word" => "recieve", "suggestion" => "receive"}
      ])
    end)

    assert {:ok, [%{word: "recieve"}]} = Spelling.check("kubectl will recieve it", ["kubectl"])
  end

  test "drops nonsense: words not in the paragraph, no-op suggestions, code-looking tokens" do
    expect(Lyreboard.Companion.ProviderMock, :request, fn _req, _config ->
      reply([
        %{"word" => "absent", "suggestion" => "x"},
        %{"word" => "same", "suggestion" => "same"},
        %{"word" => "useEffect", "suggestion" => "use effect"},
        %{"word" => "my_var", "suggestion" => "my var"},
        %{"word" => "seperate", "suggestion" => "separate"}
      ])
    end)

    assert {:ok, [%{word: "seperate", suggestion: "separate"}]} =
             Spelling.check("same useEffect and my_var are seperate", [])
  end

  test "blank paragraphs never call the model" do
    assert {:ok, []} = Spelling.check("   ", [])
  end

  test "provider failures and refusals are errors, not crashes" do
    expect(Lyreboard.Companion.ProviderMock, :request, fn _, _ -> {:error, {:api, 529, %{}}} end)
    assert {:error, {:api, 529, _}} = Spelling.check("Teh", [])

    expect(Lyreboard.Companion.ProviderMock, :request, fn _, _ ->
      {:ok, %{"stop_reason" => "refusal", "content" => []}}
    end)

    assert {:error, :refusal} = Spelling.check("Teh", [])
  end
end
