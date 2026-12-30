// A finding: the margin agent's answer, inserted into the note. It is part of
// the note (synced, saved, searchable) but marked as the agent's, and folds to
// a single line ad hoc. Folding is stored on the node, so it stays folded.
import { Node, mergeAttributes } from "@tiptap/core"

export const Finding = Node.create({
  name: "finding",
  group: "block",
  content: "block+",
  defining: true,

  addAttributes() {
    return {
      title: { default: "", parseHTML: (el) => el.getAttribute("data-title") ?? "" },
      collapsed: {
        default: false,
        parseHTML: (el) => el.getAttribute("data-collapsed") === "true",
        renderHTML: (attrs) => ({ "data-collapsed": String(attrs.collapsed) }),
      },
      marginId: { default: null, parseHTML: (el) => Number(el.getAttribute("data-margin-id")) || null },
    }
  },

  parseHTML() {
    return [{ tag: "aside[data-finding]" }]
  },

  renderHTML({ node, HTMLAttributes }) {
    return [
      "aside",
      mergeAttributes(HTMLAttributes, {
        "data-finding": "",
        "data-title": node.attrs.title,
        "data-margin-id": node.attrs.marginId ?? "",
      }),
      0,
    ]
  },

  addNodeView() {
    return ({ node, getPos, editor }) => {
      const dom = document.createElement("aside")
      dom.className = "lyre-finding"
      dom.dataset.finding = ""

      const header = document.createElement("button")
      header.type = "button"
      header.className = "lyre-finding-toggle"
      header.contentEditable = "false"
      const chevron = document.createElement("span")
      chevron.className = "lyre-finding-chevron"
      chevron.setAttribute("aria-hidden", "true")
      const label = document.createElement("span")
      label.className = "lyre-finding-label"
      header.append(chevron, label)

      const content = document.createElement("div")
      content.className = "lyre-finding-body"

      dom.append(header, content)

      let current = node
      const render = () => {
        dom.dataset.collapsed = String(current.attrs.collapsed)
        // Agent blocks carry their own label ("Agent · Claude Code");
        // margin findings are "Margin · <topic>".
        const title = current.attrs.title || "finding"
        label.textContent = title.startsWith("Agent · ") ? title : `Margin · ${title}`
        header.setAttribute("aria-expanded", String(!current.attrs.collapsed))
        header.setAttribute("aria-label", `${current.attrs.collapsed ? "Unfold" : "Fold"} finding: ${current.attrs.title}`)
      }
      render()

      header.addEventListener("mousedown", (e) => e.preventDefault())
      header.addEventListener("click", () => {
        const pos = getPos()
        if (typeof pos !== "number") return
        editor.view.dispatch(
          editor.view.state.tr.setNodeMarkup(pos, undefined, { ...current.attrs, collapsed: !current.attrs.collapsed }),
        )
      })

      return {
        dom,
        contentDOM: content,
        update(updated) {
          if (updated.type.name !== "finding") return false
          current = updated
          render()
          return true
        },
        stopEvent: (event) => header.contains(event.target),
        ignoreMutation: (m) => header.contains(m.target),
      }
    }
  },
})
