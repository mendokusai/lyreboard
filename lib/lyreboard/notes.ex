defmodule Lyreboard.Notes do
  @moduledoc """
  The Notes context: creating, editing and listing Notes.

  Every read takes a `Lyreboard.Space`: the owner's notes and each demo
  visitor's sandbox never mix. `get_note_internal/1` is for trusted server
  code that already checked the space (the collaborative document, agents
  working on a note they were given).
  """
  import Ecto.Query, warn: false

  alias Lyreboard.Notes.Note
  alias Lyreboard.Repo

  @doc "A space's notes, most recently edited first."
  def list_notes("share:" <> _ = guest) do
    case Lyreboard.Sharing.note(guest) do
      nil -> []
      note -> [note]
    end
  end

  def list_notes(space) when is_binary(space) do
    Repo.all(
      from n in Note,
        where: n.space == ^space and is_nil(n.deleted_at),
        order_by: [desc: n.updated_at, desc: n.id]
    )
  end

  def get_note!("share:" <> _ = guest, id) do
    get_note(guest, id) || raise Ecto.NoResultsError, queryable: Note
  end

  def get_note!(space, id) when is_binary(space) do
    get_note(space, id) || raise Ecto.NoResultsError, queryable: Note
  end

  # A guest opens only the shared note, while its link works.
  def get_note("share:" <> _ = guest, id) do
    with id when is_integer(id) <- cast_id(id),
         %Note{id: ^id} = note <- Lyreboard.Sharing.note(guest) do
      note
    else
      _ -> nil
    end
  end

  def get_note(space, id) when is_binary(space) do
    case cast_id(id) do
      nil ->
        nil

      id ->
        Repo.one(
          from n in Note, where: n.id == ^id and n.space == ^space and is_nil(n.deleted_at)
        )
    end
  end

  @doc "Trusted callers only: a note by id, whatever its space."
  def get_note_internal(id), do: Repo.get(Note, id)

  def create_note(space, attrs \\ %{})
  def create_note("share:" <> _, _attrs), do: {:error, :not_allowed}

  def create_note(space, attrs) when is_binary(space) do
    %Note{space: space} |> Note.changeset(attrs) |> Repo.insert() |> notify()
  end

  defp cast_id(id) when is_integer(id), do: id

  defp cast_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp cast_id(_), do: nil

  def update_note(%Note{} = note, attrs) do
    note |> Note.changeset(attrs) |> Repo.update() |> notify()
  end

  @doc "PubSub topic announcing `{:note_changed, id, space}` after any note write."
  def changes_topic, do: "notes:changes"

  @doc """
  Keyword search over my notes (for the margin agent's `search_notes` tool):
  notes containing any word of the query (3+ letters), best matches first,
  each with a snippet around the first hit.
  """
  def search(space, query, opts \\ []) when is_binary(space) do
    exclude = Keyword.get(opts, :exclude)
    limit = Keyword.get(opts, :limit, 5)

    terms =
      query
      |> String.downcase()
      |> String.split(~r/[^\p{L}\p{N}_-]+/u, trim: true)
      |> Enum.filter(&(String.length(&1) >= 3))

    if terms == [] do
      []
    else
      from(n in Note, where: n.space == ^space and is_nil(n.deleted_at))
      |> Repo.all()
      |> Enum.reject(&(&1.id == exclude))
      |> Enum.map(fn note ->
        text = String.downcase(note.title <> "\n" <> note.body)
        {note, Enum.count(terms, &String.contains?(text, &1))}
      end)
      |> Enum.filter(fn {_, score} -> score > 0 end)
      |> Enum.sort_by(fn {note, score} -> {-score, note.id} end)
      |> Enum.take(limit)
      |> Enum.map(fn {note, _} ->
        %{id: note.id, title: Note.display_title(note), snippet: snippet(note.body, terms)}
      end)
    end
  end

  defp snippet(body, terms) do
    lower = String.downcase(body)

    start =
      terms
      |> Enum.map(fn t -> :binary.match(lower, t) end)
      |> Enum.flat_map(fn
        {i, _} -> [i]
        :nomatch -> []
      end)
      |> Enum.min(fn -> 0 end)

    # Cut on character boundaries: the match offset is in bytes, so convert
    # it, or an accent or emoji split in half makes the snippet invalid text.
    chars_before = body |> binary_part(0, start) |> String.length()

    body
    |> String.slice(max(chars_before - 60, 0), 200)
    |> String.replace("\n", " ")
  end

  @doc "Every note's title and body: the corpus the companion learns from."
  def all_texts(space) when is_binary(space) do
    Repo.all(
      from n in Note, where: n.space == ^space and is_nil(n.deleted_at), select: [n.title, n.body]
    )
    |> List.flatten()
  end

  defp notify({:ok, %Note{id: id, space: space}} = result) do
    Phoenix.PubSub.broadcast(Lyreboard.PubSub, changes_topic(), {:note_changed, id, space})
    result
  end

  defp notify(other), do: other

  @doc "Delete a note softly: hidden everywhere, but restorable (`restore/2`)."
  def soft_delete(space, id) do
    cond do
      Lyreboard.Space.guest?(space) ->
        {:error, :not_allowed}

      note = get_note(space, id) ->
        # Save edits still waiting in the open document first: deleting is
        # soft, and a restore must bring back everything.
        :ok = Lyreboard.Collab.flush_open([note.id])
        note = Repo.get!(Note, note.id)

        note
        |> Ecto.Changeset.change(deleted_at: DateTime.utc_now())
        |> Repo.update()
        |> notify()
        |> deleted()

      true ->
        {:error, :not_found}
    end
  end

  # A deleted note's share links stop for good (restoring doesn't revive
  # them), and anyone with it open is told it's gone.
  defp deleted({:ok, note} = result) do
    Lyreboard.Sharing.stop_note(note.id)
    Phoenix.PubSub.broadcast(Lyreboard.PubSub, "note_title:#{note.id}", :deleted)
    result
  end

  defp deleted(other), do: other

  @doc "Bring back a softly deleted note."
  def restore(space, id) do
    with false <- Lyreboard.Space.guest?(space),
         id when is_integer(id) <- cast_id(id),
         %Note{} = note <-
           Repo.one(
             from n in Note, where: n.id == ^id and n.space == ^space and not is_nil(n.deleted_at)
           ) do
      note |> Ecto.Changeset.change(deleted_at: nil) |> Repo.update() |> notify()
    else
      true -> {:error, :not_allowed}
      _ -> {:error, :not_found}
    end
  end

  @doc "A space's deleted notes, most recently deleted first."
  def list_deleted("share:" <> _), do: []

  def list_deleted(space) when is_binary(space) do
    Repo.all(
      from n in Note,
        where: n.space == ^space and not is_nil(n.deleted_at),
        order_by: [desc: n.deleted_at, desc: n.id]
    )
  end

  @doc "Erase a note for good (demo sandbox sweeps only)."
  def delete_note(%Note{} = note) do
    # Stop its live document first so a reused id can't inherit stale content.
    :ok = Lyreboard.Collab.stop_doc(note.id)
    :ok = Lyreboard.Images.delete_for_note(note.id)
    Repo.delete(note)
  end

  @doc """
  Store a note's collaborative state with its derived plain-text body.
  Called by `Lyreboard.Collab` only; `body` is kept for the list, word count and agents.
  """
  @spec save_content(integer(), binary(), String.t(), list() | nil) ::
          {:ok, Note.t()} | {:error, :not_found}
  def save_content(note_id, yjs_state, body, todos \\ nil)
      when is_binary(yjs_state) and is_binary(body) do
    case Repo.get(Note, note_id) do
      nil ->
        {:error, :not_found}

      %Note{deleted_at: %DateTime{}} ->
        {:error, :deleted}

      note ->
        note
        |> Ecto.Changeset.change(
          [yjs_state: yjs_state, body: body] ++ if(todos, do: [todos: todos], else: [])
        )
        |> Repo.update()
        |> notify()
    end
  end

  def change_note(%Note{} = note, attrs \\ %{}), do: Note.changeset(note, attrs)
end
