defmodule Lyreboard.Companion.Agents.Research do
  @moduledoc """
  Agent Template: researches the searches the owner approved (Sonnet with
  Claude's web search) and writes a short answer with its sources.
  """
  alias Lyreboard.Companion.{Models, Response}

  @model "anthropic:claude-sonnet-5-6"
  @max_continuations 4

  @system """
  You research a question from a technical writer's notes using web search.
  Use the searches they approved. Reply with ONLY the final answer: at most
  120 words, plain prose, no preamble, no headings. Say plainly when sources
  disagree or you could not confirm something.
  """

  @spec run(String.t(), String.t(), [String.t()], keyword()) ::
          {:ok, %{answer: String.t(), sources: [map()]}} | {:error, term()}
  def run(line, known, queries, opts \\ []) do
    {:ok, {provider, model}} = Models.resolve(@model)

    request =
      Map.merge(Response.fallbacks(), %{
        model: model,
        max_tokens: 4_000,
        # Sonnet 5.6 always thinks; medium effort keeps that proportionate.
        output_config: %{effort: "medium"},
        system: @system,
        tools: [%{type: "web_search_20260209", name: "web_search", max_uses: 5}],
        messages: [
          %{
            role: "user",
            content: """
            <line>#{line}</line>
            <what_we_know>#{known}</what_we_know>
            <approved_searches>
            #{Enum.map_join(queries, "\n", &("- " <> &1))}
            </approved_searches>
            """
          }
        ]
      })

    continue(
      provider,
      request,
      Models.config(@model) ++ [agent: :research, space: opts[:space]],
      @max_continuations
    )
  end

  defp continue(_provider, _request, _config, 0), do: {:error, :too_many_turns}

  defp continue(provider, request, config, left) do
    with {:ok, response} <- provider.request(request, config) do
      case response do
        %{"stop_reason" => "refusal"} ->
          {:error, :refusal}

        # Long server-tool turns pause; send the turn back to let it finish.
        %{"stop_reason" => "pause_turn", "content" => content} ->
          request = %{
            request
            | messages: request.messages ++ [%{role: "assistant", content: content}]
          }

          continue(provider, request, config, left - 1)

        %{"content" => content} ->
          finish(content)
      end
    end
  end

  defp finish(content) do
    final = final_text_blocks(content)
    answer = final |> Enum.map_join(& &1["text"]) |> String.trim()

    if answer == "",
      do: {:error, :empty},
      else: {:ok, %{answer: answer, sources: sources(final, content)}}
  end

  # Text after the last tool activity is the answer (earlier text is the
  # model narrating its searches).
  defp final_text_blocks(content) do
    content
    |> Enum.reverse()
    |> Enum.take_while(&(&1["type"] == "text"))
    |> Enum.reverse()
  end

  # Cited pages when the answer carries citations. With dynamic filtering
  # (web_search_20260209) results are read in code and the text usually has
  # none, so fall back to the pages it searched.
  defp sources(final, content) do
    cited = Enum.flat_map(final, &(&1["citations"] || []))
    if cited == [], do: links(searched(content)), else: links(cited)
  end

  defp searched(content) do
    for %{"type" => "web_search_tool_result", "content" => results} when is_list(results) <-
          content,
        %{"url" => _} = result <- results,
        do: result
  end

  defp links(items) do
    items
    |> Enum.filter(&is_binary(&1["url"]))
    |> Enum.uniq_by(& &1["url"])
    |> Enum.take(5)
    |> Enum.map(&%{"url" => &1["url"], "title" => &1["title"] || &1["url"]})
  end
end
