defmodule LyreboardWeb.NoteLive.Index do
  use LyreboardWeb, :live_view

  alias Lyreboard.Notes
  alias Lyreboard.Notes.Note
  alias LyreboardWeb.RelativeTime

  @impl true
  def mount(_params, _session, socket) do
    space = socket.assigns.space
    notes = Notes.list_notes(space)

    case {Lyreboard.Space.guest?(space), notes} do
      {true, [note]} -> {:ok, redirect(socket, to: ~p"/notes/#{note.id}")}
      {true, []} -> {:ok, redirect(socket, to: ~p"/welcome")}
      _ -> mount_list(socket, notes)
    end
  end

  defp mount_list(socket, notes) do
    {:ok,
     socket
     |> assign(:page_title, "Notes")
     |> LyreboardWeb.DemoAssigns.assign_demo_left()
     |> assign(:all_notes, notes)
     |> assign(:deleted, Notes.list_deleted(socket.assigns.space))
     |> assign(:filter, nil)
     |> assign(:empty?, notes == [])
     |> stream(:notes, notes)}
  end

  @impl true
  def handle_event("new", _params, socket) do
    {:ok, note} = Notes.create_note(socket.assigns.space)
    {:noreply, push_navigate(socket, to: ~p"/notes/#{note}")}
  end

  # Deleted, but not forgotten: bring a note back from the Deleted filter.
  def handle_event("restore", %{"id" => id}, socket) do
    space = socket.assigns.space
    _ = Notes.restore(space, id)
    notes = Notes.list_notes(space)
    deleted = Notes.list_deleted(space)

    filter =
      if deleted == [] and socket.assigns.filter == "deleted",
        do: nil,
        else: socket.assigns.filter

    {:noreply,
     socket
     |> assign(all_notes: notes, deleted: deleted, filter: filter, empty?: notes == [])
     |> stream(:notes, Enum.filter(notes, &matches?(&1, filter)), reset: true)}
  end

  # Issues and to-dos are just notes; the filter narrows the list to them.
  @impl true
  def handle_params(params, _uri, socket) do
    if Map.has_key?(socket.assigns, :all_notes) do
      filter = if params["filter"] in ["issues", "todos", "deleted"], do: params["filter"]
      shown = Enum.filter(socket.assigns.all_notes, &matches?(&1, filter))
      {:noreply, socket |> assign(:filter, filter) |> stream(:notes, shown, reset: true)}
    else
      {:noreply, socket}
    end
  end

  defp matches?(_note, nil), do: true
  defp matches?(_note, "deleted"), do: false
  defp matches?(note, "issues"), do: note.status != nil
  defp matches?(note, "todos"), do: Enum.any?(note.todos, &(not &1["done"]))

  # The filter appears only once there are issues or to-dos to filter by.
  defp filters(notes, deleted) do
    [
      {nil, "All", true},
      {"issues", "Issues", Enum.any?(notes, &matches?(&1, "issues"))},
      {"todos", "To-dos", Enum.any?(notes, &matches?(&1, "todos"))},
      {"deleted", "Deleted", deleted != []}
    ]
    |> Enum.filter(fn {_, _, show} -> show end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} space={@space} demo_left={@demo_left} reduced={@reduced}>
      <:trailing><Layouts.timber_picker /></:trailing>

      <div :if={@empty?} id="empty-notes" class="pt-16 text-center">
        <Layouts.brand_mark
          id="mark-empty"
          class="mx-auto size-16 [--mark:var(--ink-muted)] [--mark-cut:var(--page)]"
        />
        <p class="mt-6 text-[22px] font-bold tracking-[-0.01em]">Nothing to mimic yet.</p>
        <p class="mx-auto mt-2 max-w-[28ch] text-[16px] leading-relaxed text-[var(--ink-muted)]">
          Tap the plus to write your first note.
        </p>
      </div>

      <nav
        :if={length(filters(@all_notes, @deleted)) > 1}
        id="note-filter"
        class="-mt-2 mb-2 flex justify-end gap-1"
        aria-label="Filter notes"
      >
        <.link
          :for={{key, label, _} <- filters(@all_notes, @deleted)}
          id={"filter-#{key || "all"}"}
          patch={if key, do: ~p"/?filter=#{key}", else: ~p"/"}
          aria-current={if @filter == key, do: "true"}
          class={["lyre-filter", @filter == key && "is-active"]}
        >
          {label}
        </.link>
      </nav>

      <ul :if={@filter == "deleted"} id="deleted-notes" class="-mx-6">
        <li
          :for={note <- @deleted}
          id={"deleted-#{note.id}"}
          class="flex items-center gap-4 border-b border-[var(--rule)] px-6 py-4"
        >
          <span class="min-w-0 flex-1">
            <span class="block truncate text-[17px] font-bold text-[var(--ink-muted)]">
              {Note.display_title(note)}
            </span>
            <span class="text-[13px] text-[var(--ink-muted)]">
              Deleted {RelativeTime.format(note.deleted_at)}
            </span>
          </span>
          <button
            id={"restore-#{note.id}"}
            type="button"
            phx-click="restore"
            phx-value-id={note.id}
            class="lyre-margin-btn"
          >
            Restore
          </button>
        </li>
      </ul>

      <ul
        :if={@filter != "deleted"}
        id="notes"
        phx-update="stream"
        class={["-mx-6", !(length(filters(@all_notes, @deleted)) > 1) && "-mt-6"]}
      >
        <li
          :for={{dom_id, note} <- @streams.notes}
          id={dom_id}
          class="border-b border-[var(--rule)]"
        >
          <.link
            navigate={~p"/notes/#{note}"}
            class="flex items-baseline gap-4 px-6 py-4 transition-colors hover:bg-[var(--rule)] active:bg-[var(--rule)]"
          >
            <span class="min-w-0 flex-1">
              <span data-role="note-title" class="block truncate text-[17px] font-bold">
                {Note.display_title(note)}
              </span>
              <span :if={note.status || note.todos != []} class="mt-1 flex items-center gap-2">
                <Layouts.status_pill :if={note.status} status={note.status} />
                <Layouts.todo_label :if={note.todos != []} todos={note.todos} />
              </span>
              <span
                :if={preview(note) != ""}
                class="mt-0.5 block truncate text-[15px] text-[var(--ink-muted)]"
              >
                {preview(note)}
              </span>
            </span>
            <time
              datetime={DateTime.to_iso8601(note.updated_at)}
              class="tabular shrink-0 text-[13px] text-[var(--ink-muted)]"
            >
              {RelativeTime.format(note.updated_at)}
            </time>
          </.link>
        </li>
      </ul>

      <button
        id="new-note"
        phx-click="new"
        class="fixed bottom-[calc(1.5rem+env(safe-area-inset-bottom))] right-[max(1.5rem,calc((100vw-48rem)/2+1.5rem))] grid size-14 place-items-center rounded-full bg-[var(--accent)] text-[var(--accent-ink)] shadow-[0_8px_20px_-8px_rgb(0_0_0/0.55)] transition-transform active:scale-95 phx-click-loading:opacity-70"
        aria-label="New note"
      >
        <svg
          class="size-6"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2.2"
          stroke-linecap="round"
          aria-hidden="true"
        >
          <path d="M12 5v14M5 12h14" />
        </svg>
      </button>
    </Layouts.app>
    """
  end

  # The body without the line already used as the display title.
  defp preview(%Note{title: title, body: body}) do
    text =
      if String.trim(title) == "",
        do: body |> String.split("\n", parts: 2) |> Enum.at(1, ""),
        else: body

    text |> String.replace(~r/\s+/, " ") |> String.trim() |> String.slice(0, 120)
  end
end
