// The margin agent in the editor.
//
// When the writer finishes a line (Enter, or moves to another line), the line
// goes to the server: the notice agent decides whether it deserves a margin
// note. A line starting "Q?" summons the agent straight away. Margin notes
// live on the server (they keep working when the note is closed) and arrive
// here as "margin" pushes; each renders under its line with a faint "}"
// beside the line itself:
//
//   offered     → typed note + Yes / To-do / No
//   thinking    → "thinking it through…"
//   proposed    → what it knows + searches to approve
//   researching → "searching the web…"
//   answered    → short cited answer + Insert / Dismiss
import { Extension } from "@tiptap/core"
import { pictureText } from "./picture_slot.js"
import { voiceText } from "./voice_slot.js"
import { Plugin, PluginKey, TextSelection } from "@tiptap/pm/state"
import { Decoration, DecorationSet } from "@tiptap/pm/view"
import { ySyncPluginKey } from "@tiptap/y-tiptap"
import { safeLink } from "../safe_url.js"

// Lines I typed myself, by their text. Agents only act on these: a line
// someone else wrote into a shared note (a Q?, say) never runs the agents on
// my behalf, or on my budget. (By text, not position: a collaborator's
// change arrives as one replace of the whole document.)
export const mineKey = new PluginKey("lyreMine")
const MINE_MAX = 500

// The next set of my lines after `tr`. `remote` says the change came from
// someone else (through Yjs), so it adds nothing.
export function mineAfter(tr, mine, remote) {
  if (!tr.docChanged || remote) return mine
  const touched = new Set()
  tr.mapping.maps.forEach((map, i) => {
    const rest = tr.mapping.slice(i + 1)
    map.forEach((_oldStart, _oldEnd, newStart, newEnd) => {
      const from = rest.map(newStart, -1)
      const to = rest.map(newEnd, 1)
      tr.doc.forEach((node, offset) => {
        if (offset <= to && offset + node.nodeSize >= from) touched.add(node.textContent.trim())
      })
    })
  })
  touched.delete("")
  if (!touched.size) return mine
  const next = new Set(mine)
  for (const text of touched) {
    next.delete(text) // most recent last
    next.add(text)
  }
  while (next.size > MINE_MAX) next.delete(next.values().next().value)
  return next
}

export const marginKey = new PluginKey("lyreMargin")
const MIN_WORDS = 4
const VISIBLE = new Set(["offered", "thinking", "proposed", "researching", "answered", "failed"])
const typed = new Set() // margin note ids whose prompt has already typed itself out
const arrived = new Set() // margin note ids already shown (the shadow arrival plays once)
const reducedMotion = () => window.matchMedia?.("(prefers-reduced-motion: reduce)").matches

export const isQuestion = (text) => /^\s*Q\?\s*\S/i.test(text)
// "T? buy prawns" → a checklist item "buy prawns" (no agent, instant).
export const todoText = (text) => text.match(/^\s*T\?\s*(\S.*)$/i)?.[1].trim() ?? null

// "I?" (optionally "I? some words") turns the note into an issue. Returns the
// words to keep as an ordinary line ("" when there are none), or null.
export const issueText = (text) => {
  const m = text.match(/^\s*I\?(?:\s+(.*))?$/i)
  return m ? (m[1] ?? "").trim() : null
}

// Replace the finished "I? …" line with its words (or remove it).
export function consumeIssueLine(view, blockPos) {
  const { state } = view
  const node = state.doc.nodeAt(blockPos)
  const rest = node?.type.name === "paragraph" ? issueText(node.textContent) : null
  if (rest === null) return false
  const end = blockPos + node.nodeSize
  const tr = rest
    ? state.tr.replaceWith(blockPos, end, state.schema.nodes.paragraph.create(null, state.schema.text(rest)))
    : state.doc.childCount > 1
      ? state.tr.delete(blockPos, end)
      : state.tr.replaceWith(blockPos, end, state.schema.nodes.paragraph.create())
  view.dispatch(tr)
  return true
}

// Turn the finished "T? …" line at blockPos into a checklist item. A
// checklist straight above it gains the item instead of starting a new one.
export function convertToTodo(view, blockPos) {
  const { state } = view
  const node = state.doc.nodeAt(blockPos)
  const text = node?.type.name === "paragraph" ? todoText(node.textContent) : null
  const { taskList, taskItem, paragraph } = state.schema.nodes
  if (!text || !taskList || !taskItem) return false

  const item = taskItem.create({ checked: false }, paragraph.create(null, state.schema.text(text)))
  const index = state.doc.resolve(blockPos).index(0)
  const above = index > 0 ? state.doc.child(index - 1) : null
  let tr = state.tr

  if (above?.type.name === "taskList") {
    tr = tr.delete(blockPos, blockPos + node.nodeSize).insert(blockPos - 1, item)
  } else {
    tr = tr.replaceWith(blockPos, blockPos + node.nodeSize, taskList.create(null, item))
  }
  view.dispatch(tr)
  return true
}
export const wordCount = (text) => (text.trim() ? text.trim().split(/\s+/).length : 0)

// Top-level paragraph whose text is the anchor: {pos, end} or null.
export function findAnchor(doc, anchor) {
  let found = null
  doc.forEach((node, offset) => {
    if (!found && node.type.name === "paragraph" && node.textContent.trim() === anchor.trim()) {
      found = { pos: offset, end: offset + node.nodeSize }
    }
  })
  return found
}

function el(tag, attrs = {}, ...children) {
  const node = document.createElement(tag)
  for (const [k, v] of Object.entries(attrs)) {
    if (k === "on") for (const [ev, fn] of Object.entries(v)) node.addEventListener(ev, fn)
    else if (v !== false && v != null) node.setAttribute(k, v === true ? "" : v)
  }
  for (const c of children.flat()) if (c != null) node.append(c)
  return node
}

function button(label, action, onClick, primary = false) {
  return el(
    "button",
    { type: "button", class: primary ? "lyre-margin-btn is-primary" : "lyre-margin-btn", "data-margin-action": action, on: { click: onClick } },
    label,
  )
}

function typeOut(target, text) {
  if (typed.has(target.dataset.id) || reducedMotion()) {
    target.textContent = text
    return
  }
  typed.add(target.dataset.id)
  let i = 0
  const tick = () => {
    target.textContent = text.slice(0, ++i)
    if (i < text.length) setTimeout(tick, 32)
  }
  setTimeout(tick, 380) // the shadow arrives first, then the words
}

function card(note, act) {
  const first = !arrived.has(note.id)
  arrived.add(note.id)
  const root = el("div", {
    class: first ? "lyre-margin is-arriving" : "lyre-margin",
    contenteditable: "false",
    "data-margin-id": note.id,
    "data-status": note.status,
    "data-kind": note.kind,
  })

  const say = (text) => el("p", { class: "lyre-margin-say" }, text)
  if (note.focus) root.append(el("p", { class: "lyre-margin-focus" }, "about ", el("mark", {}, note.focus)))

  switch (note.status) {
    case "offered": {
      const prompt = el("p", { class: "lyre-margin-say", "data-id": String(note.id), "aria-label": note.prompt })
      typeOut(prompt, note.prompt ?? "look into that?")
      root.append(
        prompt,
        el(
          "div",
          { class: "lyre-margin-actions" },
          button("Yes", "yes", () => act("respond", note, "yes"), true),
          button("To-do", "todo", () => act("respond", note, "todo")),
          button("No", "no", () => act("respond", note, "no")),
        ),
      )
      break
    }
    case "thinking":
      root.append(say(note.kind === "question" ? "on it, thinking it through…" : "thinking it through…"), el("span", { class: "lyre-margin-dots", "aria-hidden": "true" }))
      break
    case "researching":
      root.append(say("searching the web…"), el("span", { class: "lyre-margin-dots", "aria-hidden": "true" }))
      break
    case "proposed": {
      root.append(el("p", { class: "lyre-margin-answer" }, note.answer ?? ""))
      const queries = note.queries ?? []
      if (queries.length) {
        const boxes = queries.map((q, i) =>
          el("label", { class: "lyre-margin-query" }, el("input", { type: "checkbox", checked: true, value: q, "data-query": i }), " ", q),
        )
        const list = el("fieldset", { class: "lyre-margin-queries" }, el("legend", {}, "Search the web for:"), boxes)
        const chosen = () => [...list.querySelectorAll("input:checked")].map((i) => i.value)
        root.append(
          list,
          el(
            "div",
            { class: "lyre-margin-actions" },
            button("Search", "search", () => chosen().length && act("approve", note, chosen()), true),
            button("Insert", "insert", () => act("insert", note)),
            button("Done", "dismiss", () => act("finish", note, "dismissed")),
          ),
        )
      } else {
        root.append(
          el(
            "div",
            { class: "lyre-margin-actions" },
            button("Insert", "insert", () => act("insert", note), true),
            button("Done", "dismiss", () => act("finish", note, "dismissed")),
          ),
        )
      }
      break
    }
    case "answered":
      root.append(
        el("p", { class: "lyre-margin-answer" }, note.research ?? note.answer ?? ""),
        (note.sources ?? []).length
          ? el(
              "ol",
              { class: "lyre-margin-sources" },
              note.sources.map((s) => el("li", {}, safeLink(s.url)
                  ? el("a", { href: safeLink(s.url), target: "_blank", rel: "noopener noreferrer" }, s.title || s.url)
                  : el("span", {}, s.title || "a source"))),
            )
          : null,
        el(
          "div",
          { class: "lyre-margin-actions" },
          button("Insert", "insert", () => act("insert", note), true),
          button("Dismiss", "dismiss", () => act("finish", note, "dismissed")),
        ),
      )
      break
    case "failed":
      root.append(say(note.error ?? "Couldn't finish that one."), el("div", { class: "lyre-margin-actions" }, button("Dismiss", "dismiss", () => act("finish", note, "dismissed"))))
      break
  }
  // A Q? answer that's a list of things to do (a photographed list, say)
  // can drop straight into the note as to-dos.
  const todos = note.todos ?? []
  if (todos.length && ["proposed", "answered"].includes(note.status)) {
    const n = todos.length
    root.append(
      el("div", { class: "lyre-margin-actions" }, button(`Add ${n} to-do${n === 1 ? "" : "s"}`, "todos", () => act("todos", note), true)),
    )
  }
  return root
}

// Positions of each note's line, mapped through every edit so a card follows
// its line when the line changes (a typo fixed, a word added).
function locate(doc, note, known) {
  if (known != null && known < doc.content.size) {
    const node = doc.nodeAt(known)
    if (node?.type.name === "paragraph") return { pos: known, end: known + node.nodeSize, node }
  }
  const at = findAnchor(doc, note.anchor)
  return at ? { ...at, node: doc.nodeAt(at.pos) } : null
}

export const Margin = Extension.create({
  name: "lyreMargin",

  addOptions() {
    return {
      onLine: () => {},
      onAsk: () => {},
      onIssue: null,
      onPicture: null,
      onVoice: null,
      onAction: () => {},
      onReanchor: () => {},
    }
  },

  addCommands() {
    return {
      setMarginNotes:
        (notes) =>
        ({ state, dispatch }) => {
          dispatch?.(state.tr.setMeta(marginKey, { type: "set", notes }))
          return true
        },
      upsertMarginNote:
        (note) =>
        ({ state, dispatch }) => {
          dispatch?.(state.tr.setMeta(marginKey, { type: "upsert", note }))
          return true
        },
    }
  },

  addProseMirrorPlugins() {
    const options = this.options
    const editor = this.editor
    const act = (kind, note, arg) => options.onAction(kind, note, arg, editor)

    return [
      new Plugin({
        key: mineKey,
        state: {
          init: () => new Set(),
          apply: (tr, mine) => mineAfter(tr, mine, !!tr.getMeta(ySyncPluginKey)),
        },
      }),
      new Plugin({
        key: marginKey,
        state: {
          init: () => ({ notes: new Map(), pos: new Map() }),
          apply(tr, st) {
            const meta = tr.getMeta(marginKey)
            let pos = st.pos
            if (tr.docChanged) {
              pos = new Map()
              for (const [id, p] of st.pos) {
                const r = tr.mapping.mapResult(p, 1)
                if (!r.deleted) pos.set(id, r.pos)
              }
            }
            if (!meta) return pos === st.pos ? st : { notes: st.notes, pos }

            const notes = meta.type === "set" ? new Map() : new Map(st.notes)
            for (const n of meta.type === "set" ? meta.notes : [meta.note]) {
              if (VISIBLE.has(n.status)) notes.set(n.id, n)
              else notes.delete(n.id)
            }
            const nextPos = new Map()
            for (const n of notes.values()) {
              const at = locate(tr.doc, n, pos.get(n.id))
              if (at) nextPos.set(n.id, at.pos)
            }
            return { notes, pos: nextPos }
          },
        },
        props: {
          decorations(state) {
            const st = marginKey.getState(state)
            const decos = []
            for (const note of st.notes.values()) {
              const at = locate(state.doc, note, st.pos.get(note.id))
              if (!at) continue // the line is gone: the note waits (see Show your work)
              decos.push(Decoration.node(at.pos, at.end, { class: "lyre-margin-line" }))
              decos.push(
                Decoration.widget(at.end, () => card(note, act), {
                  side: -1,
                  key: `margin:${note.id}:${note.status}:${(note.queries ?? []).length}`,
                  stopEvent: () => true,
                  ignoreSelection: true,
                }),
              )
            }
            return DecorationSet.create(state.doc, decos)
          },
        },
        view(view) {
          const sent = new Set()
          let lastIndex = view.state.selection.$from.index(0)
          const reanchorTimers = new Map()
          const ask = askButton(view, (line, focus) => options.onAsk(line, focus))

          // Is this top-level block already the line of a margin note?
          const anchored = (blockPos) => {
            const st = marginKey.getState(view.state)
            return [...st.pos.values()].includes(blockPos)
          }

          const finished = (text, blockPos) => {
            const line = text.trim()
            if (!line || sent.has(line) || anchored(blockPos)) return
            // only lines I wrote (not a collaborator's, synced in)
            if (!mineKey.getState(view.state)?.has(line)) return
            if (options.onVoice && voiceText(line)) {
              // Not inside this update: dispatch once the view has settled.
              setTimeout(() => !view.isDestroyed && options.onVoice(blockPos), 0)
            } else if (options.onPicture && pictureText(line) !== null) {
              // Not inside this update: dispatch once the view has settled.
              const alt = pictureText(line)
              setTimeout(() => !view.isDestroyed && options.onPicture(blockPos, alt), 0)
            } else if (options.onIssue && issueText(line) !== null) {
              // Not inside this update: dispatch once the view has settled.
              setTimeout(() => {
                if (!view.isDestroyed && consumeIssueLine(view, blockPos)) options.onIssue()
              }, 0)
            } else if (todoText(line)) {
              // Not inside this update: dispatch once the view has settled.
              setTimeout(() => !view.isDestroyed && convertToTodo(view, blockPos), 0)
            } else if (isQuestion(line)) {
              sent.add(line)
              options.onAsk(line)
            } else if (wordCount(line) >= MIN_WORDS) {
              sent.add(line)
              options.onLine(line)
            }
          }

          // A note's line was edited: tell the server (debounced) so the card
          // still finds its line after a reload, and on other devices.
          const followEdits = () => {
            const st = marginKey.getState(view.state)
            for (const note of st.notes.values()) {
              const at = locate(view.state.doc, note, st.pos.get(note.id))
              const text = at?.node.textContent.trim()
              if (!text || text === note.anchor.trim()) continue
              clearTimeout(reanchorTimers.get(note.id))
              reanchorTimers.set(
                note.id,
                setTimeout(() => {
                  note.anchor = text
                  options.onReanchor(note.id, text)
                }, 800),
              )
            }
          }

          return {
            update(view, prev) {
              ask.update()
              if (!view.state.doc.eq(prev.doc)) followEdits()

              const index = view.state.selection.$from.index(0)
              if (index === lastIndex) return
              const was = lastIndex
              lastIndex = index
              // The line the cursor left, if it is still the same line (not
              // split by Enter mid-line or merged by Backspace).
              if (was >= view.state.doc.childCount || was >= prev.doc.childCount) return
              const now = view.state.doc.child(was)
              if (now.type.name !== "paragraph" || now.textContent !== prev.doc.child(was).textContent) return
              if (view.composing) return
              let blockPos = 0
              for (let i = 0; i < was; i++) blockPos += view.state.doc.child(i).nodeSize
              finished(now.textContent, blockPos)
            },
            destroy() {
              ask.destroy()
              for (const t of reanchorTimers.values()) clearTimeout(t)
            },
          }
        },
      }),
    ]
  },
})

// "Ask" appears under a selection inside one line; tapping it sends the
// selection (and its line, for context) to the margin agent.
function askButton(view, onAsk) {
  const btn = el("button", { type: "button", id: "margin-ask", class: "lyre-margin-ask", hidden: true }, "Ask the margin")
  document.body.appendChild(btn)
  let current = null

  btn.addEventListener("pointerdown", (e) => e.preventDefault()) // keep the selection
  btn.addEventListener("click", () => {
    if (!current) return
    onAsk(current.line, current.focus)
    const { to } = view.state.selection
    view.dispatch(view.state.tr.setSelection(TextSelection.create(view.state.doc, to)))
    hide()
  })

  const hide = () => {
    current = null
    btn.hidden = true
  }

  return {
    update() {
      const { from, to, empty, $from, $to } = view.state.selection
      if (empty || view.composing || !$from.sameParent($to) || $from.parent.type.name !== "paragraph" || $from.depth !== 1) return hide()
      const focus = view.state.doc.textBetween(from, to).trim()
      if (focus.length < 2) return hide()
      current = { focus, line: $from.parent.textContent.trim() }
      const end = view.coordsAtPos(to)
      const width = 150
      btn.style.top = `${end.bottom + window.scrollY + 10}px`
      btn.style.left = `${Math.max(8, Math.min(end.left + window.scrollX - width / 2, window.innerWidth - width - 8))}px`
      btn.hidden = false
    },
    destroy() {
      btn.remove()
    },
  }
}
