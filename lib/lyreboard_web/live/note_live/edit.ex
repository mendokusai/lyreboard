defmodule LyreboardWeb.NoteLive.Edit do
  use LyreboardWeb, :live_view

  alias Lyreboard.{Issues, Notes, Sharing, Space}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    note = Notes.get_note!(socket.assigns.space, id)
    if connected?(socket), do: Phoenix.PubSub.subscribe(Lyreboard.PubSub, title_topic(note.id))

    # Demo: the banner's lookups-left count follows the margin agent's work.
    if connected?(socket) and Lyreboard.Space.demo?(socket.assigns.space),
      do: Phoenix.PubSub.subscribe(Lyreboard.PubSub, Lyreboard.Margin.topic(note.id))

    {:ok,
     socket
     |> assign(:note, note)
     |> assign(:page_title, Notes.Note.display_title(note))
     |> assign(:status, :idle)
     |> assign(:words, Notes.Note.word_count(note))
     |> LyreboardWeb.DemoAssigns.assign_demo_left()
     |> assign(:guest?, Space.guest?(socket.assigns.space))
     |> assign(:share, Sharing.active(socket.assigns.space, note.id))
     |> assign(:share_open?, false)
     |> assign(:form, to_form(Notes.change_note(note)))}
  end

  @impl true
  # Title: the body is collaborative (Yjs, see LyreboardWeb.NoteChannel), so
  # only the title travels through this form.
  def handle_event("save", %{"note" => attrs}, socket) do
    case Notes.update_note(socket.assigns.note, Map.take(attrs, ["title"])) do
      {:ok, note} ->
        Phoenix.PubSub.broadcast_from(
          Lyreboard.PubSub,
          self(),
          title_topic(note.id),
          {:title, note.title}
        )

        {:reply, %{saved: true},
         socket
         |> assign(note: note, status: :saved, page_title: Notes.Note.display_title(note))
         |> push_event("autosave:done", %{title: note.title})
         |> assign(:form, to_form(Notes.change_note(note)))}

      {:error, changeset} ->
        {:reply, %{saved: false},
         socket
         |> assign(status: :error, form: to_form(changeset, action: :validate))
         |> push_event("autosave:done", %{title: attrs["title"]})}
    end
  end

  # Issues: make this note an issue, move it along, or stop it being one.
  def handle_event("set_status", %{"status" => status}, socket) do
    status = if status in Issues.statuses(), do: status

    # Replies, so the editor knows when to put the cursor back (I?).
    case Issues.set_status(socket.assigns.space, socket.assigns.note.id, status) do
      {:ok, note} -> {:reply, %{status: note.status}, assign(socket, :note, note)}
      _ -> {:reply, %{status: socket.assigns.note.status}, socket}
    end
  end

  # A limit kicked in while writing (spelling resting): refresh the banners.
  def handle_event("budget_changed", _params, socket),
    do: {:noreply, LyreboardWeb.DemoAssigns.assign_demo_left(socket)}

  # Sharing: a link anyone can use to co-edit this note, for 7 days.
  # Deleted, but not forgotten: it can be restored from Deleted in the list.
  def handle_event("delete", _params, socket) do
    case Notes.soft_delete(socket.assigns.space, socket.assigns.note.id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> put_flash(:info, "Deleted. You can bring it back from Deleted in your notes.")
         |> push_navigate(to: ~p"/")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("share_open", _params, socket) do
    case Sharing.create(socket.assigns.space, socket.assigns.note.id) do
      {:ok, share} -> {:noreply, assign(socket, share: share, share_open?: true)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("share_close", _params, socket),
    do: {:noreply, assign(socket, :share_open?, false)}

  def handle_event("share_stop", _params, socket) do
    Sharing.stop(socket.assigns.space, socket.assigns.note.id)
    {:noreply, assign(socket, share: nil, share_open?: false)}
  end

  # The editor hook reports when the server has every body edit…
  def handle_event("body_saved", _params, socket) do
    status = if socket.assigns.status == :error, do: :error, else: :saved
    {:noreply, assign(socket, :status, status)}
  end

  # …and the live word count (including collaborators' edits).
  def handle_event("word_count", %{"words" => words}, socket) when is_integer(words) do
    {:noreply, assign(socket, :words, words)}
  end

  @impl true
  # A collaborator renamed the note. (LiveView won't overwrite the field while
  # this user has it focused, so their own typing is never clobbered.)
  # Deleted (here, in another tab, by an agent): leave the note.
  def handle_info(:deleted, socket) do
    {:noreply,
     socket
     |> put_flash(:info, "That note was deleted. It can be restored from Deleted in your notes.")
     |> push_navigate(to: ~p"/")}
  end

  def handle_info({:status, status}, socket),
    do: {:noreply, assign(socket, :note, %{socket.assigns.note | status: status})}

  def handle_info({:title, title}, socket) do
    note = %{socket.assigns.note | title: title}

    {:noreply,
     socket
     |> assign(note: note, page_title: Notes.Note.display_title(note))
     |> assign(:form, to_form(Notes.change_note(note)))}
  end

  def handle_info({:margin, _m}, socket),
    do: {:noreply, LyreboardWeb.DemoAssigns.assign_demo_left(socket)}

  defp title_topic(note_id), do: "note_title:#{note_id}"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} space={@space} demo_left={@demo_left} reduced={@reduced}>
      <:leading>
        <%!-- An issue goes back to the issues: the plain list doesn't show it. --%>
        <a
          href={if @note.status, do: ~p"/?filter=issues", else: ~p"/"}
          id="back-link"
          class="-ml-2 flex items-center gap-1 rounded-md py-2 pl-1 pr-3 text-[15px] text-[var(--shell-ink)]"
        >
          <svg
            class="size-5"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            stroke-width="2"
            stroke-linecap="round"
            stroke-linejoin="round"
            aria-hidden="true"
          >
            <path d="M15 6l-6 6 6 6" />
          </svg>
          Notes
        </a>
      </:leading>
      <:trailing>
        <%!-- The save status and the note's menu share the top right. --%>
        <div class="note-actions flex items-center">
          <span class="save-indicator flex items-center pl-2 text-[13px] text-[var(--shell-muted)]">
            <span id="save-pending" phx-update="ignore" hidden>Saving…</span>
            <span
              id="save-status"
              aria-live="polite"
              class={[
                "flex items-center gap-1.5",
                @status == :error && "is-error text-[var(--shell-danger)]"
              ]}
            >
              <span
                :if={@status in [:saved, :error]}
                class={[
                  "saved-dot size-1.5 rounded-full",
                  if(@status == :error, do: "bg-[var(--shell-danger)]", else: "bg-[var(--accent)]")
                ]}
                aria-hidden="true"
              >
              </span>
              {status_text(@status)}
            </span>
          </span>
          <button
            type="button"
            id="note-menu-button"
            popovertarget="note-menu"
            aria-haspopup="true"
            aria-label="Note menu"
            class="note-menu-button grid size-11 place-items-center rounded-full"
          >
            <svg
              class="size-[22px]"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              stroke-width="1.8"
              stroke-linecap="round"
              aria-hidden="true"
            >
              <path d="M4 7h16M4 12h16M4 17h16" />
            </svg>
          </button>
          <div id="note-menu" popover class="note-menu" data-menu>
            <a id="work-link" href={~p"/notes/#{@note.id}/work"} class="note-menu-item">
              <.menu_icon name="work" /> Agent work
            </a>
            <span :if={!@guest?} id="image-picker" phx-update="ignore" class="contents">
              <button id="add-image" type="button" class="note-menu-item" data-menu-close>
                <.menu_icon name="picture" /><span data-label>Picture</span>
              </button>
              <input id="image-input" type="file" accept="image/*" hidden />
            </span>
            <span :if={!@guest?} id="voice-note-wrap" phx-update="ignore" class="contents">
              <button id="voice-note" type="button" class="note-menu-item" data-menu-close>
                <.menu_icon name="voice" /><span data-label>Voice note</span>
              </button>
            </span>
            <span id="copy-note-wrap" phx-update="ignore" class="contents">
              <button id="copy-note" type="button" class="note-menu-item">
                <.menu_icon name="copy" /><span data-label>Copy</span>
              </button>
            </span>
            <button
              :if={!@guest?}
              id="share-button"
              type="button"
              class="note-menu-item"
              phx-click="share_open"
              data-menu-close
            >
              <.menu_icon name="share" /> {if @share, do: "Shared", else: "Share"}
            </button>
            <button
              :if={!@guest?}
              id="delete-note"
              type="button"
              class="note-menu-item is-danger"
              phx-click="delete"
              data-menu-close
            >
              <.menu_icon name="delete" /> Delete
            </button>
          </div>
        </div>
      </:trailing>

      <div
        id="note-editor"
        phx-hook="NoteEditor"
        data-note-id={@note.id}
        data-presence-role={presence_role(@space)}
        class="max-w-[65ch]"
      >
        <.form for={@form} id="note-form" phx-change="save">
          <label for="note-title" class="sr-only">Title</label>
          <textarea
            id="note-title"
            name={@form[:title].name}
            rows="1"
            placeholder="Title"
            phx-debounce="400"
            autocomplete="off"
            enterkeyhint="next"
            class="block w-full resize-none border-0 bg-transparent p-0 text-[30px] font-bold leading-tight tracking-[-0.02em] [field-sizing:content] placeholder:text-[var(--ink-muted)]/80 focus:outline-none"
          >{Phoenix.HTML.Form.normalize_value("textarea", @form[:title].value)}</textarea>
          <p
            :for={msg <- Enum.map(@form[:title].errors, &translate_error/1)}
            class="mt-1 text-[14px] text-[var(--danger)]"
          >
            {msg}
          </p>
        </.form>
        <p id="note-meta" class="tabular mb-2 mt-1.5 text-[13px] text-[var(--ink-muted)]">
          Edited {LyreboardWeb.RelativeTime.format(@note.updated_at)} · {word_label(@words)}
          <span id="presence" phx-update="ignore"></span>
          <span id="spell-review" phx-update="ignore"></span>
        </p>

        <%!-- The issue controls and share panel sit in slots that are always on
             the page (only their contents change), so LiveView never moves the
             editor below to make room, which would blur it mid-typing (I?). --%>
        <div id="issue-slot">
          <div
            :if={@note.status && issue_controls?(@space)}
            id="issue-controls"
            class="lyre-issue-controls"
          >
            <span :if={@note.status} class="flex flex-wrap items-center gap-2">
              <span class="text-[13px] text-[var(--ink-muted)]">Issue:</span>
              <button
                :for={s <- Issues.statuses()}
                id={"status-#{s}"}
                type="button"
                phx-click="set_status"
                phx-value-status={s}
                aria-pressed={to_string(@note.status == s)}
                class={["lyre-status", "is-#{s}", @note.status != s && "is-off"]}
              >
                {Layouts.status_label(s)}
              </button>
              <button
                id="not-issue"
                type="button"
                class="lyre-work-link text-[13px]"
                phx-click="set_status"
                phx-value-status=""
              >
                not an issue
              </button>
            </span>
          </div>
        </div>

        <div id="share-slot">
          <div :if={@share_open? && @share} id="share-panel" class="lyre-share-panel">
            <p class="text-[15px] font-bold">Share this note</p>
            <p class="mt-1 text-[14px] text-[var(--ink-muted)]">
              Anyone with this link can read and edit this note, without an account, until {Calendar.strftime(
                @share.expires_at,
                "%-d %b"
              )}. They can't see your other notes, and they can't run the agents.
            </p>
            <div class="mt-3 flex gap-2">
              <input
                id="share-url"
                type="text"
                readonly
                value={url(~p"/s/#{@share.token}")}
                class="min-w-0 flex-1 rounded-lg border border-[var(--rule)] bg-[var(--page)] px-3 py-2 text-[14px]"
              />
              <button
                id="share-copy"
                type="button"
                class="lyre-margin-btn is-primary"
                phx-click={JS.dispatch("lyreboard:copy", detail: %{from: "#share-url"})}
              >
                Copy
              </button>
            </div>
            <div class="mt-3 flex gap-2">
              <button id="share-stop" type="button" class="lyre-margin-btn" phx-click="share_stop">
                Stop sharing
              </button>
              <button id="share-done" type="button" class="lyre-margin-btn" phx-click="share_close">
                Done
              </button>
            </div>
          </div>
        </div>

        <%!-- First paint is the saved text; the NoteEditor hook replaces it with
             the live collaborative editor. LiveView must not patch inside. --%>
        <div id="note-body" phx-update="ignore" class="min-h-[60dvh]">
          <div class="lyre-prose lyre-first-paint">
            <p :for={line <- String.split(@note.body, "\n")}>{line}</p>
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end

  # Only the note's own space manages its issue status (not share guests).
  defp issue_controls?(space), do: Lyreboard.Space.owner?(space) or Lyreboard.Space.demo?(space)

  # How this person appears to the others editing the note (see presence.js).
  defp presence_role(space) do
    cond do
      Lyreboard.Space.owner?(space) -> "owner"
      Lyreboard.Space.demo?(space) -> "demo"
      true -> "guest"
    end
  end

  attr :name, :string, required: true

  # The menu's icons: one stroke family (24px grid, 1.8 stroke, round caps).
  defp menu_icon(assigns) do
    ~H"""
    <svg
      class="note-menu-icon"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.8"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
    >
      <%= case @name do %>
        <% "work" -> %>
          <path d="M4 19c2.5-7 6.5-11 15-14-1 6-4 11-11 13" /><path d="M8 15c2-.5 4-1.5 6-3" />
        <% "picture" -> %>
          <rect x="3.5" y="5" width="17" height="14" rx="2" /><circle cx="9" cy="10" r="1.6" /><path d="M20.5 16l-5-5-8.5 8" />
        <% "voice" -> %>
          <rect x="9" y="3.5" width="6" height="11" rx="3" /><path d="M5.5 11.5a6.5 6.5 0 0 0 13 0" /><path d="M12 18v2.5" />
        <% "copy" -> %>
          <rect x="8.5" y="8.5" width="11" height="11" rx="2" /><path d="M15.5 8.5V6a1.5 1.5 0 0 0-1.5-1.5H6A1.5 1.5 0 0 0 4.5 6v8A1.5 1.5 0 0 0 6 15.5h2.5" />
        <% "share" -> %>
          <path d="M10 14l4-4" /><path d="M8.5 10.5l-2 2a3.5 3.5 0 0 0 5 5l2-2" /><path d="M15.5 13.5l2-2a3.5 3.5 0 0 0-5-5l-2 2" />
        <% "delete" -> %>
          <path d="M4.5 7h15" /><path d="M9.5 7V5h5v2" /><path d="M6.5 7l1 12h9l1-12" />
      <% end %>
    </svg>
    """
  end

  defp word_label(count) do
    case count do
      1 -> "1 word"
      n -> "#{n} words"
    end
  end

  defp status_text(:idle), do: ""
  defp status_text(:saved), do: "Saved"
  defp status_text(:error), do: "Not saved"
end
