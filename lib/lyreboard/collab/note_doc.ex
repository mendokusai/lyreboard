defmodule Lyreboard.Collab.NoteDoc do
  @moduledoc """
  Holds one Note's Yjs document while anyone has it open.

  * On start: restores `yjs_state`, or seeds the document from the note's
    plain-text body (first time a note is opened collaboratively).
  * On every update: broadcasts it to the note's other editors and schedules
    a debounced write (`@flush_after` ms after the last change).
  * Editors register with `join/2`; when the last one leaves the document is
    flushed and the process stops after `@idle_shutdown` ms.
  """
  use Yex.DocServer
  require Logger

  alias Lyreboard.Collab
  alias Lyreboard.Collab.Content
  alias Lyreboard.Notes
  alias Yex.{Awareness, Sync}

  @flush_after 300
  @idle_shutdown 10_000

  def child_spec(opts) do
    note_id = Keyword.fetch!(opts, :note_id)

    %{
      id: {__MODULE__, note_id},
      start: {__MODULE__, :start_link, [[note_id: note_id], [name: Keyword.fetch!(opts, :name)]]},
      restart: :transient,
      shutdown: 5_000
    }
  end

  # ── Public API ───────────────────────────────────────────────────────────
  def join(pid, editor), do: GenServer.call(pid, {:join, editor})
  def text(pid), do: GenServer.call(pid, :text)
  def state(pid), do: GenServer.call(pid, :state)
  def apply_update(pid, update), do: GenServer.call(pid, {:apply_update, update})
  def flush(pid), do: GenServer.call(pid, :flush)

  @doc "Read from the live document (returns `fun.(doc)`)."
  def read(pid, fun) when is_function(fun, 1) do
    case GenServer.call(pid, {:read, fun}) do
      {:error, {:raised, _}} = error -> error
      value -> value
    end
  end

  @doc "Change the document on the server; the change reaches every open editor."
  def edit(pid, fun) when is_function(fun, 1) do
    case GenServer.call(pid, {:edit, fun}) do
      {:error, _} = error -> error
      _ -> :ok
    end
  end

  # ── DocServer callbacks ──────────────────────────────────────────────────
  @impl true
  def init(opts, %{doc: doc} = state) do
    Process.flag(:trap_exit, true)
    note_id = Keyword.fetch!(opts, :note_id)

    case load(doc, note_id) do
      {:ok, dirty?} ->
        state =
          assign(state, %{
            note_id: note_id,
            topic: Collab.topic(note_id),
            editors: %{},
            # editor pid => awareness client ids it has set (its caret)
            presence: %{},
            dirty: false,
            flush_ref: nil,
            idle_ref: nil
          })

        state = if dirty?, do: mark_dirty(state), else: state
        {:ok, schedule_idle_shutdown(state)}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_update_v1(_doc, update, origin, state) do
    with {:ok, sync} <- Sync.get_update(update),
         {:ok, message} <- Sync.message_encode({:sync, sync}) do
      broadcast(origin, state.assigns.topic, message)
    end

    {:noreply, mark_dirty(state)}
  end

  @impl true
  def handle_awareness_update(awareness, %{added: a, updated: u, removed: r}, origin, state) do
    with {:ok, update} <- Awareness.encode_update(awareness, a ++ u ++ r),
         {:ok, message} <- Sync.message_encode({:awareness, update}) do
      broadcast(origin, state.assigns.topic, message)
    end

    {:noreply, track_presence(state, origin, a ++ u, r)}
  end

  # Remember which carets each editor connection set, so they can be removed
  # the moment it goes away (instead of after Yjs's 30s timeout).
  defp track_presence(state, editor, set, removed) when is_pid(editor) do
    if Map.has_key?(state.assigns.editors, editor) do
      presence =
        Map.update(
          state.assigns.presence,
          editor,
          MapSet.new(set),
          &MapSet.union(&1, MapSet.new(set))
        )
        |> Map.update!(editor, &MapSet.difference(&1, MapSet.new(removed)))

      assign(state, :presence, presence)
    else
      state
    end
  end

  defp track_presence(state, _origin, _set, _removed), do: state

  @impl true
  def handle_call({:join, editor}, _from, state) do
    ref = Process.monitor(editor)
    state = cancel_idle(state)
    {:reply, :ok, assign(state, :editors, Map.put(state.assigns.editors, editor, ref))}
  end

  def handle_call(:text, _from, state), do: {:reply, Content.to_text(state.doc), state}

  # A change made on the server (ticking a to-do from the list, an agent
  # adding one). It reaches open editors like any other update.
  # A bad read or edit (from an agent's arguments, say) is an error for the
  # caller, never a crash that would drop everyone editing this note.
  def handle_call({:read, fun}, _from, state),
    do: {:reply, safely(fn -> fun.(state.doc) end), state}

  def handle_call({:edit, fun}, _from, state) do
    result = safely(fn -> Yex.Doc.transaction(state.doc, fn -> fun.(state.doc) end) end)
    {:reply, result, state}
  end

  def handle_call(:state, _from, state) do
    {:ok, update} = Yex.encode_state_as_update(state.doc)
    {:reply, update, state}
  end

  def handle_call({:apply_update, update}, _from, state) do
    {:reply, Yex.apply_update(state.doc, update), state}
  end

  def handle_call(:flush, _from, state) do
    {result, state} = persist(state)
    {:reply, result, state}
  end

  @impl true
  def handle_info(:flush, state) do
    {_, state} = persist(assign(state, :flush_ref, nil))
    {:noreply, state}
  end

  def handle_info({:DOWN, _ref, :process, pid, _reason}, state) do
    editors = Map.delete(state.assigns.editors, pid)
    {carets, presence} = Map.pop(state.assigns.presence, pid, MapSet.new())

    # Its carets go at once; the removal is broadcast to the other editors.
    if state.awareness && MapSet.size(carets) > 0,
      do: Awareness.remove_states(state.awareness, MapSet.to_list(carets))

    state = assign(state, %{editors: editors, presence: presence})

    if editors == %{} do
      {_, state} = persist(state)
      {:noreply, schedule_idle_shutdown(state)}
    else
      {:noreply, state}
    end
  end

  def handle_info(:idle_shutdown, state) do
    if state.assigns.editors == %{}, do: {:stop, :normal, state}, else: {:noreply, state}
  end

  def handle_info({:EXIT, _pid, reason}, state), do: {:stop, reason, state}

  @impl true
  def terminate(_reason, state) do
    if state.assigns[:note_id], do: persist(state)
    :ok
  end

  # ── Internals ────────────────────────────────────────────────────────────
  defp load(doc, note_id) do
    case Notes.get_note_internal(note_id) do
      nil ->
        {:error, :not_found}

      %{yjs_state: state} when is_binary(state) ->
        :ok = Yex.apply_update(doc, state)
        {:ok, false}

      %{body: body} ->
        :ok = Content.seed(doc, body)
        {:ok, body != ""}
    end
  end

  defp broadcast(nil, topic, message),
    do: LyreboardWeb.Endpoint.broadcast(topic, "yjs", {:binary, message})

  defp broadcast(origin, topic, message),
    do: LyreboardWeb.Endpoint.broadcast_from(origin, topic, "yjs", {:binary, message})

  defp mark_dirty(state) do
    if ref = state.assigns.flush_ref, do: Process.cancel_timer(ref)
    ref = Process.send_after(self(), :flush, @flush_after)
    assign(state, %{dirty: true, flush_ref: ref})
  end

  defp safely(fun) do
    fun.()
  rescue
    e ->
      Logger.warning("NoteDoc: refused a server-side change: #{Exception.message(e)}")
      {:error, {:raised, Exception.message(e)}}
  end

  defp persist(%{assigns: %{dirty: false}} = state), do: {:ok, state}

  defp persist(state) do
    if ref = state.assigns.flush_ref, do: Process.cancel_timer(ref)
    {:ok, update} = Yex.encode_state_as_update(state.doc)

    case Notes.save_content(
           state.assigns.note_id,
           update,
           Content.to_text(state.doc),
           Content.todos(state.doc)
         ) do
      {:ok, _note} ->
        {:ok, assign(state, %{dirty: false, flush_ref: nil})}

      {:error, reason} ->
        Logger.error("NoteDoc #{state.assigns.note_id}: save failed: #{inspect(reason)}")
        {{:error, reason}, assign(state, :flush_ref, nil)}
    end
  end

  defp schedule_idle_shutdown(state) do
    state = cancel_idle(state)
    assign(state, :idle_ref, Process.send_after(self(), :idle_shutdown, @idle_shutdown))
  end

  defp cancel_idle(state) do
    if ref = state.assigns.idle_ref, do: Process.cancel_timer(ref)
    assign(state, :idle_ref, nil)
  end
end
