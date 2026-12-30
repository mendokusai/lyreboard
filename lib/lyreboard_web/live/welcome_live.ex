defmodule LyreboardWeb.WelcomeLive do
  @moduledoc "The front door for anyone not signed in."
  use LyreboardWeb, :live_view

  @impl true
  def mount(_params, _session, socket),
    do:
      {:ok,
       assign(socket,
         page_title: "Lyreboard",
         front_door: true,
         sign_in?: Lyreboard.WorkOS.configured?()
       )}

  # Static illustrations (no assigns used; ~H just needs the binding).
  defp examples do
    assigns = %{}

    [
      %{
        id: "typeahead",
        title: "Type-ahead in your words.",
        caption:
          "It learns from your own notes, so the names and words you use finish themselves. Tap the grey text to take it.",
        illustration: ~H"""
        <p>Weekend at the cabin with Mar<span class="lyre-ghost">got</span></p>
        """
      },
      %{
        id: "spelling",
        title: "Spelling that never auto-corrects.",
        caption:
          "A fix floats above a misspelt word. Tap it if you agree; ignore it and it fades.",
        illustration: ~H"""
        <p>
          We'll
          <span class="lyre-spell-anchor"><span class="lyre-spell-chip">receive</span></span><span class="lyre-spell">recieve</span>
          it on Friday.
        </p>
        """
      },
      %{
        id: "margin",
        title: "A margin agent that notices.",
        caption:
          "Finish a line worth a look and it brackets it with a quiet question. Yes, To-do, or No.",
        illustration: ~H"""
        <p class="lyre-margin-line">not sure if the ferry runs on New Year's Day</p>
        <div class="lyre-margin">
          <p class="lyre-margin-say">want me to check the timetable?</p>
          <div class="lyre-margin-actions">
            <span class="lyre-margin-btn is-primary">Yes</span>
            <span class="lyre-margin-btn">To-do</span>
            <span class="lyre-margin-btn">No</span>
          </div>
        </div>
        """
      },
      %{
        id: "ask",
        title: "Ask with Q?",
        caption:
          "Start a line with Q? (or select words and tap Ask). It reads your notes, proposes web searches, runs the ones you approve, and answers with sources.",
        illustration: ~H"""
        <p class="lyre-margin-line">Q? how long do prawns keep in an esky</p>
        <div class="lyre-margin">
          <p class="lyre-margin-answer">
            About a day, packed in plenty of ice and kept out of the sun. Drain the meltwater as it builds up.
          </p>
          <ol class="lyre-margin-sources">
            <li><a>a food safety guide</a></li>
          </ol>
        </div>
        """
      },
      %{
        id: "issues",
        title: "Issues with I?",
        caption:
          "Finish a line with I? and the note becomes an issue: Open, Doing, Done. Its to-dos are its tasks, and the list labels and filters them.",
        illustration: ~H"""
        <p class="font-bold">Porch light flickers</p>
        <p class="mt-2 flex items-center gap-2">
          <span class="lyre-status is-doing">Doing</span>
          <span class="lyre-todo-count">☐ 1/3</span>
        </p>
        """
      },
      %{
        id: "todo",
        title: "To-dos with T?",
        caption: "Finish a line starting with T? and it becomes a checklist item.",
        illustration: ~H"""
        <ul data-type="taskList">
          <li>
            <label><input type="checkbox" checked /></label>
            <div>
              <p>T? book the ferry</p>
            </div>
          </li>
          <li>
            <label><input type="checkbox" /></label>
            <div>
              <p>buy prawns</p>
            </div>
          </li>
        </ul>
        """
      },
      %{
        id: "picture",
        title: "Pictures with P?",
        caption:
          "Finish a line with P? and the camera or gallery opens; the picture lands right there. Tap it to make it small and let the text flow around it, or crop it. Tap ✦ for its agent options: Read list turns a photographed list into to-dos, Describe gives it alt text.",
        illustration: ~H"""
        <p class="flow-root">
          <span class="lyre-welcome-pic" aria-hidden="true"></span>
          Saturday at the lookout. The fog lifted just as we reached the top, and the whole valley opened up below us.
        </p>
        """
      },
      %{
        id: "voice",
        title: "Voice notes with V?",
        caption:
          "A line that's just V? starts recording (or pick Voice note from the menu). Tap Done and your words land right there, written up by Deepgram.",
        illustration: ~H"""
        <p>
          <span class="lyre-voice-slot" data-state="recording" aria-hidden="true">
            <span class="lyre-voice-dot"></span><span class="lyre-voice-status">0:07</span>
          </span>
        </p>
        """
      }
    ]
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div id="welcome" class="pt-16 text-center">
        <Layouts.brand_mark
          id="mark-welcome"
          class="mx-auto size-16 [--mark:var(--ink-muted)] [--mark-cut:var(--page)]"
        />
        <h1 class="mt-6 text-[26px] font-bold tracking-[-0.01em]">
          A notebook that learns how you write.
        </h1>
        <p class="mx-auto mt-3 max-w-[32ch] text-[16px] leading-relaxed text-[var(--ink-muted)]">
          Type-ahead in your own words, spelling that never auto-corrects, and a margin agent that looks things up when you ask.
        </p>
        <div class="mt-8 flex flex-col items-center gap-3">
          <a
            :if={@sign_in?}
            id="sign-in"
            href={~p"/auth/sign-in"}
            class="inline-flex min-h-12 items-center rounded-full bg-[var(--accent)] px-6 text-[16px] font-bold text-[var(--accent-ink)]"
          >
            Sign in
          </a>
          <.form for={%{}} id="try-demo" action={~p"/demo"} method="post">
            <button
              type="submit"
              class="inline-flex min-h-12 items-center rounded-full border border-[var(--rule)] px-6 text-[16px] text-[var(--ink)]"
            >
              Try the demo
            </button>
          </.form>
          <p class="max-w-[34ch] text-[13px] text-[var(--ink-muted)]">
            No account needed. You get a sandbox of your own, with the agents running for real.
          </p>
        </div>
      </div>

      <%!-- How it works: drawn with the app's own styles (so they follow the
           theme), not screenshots. Illustrations only: inert and hidden from
           screen readers; the captions say what each one shows. --%>
      <section
        id="examples"
        class="mx-auto mt-16 max-w-[34rem] text-left"
        aria-labelledby="examples-title"
      >
        <h2 id="examples-title" class="text-[20px] font-bold tracking-[-0.01em]">How it works</h2>
        <div class="mt-5 space-y-5">
          <figure :for={ex <- examples()} id={"example-#{ex.id}"} class="lyre-example">
            <div class="lyre-example-page lyre-prose" inert aria-hidden="true">
              {ex.illustration}
            </div>
            <figcaption class="mt-3 text-[15px] leading-relaxed text-[var(--ink-muted)]">
              <span class="font-bold text-[var(--ink)]">{ex.title}</span> {ex.caption}
            </figcaption>
          </figure>
        </div>
      </section>
    </Layouts.app>
    """
  end
end
