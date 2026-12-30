defmodule LyreboardWeb.OAuthAuthorizeHTML do
  use LyreboardWeb, :html

  def consent(assigns) do
    ~H"""
    <Layouts.app flash={@flash} space={@space}>
      <div id="oauth-consent" class="mx-auto max-w-[44ch] pt-6">
        <h1 class="text-[26px] font-bold tracking-[-0.01em]">Connect an agent?</h1>
        <p class="mt-3 text-[16px] leading-relaxed">
          An app calling itself
          <span id="oauth-client" class="font-bold">{@request.client_name}</span>
          wants to read and work on {if @demo?, do: "this demo sandbox", else: "your notes"}.
        </p>
        <ul class="mt-4 space-y-1.5 text-[15px] text-[var(--ink-muted)]">
          <li>It can search, read, add to and edit notes, move issues along and tick to-dos.</li>
          <li>What it writes is labelled. Deleting is soft, so nothing is lost.</li>
          <li>You can disconnect it any time on the Agents page.</li>
        </ul>
        <p class="mt-4 text-[13px] text-[var(--ink-muted)]">
          It will send you back to <span id="oauth-host" class="font-bold">{@request.redirect_host}</span>.
          Only approve if you just started this from your own agent.
        </p>
        <.form
          for={%{}}
          id="oauth-decision"
          action={~p"/oauth/authorize"}
          method="post"
          class="mt-6 flex gap-2"
        >
          <input type="hidden" name="request" value={@blob} />
          <button
            id="oauth-allow"
            type="submit"
            name="decision"
            value="allow"
            class="lyre-margin-btn is-primary"
          >
            Allow
          </button>
          <button id="oauth-deny" type="submit" name="decision" value="deny" class="lyre-margin-btn">
            Deny
          </button>
        </.form>
      </div>
    </Layouts.app>
    """
  end

  def signed_out(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div id="oauth-signed-out" class="mx-auto max-w-[44ch] pt-6">
        <h1 class="text-[26px] font-bold tracking-[-0.01em]">Connect an agent</h1>
        <p class="mt-3 text-[16px] leading-relaxed">
          An agent wants to work on a Lyreboard. Sign in to connect it to your notes, or try it on a
          demo sandbox of your own. You'll come straight back here to approve it.
        </p>
        <div class="mt-6 flex flex-wrap gap-2">
          <a id="oauth-sign-in" href={~p"/auth/sign-in"} class="lyre-margin-btn is-primary">
            Sign in
          </a>
          <.form for={%{}} id="oauth-try-demo" action={~p"/demo"} method="post">
            <button type="submit" class="lyre-margin-btn">Use a demo sandbox</button>
          </.form>
        </div>
      </div>
    </Layouts.app>
    """
  end

  def error(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div id="oauth-error" class="mx-auto max-w-[44ch] pt-6">
        <h1 class="text-[26px] font-bold tracking-[-0.01em]">Can't connect that agent</h1>
        <p class="mt-3 text-[16px] leading-relaxed">{@message}</p>
      </div>
    </Layouts.app>
    """
  end
end
