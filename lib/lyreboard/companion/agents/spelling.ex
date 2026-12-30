defmodule Lyreboard.Companion.Agents.Spelling do
  @moduledoc """
  Agent Template: the spelling companion.

  Checks one finished paragraph in context and returns genuine misspellings
  with their correction. It never changes text itself: the editor shows the
  suggestion above the word and the owner decides. Words from the owner's own
  vocabulary, and anything that looks like code, are never flagged (the owner
  writes a lot about programming).
  """

  alias Lyreboard.Companion.Models

  @model "anthropic:claude-haiku-5-5"
  @max_vocabulary 400

  @system """
  You are a quiet spelling checker for a technical writer's personal notes.
  Report only genuine spelling mistakes in the paragraph. Do not fix grammar,
  punctuation, style or word choice. Never flag: words in the writer's
  vocabulary, code identifiers (camelCase, snake_case, PascalCase), command
  names, file paths, URLs, acronyms, product names, or proper nouns unless
  they are clearly misspelt. Each "word" must appear in the paragraph exactly
  as written. If nothing is misspelt, return an empty list.
  """

  @schema %{
    type: "object",
    properties: %{
      corrections: %{
        type: "array",
        items: %{
          type: "object",
          properties: %{word: %{type: "string"}, suggestion: %{type: "string"}},
          required: ["word", "suggestion"],
          additionalProperties: false
        }
      }
    },
    required: ["corrections"],
    additionalProperties: false
  }

  def model, do: @model

  @spec check(String.t(), [String.t()], keyword()) ::
          {:ok, [%{word: String.t(), suggestion: String.t()}]} | {:error, term()}
  def check(paragraph, vocabulary, opts \\ []) when is_binary(paragraph) do
    if String.trim(paragraph) == "" do
      {:ok, []}
    else
      {:ok, {provider, model}} = Models.resolve(@model)
      vocab = vocabulary |> Enum.take(@max_vocabulary)

      with {:ok, response} <-
             provider.request(
               request(model, paragraph, vocab),
               Models.config(@model) ++ [agent: :spelling, space: opts[:space]]
             ),
           {:ok, corrections} <- decode(response) do
        {:ok, Enum.filter(corrections, &plausible?(&1, paragraph, vocab))}
      end
    end
  end

  defp request(model, paragraph, vocab) do
    %{
      model: model,
      max_tokens: 2_000,
      system: @system,
      output_config: %{effort: "low", format: %{type: "json_schema", schema: @schema}},
      messages: [
        %{
          role: "user",
          content: """
          <vocabulary>#{Enum.join(vocab, " ")}</vocabulary>
          <paragraph>#{paragraph}</paragraph>
          """
        }
      ]
    }
  end

  defp decode(%{"stop_reason" => "refusal"}), do: {:error, :refusal}

  defp decode(%{"content" => content}) do
    text = for %{"type" => "text", "text" => t} <- content, into: "", do: t

    case Jason.decode(text) do
      {:ok, %{"corrections" => list}} when is_list(list) ->
        {:ok, for(%{"word" => w, "suggestion" => s} <- list, do: %{word: w, suggestion: s})}

      _ ->
        {:error, :unparseable}
    end
  end

  defp decode(_), do: {:error, :unparseable}

  # Belt and braces: the model is told these rules; we enforce them too.
  defp plausible?(%{word: word, suggestion: suggestion}, paragraph, vocab) do
    vocab_lower = MapSet.new(vocab, &String.downcase/1)

    word != suggestion and String.trim(suggestion) != "" and
      Regex.match?(~r/(?<![\p{L}\p{N}_])#{Regex.escape(word)}(?![\p{L}\p{N}_])/u, paragraph) and
      not MapSet.member?(vocab_lower, String.downcase(word)) and not code_like?(word)
  end

  defp code_like?(word) do
    String.contains?(word, ["_", "/", ".", "::", "()", "$"]) or
      Regex.match?(~r/[a-z][A-Z]/, word) or Regex.match?(~r/^[A-Z0-9]{2,}$/, word)
  end
end
