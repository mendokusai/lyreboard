defmodule Lyreboard.Issues do
  @moduledoc """
  Lyreboard as an issue tracker. Any note can be an issue (status open,
  doing or done); its to-dos (checklists, `T?` lines) are its tasks. The
  board and the to-do list span a space's notes, so they inherit the same
  walls as everything else: they're built from `Notes.list_notes/1`.

  To-dos can be ticked or added from outside the editor (the to-do list, an
  agent); the change goes through the note's live document, so open editors
  see it at once.
  """
  alias Lyreboard.{Collab, Notes, Space}

  @statuses ~w(open doing done)

  def statuses, do: @statuses

  @doc "Make a note an issue (or change its status), or stop it being one (nil)."
  def set_status(space, note_id, status) when status in [nil | @statuses] do
    cond do
      not (Space.owner?(space) or Space.demo?(space)) ->
        {:error, :not_allowed}

      note = Notes.get_note(space, note_id) ->
        note |> Ecto.Changeset.change(status: status) |> Lyreboard.Repo.update() |> announce()

      true ->
        {:error, :not_found}
    end
  end

  def set_status(_space, _note_id, _status), do: {:error, :invalid_status}

  # Open note pages (any tab, any collaborator) follow status changes,
  # whoever made them: an agent, another device.
  defp announce({:ok, note} = result) do
    Phoenix.PubSub.broadcast(Lyreboard.PubSub, "note_title:#{note.id}", {:status, note.status})
    result
  end

  defp announce(other), do: other

  @doc "A space's issues by status, with their to-do progress."
  def board(space) do
    issues =
      for note <- Notes.list_notes(space), note.status in @statuses do
        %{
          id: note.id,
          title: Notes.Note.display_title(note),
          status: note.status,
          done: Enum.count(note.todos, & &1["done"]),
          total: length(note.todos),
          updated_at: note.updated_at
        }
      end

    Map.new(@statuses, fn s -> {String.to_atom(s), Enum.filter(issues, &(&1.status == s))} end)
  end

  @doc "Every to-do in a space's notes: open ones first, then done."
  def todos(space) do
    items =
      for note <- Notes.list_notes(space), {todo, index} <- Enum.with_index(note.todos) do
        %{
          note_id: note.id,
          note_title: Notes.Note.display_title(note),
          index: index,
          text: todo["text"],
          done: todo["done"] == true
        }
      end

    {done, open} = Enum.split_with(items, & &1.done)
    open ++ done
  end

  @doc "Tick or untick a to-do in a note the space can open."
  def set_todo(space, note_id, index, done) do
    in_note(space, note_id, &Collab.Content.set_todo(&1, index, done))
  end

  @doc "Add a to-do to a note the space can open."
  def add_todo(space, note_id, text) do
    case String.trim(text || "") do
      "" -> {:error, :empty}
      text -> in_note(space, note_id, &Collab.Content.append_todo(&1, String.slice(text, 0, 500)))
    end
  end

  defp in_note(space, note_id, fun) do
    with %Notes.Note{id: id} <- Notes.get_note(space, note_id) || {:error, :not_found},
         {:ok, pid} <- Collab.ensure_doc(id),
         :ok <- Collab.edit(pid, fun) do
      Collab.flush(pid)
    end
  end
end
