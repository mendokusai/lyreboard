// Links in notes. Tapping a link puts the cursor in it (for editing), as on a
// phone you can't hover. While the cursor is in a link, a small "Open ↗" chip
// under it opens the address in a new tab.
import { safeLink } from "../safe_url.js"
import { Extension, getMarkRange } from "@tiptap/core"
import { Plugin, PluginKey } from "@tiptap/pm/state"

export const linkOpenKey = new PluginKey("lyreLinkOpen")

export const hostOf = (href) => {
  try {
    return new URL(href).host.replace(/^www\./, "")
  } catch (_bad) {
    return href
  }
}

export const LinkOpen = Extension.create({
  name: "lyreLinkOpen",

  addProseMirrorPlugins() {
    return [
      new Plugin({
        key: linkOpenKey,
        view(view) {
          const btn = document.createElement("button")
          btn.type = "button"
          btn.id = "link-open"
          btn.className = "lyre-link-open"
          btn.hidden = true
          document.body.appendChild(btn)
          let href = null

          btn.addEventListener("pointerdown", (e) => e.preventDefault()) // keep the cursor
          btn.addEventListener("click", () => {
            const safe = safeLink(href) // a collaborator could have written any href
            if (safe) window.open(safe, "_blank", "noopener,noreferrer")
          })

          const hide = () => {
            href = null
            btn.hidden = true
          }

          const update = () => {
            const { state } = view
            const { empty, $from } = state.selection
            const type = state.schema.marks.link
            if (!empty || !type || !view.hasFocus()) return hide()
            const mark = $from.marks().find((m) => m.type === type)
            const range = mark && getMarkRange($from, type)
            if (!range) return hide()
            href = mark.attrs.href
            btn.textContent = `Open ${hostOf(href)} ↗`
            const at = view.coordsAtPos(range.from)
            btn.style.top = `${at.bottom + window.scrollY + 8}px`
            btn.style.left = `${Math.max(8, Math.min(at.left + window.scrollX, window.innerWidth - 220))}px`
            btn.hidden = false
          }

          const onBlur = () => setTimeout(() => !view.hasFocus() && hide(), 150)
          view.dom.addEventListener("blur", onBlur)

          return {
            update,
            destroy() {
              view.dom.removeEventListener("blur", onBlur)
              btn.remove()
            },
          }
        },
      }),
    ]
  },
})
