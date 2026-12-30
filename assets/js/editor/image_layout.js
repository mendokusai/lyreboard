// Images in notes can be sized and placed. Tap one and a small bar offers
// Small · Medium · Full and Left · Right; on a computer a corner handle drags
// to any width. A narrow image (up to 60%) lets text flow around it, on the
// side chosen (left by default); a wide one sits on its own. Width and side
// are attributes of the image in the note, so every collaborator sees the
// same layout.
import Image from "@tiptap/extension-image"
import { mergeAttributes } from "@tiptap/core"
import { Plugin, PluginKey, NodeSelection, TextSelection } from "@tiptap/pm/state"
import { openCropper, parseCrop } from "./image_crop.js"
import { taskListNode } from "./pictures_near.js"
import { safePicture } from "../safe_url.js"
import { toast } from "../toast.js"

export const SIZES = { small: 33, medium: 50, full: 100 }
export const FLOW_MAX = 60
const MIN = 20

// How an image sits: its width (%), and whether text flows beside it.
export function layoutFor(width, align) {
  const w = Number.isFinite(width) ? Math.min(100, Math.max(MIN, width)) : 100
  const flow = w <= FLOW_MAX ? (align === "right" ? "right" : "left") : null
  return { width: w, flow }
}

// A dragged width (px) as a tidy percentage of the note's width.
export function snapWidth(px, containerPx) {
  if (!containerPx) return 100
  const pct = Math.round(((px / containerPx) * 100) / 5) * 5
  return Math.min(100, Math.max(MIN, pct))
}

export const LyreImage = Image.extend({
  addOptions() {
    return { ...this.parent?.(), upload: null, agent: null }
  },

  addAttributes() {
    return {
      ...this.parent?.(),
      width: {
        default: null,
        parseHTML: (el) => Number.parseInt(el.getAttribute("data-width"), 10) || null,
        renderHTML: (attrs) => (attrs.width ? { "data-width": attrs.width } : {}),
      },
      align: {
        default: null,
        parseHTML: (el) => el.getAttribute("data-align"),
        renderHTML: (attrs) => (attrs.align ? { "data-align": attrs.align } : {}),
      },
      // Cropping keeps the original, and the box (fractions of it), so a
      // later crop starts from the whole picture.
      original: {
        default: null,
        parseHTML: (el) => el.getAttribute("data-original"),
        renderHTML: (attrs) => (attrs.original ? { "data-original": attrs.original } : {}),
      },
      crop: {
        default: null,
        parseHTML: (el) => el.getAttribute("data-crop"),
        renderHTML: (attrs) => (attrs.crop ? { "data-crop": attrs.crop } : {}),
      },
    }
  },

  renderHTML({ node, HTMLAttributes }) {
    const { width, flow } = layoutFor(node.attrs.width ?? 100, node.attrs.align)
    const extra = { style: `width: ${width}%` }
    if (flow) extra["data-flow"] = flow
    const attrs = mergeAttributes(this.options.HTMLAttributes, HTMLAttributes, extra)
    // only this Lyreboard's own uploads load (anything else could be a tracking pixel)
    attrs.src = safePicture(node.attrs.src) ?? ""
    return ["img", attrs]
  },

  addProseMirrorPlugins() {
    return [...(this.parent?.() ?? []), imageBar(this.name, this.options)]
  },
})

const key = new PluginKey("lyreImageBar")

function imageBar(typeName, { upload, agent }) {
  return new Plugin({
    key,
    view(view) {
      const bar = document.createElement("div")
      bar.id = "image-bar"
      bar.className = "lyre-image-bar"
      bar.hidden = true
      const button = (id, label, title, onClick) => {
        const b = document.createElement("button")
        b.type = "button"
        b.id = id
        b.textContent = label
        b.title = title
        b.addEventListener("pointerdown", (e) => e.preventDefault()) // keep the selection
        b.addEventListener("click", onClick)
        bar.appendChild(b)
        return b
      }

      const handle = document.createElement("div")
      handle.id = "image-handle"
      handle.className = "lyre-image-handle"
      handle.hidden = true
      document.body.append(bar, handle)

      const selected = () => {
        const sel = view.state.selection
        return sel instanceof NodeSelection && sel.node.type.name === typeName ? sel : null
      }
      const set = (attrs) => {
        const sel = selected()
        if (!sel) return
        const tr = view.state.tr.setNodeMarkup(sel.from, null, { ...sel.node.attrs, ...attrs })
        tr.setSelection(NodeSelection.create(tr.doc, sel.from))
        view.dispatch(tr)
      }

      const sizes = {
        small: button("image-size-small", "Small", "Small, text flows beside it", () => set({ width: SIZES.small })),
        medium: button("image-size-medium", "Medium", "Medium, text flows beside it", () => set({ width: SIZES.medium })),
        full: button("image-size-full", "Full", "Full width", () => set({ width: null, align: null })),
      }
      const crop = upload
        ? button("image-crop", "Crop", "Crop the image", async () => {
            const sel = selected()
            if (!sel) return
            const pos = sel.from
            const attrs = sel.node.attrs
            const original = attrs.original || attrs.src
            hide()
            const result = await openCropper(original, parseCrop(attrs.crop))
            const still = view.state.doc.nodeAt(pos)
            if (!result || still?.type.name !== typeName || still.attrs.src !== attrs.src) return view.focus()
            let next
            if (!result.blob) {
              next = { src: original, original: null, crop: null }
            } else {
              crop.textContent = "Cropping…"
              try {
                const file = new File([result.blob], "crop", { type: result.type })
                next = { src: await upload(file), original, crop: JSON.stringify(result.rect) }
              } catch (_e) {
                next = null
              } finally {
                crop.textContent = "Crop"
              }
            }
            if (next) {
              const tr = view.state.tr.setNodeMarkup(pos, null, { ...still.attrs, ...next })
              tr.setSelection(NodeSelection.create(tr.doc, pos))
              view.dispatch(tr)
            }
            view.focus()
          })
        : null
      // Agent options: a small menu of things the agent can do with the picture.
      let menu = null
      let agentButton = null
      if (agent) {
        agentButton = button("image-agent", "✦", "Agent options", (e) => (menu.hidden ? openMenu(e.detail === 0) : closeMenu()))
        agentButton.setAttribute("aria-label", "Agent options")
        agentButton.setAttribute("aria-haspopup", "menu")
        agentButton.setAttribute("aria-expanded", "false")
        agentButton.classList.add("lyre-image-agent")
        menu = document.createElement("div")
        menu.id = "image-agent-menu"
        menu.className = "lyre-image-menu"
        menu.setAttribute("role", "menu")
        menu.hidden = true
        bar.appendChild(menu)

        const item = (id, label, hint, onClick) => {
          const b = document.createElement("button")
          b.type = "button"
          b.id = id
          b.setAttribute("role", "menuitem")
          b.innerHTML = `<span class="lyre-image-menu-label"></span><span class="lyre-image-menu-hint"></span>`
          b.firstChild.textContent = label
          b.lastChild.textContent = hint
          b.addEventListener("pointerdown", (e) => e.preventDefault())
          b.addEventListener("click", async () => {
            const sel = selected()
            if (!sel) return closeMenu()
            await onClick(sel, b)
            if (!view.hasFocus()) view.focus()
          })
          menu.appendChild(b)
          return b
        }

        // Where the picture with this src is now (edits may have moved it).
        const pictureEnd = (src) => {
          let at = null
          view.state.doc.descendants((node, pos) => {
            if (at === null && node.type.name === typeName && node.attrs.src === src) at = { pos, end: pos + node.nodeSize }
          })
          return at
        }
        const busy = async (b, text, run) => {
          const label = b.firstChild.textContent
          b.firstChild.textContent = text
          b.disabled = true
          try {
            return await run()
          } finally {
            b.firstChild.textContent = label
            b.disabled = false
          }
        }

        item("image-read-list", "Read list", "Its items become to-dos", async (sel, b) => {
          const src = sel.node.attrs.src
          const reply = await busy(b, "Reading…", () => agent("read_list", src))
          closeMenu()
          if (reply.resting) return toast(reply.resting)
          if (reply.error) return toast(reply.error)
          const items = reply.items ?? []
          if (!items.length) return toast("Couldn't find a list in that picture.")
          const at = pictureEnd(src)
          if (!at) return
          view.dispatch(view.state.tr.insert(at.end, view.state.schema.nodeFromJSON(taskListNode(items))))
          toast(`Added ${items.length} to-do${items.length === 1 ? "" : "s"} from the picture. Give them a check.`)
        })

        item("image-ask", "Ask about this…", "Starts a Q? below it", (sel) => {
          closeMenu()
          const { paragraph } = view.state.schema.nodes
          const at = sel.from + sel.node.nodeSize
          const tr = view.state.tr.insert(at, paragraph.create(null, view.state.schema.text("Q? ")))
          tr.setSelection(TextSelection.create(tr.doc, at + 4))
          view.dispatch(tr.scrollIntoView())
          view.focus()
        })

        item("image-describe", "Describe", "Alt text for screen readers", async (sel, b) => {
          const src = sel.node.attrs.src
          const reply = await busy(b, "Looking…", () => agent("describe", src))
          closeMenu()
          if (reply.resting) return toast(reply.resting)
          if (reply.error || !reply.alt) return toast(reply.error ?? "Couldn't describe that one.")
          const at = pictureEnd(src)
          if (!at) return
          const node = view.state.doc.nodeAt(at.pos)
          view.dispatch(view.state.tr.setNodeMarkup(at.pos, null, { ...node.attrs, alt: reply.alt }))
          toast(`Described: “${reply.alt}”`)
        })
      }
      // keys: opened from the keyboard, so show where focus is
      const openMenu = (keys = false) => {
        menu.dataset.keys = String(keys)
        menu.hidden = false
        agentButton.setAttribute("aria-expanded", "true")
        menu.querySelector("button")?.focus({ preventScroll: true })
      }
      const closeMenu = () => {
        if (!menu) return
        menu.hidden = true
        agentButton.setAttribute("aria-expanded", "false")
      }
      menu?.addEventListener("keydown", (e) => {
        const items = [...menu.querySelectorAll("button")]
        const i = items.indexOf(document.activeElement)
        menu.dataset.keys = "true"
        if (e.key === "Escape") {
          e.preventDefault()
          closeMenu()
          view.focus()
        } else if (e.key === "ArrowDown" || e.key === "ArrowUp") {
          e.preventDefault()
          items[(i + (e.key === "ArrowDown" ? 1 : items.length - 1)) % items.length]?.focus()
        }
      })
      const sides = {
        left: button("image-align-left", "◧ Left", "Text flows on the right", () => set({ align: "left" })),
        right: button("image-align-right", "Right ◨", "Text flows on the left", () => set({ align: "right" })),
      }

      const hide = () => {
        bar.hidden = true
        handle.hidden = true
        closeMenu()
      }

      const update = () => {
        const sel = selected()
        // (focus moving into the agent menu briefly blurs the editor: not a reason to hide)
        const menuOpen = menu && !menu.hidden
        if (!sel || !(view.hasFocus() || menuOpen || bar.contains(document.activeElement))) return hide()
        const img = view.nodeDOM(sel.from)
        if (!img?.getBoundingClientRect) return hide()
        const { width, flow } = layoutFor(sel.node.attrs.width ?? 100, sel.node.attrs.align)
        for (const [name, b] of Object.entries(sizes)) b.setAttribute("aria-pressed", String(width === (SIZES[name] ?? -1)))
        for (const [name, b] of Object.entries(sides)) {
          b.hidden = !flow
          b.setAttribute("aria-pressed", String(flow === name))
        }
        const r = img.getBoundingClientRect()
        bar.hidden = false
        const top = r.top + window.scrollY - bar.offsetHeight - 8
        bar.style.top = `${top < window.scrollY + 60 ? r.bottom + window.scrollY + 8 : top}px`
        bar.style.left = `${Math.max(8, Math.min(r.left + window.scrollX, window.innerWidth - bar.offsetWidth - 8))}px`
        handle.hidden = false
        handle.style.top = `${r.bottom + window.scrollY - 14}px`
        handle.style.left = `${r.right + window.scrollX - 14}px`
      }

      // Drag the corner: preview the width while dragging, save it on release.
      handle.addEventListener("pointerdown", (e) => {
        const sel = selected()
        const img = sel && view.nodeDOM(sel.from)
        if (!img) return
        e.preventDefault()
        handle.setPointerCapture(e.pointerId)
        const left = img.getBoundingClientRect().left
        const container = view.dom.getBoundingClientRect().width
        let width = layoutFor(sel.node.attrs.width ?? 100).width
        const move = (ev) => {
          width = snapWidth(ev.clientX - left, container)
          img.style.width = `${width}%`
          handle.style.left = `${img.getBoundingClientRect().right + window.scrollX - 14}px`
        }
        const up = () => {
          handle.removeEventListener("pointermove", move)
          handle.removeEventListener("pointerup", up)
          set({ width: width >= 100 ? null : width })
        }
        handle.addEventListener("pointermove", move)
        handle.addEventListener("pointerup", up)
      })

      const onBlur = () => setTimeout(() => !view.hasFocus() && !bar.contains(document.activeElement) && hide(), 150)
      const onScroll = () => !bar.hidden && update()
      view.dom.addEventListener("blur", onBlur)
      window.addEventListener("scroll", onScroll, { passive: true })
      window.addEventListener("resize", onScroll)

      return {
        update,
        destroy() {
          view.dom.removeEventListener("blur", onBlur)
          window.removeEventListener("scroll", onScroll)
          window.removeEventListener("resize", onScroll)
          bar.remove()
          handle.remove()
        },
      }
    },
  })
}
