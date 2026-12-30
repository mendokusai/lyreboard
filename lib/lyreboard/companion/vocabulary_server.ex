defmodule Lyreboard.Companion.VocabularyServer do
  @moduledoc """
  Keeps each space's Vocabulary Model current.

    * **Owner:** built from the owner's notes (titles and bodies), rebuilt
      `@rebuild_after` ms after any note changes, so it learns while you write.
    * **Demo:** built once from a fixed technical corpus
      (`priv/demo/vocabulary.txt`). Demo visitors never get completions or
      never-correct words learned from the owner's private notes.

  Reads go straight to `:persistent_term`, so suggesting costs microseconds
  and never waits on this process.
  """
  use GenServer

  alias Lyreboard.Companion.Vocabulary
  alias Lyreboard.{Notes, Space}

  @rebuild_after 2_000

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Type-ahead for the text before the cursor, in a space's vocabulary, or nil."
  @spec suggest(Space.t(), String.t()) :: String.t() | nil
  def suggest(space, before), do: Vocabulary.suggest(current(space), before)

  @doc "The space's most used words (sent to the spelling agent as never-correct)."
  # A word counts as "mine" (never corrected) once I've used it at least twice,
  # so a fresh one-off typo is still offered a correction. Identifiers
  # (camelCase, snake_case, digits) count from their first use.
  def top_words(space, n \\ 400),
    do: Vocabulary.top_words(current(space), n, min_count: 2, keep_identifiers: true)

  def current(space), do: :persistent_term.get(key(Space.vocabulary(space)), Vocabulary.build([]))

  @doc "Rebuild the owner's vocabulary synchronously (tests, and boot)."
  def rebuild_now, do: GenServer.call(__MODULE__, :rebuild)

  def rebuild_pending?, do: GenServer.call(__MODULE__, :pending?)

  @impl true
  def init(_opts) do
    Phoenix.PubSub.subscribe(Lyreboard.PubSub, Notes.changes_topic())
    {:ok, %{timer: nil}, {:continue, :build}}
  end

  @impl true
  def handle_continue(:build, state) do
    :persistent_term.put(key(:demo), Vocabulary.build([demo_corpus()]))
    {:noreply, rebuild(state)}
  end

  @impl true
  def handle_call(:rebuild, _from, state), do: {:reply, :ok, rebuild(state)}
  def handle_call(:pending?, _from, state), do: {:reply, state.timer != nil, state}

  @impl true
  # Only the owner's writing feeds the owner's vocabulary. The rebuild runs
  # @rebuild_after ms after the first change in a burst; later changes don't
  # postpone it, so steady writing can't starve it.
  def handle_info({:note_changed, _id, "owner"}, %{timer: nil} = state),
    do: {:noreply, %{state | timer: Process.send_after(self(), :rebuild, @rebuild_after)}}

  def handle_info({:note_changed, _id, _space}, state), do: {:noreply, state}

  def handle_info(:rebuild, state), do: {:noreply, rebuild(state)}

  defp rebuild(state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    :persistent_term.put(key(:owner), Vocabulary.build(Notes.all_texts(Space.owner())))
    %{state | timer: nil}
  end

  defp key(kind), do: {__MODULE__, kind}

  defp demo_corpus do
    :lyreboard |> :code.priv_dir() |> Path.join("demo/vocabulary.txt") |> File.read!()
  end
end
