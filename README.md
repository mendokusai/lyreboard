<p align="center">
  <img src="priv/static/icons/lyrebird.png" width="240" alt="Lyreboard's logo: a festive lyrebird with striped tail feathers, perched on a branch inside a gold ring">
</p>

<h1 align="center">Lyreboard</h1>

<p align="center"><em>Notes, with an agent in the margin.</em></p>

<p align="center">
  <a href="https://youtu.be/ygtAXvcEUBs"><img src="https://img.youtube.com/vi/ygtAXvcEUBs/maxresdefault.jpg" width="640" alt="Watch the Lyreboard demo on YouTube"></a>
  <br>
  <a href="https://youtu.be/ygtAXvcEUBs">▶ Watch the demo (3 minutes)</a>
</p>

Lyreboard is my personal agent on a Fly.io Sprite. It's a notes app whose companion learns how I write, answers my `Q?` questions from my own notes and the web, and turns a photo or a spoken list into to-dos. My other agents work through it too: Claude Code connects over MCP to read my notes and tick things off.

It's named after the lyrebird, Australia's great mimic. It's built in Elixir (Phoenix LiveView) for Fly.io's **12 Days of Hack-mas**. The agents run on a **Sprite** and reach Claude and Deepgram through two Sprites **connectors**.

**Try it:** <https://lyreboard-prod-2mu.sprites.app>. Tap **Try the demo** for a sandbox of your own, with no account needed.

## What it does

Write as usual. When you want the agent, start or finish a line with a trigger:

| Trigger | What happens |
|---|---|
| `Q?` | **Ask the margin.** It reads your other notes first, proposes web searches, runs only the ones you approve, and answers in the margin with sources. Insert the answer, or dismiss it. |
| `P?` | **Picture.** The camera or gallery opens and the picture lands on that line. Resize, crop or wrap text around it. Tap ✦ for the agent: **Read list** turns a photographed (even handwritten) list into to-dos, and **Describe** writes its alt text. |
| `V?` | **Voice note.** Talk for up to two minutes, tap Done, and the words land in the note. |
| `T?` | **To-do.** The line becomes a checklist item. |
| `I?` | **Issue.** The note becomes an issue (Open, Doing, Done) whose to-dos are its tasks. Find it under **Issues** in the list, by status. |

Underneath, without being asked:

- **Type-ahead** from a vocabulary learned from your own notes, so your words come out the way you write them.
- **Spelling:** a correction floats above the misspelt word, and you tap it if you agree. It never auto-corrects, and your own vocabulary is left alone.
- **Noticing:** the margin brackets a line worth a look ("look into that?"). Answer **Yes**, **To-do** or **No**.
- **Agent work** lists everything the agent noticed, thought, searched, read and found.

And around the notes:

- **Live co-editing** with Yjs over Phoenix channels: share a note's link, and a guest edits alongside you in their own colour.
- **MCP server**, so Claude Code (or any MCP client) can search, read and write your notes, tick to-dos and move issues along.
- **Timber themes**, plus *Xmas cheer to the max* from 1 December to 5 January.

## The agents

| Agent | Model | Through |
|---|---|---|
| Spelling, noticing, picture descriptions | Claude Haiku 5.5 | Sprites Anthropic connector |
| `Q?` thinking, web research, reading lists from photos | Claude Sonnet 5.6 | Sprites Anthropic connector |
| Voice notes | Deepgram Nova-3 | Sprites Deepgram connector |

Neither credential lives in the app: the sprite calls each connector's gateway URL, and the gateway attaches the key. Every call is recorded with its tokens and cost (**Usage** in the menu), and each kind of task has a daily dollar ceiling. [`docs/costs.md`](docs/costs.md) has the measured costs.

## Who can see what

Every note belongs to a **space**. There are two kinds:

| Space | Who | How they get in |
|---|---|---|
| `owner` | The person whose Lyreboard this is | **Sign in** with WorkOS AuthKit. The email must be in `LYREBOARD_OWNER_EMAILS`. |
| `demo:<random id>` | Anyone else, e.g. judges | **Try the demo** on the welcome page. No account; a signed session cookie remembers them. |
| `share:<id>` | A friend you shared one note with | Opening the share link. No account; access ends when the link expires or sharing stops. |

Anyone not signed in sees only the welcome page. Sessions are recorded on the server, so signing out revokes the cookie (and any copy of it) and disconnects that session's live connections. Every way of reading notes takes a space: the pages, the live editing connection (a signed token names the space), the margin agent's note tools, and type-ahead. Nothing crosses between spaces. `test/lyreboard/scoping_test.exs` plants a secret word in an owner note and checks that no demo space can surface it by any of those paths.

**Owner sign-in (WorkOS AuthKit).** Sign-ups are switched off in WorkOS, so only the owner has an account. Lyreboard also checks the email itself, so even an account WorkOS let through couldn't open the owner's notes. If WorkOS isn't configured, nobody can sign in as the owner: the app fails closed.

**Demo mode.** Each visitor gets a sandbox of their own: seeded notes with a typo to fix, a line the margin agent has already noticed, and a `Q?` line to try. The agents run for real, within a daily budget:

| Agent | All visitors, per day | Each network address, per day |
|---|---|---|
| Spelling (Haiku) | 1,500 | 80 |
| Noticing lines (Haiku) | 1,500 | 80 |
| Thinking it through (Sonnet) | 150 | 10 |
| Web research (Sonnet + web search) | 40 | 3 |
| Reading a list from a photo (Sonnet) | 200 | 10 |
| Describing a picture (Haiku) | 300 | 15 |
| Voice notes (Deepgram) | 300 | 20 |
| Pictures added | 300 | 15 |
| New demo sandboxes | 400 | 6 |

- A visitor's share is counted per network address (stored only as a keyed hash), so clearing cookies doesn't buy a new one.
- **Try the demo** is a button (a POST), so crawlers following links can't create sandboxes.
- The counts live in SQLite, so restarting the app doesn't reset them.
- The owner is never limited.
- When a visitor's budget runs out, the margin agent says it's resting until tomorrow, rather than going quiet.
- Demo type-ahead uses a fixed technical vocabulary (`priv/demo/vocabulary.txt`), never words learned from the owner's notes.
- A sandbox is wiped as a whole, a day after its visitor last wrote anywhere in it.
- Each kind of task also has a daily dollar ceiling across everyone, and the owner has a $5 a day seatbelt.
- When a ceiling is near, a banner says features are reduced for the day.
- The caps are in `config/config.exs`. Set a spending limit on the Anthropic workspace as well; that's the hard ceiling.

**Sharing.** **Share** on a note gives a link. Anyone who opens it becomes a *guest* of that one note (space `share:<id>`): they co-edit it live, with no account, for 7 days or until **Stop sharing**, which also disconnects them. Guests can see the note's pictures but can't add any, never run the agents (a guest's `Q?` stays plain text), and can't see any other note. Opening a share link while signed in asks first, rather than swapping your session. Demo visitors can share their sandbox notes too, so a judge can try live co-editing from two browsers.

## Agents (MCP)

Lyreboard is an MCP server, so Claude Code (or any MCP client) can work on your notes: find them, read them, add findings, move issues along, tick to-dos.

1. Add it to Claude Code:
   ```sh
   claude mcp add --transport http lyreboard https://<your lyreboard>/mcp
   ```
2. In Claude Code run `/mcp`, choose **lyreboard**, then **Authenticate**. Your browser opens Lyreboard and asks you to approve the agent. If you're signed out, you can sign in, or use a demo sandbox and come straight back.

**Agents without browser sign-in:** create a token on **Connect an agent (MCP)** in the menu and add `--header "Authorization: Bearer lb_…"` to the command.

- **OAuth:** MCP authorization (spec 2025-11-25): protected resource metadata, authorization server metadata, dynamic client registration (public clients, https or loopback redirects), the authorization code flow with PKCE (S256), and resource-bound access tokens. Access tokens last an hour; refresh tokens rotate, with reuse detection. Every connection needs an explicit approval. Connected agents appear on the Agents page, where you can disconnect them. Client ID metadata documents aren't supported yet: they would make the server fetch URLs chosen by clients.
- **Tools:** `search_notes`, `list_notes`, `read_note`, `create_note`, `append_to_note`, `replace_in_note`, `delete_note`, `restore_note`, `list_issues`, `set_issue_status`, `list_todos`, `add_todo`, `complete_todo`.
- **Walls:** a token acts in exactly one space. Demo visitors can connect an agent to their sandbox; those tokens last a day and have a daily allowance. Share guests can't connect agents.
- **Labelled writing:** what an agent adds appears in the note as a foldable block labelled *Agent · Claude Code*.
- **Soft deletes:** a deleted note is hidden everywhere, but you can restore it from **Deleted** in the list.
- **Storage:** only a hash of each token is kept, and you can revoke tokens on the same page.
- **Live:** changes go through the note's live document, so they appear immediately if the note is open.
- **Protocol:** MCP Streamable HTTP, spec 2025-11-25. The server is stateless and answers with JSON.

## Running it locally

Requires Elixir 1.18+ / OTP 27, Node 20+, and SQLite. Run `bin/doctor` to check your toolchain.

```sh
mix setup                      # deps, database, assets
scripts/setup-workos.sh        # optional: owner sign-in (writes .env, gitignored)
LYREBOARD_DEV_LOGIN=1 mix phx.server
```

- **Sign in locally:** open <http://localhost:4000/dev/login> to sign in as the owner without WorkOS. This shortcut exists only when `LYREBOARD_DEV_LOGIN=1` is set and never in production.
- **Claude access:** in development, the agents call Anthropic directly with `LYREBOARD_ANT_API_KEY` from your environment.
- **Voice notes** need `LYRE_DEEPGRAM_BASE_URL` (a Deepgram connector gateway URL). Without it, voice notes are unavailable (the server answers 503).
- **Other variables:**
  - `LYREBOARD_HOLIDAY=on|off` forces the holiday season on or off.
  - `LYREBOARD_FAKE_COMPANION=1` swaps Claude for a deterministic fake, which the e2e tests use.

## Tests

```sh
mix test                       # ExUnit, including property tests
cd assets && npm test          # Vitest
cd e2e && npx playwright test  # Playwright, Pixel 7 viewport, against a throwaway database
mix credo --strict
```

The e2e server runs on port 4100 with its own database (`_build/e2e.db`), the fake companion, and the dev login, which a global setup uses once to sign in. Screenshots are opt-in (`SHOTS_DIR=name npx playwright test` writes them to `e2e/screenshots/name/`) and are never committed.

## Deploying to a Sprite

`scripts/deploy-sprite.sh <sprite>` builds a release on the sprite and restarts the `web` service. The sprite's run script loads three private env files, copied from the Mac without ever echoing them:

- `~/.lyre-ant.env`: `LYRE_ANT_BASE_URL` / `LYRE_ANT_API_KEY`. That's the connector gateway URL plus a placeholder key; the gateway attaches the real credential.
- `~/.lyre-workos.env`: `WORKOS_CLIENT_ID`, `WORKOS_API_KEY`, `LYREBOARD_OWNER_EMAILS`.
- `~/.lyre-deepgram.env`: `LYRE_DEEPGRAM_BASE_URL`, the Deepgram connector's gateway URL. The gateway attaches the key, so no secret is needed.

## Licence

MIT. See [`LICENSE`](LICENSE).
