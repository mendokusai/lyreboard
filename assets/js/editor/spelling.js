// Spelling companion: never auto-corrects.
// After a pause, finished paragraphs are checked by the server (Claude, with
// the owner's vocabulary as never-correct). A misspelt word gets a faint wavy
// underline and its correction floats above it; tapping the correction
// substitutes it. Ignored corrections fade after FADE_MS but are kept: "Check
// spelling" mode brings every outstanding one back, each can be fixed or left.
import { Extension } from "@tiptap/core"
import { Plugin, PluginKey } from "@tiptap/pm/state"
import { Decoration, DecorationSet } from "@tiptap/pm/view"

export const spellKey = new PluginKey("lyreSpelling")
const FADE_MS = 8000
const MIN_WORDS = 3
const FADE_OUT_MS = 700 // matches the CSS spell-out animation

const wordRe = (word) =>
  new RegExp(`(?<![\\p{L}\\p{N}_])${word.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?![\\p{L}\\p{N}_])`, "gu")

const initial = () => ({
  results: new Map(), // paragraph text -> [{word, suggestion}]
  freshUntil: new Map(), // paragraph text -> timestamp until which it shows actively
  kept: new Set(), // "word" the owner chose to leave (this session)
  reviewing: false,
})

// All outstanding corrections, with document positions.
function findItems(doc, st) {
  const items = []
  doc.descendants((node, pos) => {
    if (!node.isTextblock) return true
    const text = node.textContent
    const corrections = st.results.get(text)
    if (!corrections) return false
    for (const c of corrections) {
      if (st.kept.has(c.word)) continue
      for (const m of text.matchAll(wordRe(c.word))) {
        const from = pos + 1 + m.index
        items.push({ ...c, from, to: from + c.word.length, text })
      }
    }
    return false
  })
  return items
}

function chip(item, reviewing, faded) {
  const wrap = document.createElement("span")
  wrap.className = "lyre-spell-anchor"
  const el = document.createElement("span")
  el.className = "lyre-spell-chip" + (faded && !reviewing ? " is-faded" : "")
  el.dataset.spellFrom = item.from
  el.dataset.spellTo = item.to
  el.dataset.suggestion = item.suggestion
  el.setAttribute("role", "button")
  el.setAttribute("aria-label", `Replace ${item.word} with ${item.suggestion}`)
  el.textContent = item.suggestion
  if (reviewing) {
    const leave = document.createElement("span")
    leave.className = "lyre-spell-leave"
    leave.dataset.spellLeave = item.word
    leave.setAttribute("aria-label", `Leave ${item.word}`)
    leave.textContent = "✕"
    el.appendChild(leave)
  }
  wrap.appendChild(el)
  return wrap
}

export const Spelling = Extension.create({
  name: "lyreSpelling",

  addOptions() {
    return { check: async () => [], debounce: 1500, onOutstanding: () => {} }
  },

  addCommands() {
    return {
      toggleSpellReview:
        (on) =>
        ({ state, dispatch }) => {
          const st = spellKey.getState(state)
          dispatch?.(state.tr.setMeta(spellKey, { type: "review", on: on ?? !st.reviewing }))
          return true
        },
    }
  },

  addProseMirrorPlugins() {
    const options = this.options

    return [
      new Plugin({
        key: spellKey,
        state: {
          init: initial,
          apply(tr, st) {
            const meta = tr.getMeta(spellKey)
            if (!meta) return st
            const next = { ...st, results: new Map(st.results), freshUntil: new Map(st.freshUntil), kept: new Set(st.kept) }
            if (meta.type === "result") {
              next.results.set(meta.text, meta.corrections)
              if (meta.corrections.length) next.freshUntil.set(meta.text, Date.now() + FADE_MS)
            } else if (meta.type === "carry") {
              // A correction was applied: keep the paragraph's other results under its new text.
              next.results.set(meta.text, meta.corrections)
              next.freshUntil.set(meta.text, st.freshUntil.get(meta.oldText) ?? 0)
            } else if (meta.type === "leave") {
              next.kept.add(meta.word)
            } else if (meta.type === "review") {
              next.reviewing = meta.on
            }
            return next
          },
        },
        props: {
          decorations(state) {
            const st = spellKey.getState(state)
            const now = Date.now()
            const decos = []
            for (const item of findItems(state.doc, st)) {
              const until = st.freshUntil.get(item.text) ?? 0
              const faded = until < now
              const fadingOut = faded && !st.reviewing && now - until < FADE_OUT_MS
              if (faded && !st.reviewing && !fadingOut) continue
              const cls = fadingOut ? "lyre-spell is-fading" : "lyre-spell"
              decos.push(Decoration.inline(item.from, item.to, { class: cls }))
              decos.push(
                Decoration.widget(item.from, () => chip(item, st.reviewing, fadingOut), {
                  side: -1,
                  ignoreSelection: true,
                  key: `spell:${item.from}:${item.word}:${st.reviewing}:${fadingOut}`,
                }),
              )
            }
            return DecorationSet.create(state.doc, decos)
          },
          handleDOMEvents: {
            pointerdown(view, event) {
              const leave = event.target?.closest?.("[data-spell-leave]")
              if (leave) {
                event.preventDefault()
                view.dispatch(view.state.tr.setMeta(spellKey, { type: "leave", word: leave.dataset.spellLeave }))
                return true
              }
              const el = event.target?.closest?.("[data-spell-from]")
              if (!el) return false
              event.preventDefault()
              const from = Number(el.dataset.spellFrom)
              const to = Number(el.dataset.spellTo)
              const st = spellKey.getState(view.state)
              const $from = view.state.doc.resolve(from)
              const oldText = $from.parent.textContent
              const word = view.state.doc.textBetween(from, to)
              let tr = view.state.tr.insertText(el.dataset.suggestion, from, to)
              const newText = tr.doc.resolve(tr.mapping.map(from)).parent.textContent
              const rest = (st.results.get(oldText) ?? []).filter((c) => c.word !== word)
              tr = tr.setMeta(spellKey, { type: "carry", oldText, text: newText, corrections: rest })
              view.dispatch(tr)
              return true
            },
            mousedown(view, event) {
              if (event.target?.closest?.("[data-spell-from],[data-spell-leave]")) {
                event.preventDefault()
                return true
              }
              return false
            },
          },
        },
        view(view) {
          let timer = null
          let fadeTimer = null
          const inflight = new Set()

          const report = () => {
            const st = spellKey.getState(view.state)
            const now = Date.now()
            const items = findItems(view.state.doc, st)
            const outstanding = items.filter((i) => (st.freshUntil.get(i.text) ?? 0) < now).length
            options.onOutstanding({ outstanding, total: items.length, reviewing: st.reviewing })
          }

          // Re-render when fresh corrections age into "faded".
          const scheduleFade = () => {
            clearTimeout(fadeTimer)
            const st = spellKey.getState(view.state)
            // Wake when a correction starts fading, and again when the fade ends.
            const now = Date.now()
            const marks = [...st.freshUntil.values()].flatMap((t) => [t, t + FADE_OUT_MS])
            const next = Math.min(...marks.filter((t) => t > now))
            if (Number.isFinite(next)) {
              fadeTimer = setTimeout(() => {
                if (!view.isDestroyed) view.dispatch(view.state.tr.setMeta("lyreSpellTick", true))
              }, next - Date.now() + 50)
            }
          }

          const checkFinished = () => {
            const st = spellKey.getState(view.state)
            view.state.doc.descendants((node) => {
              if (!node.isTextblock) return true
              const text = node.textContent
              if (st.results.has(text) || inflight.has(text)) return false
              if (text.trim().split(/\s+/).length < MIN_WORDS) return false
              inflight.add(text)
              options
                .check(text)
                .then((corrections) => {
                  if (!view.isDestroyed)
                    view.dispatch(view.state.tr.setMeta(spellKey, { type: "result", text, corrections: corrections ?? [] }))
                })
                .catch(() => {})
                .finally(() => inflight.delete(text))
              return false
            })
          }

          return {
            update(view, prev) {
              if (!view.state.doc.eq(prev.doc)) {
                clearTimeout(timer)
                timer = setTimeout(() => !view.isDestroyed && !view.composing && checkFinished(), options.debounce)
              }
              scheduleFade()
              report()
            },
            destroy() {
              clearTimeout(timer)
              clearTimeout(fadeTimer)
            },
          }
        },
      }),
    ]
  },
})
