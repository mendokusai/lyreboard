defmodule LyreboardWeb.NoteLive.Work do
  @moduledoc """
  "Show your work": everything the margin agents did for a note (what they
  noticed or were asked, what they thought, what they searched, what they
  found, with sources), including findings I dismissed, which I can bring
  back. Updates live while an agent works.
  """
  use LyreboardWeb, :live_view

  alias Lyreboard.{Margin, Notes}

  @impl true
  # Share guests never see the agents' work: it can draw on the owner's other notes.
  def mount(%{"id" => id}, _session, %{assigns: %{space: "share:" <> _}} = socket),
    do: {:ok, push_navigate(socket, to: ~p"/notes/#{id}")}

  def mount(%{"id" => id}, _session, socket) do
    note = Notes.get_note!(socket.assigns.space, id)
    if connected?(socket), do: Phoenix.PubSub.subscribe(Lyreboard.PubSub, Margin.topic(note.id))
    work = Margin.work(note.id)

    {:ok,
     socket
     |> assign(
       note: note,
       page_title: "Work · " <> Notes.Note.display_title(note),
       count: length(work)
     )
     |> LyreboardWeb.DemoAssigns.assign_demo_left()
     |> stream(:work, work, dom_id: &"work-#{&1.id}")}
  end

  @impl true
  def handle_event("restore", %{"id" => id}, socket) do
    id = String.to_integer(id)

    if Margin.belongs_to?(id, socket.assigns.note.id) do
      {:ok, _} = Margin.restore(id)
    end

    {:noreply, socket}
  end

  @impl true
  def handle_info({:margin, %{status: "skipped"}}, socket), do: {:noreply, socket}

  def handle_info({:margin, m}, socket) do
    # Newest first: a new item goes on top; an existing one updates in place.
    work = Margin.work(socket.assigns.note.id)
    item = Enum.find(work, &(&1.id == m.id))

    {:noreply,
     socket
     |> assign(:count, length(work))
     |> LyreboardWeb.DemoAssigns.assign_demo_left()
     |> stream_insert(:work, item, at: 0)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} space={@space} demo_left={@demo_left} reduced={@reduced}>
      <:leading>
        <.link
          navigate={~p"/notes/#{@note.id}"}
          id="back-to-note"
          class="-ml-2 flex min-w-0 items-center gap-1 rounded-md py-2 pl-1 pr-3 text-[15px] text-[var(--shell-ink)]"
        >
          <svg
            class="size-5 shrink-0"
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
          <span class="truncate">{Notes.Note.display_title(@note)}</span>
        </.link>
      </:leading>

      <div class="max-w-[65ch]">
        <h1 class="text-[26px] font-bold leading-tight tracking-[-0.02em]">Show your work</h1>
        <p class="mb-6 mt-1 text-[14px] text-[var(--ink-muted)]">
          What the margin agent noticed, thought, searched and found in this note. Nothing here is lost when you dismiss it.
        </p>

        <ol id="work" phx-update="stream" class="space-y-4">
          <li id="work-empty" class="hidden only:block text-[15px] text-[var(--ink-muted)]">
            Nothing yet. Finish a line that's worth a look, start one with <code>Q?</code>, or select text and tap <em>Ask</em>.
          </li>
          <li
            :for={{dom_id, m} <- @streams.work}
            id={dom_id}
            class={["lyre-work", m.status in ["dismissed", "failed"] && "is-muted"]}
          >
            <div class="flex items-baseline justify-between gap-3">
              <span
                data-role="kind"
                class="text-[12px] uppercase tracking-[0.06em] text-[var(--ink-muted)]"
              >
                {if m.kind == "question", do: "Asked", else: "Noticed"}
              </span>
              <span data-role="status" class="lyre-work-status">{status_label(m.status)}</span>
            </div>
            <blockquote data-role="line" class="lyre-work-line">{m.anchor}</blockquote>
            <p :if={m.focus} class="text-[14px] text-[var(--ink-muted)]">
              About <mark data-role="focus" class="lyre-work-focus">{m.focus}</mark>
            </p>
            <p :if={m.prompt} data-role="prompt" class="lyre-work-say">{m.prompt}</p>

            <section :if={m.answer} class="lyre-work-section">
              <h2>Thought it through</h2>
              <p data-role="thought">{m.answer}</p>
            </section>
            <section :if={m.queries != []} class="lyre-work-section">
              <h2>{if m.research, do: "Searched the web for", else: "Proposed searches"}</h2>
              <ul class="lyre-work-queries">
                <li :for={q <- m.queries} data-role="query">{q}</li>
              </ul>
            </section>
            <section :if={m.research} class="lyre-work-section">
              <h2>Found</h2>
              <p data-role="research">{m.research}</p>
              <ol :if={m.sources != []} class="lyre-work-sources">
                <li :for={s <- m.sources}>
                  <a href={safe_link(s["url"])} target="_blank" rel="noopener noreferrer">
                    {s["title"] || s["url"]}
                  </a>
                </li>
              </ol>
            </section>
            <p :if={m.todo && m.status == "todo"} class="text-[14px]">☐ {m.todo}</p>

            <button
              :if={m.status == "dismissed"}
              id={"restore-#{m.id}"}
              type="button"
              phx-click="restore"
              phx-value-id={m.id}
              class="lyre-margin-btn mt-3"
            >
              Bring it back
            </button>
          </li>
        </ol>
      </div>
    </Layouts.app>
    """
  end

  defp status_label("offered"), do: "Waiting for you"
  defp status_label("thinking"), do: "Thinking…"
  defp status_label("proposed"), do: "Searches proposed"
  defp status_label("researching"), do: "Searching…"
  defp status_label("answered"), do: "Answered"
  defp status_label("inserted"), do: "In your note"
  defp status_label("todo"), do: "Made a to-do"
  defp status_label("dismissed"), do: "Dismissed"
  defp status_label("failed"), do: "Couldn't finish"

  # Sources come from web search: link only to the web.
  defp safe_link(url) when is_binary(url) do
    if String.starts_with?(String.downcase(url), ["https://", "http://"]), do: url, else: "#"
  end

  defp safe_link(_), do: "#"
end
