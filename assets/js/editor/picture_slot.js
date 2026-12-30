// "P?" puts a picture where the line was. Finishing the line removes it,
// leaves a small "Add a picture" chip in its place, and opens the picker
// (camera or gallery on a phone). If the browser won't open a picker without
// a direct tap (iPhones often won't), the small "Add a picture" chip is that
// tap. Words after P?
// become the picture's description (alt text).
//
// The chip is a widget decoration, not part of the note: only the person who
// typed P? sees it, and it follows the text as anyone edits around it, so
// the picture lands in the right place even if the note changed meanwhile.
import { Extension } from "@tiptap/core"
import { Plugin, PluginKey } from "@tiptap/pm/state"
import { Decoration, DecorationSet } from "@tiptap/pm/view"

export const pictureKey = new PluginKey("lyrePictureSlot")

export const pictureText = (text) => {
  const m = text.match(/^\s*P\?(?:\s+(.*))?$/i)
  return m ? (m[1] ?? "").trim() : null
}

let nextId = 1

export const PictureSlot = Extension.create({
  name: "lyrePictureSlot",

  addOptions() {
    return { upload: null, onError: () => {} }
  },

  addCommands() {
    return {
      // Replace the P? paragraph at blockPos with a picture slot.
      pictureAt:
        (blockPos, alt = "") =>
        ({ view, state }) => {
          const node = state.doc.nodeAt(blockPos)
          if (!node || node.type.name !== "paragraph" || pictureText(node.textContent) === null) return false
          const id = nextId++
          const tr = state.tr.delete(blockPos, blockPos + node.nodeSize).setMeta(pictureKey, { add: { id, pos: blockPos, alt } })
          view.dispatch(tr)
          pick(view, id, this.options)
          return true
        },
    }
  },

  addProseMirrorPlugins() {
    const options = this.options
    return [
      new Plugin({
        key: pictureKey,
        state: {
          init: () => DecorationSet.empty,
          apply(tr, set) {
            set = set.map(tr.mapping, tr.doc)
            const meta = tr.getMeta(pictureKey)
            if (meta?.add) {
              const { id, pos, alt } = meta.add
              set = set.add(tr.doc, [Decoration.widget(pos, (view) => chip(view, id, options), { id, alt, side: -1, key: `pic-${id}` })])
            }
            if (meta?.remove) set = set.remove(set.find(undefined, undefined, (spec) => spec.id === meta.remove))
            if (meta?.busy) {
              const [d] = set.find(undefined, undefined, (spec) => spec.id === meta.busy)
              if (d) d.spec.busy = true
            }
            return set
          },
        },
        props: {
          decorations: (state) => pictureKey.getState(state),
        },
      }),
    ]
  },
})

function slot(view, id) {
  const [d] = pictureKey.getState(view.state).find(undefined, undefined, (spec) => spec.id === id)
  return d ? { pos: d.from, alt: d.spec.alt } : null
}

function remove(view, id) {
  view.dispatch(view.state.tr.setMeta(pictureKey, { remove: id }))
}

function chip(view, id, options) {
  const wrap = document.createElement("div")
  wrap.className = "lyre-picture-slot"
  wrap.contentEditable = "false"
  wrap.dataset.slot = String(id)
  const add = document.createElement("button")
  add.type = "button"
  add.className = "lyre-picture-add"
  add.textContent = "Add a picture"
  add.addEventListener("pointerdown", (e) => e.preventDefault())
  add.addEventListener("click", () => pick(view, id, options))
  const dismiss = document.createElement("button")
  dismiss.type = "button"
  dismiss.className = "lyre-picture-dismiss"
  dismiss.setAttribute("aria-label", "No picture")
  dismiss.textContent = "×"
  dismiss.addEventListener("pointerdown", (e) => e.preventDefault())
  dismiss.addEventListener("click", () => remove(view, id))
  wrap.append(add, dismiss)
  return wrap
}

// Open a picker for slot `id`. A pick uploads and places the picture; a
// cancel removes the slot. If the browser blocked the picker, nothing fires
// and the chip stays for a tap.
function pick(view, id, options) {
  const input = document.createElement("input")
  input.type = "file"
  input.accept = "image/*"
  input.hidden = true
  document.body.appendChild(input)
  const done = () => input.remove()

  input.addEventListener("cancel", () => {
    done()
    remove(view, id)
  })
  input.addEventListener("change", async () => {
    const file = input.files?.[0]
    done()
    if (!file || !options.upload) return remove(view, id)
    setLabel(view, id, "Adding picture…")
    try {
      const src = await options.upload(file)
      const at = slot(view, id)
      if (!at || view.isDestroyed) return
      const image = view.state.schema.nodes.image.create({ src, alt: at.alt })
      view.dispatch(view.state.tr.insert(at.pos, image).setMeta(pictureKey, { remove: id }))
    } catch (e) {
      setLabel(view, id, "Add a picture")
      options.onError(e)
    }
  })

  try {
    input.click()
  } catch (_blocked) {
    // the chip stays; a tap on it opens the picker
  }
}

function setLabel(view, id, text) {
  const el = view.dom.querySelector(`.lyre-picture-slot[data-slot="${id}"] .lyre-picture-add`)
  if (el) el.textContent = text
}
