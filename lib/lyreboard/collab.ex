defmodule Lyreboard.Collab do
  @moduledoc """
  Live co-editing of Notes. One `Lyreboard.Collab.NoteDoc` process per open
  note holds its Yjs document, syncs connected editors and persists the state
  (debounced) together with a plain-text body.
  """

  alias Lyreboard.Collab.NoteDoc

  @registry Lyreboard.Collab.Registry
  @supervisor Lyreboard.Collab.Supervisor

  @doc "PubSub topic for a note's document (editors subscribe via the channel)."
  def topic(note_id), do: "note:#{note_id}"

  @doc "Find or start the document process for a note."
  @spec ensure_doc(integer()) :: {:ok, pid()} | {:error, term()}
  def ensure_doc(note_id, attempts \\ 20) when is_integer(note_id) do
    spec = {NoteDoc, note_id: note_id, name: {:via, Registry, {@registry, note_id}}}

    result =
      case Registry.lookup(@registry, note_id) do
        [{pid, _}] -> {:ok, pid}
        [] -> DynamicSupervisor.start_child(@supervisor, spec)
      end

    case result do
      {:ok, pid} -> live_or_retry(pid, note_id, attempts)
      {:error, {:already_started, pid}} -> live_or_retry(pid, note_id, attempts)
      {:error, reason} -> {:error, reason}
    end
  end

  # The Registry drops a stopped process's name asynchronously, so a lookup
  # can briefly return a dead pid (e.g. a reconnect racing the idle shutdown).
  defp live_or_retry(pid, note_id, attempts) do
    cond do
      Process.alive?(pid) -> {:ok, pid}
      attempts > 0 -> Process.sleep(5) && ensure_doc(note_id, attempts - 1)
      true -> {:error, :doc_unavailable}
    end
  end

  @doc "Stop a note's document process (if running), persisting unsaved changes."
  @spec stop_doc(integer()) :: :ok
  def stop_doc(note_id) do
    case Registry.lookup(@registry, note_id) do
      [{pid, _}] -> DynamicSupervisor.terminate_child(@supervisor, pid) && :ok
      [] -> :ok
    end
  end

  @doc "Plain text of the live document."
  defdelegate text(pid), to: NoteDoc
  @doc "Full document state as a Yjs v1 update."
  defdelegate state(pid), to: NoteDoc
  @doc "Apply a Yjs v1 update that did not come from a channel."
  defdelegate apply_update(pid, update), to: NoteDoc
  @doc "Persist now if there are unsaved changes; returns once written."
  defdelegate flush(pid), to: NoteDoc
  defdelegate edit(pid, fun), to: NoteDoc

  @doc """
  Save every note that's open for editing right now (their latest edits may
  still be in the debounce window). For agents that read across notes.
  """
  def flush_open(note_ids) do
    ids = MapSet.new(note_ids)

    for {id, pid} <- Registry.select(@registry, [{{:"$1", :"$2", :_}, [], [{{:"$1", :"$2"}}]}]),
        MapSet.member?(ids, id) do
      try do
        NoteDoc.flush(pid)
      catch
        :exit, _ -> :ok
      end
    end

    :ok
  end

  defdelegate read(pid, fun), to: NoteDoc
end
