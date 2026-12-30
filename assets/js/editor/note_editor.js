// LiveView hook for the note editor: TipTap bound to a Yjs document that is
// synced with the server over a Phoenix channel (y-phoenix-channel).
//
// Mounted on #note-editor (wraps the title form and the body). The body
// container (#note-body) is phx-update="ignore": LiveView renders the note's
// text there for first paint, then TipTap takes it over.
import { Socket } from "phoenix"
import * as Y from "yjs"
import { PhoenixChannelProvider } from "y-phoenix-channel"
import { Editor } from "@tiptap/core"
import StarterKit from "@tiptap/starter-kit"
import Collaboration from "@tiptap/extension-collaboration"
import { Placeholder } from "@tiptap/extensions"
import { SaveTracker } from "./save_tracker.js"
import { promptFor } from "./prompts.js"
import { toMarkdown } from "./markdown.js"
import CollaborationCaret from "@tiptap/extension-collaboration-caret"
import { identityFor, tabSeed, others, renderCaret } from "./presence.js"
import { GhostText } from "./ghost_text.js"
import { Spelling } from "./spelling.js"
import { LinkOpen } from "./link_open.js"
import { CodeBlock, CodeTab } from "./code_blocks.js"
import { LyreImage } from "./image_layout.js"
import { PictureSlot } from "./picture_slot.js"
import { VoiceSlot } from "./voice_slot.js"
import { toast } from "../toast.js"
import { picturesNear, taskListNode } from "./pictures_near.js"

// A menu item's text, leaving its icon alone.
const label = (btn, text) => ((btn.querySelector("[data-label]") ?? btn).textContent = text)
import { isImageFile, upload, errorText } from "./images.js"
import { Margin, findAnchor } from "./margin.js"
import { Finding } from "./finding.js"
import { TaskList, TaskItem } from "@tiptap/extension-list"

const FLUSH_TIMEOUT_MS = 3000
const REVEAL_FALLBACK_MS = 5000 // offline: show the editor anyway
let socket // one collaboration socket per page

function collabSocket() {
  if (!socket) {
    // The page carries a signed, short-lived token naming whose notes this
    // socket may open. Reconnects use the latest one; if a reconnect is
    // refused (the token expired in a long-open tab), fetch a fresh one, and
    // if the session has ended, reload (which lands on the welcome page).
    let token = document.querySelector('meta[name="socket-token"]')?.content
    let lastRefresh = 0
    socket = new Socket("/socket", { params: () => ({ token }) })
    socket.onError(async () => {
      if (Date.now() - lastRefresh < 10_000) return
      lastRefresh = Date.now()
      try {
        const res = await fetch("/auth/socket-token", { credentials: "same-origin" })
        if (res.ok) token = (await res.json()).token
        else if (res.status === 401) window.location.reload()
      } catch (_offline) {
        // offline: keep retrying with the token we have
      }
    })
    socket.connect()
  }
  return socket
}

const words = (text) => (text.trim() === "" ? 0 : text.trim().split(/\s+/).length)

export const NoteEditor = {
  mounted() {
    const noteId = this.el.dataset.noteId
    this.body = this.el.querySelector("#note-body")
    this.pendingEl = document.getElementById("save-pending")
    this.titlePending = false

    // ── Body: Yjs + TipTap ────────────────────────────────────────────────
    this.ydoc = new Y.Doc()
    this.provider = new PhoenixChannelProvider(collabSocket(), `note:${noteId}`, this.ydoc, {
      disableBc: true, // the server is the only relay; keeps acks exact
    })

    this.tracker = new SaveTracker((state) => this.renderState(state))
    this.ydoc.on("update", (_update, origin) => {
      if (origin !== this.provider) {
        this.tracker.edited()
        this.scheduleSafetyFlush()
      }
      this.scheduleWordCount() // collaborators' edits change it too
    })
    this.watchChannel()
    this.provider.on("status", ({ status }) => {
      if (status === "connected") this.watchChannel()
      if (status === "disconnected") this.tracker.disconnected()
    })
    // Edits made while the channel is (re)joining aren't pushed live: the
    // provider sends them in the join handshake instead, which isn't acked per
    // edit. Once the handshake completes, a server flush confirms them.
    this.provider.on("sync", (synced) => {
      if (!synced) return
      this.reveal()
      if (!this.tracker.online) this.tracker.reconnected()
      if (this.tracker.pending > 0) this.confirmByFlush()
    })

    // Opening gracefully: the server-rendered text stays on screen while the
    // live editor loads out of sight; once the document has synced, the editor
    // takes its place (same words, so nothing jumps). If that takes a moment,
    // the text breathes gently (CSS, after 250ms) instead of going blank.
    this.firstPaint = this.body.querySelector(".lyre-first-paint")
    this.host = document.createElement("div")
    this.host.className = "lyre-editor-host"
    this.host.hidden = true
    this.body.appendChild(this.host)
    this.el.dataset.opening = "true"
    this.revealTimer = setTimeout(() => this.reveal(), REVEAL_FALLBACK_MS)

    this.watchPresence()
    this.editor = new Editor({
      element: this.host,
      extensions: [
        StarterKit.configure({
          undoRedo: false, // Yjs owns undo history
          codeBlock: false, // replaced by CodeBlock (highlighting, Tab)
          // Typed or pasted addresses become links; a tap puts the cursor in a
          // link (to edit it) and the Open chip opens it (see link_open.js).
          link: {
            autolink: true,
            linkOnPaste: true,
            openOnClick: false,
            defaultProtocol: "https",
            HTMLAttributes: { rel: "noopener noreferrer nofollow", target: "_blank" },
          },
        }),
        LinkOpen,
        CodeBlock,
        CodeTab,
        Collaboration.configure({ document: this.ydoc, field: "default" }),
        CollaborationCaret.configure({ provider: this.provider, user: this.me, render: renderCaret }),
        Placeholder.configure({ placeholder: promptFor(noteId) }),
        GhostText.configure({ fetch: (before) => this.suggest(before) }),
        Spelling.configure({
          check: (text) => this.spellcheck(text),
          onOutstanding: (s) => this.renderSpellReview(s),
        }),
        PictureSlot.configure({
          upload: this.el.dataset.presenceRole === "guest" ? null : (file) => upload(noteId, file),
          onError: (e) => toast(errorText(e.message)),
        }),
        VoiceSlot.configure({
          transcribe: this.el.dataset.presenceRole === "guest" ? null : (blob) => this.transcribe(noteId, blob),
          onMessage: (text) => toast(text),
        }),
        LyreImage.configure({
          inline: false,
          allowBase64: false,
          HTMLAttributes: { class: "lyre-image", loading: "lazy" },
          // Guests of a shared note can't add images, so can't crop either.
          upload: this.el.dataset.presenceRole === "guest" ? null : (file) => upload(noteId, file),
          // the picture's agent options (not for share guests)
          agent: this.el.dataset.presenceRole === "guest" ? null : (event, src) => this.pictureAgent(event, src),
        }),
        TaskList,
        Finding,
        TaskItem.configure({ nested: false }),
        Margin.configure({
          onLine: (text) => this.marginPush("margin_line", { text, context: this.noteContext() }),
          onAsk: (text, focus) =>
            this.marginPush("margin_ask", {
              text,
              focus,
              context: this.noteContext(),
              // the pictures it's likely about, so the agent can see them
              pictures: picturesNear(this.editor.state.doc, text),
            }),
          // "I?" makes the note an issue (not for share guests).
          onIssue: this.el.dataset.presenceRole === "guest" ? null : () => this.makeIssue(),
          // "P?" puts a picture there (not for share guests, who can't add pictures).
          onPicture:
            this.el.dataset.presenceRole === "guest"
              ? null
              : (blockPos, alt) => this.editor.commands.pictureAt(blockPos, alt),
          // "V?" records a voice note there (not for share guests).
          onVoice: this.el.dataset.presenceRole === "guest" ? null : (blockPos) => this.editor.commands.voiceAt(blockPos),
          onReanchor: (id, text) => this.marginPush("margin_reanchor", { id, text }),
          onAction: (kind, note, arg) => this.marginAction(kind, note, arg),
        }),
      ],
      editorProps: {
        attributes: { class: "lyre-prose", "aria-label": "Note", "aria-multiline": "true", role: "textbox" },
        // Pasted or dropped images upload into the note.
        handlePaste: (_view, event) => this.addImages(event.clipboardData?.files),
        handleDrop: (_view, event) => this.addImages(event.dataTransfer?.files),
      },
    })

    // ── Title: LiveView form (debounced phx-change "save") ────────────────
    this.title = this.el.querySelector("#note-title")
    this.title.addEventListener("keydown", (e) => {
      if (e.key === "Enter") {
        e.preventDefault()
        this.editor.commands.focus("start")
      }
    })
    this.title.addEventListener("input", () => {
      this.titlePending = true
      this.renderState(this.tracker.state)
    })
    // The server echoes the title it handled; pending only clears once that
    // matches what's in the field now (a blur can flush an older value early).
    this.handleEvent("autosave:done", ({ title }) => {
      if ((title ?? "") === this.title.value) {
        this.titlePending = false
        this.renderState(this.tracker.state)
      }
    })

    // ── Leaving: make sure everything is on the server first ─────────────
    this.backLink = document.getElementById("back-link")
    this.onBack = (e) => {
      e.preventDefault()
      const href = this.backLink.getAttribute("href")
      this.flushAll().finally(() => this.js().navigate(href))
    }
    this.backLink.addEventListener("click", this.onBack)
    this.wireCopy()
    this.wireImagePicker()
    document.getElementById("voice-note")?.addEventListener("click", () => this.editor?.commands.voiceHere())
    this.workLink = document.getElementById("work-link")
    this.onWork = (e) => {
      e.preventDefault()
      const href = this.workLink.getAttribute("href")
      this.flushAll().finally(() => this.js().navigate(href))
    }
    this.workLink?.addEventListener("click", this.onWork)
    this.onHide = () => this.flushTitle()
    window.addEventListener("pagehide", this.onHide)
  },

  reveal() {
    if (!this.host?.hidden) return
    clearTimeout(this.revealTimer)
    this.host.hidden = false
    this.firstPaint?.remove()
    delete this.el.dataset.opening
  },

  // ── Images ────────────────────────────────────────────────────────────
  wireImagePicker() {
    this.imageButton = document.getElementById("add-image")
    this.imageInput = document.getElementById("image-input")
    if (!this.imageButton || !this.imageInput) return
    this.imageButton.addEventListener("click", () => this.imageInput.click())
    this.imageInput.addEventListener("change", () => {
      this.addImages(this.imageInput.files)
      this.imageInput.value = ""
    })
  },

  // Returns true when it took the event (some files were images).
  addImages(fileList) {
    const files = [...(fileList ?? [])].filter(isImageFile)
    if (!files.length) return false
    const noteId = this.el.dataset.noteId
    const adding = toast("Adding picture…", { sticky: true })
    ;(async () => {
      let failure = null
      for (const file of files) {
        try {
          const src = await upload(noteId, file)
          this.editor.chain().focus().setImage({ src, alt: "" }).run()
        } catch (e) {
          failure = errorText(e.message)
        }
      }
      adding.dismiss()
      if (failure) toast(failure)
    })()
    return true
  },

  // Copy the whole note (title and body) to the clipboard as Markdown.
  wireCopy() {
    const btn = document.getElementById("copy-note")
    if (!btn) return
    btn.addEventListener("click", async () => {
      const md = toMarkdown(this.editor.getJSON(), { title: this.title.value, origin: window.location.origin })
      try {
        await navigator.clipboard.writeText(md)
        label(btn, "Copied")
      } catch (_denied) {
        label(btn, "Couldn't copy")
      }
      // a moment to see "Copied", then the menu folds away
      setTimeout(() => {
        label(btn, "Copy")
        document.getElementById("note-menu")?.hidePopover?.()
      }, 700)
    })
  },

  // ── Who's here ────────────────────────────────────────────────────────
  watchPresence() {
    this.me = identityFor(this.el.dataset.presenceRole, tabSeed())
    const render = () => {
      const slot = document.getElementById("presence")
      if (!slot) return
      const people = others(this.provider.awareness.getStates(), this.provider.awareness.clientID)
      slot.replaceChildren(
        ...(people.length ? [document.createTextNode("· with ")] : []),
        ...people.map((u, i) => {
          const tag = document.createElement("span")
          tag.className = "lyre-presence"
          tag.style.setProperty("--who", u.color)
          tag.textContent = u.name
          return i < people.length - 1 ? [tag, document.createTextNode(", ")] : [tag]
        }).flat(),
      )
    }
    this.provider.awareness.on("change", render)
    // Leaving (tab closed, navigating away): say so, so others' view of our
    // caret goes at once (Yjs otherwise drops a silent peer after 30s).
    this.onLeave = () => this.provider.awareness.setLocalState(null)
    window.addEventListener("pagehide", this.onLeave)
  },

  // "I?": the note becomes an issue (the page keeps the editor in place, so
  // the writer carries on typing; see the slots in NoteLive.Edit).
  makeIssue() {
    this.pushEvent("set_status", { status: "open" })
  },

  destroyed() {
    window.removeEventListener("pagehide", this.onLeave)
    this.provider?.awareness.setLocalState(null)
    clearTimeout(this.revealTimer)
    this.backLink?.removeEventListener("click", this.onBack)
    this.workLink?.removeEventListener("click", this.onWork)
    window.removeEventListener("pagehide", this.onHide)
    clearTimeout(this.wordTimer)
    clearTimeout(this.safetyTimer)
    this.editor?.destroy()
    this.provider?.destroy()
    this.ydoc?.destroy()
  },

  // Listen for the server's "synced" acks on the provider's current channel.
  watchChannel() {
    const channel = this.provider.channel
    if (!channel || channel.__lyreboardAcks) return
    channel.__lyreboardAcks = true
    channel.on("synced", () => {
      this.tracker.acked()
    })
    // Margin notes: live changes, and everything open when (re)joining.
    channel.on("margin", (note) => this.editor?.commands.upsertMarginNote(note))
    const load = () =>
      channel.push("margin_list", {}, 10000).receive("ok", ({ notes }) => this.editor?.commands.setMarginNotes(notes))
    if (channel.state === "joined") load()
    else channel.joinPush.receive("ok", load)
  },

  // ── Margin agent ──────────────────────────────────────────────────────
  noteContext() {
    return (this.editor?.getText({ blockSeparator: "\n" }) ?? "").slice(-3000)
  },

  // A picture agent ("read_list" | "describe"): {items} | {alt} | {resting} | {error}.
  pictureAgent(event, src) {
    const channel = this.provider.channel
    if (!channel) return Promise.resolve({ error: "Not connected." })
    return new Promise((resolve) => {
      channel
        .push(event, { src }, 60000)
        .receive("ok", (reply) => {
          if (reply?.resting) this.pushEvent("budget_changed", {})
          resolve(reply ?? {})
        })
        .receive("error", () => resolve({ error: "Couldn't read that one." }))
        .receive("timeout", () => resolve({ error: "That took too long. Try again?" }))
    })
  },

  // Send a recording to be written up: {text} | {resting} | {error}.
  async transcribe(noteId, blob) {
    const ext = blob.type.includes("mp4") ? "m4a" : blob.type.includes("ogg") ? "ogg" : "webm"
    const form = new FormData()
    form.append("audio", blob, `voice.${ext}`)
    const csrf = document.querySelector("meta[name='csrf-token']")?.content
    const res = await fetch(`/notes/${noteId}/voice`, { method: "POST", body: form, headers: csrf ? { "x-csrf-token": csrf } : {} })
    const reply = await res.json().catch(() => ({}))
    if (reply.resting) this.pushEvent("budget_changed", {})
    return reply
  },

  marginPush(event, payload) {
    const channel = this.provider.channel
    if (!channel) return Promise.resolve(null)
    return new Promise((resolve) => {
      channel
        .push(event, payload, 20000)
        .receive("ok", (reply) => resolve(reply))
        .receive("error", () => resolve(null))
        .receive("timeout", () => resolve(null))
    })
  },

  marginAction(kind, note, arg) {
    if (kind === "respond") {
      this.marginPush("margin_respond", { id: note.id, action: arg, context: this.noteContext() }).then((reply) => {
        if (arg === "todo" && reply?.todo) this.insertAfterLine(note.anchor, this.todoNode(reply.todo))
      })
    } else if (kind === "approve") {
      this.marginPush("margin_approve", { id: note.id, queries: arg })
    } else if (kind === "insert") {
      this.insertAfterLine(note.anchor, this.answerNode(note))
      this.marginPush("margin_finish", { id: note.id, status: "inserted" })
    } else if (kind === "todos") {
      this.insertAfterLine(note.anchor, taskListNode(note.todos ?? []))
      this.marginPush("margin_finish", { id: note.id, status: "inserted" })
    } else if (kind === "finish") {
      this.marginPush("margin_finish", { id: note.id, status: arg })
    }
  },

  insertAfterLine(anchor, content) {
    const at = findAnchor(this.editor.state.doc, anchor)
    const pos = at ? at.end : this.editor.state.doc.content.size
    this.editor.chain().insertContentAt(pos, content).run()
  },

  todoNode(text) {
    return {
      type: "taskList",
      content: [{ type: "taskItem", attrs: { checked: false }, content: [{ type: "paragraph", content: [{ type: "text", text }] }] }],
    }
  },

  answerNode(note) {
    const text = note.research ?? note.answer ?? ""
    const paragraphs = [{ type: "paragraph", content: [{ type: "text", text }] }]
    const sources = note.sources ?? []
    if (sources.length) {
      const parts = [{ type: "text", text: "Sources: " }]
      sources.forEach((s, i) => {
        if (i) parts.push({ type: "text", text: ", " })
        parts.push({ type: "text", text: s.title || s.url, marks: [{ type: "link", attrs: { href: s.url } }] })
      })
      paragraphs.push({ type: "paragraph", content: parts })
    }
    const about = (note.focus || note.anchor).replace(/^\s*Q\?\s*/i, "")
    const title = about.length > 60 ? about.slice(0, 57) + "…" : about
    return { type: "finding", attrs: { title, collapsed: false, marginId: note.id }, content: paragraphs }
  },

  scheduleWordCount() {
    clearTimeout(this.wordTimer)
    this.wordTimer = setTimeout(() => {
      const count = words(this.editor?.getText() ?? "")
      if (count !== this.lastWords) {
        this.lastWords = count
        this.pushEvent("word_count", { words: count })
      }
    }, 400)
  },

  renderState(state) {
    // Exposed for debugging and e2e tests.
    this.el.dataset.bodyState = state
    this.el.dataset.titlePending = String(this.titlePending)
    const pending = this.titlePending || state !== "saved"
    this.pendingEl.textContent = state === "offline" ? "Offline" : "Saving…"
    this.pendingEl.hidden = !pending
    if (!pending) this.pushEvent("body_saved", {})
  },

  // Ask the server to write everything it has; when it confirms, every edit
  // made so far is saved (covers edits that travelled in a handshake).
  confirmByFlush() {
    const pendingAtRequest = this.tracker.pending
    this.flushBody().then((ok) => {
      if (ok && this.tracker.pending <= pendingAtRequest) this.tracker.flushed()
    })
  },

  // Safety net: an edit unacknowledged for a while gets confirmed by a flush.
  scheduleSafetyFlush() {
    clearTimeout(this.safetyTimer)
    this.safetyTimer = setTimeout(() => {
      if (this.tracker.pending > 0 && this.provider.channel?.state === "joined") this.confirmByFlush()
    }, 1500)
  },

  flushTitle() {
    if (!this.titlePending) return Promise.resolve(true)
    const data = new FormData(this.el.querySelector("#note-form"))
    return new Promise((resolve) => {
      this.pushEvent("save", { note: { title: data.get("note[title]") } }, () => resolve(true))
    })
  },

  // Type-ahead from the companion (the owner's vocabulary, on the server).
  suggest(before) {
    const channel = this.provider.channel
    if (!channel) return Promise.resolve(null)
    return new Promise((resolve) => {
      channel
        .push("suggest", { before }, 1500)
        .receive("ok", ({ text }) => resolve(text ?? null))
        .receive("error", () => resolve(null))
        .receive("timeout", () => resolve(null))
    })
  },

  // The spelling companion (Claude on the server, cached per paragraph).
  spellcheck(text) {
    const channel = this.provider.channel
    if (!channel) return Promise.resolve([])
    return new Promise((resolve) => {
      channel
        .push("spellcheck", { text }, 20000)
        .receive("ok", ({ corrections, resting }) => {
          // Stopped by a limit: say so once per visit, not on every line.
          if (resting && !this.toldResting) {
            this.toldResting = true
            toast(resting)
            // and the page's "features reduced" banner appears now, not on the next visit
            this.pushEvent("budget_changed", {})
          }
          resolve(corrections ?? [])
        })
        .receive("error", () => resolve([]))
        .receive("timeout", () => resolve([]))
    })
  },

  // "Check spelling (n)" in the meta line: shown when faded corrections wait.
  renderSpellReview({ outstanding, reviewing }) {
    const slot = document.getElementById("spell-review")
    if (!slot) return
    if (!this.spellButton) {
      this.spellButton = document.createElement("button")
      this.spellButton.type = "button"
      this.spellButton.id = "spell-review-button"
      this.spellButton.className = "lyre-spell-review"
      this.spellButton.addEventListener("click", () => this.editor.commands.toggleSpellReview())
      slot.appendChild(this.spellButton)
    }
    this.spellButton.hidden = !reviewing && outstanding === 0
    this.spellButton.textContent = reviewing ? "Done checking" : `Check spelling (${outstanding})`
    this.spellButton.setAttribute("aria-pressed", String(reviewing))
  },

  // Ask the server to persist now; resolves true once it has written.
  flushBody() {
    const channel = this.provider.channel
    if (!channel) return Promise.resolve(false)
    return new Promise((resolve) => {
      channel
        .push("flush", {}, FLUSH_TIMEOUT_MS)
        .receive("ok", () => resolve(true))
        .receive("error", () => resolve(false))
        .receive("timeout", () => resolve(false))
    })
  },

  flushAll() {
    return Promise.all([this.flushTitle(), this.flushBody()])
  },
}
