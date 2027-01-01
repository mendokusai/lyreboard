defmodule LyreboardWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use LyreboardWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://hexdocs.pm/phoenix/scopes.html)"

  attr :space, :string,
    default: nil,
    doc: "the session's space; a demo space shows the demo banner"

  attr :demo_left, :integer, default: nil, doc: "web lookups left today (demo banner)"

  attr :reduced, :map,
    default: nil,
    doc: "features resting right now (Lyreboard.Budget.resting/1)"

  slot :leading, doc: "replaces the wordmark on the left of the header (e.g. a back link)"
  slot :trailing, doc: "controls on the right of the header"
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <div class="min-h-dvh flex flex-col bg-[var(--page)] text-[var(--ink)]">
      <header class="sticky top-0 z-20 bg-[var(--shell)] text-[var(--shell-ink)] pt-[env(safe-area-inset-top)]">
        <div
          :if={@leading == []}
          class="mx-auto flex h-14 w-full max-w-3xl items-center justify-between gap-2 px-4"
        >
          {wordmark(assigns)}
          <div class="flex items-center gap-1">{render_slot(@trailing)}</div>
        </div>
        <div
          :if={@leading != []}
          class="mx-auto grid h-14 w-full max-w-3xl grid-cols-[1fr_auto_1fr] items-center gap-2 px-4"
        >
          <div class="flex min-w-0 items-center">{render_slot(@leading)}</div>
          {wordmark(assigns)}
          <div class="flex items-center justify-end gap-1">{render_slot(@trailing)}</div>
        </div>
        <div class="holiday-lights" aria-hidden="true"><span :for={_ <- 1..32}></span></div>
      </header>

      <div
        :if={@space && Lyreboard.Space.guest?(@space)}
        id="guest-banner"
        class="relative z-[1] border-b border-[var(--rule)] bg-[var(--page-raised)] px-4 py-2 text-center text-[13px] text-[var(--ink-muted)]"
      >
        <span class="font-bold text-[var(--ink)]">Shared with you</span>
        · you can edit this note {guest_until(@space)} ·
        <.link
          id="leave-share"
          href={~p"/sign-out"}
          method="delete"
          class="underline underline-offset-2"
        >
          Leave
        </.link>
      </div>

      <div
        :if={reduced?(@reduced)}
        id="reduced-banner"
        role="status"
        class="relative z-[1] border-b border-[var(--rule)] bg-[var(--page-raised)] px-4 py-2 text-center text-[13px] text-[var(--ink)]"
      >
        <%= cond do %>
          <% @reduced.seatbelt -> %>
            <span class="font-bold">Agents paused</span>
            · you've reached your daily seatbelt · back {Lyreboard.Budget.Message.back_in()}
          <% @reduced.everyone != [] -> %>
            <span class="font-bold">Features reduced due to popularity</span>
            · {feature_list(@reduced.everyone)} resting for now · back {Lyreboard.Budget.Message.back_in()}
          <% true -> %>
            <span class="font-bold">You've used today's share</span>
            of {feature_list(@reduced.yours)} · back {Lyreboard.Budget.Message.back_in()}
        <% end %>
      </div>

      <div
        :if={@space && Lyreboard.Space.demo?(@space)}
        id="demo-banner"
        class="relative z-[1] border-b border-[var(--rule)] bg-[var(--page-raised)] px-4 py-2 text-center text-[13px] text-[var(--ink-muted)]"
      >
        <span class="font-bold text-[var(--ink)]">Demo</span>
        · your own sandbox, wiped a day after you last write ·
        <span id="demo-research-left">{demo_research_left(@demo_left)}</span>
        ·
        <.link
          id="leave-demo"
          href={~p"/sign-out"}
          method="delete"
          class="underline underline-offset-2"
        >
          Leave
        </.link>
      </div>

      <div class="holiday-decor" aria-hidden="true">
        <span class="holiday-holly holiday-holly-left"></span>
        <span class="holiday-holly holiday-holly-right"></span>
        <span class="holiday-drift"></span>
      </div>
      <main class="mx-auto w-full max-w-3xl flex-1 px-6 pb-28 pt-6">
        {render_slot(@inner_block)}
      </main>

      <.flash_group flash={@flash} />
    </div>
    """
  end

  defp wordmark(assigns) do
    ~H"""
    <.link navigate={~p"/"} id="home-link" class="-ml-2 flex items-center gap-2 rounded-md px-2 py-2">
      <.brand_mark id="mark-header" class="size-6" />
      <span class="relative">
        <%!-- Holiday only: a Santa hat, jaunty on the L. --%>
        <svg class="wordmark-hat" viewBox="0 0 64 48" aria-hidden="true">
          <path
            d="M8 38 C 10 20, 24 6, 44 6 C 54 6, 60 12, 58 22 C 52 16, 46 16, 44 18 C 48 24, 50 30, 52 38 Z"
            fill="#e0262c"
            stroke="#fff8ec"
            stroke-width="2.5"
            stroke-linejoin="round"
          />
          <rect x="4" y="34" width="52" height="12" rx="6" fill="#fff8ec" />
          <circle cx="58" cy="22" r="6" fill="#fff8ec" />
        </svg>
        <span class="wordmark-text text-[17px] font-bold tracking-[-0.01em]">Lyreboard</span>
      </span>
    </.link>
    """
  end

  defp guest_until(space) do
    case Lyreboard.Sharing.expires_at(space) do
      nil -> ""
      at -> "until " <> Calendar.strftime(at, "%-d %b")
    end
  end

  defp reduced?(%{seatbelt: true}), do: true
  defp reduced?(%{everyone: e, yours: y}), do: e != [] or y != []
  defp reduced?(_), do: false

  @feature_names %{
    spelling: "spelling",
    think: "Q? answers",
    research: "web lookups",
    read_list: "reading lists from pictures",
    describe: "describing pictures",
    voice: "voice notes"
  }

  defp feature_list(agents) do
    names = Enum.map(agents, &Map.fetch!(@feature_names, &1))

    case names do
      [one] -> one
      _ -> Enum.join(Enum.drop(names, -1), ", ") <> " and " <> List.last(names)
    end
  end

  defp demo_research_left(left) do
    case left || 0 do
      0 -> "no web lookups left today"
      1 -> "1 web lookup left today"
      n -> "#{n} web lookups left today"
    end
  end

  @doc "An issue's status as a small coloured pill."
  attr :status, :string, required: true
  attr :id, :string, default: nil

  def status_pill(assigns) do
    ~H"""
    <span id={@id} class={["lyre-status", "is-#{@status}"]}>{status_label(@status)}</span>
    """
  end

  @doc "A note's to-do progress (e.g. ☐ 1/3) as a small label."
  attr :todos, :list, required: true

  def todo_label(assigns) do
    assigns =
      assign(assigns, done: Enum.count(assigns.todos, & &1["done"]), total: length(assigns.todos))

    ~H"""
    <span class="lyre-todo-count" title={"#{@done} of #{@total} to-dos done"}>
      ☐ {@done}/{@total}
    </span>
    """
  end

  def status_label("open"), do: "Open"
  def status_label("doing"), do: "Doing"
  def status_label("done"), do: "Done"
  def status_label(_), do: ""

  @doc """
  The Lyreboard mark: a superb lyrebird's tail feather, in the timber's mark
  colour. The notches are cut in `--mark-cut` (the surface behind the mark).
  """
  attr :id, :string, required: true, doc: "unique per page; prefixes the SVG's internal ids"
  attr :class, :string, default: "size-6"

  def brand_mark(assigns) do
    ~H"""
    <svg id={@id} class={@class} viewBox="0 0 512 512" aria-hidden="true">
      <defs>
        <path
          id={"#{@id}-vane"}
          d="M132 420 C 128 330, 168 250, 236 186 C 290 136, 346 104, 384 92 C 420 82, 438 104, 420 132 C 404 158, 372 166, 352 156 C 336 190, 300 240, 250 290 C 210 330, 172 380, 150 432 Z"
        />
        <clipPath id={"#{@id}-clip"}><use href={"##{@id}-vane"} /></clipPath>
      </defs>
      <use href={"##{@id}-vane"} fill="var(--mark)" />
      <g
        clip-path={"url(##{@id}-clip)"}
        fill="none"
        stroke="var(--mark-cut, var(--shell))"
        stroke-width="14"
        stroke-linecap="round"
      >
        <path d="M140 352 q 40 4 78 -12" /><path d="M168 296 q 44 6 86 -10" />
        <path d="M204 246 q 46 6 90 -10" /><path d="M246 204 q 44 4 86 -12" />
        <path d="M292 168 q 40 2 72 -14" />
      </g>
      <path
        d="M112 474 C 132 380, 170 290, 232 222 C 292 158, 350 120, 396 108"
        fill="none"
        stroke="var(--mark)"
        stroke-width="12"
        stroke-linecap="round"
      />
    </svg>
    """
  end

  @timbers [
    {"holiday", "Xmas cheer to the max", "Snow in summer, tinsel everywhere"},
    {"system", "Match phone", "Huon by day, Blackwood by night"},
    {"huon", "Huon", "Golden pine"},
    {"myrtle", "Myrtle", "Salmon-pink"},
    {"celerytop", "Celery-top", "Pale, for bright sun"},
    {"blackwood", "Blackwood", "Dark"}
  ]

  @doc """
  The timber (theme) picker: a header button that opens a native popover.
  Choosing a timber dispatches `lyreboard:set-timber`, handled in root.html.heex.
  """
  def timber_picker(assigns) do
    # The holiday theme is only on offer in season (1 Dec to 5 Jan).
    timbers =
      if Lyreboard.Holiday.active?(),
        do: @timbers,
        else: Enum.reject(@timbers, &(elem(&1, 0) == "holiday"))

    assigns = assign(assigns, :timbers, timbers)

    ~H"""
    <button
      type="button"
      id="timber-button"
      popovertarget="timber-menu"
      class="grid size-11 place-items-center rounded-full text-[var(--shell-muted)] hover:text-[var(--shell-ink)] active:bg-white/10"
      aria-label="Choose a timber (theme)"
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
        <circle cx="12" cy="12" r="8.5" /><path d="M12 3.5a8.5 8.5 0 0 0 0 17z" fill="currentColor" />
      </svg>
    </button>
    <div
      id="timber-menu"
      popover
      class="timber-menu m-0 w-72 rounded-xl border border-[var(--rule)] bg-[var(--page-raised)] p-1.5 text-[var(--ink)] shadow-[0_12px_32px_-12px_rgb(0_0_0/0.5)]"
    >
      <p class="px-3 pb-1 pt-2 text-[13px] text-[var(--ink-muted)]">Timber</p>
      <button
        :for={{id, name, hint} <- @timbers}
        type="button"
        data-timber-choice={id}
        phx-click={JS.dispatch("lyreboard:set-timber") |> JS.dispatch("lyreboard:close-timber")}
        class="timber-choice flex w-full items-center gap-3 rounded-lg px-3 py-2.5 text-left hover:bg-[var(--rule)]"
      >
        <span class={"timber-swatch swatch-#{id}"} aria-hidden="true"></span>
        <span class="flex-1">
          <span class="block text-[15px] font-medium">{name}</span>
          <span class="block text-[13px] text-[var(--ink-muted)]">{hint}</span>
        </span>
        <svg
          class="timber-check size-4"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          stroke-width="2.4"
          stroke-linecap="round"
          aria-hidden="true"
        >
          <path d="M5 12.5l4.5 4.5L19 7.5" />
        </svg>
      </button>
      <button
        id="install-app"
        type="button"
        phx-click={JS.dispatch("lyreboard:install")}
        class="install-app mt-1 w-full items-center gap-2 rounded-lg border-t border-[var(--rule)] px-3 py-2.5 text-left text-[15px] text-[var(--ink-muted)] hover:bg-[var(--rule)]"
      >
        Install app
      </button>
      <.link
        id="agents-link"
        navigate={~p"/agents"}
        class="mt-1 flex w-full items-center rounded-lg border-t border-[var(--rule)] px-3 py-2.5 text-[15px] text-[var(--ink-muted)] hover:bg-[var(--rule)]"
      >
        Connect an agent (MCP)
      </.link>
      <.link
        id="sign-out"
        href={~p"/sign-out"}
        method="delete"
        class="mt-1 flex w-full items-center rounded-lg border-t border-[var(--rule)] px-3 py-2.5 text-[15px] text-[var(--ink-muted)] hover:bg-[var(--rule)]"
      >
        Sign out
      </.link>
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={show(".phx-client-error #client-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={show(".phx-server-error #server-error") |> JS.remove_attribute("hidden")}
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end
end
