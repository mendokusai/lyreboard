defmodule Lyreboard.Companion.Spellcheck do
  @moduledoc """
  Runs the spelling agent for a paragraph, at most once per distinct text
  (results cached in ETS for the life of the node). Failures degrade to "no
  corrections": the writer never sees an error from the companion.
  """
  require Logger

  alias Lyreboard.Budget.Message
  alias Lyreboard.Companion.Agents.Spelling
  alias Lyreboard.Companion.VocabularyServer

  @table __MODULE__
  @max_chars 4_000

  def init_cache do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    :ok
  end

  @spec check(Lyreboard.Space.t(), String.t()) ::
          [%{word: String.t(), suggestion: String.t()}] | {:resting, String.t()}
  def check(space, paragraph) do
    text = String.slice(paragraph, 0, @max_chars)
    # Results depend on the space's vocabulary (its never-correct words).
    key = {Lyreboard.Space.vocabulary(space), :crypto.hash(:sha256, text)}

    case :ets.lookup(@table, key) do
      [{^key, corrections}] ->
        corrections

      [] ->
        # Demo visitors spend from the daily budget; the owner never does.
        with :ok <- Lyreboard.Budget.spend(space, :spelling),
             {:ok, corrections} <-
               Spelling.check(text, VocabularyServer.top_words(space), space: space) do
          :ets.insert(@table, {key, corrections})
          corrections
        else
          {:error, :budget_exhausted} ->
            {:resting, Message.for(space, :spelling)}

          {:error, reason} ->
            Logger.warning("spellcheck failed: #{inspect(reason)}")
            []
        end
    end
  end

  @doc "Forget cached results (tests; and when the vocabulary changes a lot)."
  def clear, do: :ets.delete_all_objects(@table)
end
