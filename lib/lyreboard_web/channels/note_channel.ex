defmodule LyreboardWeb.NoteChannel do
  @moduledoc """
  Yjs sync for one note, speaking the protocol of the `y-phoenix-channel`
  client: binary `yjs_sync` (handshake) and `yjs` (updates, awareness) in;
  binary `yjs` out. Adds two Lyreboard events:

    * `synced` – pushed to the sender once the server has applied one of its
      document updates (drives the "Saved" indicator);
    * `flush` – request/reply: persist now, reply `:ok` once written (used
      before navigating away).
  """
  use Phoenix.Channel
  require Logger

  alias Lyreboard.Budget.Message
  alias Lyreboard.Collab
  alias Lyreboard.Collab.NoteDoc
  alias Lyreboard.Companion.Agents.{Describe, ReadList}
  alias Lyreboard.Companion.{Pictures, Spellcheck, VocabularyServer}
  alias Lyreboard.Margin
  alias Yex.Sync

  @impl true
  def join("note:" <> raw_id, _payload, socket) do
    # Only notes in this socket's space can be opened.
    with {note_id, ""} <- Integer.parse(raw_id),
         %Lyreboard.Notes.Note{} <- Lyreboard.Notes.get_note(socket.assigns.space, note_id),
         {:ok, pid} <- Collab.ensure_doc(note_id) do
      Process.monitor(pid)
      :ok = NoteDoc.join(pid, self())
      Phoenix.PubSub.subscribe(Lyreboard.PubSub, Margin.topic(note_id))
      Phoenix.PubSub.subscribe(Lyreboard.PubSub, "note_title:#{note_id}")
      {:ok, assign(socket, note_id: note_id, doc_pid: pid)}
    else
      _ -> {:error, %{reason: "not_found"}}
    end
  end

  @impl true
  def handle_in("yjs_sync", {:binary, message}, socket) do
    process(socket, message)
    {:noreply, socket}
  end

  def handle_in("yjs", {:binary, message}, socket) do
    process(socket, message)
    if document_update?(message), do: push(socket, "synced", %{})
    {:noreply, socket}
  end

  # Type-ahead: the text before the cursor in, the suggestion (or nil) out.
  def handle_in("suggest", %{"before" => before}, socket) when is_binary(before) do
    text =
      before
      |> String.slice(-200..-1//1)
      |> then(&VocabularyServer.suggest(socket.assigns.space, &1))

    {:reply, {:ok, %{text: text}}, socket}
  end

  # The picture's agent options: Read list (a picture of a list becomes
  # to-dos) and Describe (alt text). Not for share guests.
  def handle_in(event, %{"src" => src}, socket)
      when event in ["read_list", "describe"] and is_binary(src) do
    if companion_allowed?(socket) do
      ref = socket_ref(socket)
      space = socket.assigns.space
      agent = if event == "describe", do: :describe, else: :read_list

      Task.Supervisor.start_child(Lyreboard.Companion.TaskSupervisor, fn ->
        Phoenix.Channel.reply(ref, {:ok, picture_agent(agent, space, src)})
      end)

      {:noreply, socket}
    else
      {:reply, {:error, %{reason: "forbidden"}}, socket}
    end
  end

  # Spelling: runs in a task so a slow model never blocks this channel's live
  # sync; replies when the agent answers.
  def handle_in("spellcheck", %{"text" => text}, socket) when is_binary(text) do
    ref = socket_ref(socket)
    space = socket.assigns.space

    Task.Supervisor.start_child(Lyreboard.Companion.TaskSupervisor, fn ->
      # Whatever happens, reply: the editor shouldn't wait on silence.
      reply =
        try do
          case Spellcheck.check(space, text) do
            # stopped by a limit: no corrections, and why
            {:resting, message} -> %{text: text, corrections: [], resting: message}
            corrections -> %{text: text, corrections: corrections}
          end
        rescue
          error ->
            Logger.warning("spellcheck crashed: #{Exception.message(error)}")
            %{text: text, corrections: []}
        end

      Phoenix.Channel.reply(ref, {:ok, reply})
    end)

    {:noreply, socket}
  end

  # ── Margin agent ──────────────────────────────────────────────────────
  # Agent work is slow; it runs in supervised tasks and every change comes
  # back as a "margin" push (to every editor of the note).
  def handle_in("margin" <> _ = event, payload, socket) do
    if companion_allowed?(socket),
      do: margin(event, payload, socket),
      else: {:reply, {:error, %{reason: "forbidden"}}, socket}
  end

  def handle_in("flush", _payload, socket) do
    case NoteDoc.flush(socket.assigns.doc_pid) do
      :ok -> {:reply, :ok, socket}
      {:error, _} -> {:reply, :error, socket}
    end
  end

  defp margin("margin_list", _payload, socket) do
    {:reply, {:ok, %{notes: Margin.list(socket.assigns.note_id)}}, socket}
  end

  defp margin("margin_line", %{"text" => text} = payload, socket) when is_binary(text) do
    note_id = socket.assigns.note_id
    context = payload["context"] || ""
    start_companion_task(fn -> Margin.notice(note_id, String.slice(text, 0, 1_000), context) end)
    {:noreply, socket}
  end

  defp margin("margin_ask", %{"text" => text} = payload, socket) when is_binary(text) do
    {:ok, m} =
      Margin.ask(
        socket.assigns.note_id,
        String.slice(text, 0, 1_000),
        payload["context"] || "",
        payload["focus"],
        # pictures near the line, so the agent can see them (space-checked later)
        List.wrap(payload["pictures"]) |> Enum.take(2)
      )

    {:reply, {:ok, m}, socket}
  end

  defp margin("margin_respond", %{"id" => id, "action" => action} = payload, socket)
       when action in ["yes", "todo", "no"] do
    with_own_margin(socket, id, fn -> Margin.respond(id, action, payload["context"] || "") end)
  end

  defp margin("margin_approve", %{"id" => id, "queries" => queries}, socket)
       when is_list(queries) do
    with_own_margin(socket, id, fn -> Margin.approve(id, queries) end)
  end

  defp margin("margin_finish", %{"id" => id, "status" => status}, socket)
       when status in ["inserted", "dismissed"] do
    with_own_margin(socket, id, fn ->
      with {:ok, m} <- Margin.finish(id, status), do: {:ok, Margin.to_map(m)}
    end)
  end

  defp margin("margin_reanchor", %{"id" => id, "text" => text}, socket)
       when is_binary(text) and text != "" do
    with_own_margin(socket, id, fn -> Margin.reanchor(id, text) end)
  end

  defp margin(_event, _payload, socket), do: {:reply, {:error, %{reason: "bad_request"}}, socket}

  defp with_own_margin(socket, id, fun) do
    if Margin.belongs_to?(id, socket.assigns.note_id) do
      case fun.() do
        {:ok, m} -> {:reply, {:ok, m}, socket}
        _ -> {:reply, {:error, %{reason: "failed"}}, socket}
      end
    else
      {:reply, {:error, %{reason: "not_found"}}, socket}
    end
  end

  # S4/S5 fill this in: only the owner may spend on the companion (guests
  # can co-edit but never run agents). Everyone is the owner until login.
  # Guests of a shared note co-edit, but never run (or see) the agents.
  defp companion_allowed?(socket), do: not Lyreboard.Space.guest?(socket.assigns.space)

  defp picture_agent(agent, space, src) do
    with {:ok, block} <- Pictures.block(space, src),
         :ok <- Lyreboard.Budget.spend(space, agent),
         {:ok, result} <- run_picture_agent(agent, block, space) do
      result
    else
      :error ->
        %{error: "That picture isn't available."}

      {:error, :budget_exhausted} ->
        %{resting: Message.for(space, agent)}

      {:error, reason} ->
        Logger.warning("#{agent} failed: #{inspect(reason)}")
        %{error: "Couldn't read that one. Try again?"}
    end
  rescue
    error ->
      Logger.warning("#{agent} crashed: #{Exception.message(error)}")
      %{error: "Couldn't read that one. Try again?"}
  end

  defp run_picture_agent(:read_list, block, space) do
    with {:ok, items} <- ReadList.run(block, space: space), do: {:ok, %{items: items}}
  end

  defp run_picture_agent(:describe, block, space) do
    with {:ok, alt} <- Describe.run(block, space: space), do: {:ok, %{alt: alt}}
  end

  defp start_companion_task(fun),
    do: Task.Supervisor.start_child(Lyreboard.Companion.TaskSupervisor, fun)

  @impl true
  def handle_info({:margin, m}, socket) do
    if companion_allowed?(socket), do: push(socket, "margin", m)
    {:noreply, socket}
  end

  def handle_info({:yjs, message, _from}, socket) do
    push(socket, "yjs", {:binary, message})
    {:noreply, socket}
  end

  def handle_info({:DOWN, _ref, :process, pid, _reason}, %{assigns: %{doc_pid: pid}} = socket) do
    # The document process restarted (e.g. idle shutdown raced a reconnect):
    # rejoin a fresh one and ask the client to resync.
    case Collab.ensure_doc(socket.assigns.note_id) do
      {:ok, new_pid} ->
        Process.monitor(new_pid)
        :ok = NoteDoc.join(new_pid, self())
        push(socket, "yjs_resync", %{})
        {:noreply, assign(socket, :doc_pid, new_pid)}

      {:error, reason} ->
        push(socket, "yjs_server_down", %{})
        {:stop, {:shutdown, reason}, socket}
    end
  end

  def handle_info({:DOWN, _, _, _, _}, socket), do: {:noreply, socket}

  # The note was deleted: this editor's live connection ends (its page
  # navigates away; a guest is disconnected by Sharing).
  def handle_info(:deleted, socket) do
    push(socket, "deleted", %{})
    {:stop, :normal, socket}
  end

  # Title and status changes are for the LiveView page, not the document.
  def handle_info({:title, _}, socket), do: {:noreply, socket}
  def handle_info({:status, _}, socket), do: {:noreply, socket}

  defp process(socket, message) do
    pid = socket.assigns.doc_pid

    case NoteDoc.process_message_v1(pid, message, self()) do
      :ok -> :ok
      {:ok, replies} -> Enum.each(replies, &push(socket, "yjs", {:binary, &1}))
      {:error, reason} -> Logger.warning("NoteChannel: bad yjs message: #{inspect(reason)}")
    end
  end

  # Only document updates from this client count towards "Saved";
  # handshake replies and awareness (cursors) don't.
  defp document_update?(message) do
    match?({:ok, {:sync, {:sync_update, _}}}, Sync.message_decode(message))
  end
end
