// Ghost text: the companion's type-ahead, drawn in graphite after the cursor.
//
// When the caret sits at the end of a paragraph with nothing selected (and the
// keyboard isn't mid-composition, e.g. Gboard), we ask `fetch(textBefore)` for
// a suggestion after a short pause and show it as a non-editable widget.
// Accept by tapping it, Tab, or → at the end of the line; any other typing
// replaces it. Accepting a word immediately asks for the next one.
import { Extension } from "@tiptap/core"
import { Plugin, PluginKey } from "@tiptap/pm/state"
import { Decoration, DecorationSet } from "@tiptap/pm/view"

export const ghostKey = new PluginKey("lyreGhostText")
const EMPTY = { text: null, pos: null }

function accept(view) {
  const { text, pos } = ghostKey.getState(view.state)
  if (!text || pos !== view.state.selection.head) return false
  view.dispatch(view.state.tr.insertText(text, pos).setMeta(ghostKey, EMPTY))
  return true
}

// Text of the current paragraph before the caret, or null if the caret isn't
// at the end of its paragraph (we don't suggest mid-sentence).
function contextAtCaret(state) {
  const sel = state.selection
  if (!sel.empty) return null
  const $pos = sel.$head
  if (!$pos.parent.isTextblock) return null
  const after = $pos.parent.textBetween($pos.parentOffset, $pos.parent.content.size)
  if (after.trim() !== "") return null
  return $pos.parent.textBetween(0, $pos.parentOffset, undefined, " ")
}

export const GhostText = Extension.create({
  name: "lyreGhostText",

  addOptions() {
    return { fetch: async () => null, debounce: 120 }
  },

  addProseMirrorPlugins() {
    const options = this.options

    return [
      new Plugin({
        key: ghostKey,
        state: {
          init: () => EMPTY,
          apply(tr, value) {
            const meta = tr.getMeta(ghostKey)
            if (meta) return meta
            return tr.docChanged || tr.selectionSet ? EMPTY : value
          },
        },
        props: {
          decorations(state) {
            const { text, pos } = ghostKey.getState(state)
            if (!text || pos !== state.selection.head) return null
            const widget = () => {
              const el = document.createElement("span")
              el.className = "lyre-ghost"
              el.dataset.ghost = ""
              el.textContent = text
              el.setAttribute("aria-hidden", "true")
              return el
            }
            return DecorationSet.create(state.doc, [
              Decoration.widget(pos, widget, { side: 1, ignoreSelection: true, key: `ghost:${text}` }),
            ])
          },
          handleKeyDown(view, event) {
            const { text } = ghostKey.getState(view.state)
            if (!text) return false
            const atLineEnd = contextAtCaret(view.state) !== null
            if (event.key === "Tab" || (event.key === "ArrowRight" && atLineEnd)) {
              if (accept(view)) {
                event.preventDefault()
                return true
              }
            }
            return false
          },
          handleDOMEvents: {
            // Tap to accept. Handle on press so the caret doesn't move first.
            pointerdown(view, event) {
              if (event.target?.closest?.("[data-ghost]") && accept(view)) {
                event.preventDefault()
                return true
              }
              return false
            },
            mousedown(view, event) {
              if (event.target?.closest?.("[data-ghost]")) {
                event.preventDefault()
                return true
              }
              return false
            },
          },
        },
        view() {
          let timer = null
          let seq = 0
          return {
            update(view, prev) {
              if (view.state.doc.eq(prev.doc) && view.state.selection.eq(prev.selection)) return
              clearTimeout(timer)
              if (view.composing) return
              const before = contextAtCaret(view.state)
              if (before === null || before.trim() === "") return
              const mine = ++seq
              const head = view.state.selection.head
              timer = setTimeout(async () => {
                let text = null
                try {
                  text = await options.fetch(before)
                } catch (_e) {
                  return
                }
                if (mine !== seq || view.isDestroyed || view.composing) return
                if (view.state.selection.head !== head || !text) return
                view.dispatch(view.state.tr.setMeta(ghostKey, { text, pos: head }))
              }, options.debounce)
            },
            destroy() {
              clearTimeout(timer)
            },
          }
        },
      }),
    ]
  },
})
