defmodule Lyreboard.Companion.Vocabulary do
  @moduledoc """
  The local Vocabulary Model: instant type-ahead learned from the owner's own
  notes, with no API call.

  It counts words and word pairs (within sentences) and answers one question:
  given the text before the cursor, what should come next?

    * **Finishing a word** – of the words I've written that start with the
      fragment, pick the best by `10 × pair count (previous word → candidate) +
      word count`. Fragments shorter than #{2} letters get nothing.
    * **Next word** – after a space, suggest my most frequent follower of the
      previous word, but only if I've used that pair at least
      `@min_pair_count` times (the companion stays quiet unless confident).

  Suggestions keep my usual capitalisation of each word.
  """

  @min_fragment 2
  @min_pair_count 2
  # Letters, digits and underscores (snake_case is one word), plus inner ' ’ -
  @word ~r/[\p{L}\p{N}_][\p{L}\p{N}_'’-]*/u
  @sentence_end ~r/[.!?…]+/u

  defstruct words: %{}, pairs: %{}, forms: %{}

  @type t :: %__MODULE__{
          words: %{String.t() => pos_integer()},
          pairs: %{{String.t(), String.t()} => pos_integer()},
          forms: %{String.t() => String.t()}
        }

  @doc "Build a vocabulary from texts (note bodies, titles…)."
  @spec build([String.t()]) :: t()
  def build(texts) when is_list(texts) do
    sentences = Enum.flat_map(texts, &String.split(&1, @sentence_end))
    tokens = Enum.map(sentences, &tokens/1)

    words = tokens |> List.flatten() |> Enum.frequencies_by(&String.downcase/1)

    pairs =
      tokens
      |> Enum.flat_map(fn sentence ->
        sentence |> Enum.map(&String.downcase/1) |> Enum.chunk_every(2, 1, :discard)
      end)
      |> Enum.frequencies_by(fn [a, b] -> {a, b} end)

    forms =
      tokens
      |> List.flatten()
      |> Enum.frequencies()
      |> Enum.group_by(fn {form, _} -> String.downcase(form) end)
      |> Map.new(fn {lower, counts} ->
        {form, _} = Enum.max_by(counts, fn {form, n} -> {n, form} end)
        {lower, form}
      end)

    %__MODULE__{words: words, pairs: pairs, forms: forms}
  end

  @doc "My most used words, most frequent first, in my usual capitalisation."
  @spec top_words(t(), pos_integer(), keyword()) :: [String.t()]
  def top_words(%__MODULE__{} = vocab, n, opts \\ []) do
    min_count = Keyword.get(opts, :min_count, 1)
    keep_identifiers? = Keyword.get(opts, :keep_identifiers, false)

    vocab.words
    |> Enum.filter(fn {word, count} ->
      count >= min_count or (keep_identifiers? and identifier?(Map.get(vocab.forms, word, word)))
    end)
    |> Enum.sort_by(fn {word, count} -> {-count, word} end)
    |> Enum.take(n)
    |> Enum.map(fn {word, _} -> Map.get(vocab.forms, word, word) end)
  end

  # camelCase, snake_case, or with digits: code, not a typo.
  defp identifier?(word), do: Regex.match?(~r/[a-z][A-Z]|_|\d/, word)

  @doc """
  The text to insert after the cursor, or `nil`. `before` is the text before
  the cursor (the current paragraph is plenty).
  """
  @spec suggest(t(), String.t()) :: String.t() | nil
  def suggest(%__MODULE__{} = vocab, before) when is_binary(before) do
    cond do
      before == "" -> nil
      String.match?(before, ~r/\s$/u) -> next_word(vocab, before)
      true -> finish_word(vocab, before)
    end
  end

  defp finish_word(vocab, before) do
    {previous, fragment} = split_last_word(before)
    lower = String.downcase(fragment)

    if String.length(fragment) >= @min_fragment and fragment != "" do
      vocab.words
      |> Enum.filter(fn {word, _} -> String.starts_with?(word, lower) and word != lower end)
      |> best(fn {word, count} -> 10 * pair_count(vocab, previous, word) + count end)
      |> case do
        nil -> nil
        {word, _} -> remainder(vocab, word, lower)
      end
    end
  end

  defp next_word(vocab, before) do
    trimmed = String.trim_trailing(before)

    # A sentence just ended: no habit to go on.
    if String.match?(trimmed, ~r/[.!?…]$/u) do
      nil
    else
      {_, last} = split_last_word(trimmed)
      previous = String.downcase(last)

      vocab.pairs
      |> Enum.filter(fn {{a, _}, n} -> a == previous and n >= @min_pair_count end)
      |> best(fn {{_, _}, n} -> n end)
      |> case do
        nil -> nil
        {{_, word}, _} -> Map.get(vocab.forms, word, word)
      end
    end
  end

  # Deterministic best: highest score, then shortest, then alphabetical.
  defp best([], _score), do: nil

  defp best(candidates, score) do
    Enum.max_by(candidates, fn c -> {score.(c), -byte_size(key(c)), invert(key(c))} end)
  end

  defp key({{_, word}, _}), do: word
  defp key({word, _}), do: word
  defp invert(word), do: word |> String.to_charlist() |> Enum.map(&(-&1))

  defp pair_count(_vocab, nil, _word), do: 0
  defp pair_count(vocab, previous, word), do: Map.get(vocab.pairs, {previous, word}, 0)

  # Use my usual form of the word, but only the part after what I've typed.
  defp remainder(vocab, word, typed_lower) do
    form = Map.get(vocab.forms, word, word)
    len = String.length(typed_lower)

    if String.downcase(String.slice(form, 0, len)) == typed_lower,
      do: String.slice(form, len..-1//1),
      else: String.slice(word, len..-1//1)
  end

  # {previous word (downcased) or nil, trailing fragment as typed}
  defp split_last_word(text) do
    case Regex.run(~r/([\p{L}\p{N}_'’-]*)$/u, text) do
      [_, fragment] ->
        head = String.slice(text, 0, String.length(text) - String.length(fragment))
        previous = head |> tokens() |> List.last()
        sentence_break? = String.match?(head, ~r/[.!?…]\s*$/u)
        {if(previous && !sentence_break?, do: String.downcase(previous)), fragment}

      _ ->
        {nil, ""}
    end
  end

  defp tokens(text), do: @word |> Regex.scan(text) |> List.flatten()
end
