defmodule Lyreboard.Margin do
  @moduledoc """
  The margin agent's notes. A note lives beside one line of a note and moves
  through: offered → (Yes) thinking → proposed → (approve searches)
  researching → answered → inserted | dismissed. To-do and No close it at
  once. `Q?` lines start at thinking.

  Agent work runs in supervised tasks and every change is broadcast on
  `topic/1`, so it keeps going when the writer closes the note, and the
  result is waiting when they come back.
  """
  import Ecto.Query, only: [where: 3, order_by: 2]
  require Logger

  alias Lyreboard.{Budget, Notes, Repo}
  alias Lyreboard.Budget.Message
  alias Lyreboard.Companion.Agents.{Notice, Research, Think}
  alias Lyreboard.Companion.Pictures
  alias Lyreboard.Margin.MarginNote

  @open ~w(offered thinking proposed researching answered failed)

  def topic(note_id), do: "margin:#{note_id}"

  @doc "Open margin notes for a note, oldest first."
  def list(note_id) do
    MarginNote
    |> where([m], m.note_id == ^note_id and m.status in ^@open)
    |> order_by(:inserted_at)
    |> Repo.all()
    |> Enum.map(&to_map/1)
  end

  @doc "Ask the notice agent about a finished line (each line text once per note)."
  def notice(note_id, line, context) do
    # Spend first: a line that arrives while the budget is spent isn't
    # remembered, so it can still be noticed another day.
    with false <- seen?(note_id, line),
         %{space: space} <- Notes.get_note_internal(note_id),
         :ok <- Budget.spend(space, :notice) do
      # Remember the line before asking, so a quick repeat doesn't ask twice.
      {:ok, m} = insert(note_id, %{anchor: line, kind: "notice", status: "skipped"})
      line |> Notice.run(context, space: space) |> offer_if_worth(m)
    else
      _seen_gone_or_out_of_budget -> :ok
    end
  end

  defp offer_if_worth({:ok, %{note: note, todo: todo}}, m) do
    update(m, %{status: "offered", prompt: note, todo: todo})
    :ok
  end

  defp offer_if_worth({:ok, :skip}, _m), do: :ok

  defp offer_if_worth({:error, reason}, _m) do
    Logger.warning("margin notice failed: #{inspect(reason)}")
    :ok
  end

  @doc "Create an offered note directly."
  def offer(note_id, anchor, prompt, todo) do
    with {:ok, m} <-
           insert(note_id, %{
             anchor: anchor,
             kind: "notice",
             status: "offered",
             prompt: prompt,
             todo: todo
           }) do
      broadcast(m)
      {:ok, m}
    end
  end

  @doc """
  Ask the agent directly: a `Q? …` line, or text I selected (`focus`) within
  `line`. It thinks it through straight away.
  """
  def ask(note_id, line, context, focus \\ nil, pictures \\ []) do
    focus = if is_binary(focus) and String.trim(focus) != "", do: String.slice(focus, 0, 1_000)

    with {:ok, m} <-
           insert(note_id, %{anchor: line, kind: "question", status: "thinking", focus: focus}) do
      broadcast(m)
      run(fn -> think(m, context, pictures) end)
      {:ok, to_map(m)}
    end
  end

  @doc ~s|The writer's answer to an offered note: "yes", "todo" or "no".|
  def respond(id, action, context \\ "") do
    m = Repo.get!(MarginNote, id)

    status = %{"yes" => "thinking", "todo" => "todo", "no" => "dismissed"}[action]

    with {:ok, m} <- update(m, %{status: status}) do
      maybe_think(action, m, context)
      {:ok, to_map(m)}
    end
  end

  defp maybe_think("yes", m, context), do: run(fn -> think(m, context) end)
  defp maybe_think(_action, _m, _context), do: :ok

  @max_query 200

  @doc "Run the searches the writer approved."
  def approve(id, queries) do
    m = Repo.get!(MarginNote, id)

    queries =
      queries
      |> Enum.filter(&(is_binary(&1) and &1 != ""))
      # a search is a few words: anything longer is trimmed, not sent on
      |> Enum.map(&String.slice(&1, 0, @max_query))
      |> Enum.take(5)

    with {:ok, m} <- update(m, %{status: "researching", queries: queries}) do
      run(fn -> research(m) end)
      {:ok, to_map(m)}
    end
  end

  @doc ~s|Close a note: "inserted" (answer added to the text) or "dismissed".|
  def finish(id, status) when status in ["inserted", "dismissed"] do
    MarginNote |> Repo.get!(id) |> update(%{status: status})
  end

  @doc "The line a card belongs to was edited: follow it."
  def reanchor(id, text) when is_binary(text) and text != "" do
    with {:ok, m} <-
           MarginNote |> Repo.get!(id) |> update(%{anchor: String.slice(text, 0, 1_000)}),
         do: {:ok, to_map(m)}
  end

  @doc "Bring a dismissed note back to where it was."
  def restore(id) do
    m = Repo.get!(MarginNote, id)

    status =
      cond do
        m.research -> "answered"
        m.answer -> "proposed"
        true -> "offered"
      end

    with {:ok, m} <- update(m, %{status: status}), do: {:ok, to_map(m)}
  end

  @doc """
  "Show your work": everything the agents did for a note, newest first,
  including dismissed and inserted ones (never the lines they skipped).
  """
  def work(note_id) do
    MarginNote
    |> where([m], m.note_id == ^note_id and m.status != "skipped")
    |> order_by(desc: :inserted_at, desc: :id)
    |> Repo.all()
    |> Enum.map(&work_map/1)
  end

  defp work_map(m),
    do: m |> to_map() |> Map.merge(%{inserted_at: m.inserted_at, updated_at: m.updated_at})

  def update(%MarginNote{} = m, attrs) do
    with {:ok, m} <- m |> MarginNote.changeset(attrs) |> Repo.update() do
      broadcast(m)
      {:ok, m}
    end
  end

  def to_map(%MarginNote{} = m) do
    Map.take(m, [
      :id,
      :note_id,
      :anchor,
      :kind,
      :status,
      :prompt,
      :todo,
      :focus,
      :answer,
      :research,
      :queries,
      :todos,
      :sources,
      :error
    ])
  end

  defp think(m, context, pictures \\ []) do
    # The agent's note tools see only this note's space. (The note may have
    # been deleted meanwhile, taking this margin note with it: nothing to do.)
    case Notes.get_note_internal(m.note_id) do
      nil -> :ok
      note -> think_in(m, context, note.space, pictures)
    end
  end

  # Demo visitors spend from the daily budget before any model call.
  defp think_in(m, context, space, pictures) do
    with :ok <- Budget.spend(space, :think),
         {:ok, %{answer: answer, queries: queries} = result} <-
           Think.run(m.anchor, context, m.note_id, m.focus, space,
             pictures: Pictures.blocks(space, pictures),
             # A shared note has a guest's words in it: no searching the
             # owner's other notes, so nothing a guest wrote can pull them in.
             note_tools: is_nil(Lyreboard.Sharing.active(space, m.note_id))
           ) do
      update(m, %{
        status: "proposed",
        answer: answer,
        queries: queries,
        todos: Map.get(result, :todos, [])
      })
    else
      {:error, :budget_exhausted} -> stopped(m, space, :think)
      {:error, reason} -> fail(m, reason)
    end
  end

  defp research(m) do
    case Notes.get_note_internal(m.note_id) do
      nil -> :ok
      note -> research(m, note.space)
    end
  end

  defp research(m, space) do
    with :ok <- Budget.spend(space, :research),
         {:ok, %{answer: answer, sources: sources}} <-
           Research.run(m.focus || m.anchor, m.answer || "", m.queries, space: space) do
      update(m, %{status: "answered", research: answer, sources: sources})
    else
      {:error, :budget_exhausted} -> stopped(m, space, :research)
      {:error, reason} -> fail(m, reason)
    end
  end

  # A limit stopped it: say whose, and when it's back.
  defp stopped(m, space, agent),
    do: update(m, %{status: "failed", error: Message.for(space, agent)})

  defp fail(m, reason) do
    Logger.warning("margin agent failed: #{inspect(reason)}")
    update(m, %{status: "failed", error: "Couldn't finish that one."})
  end

  defp run(fun), do: Task.Supervisor.start_child(Lyreboard.Companion.TaskSupervisor, fun)

  defp seen?(note_id, line) do
    MarginNote |> where([m], m.note_id == ^note_id and m.anchor == ^line) |> Repo.exists?()
  end

  defp insert(note_id, attrs) do
    %MarginNote{note_id: note_id} |> MarginNote.changeset(attrs) |> Repo.insert()
  end

  defp broadcast(m),
    do: Phoenix.PubSub.broadcast(Lyreboard.PubSub, topic(m.note_id), {:margin, to_map(m)})

  @doc "Is margin note `id` attached to note `note_id`?"
  def belongs_to?(id, note_id) when is_integer(id) do
    MarginNote |> where([m], m.id == ^id and m.note_id == ^note_id) |> Repo.exists?()
  end

  def belongs_to?(_, _), do: false
end
