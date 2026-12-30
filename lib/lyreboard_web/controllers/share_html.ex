defmodule LyreboardWeb.ShareHTML do
  use LyreboardWeb, :html

  # Opening a share link while signed in: ask before leaving this session.
  def confirm(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div id="share-confirm" class="mx-auto max-w-[44ch] pt-6">
        <h1 class="text-[26px] font-bold tracking-[-0.01em]">Open a shared note?</h1>
        <p class="mt-3 text-[16px] leading-relaxed">
          Someone shared a note with you. Opening it leaves the Lyreboard you're in now: you'll be a
          guest of just that one note.
        </p>
        <p class="mt-4 text-[13px] text-[var(--ink-muted)]">
          Only open it if you were expecting a link. You can sign back in afterwards.
        </p>
        <.form
          for={%{}}
          id="share-accept"
          action={~p"/s/#{@token}"}
          method="post"
          class="mt-6 flex gap-2"
        >
          <button id="share-open" type="submit" class="lyre-margin-btn is-primary">
            Open as a guest
          </button>
          <a id="share-stay" href={~p"/"} class="lyre-margin-btn">Stay here</a>
        </.form>
      </div>
    </Layouts.app>
    """
  end
end
