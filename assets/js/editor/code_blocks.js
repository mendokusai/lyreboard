// Code blocks: syntax highlighting (lowlight, common languages; start one
// with ``` or ```js and a space), and Tab / Shift-Tab to indent and outdent
// inside them (two spaces), instead of leaving the editor.
import { Extension } from "@tiptap/core"
import CodeBlockLowlight from "@tiptap/extension-code-block-lowlight"
import { createLowlight, common } from "lowlight"

export const INDENT = "  "

// Where the current line starts in a code block's text, and how much of
// INDENT it begins with (for Shift-Tab).
export function outdentAt(text, offset) {
  const lineStart = text.lastIndexOf("\n", offset - 1) + 1
  let n = 0
  while (n < INDENT.length && text[lineStart + n] === " ") n++
  return { lineStart, remove: n }
}

export const CodeBlock = CodeBlockLowlight.configure({
  lowlight: createLowlight(common),
  HTMLAttributes: { class: "lyre-code", spellcheck: "false" },
})

export const CodeTab = Extension.create({
  name: "lyreCodeTab",

  addKeyboardShortcuts() {
    return {
      Tab: ({ editor }) => {
        if (!editor.isActive("codeBlock")) return false
        return editor.commands.insertContent(INDENT)
      },
      "Shift-Tab": ({ editor }) => {
        if (!editor.isActive("codeBlock")) return false
        const { $from } = editor.state.selection
        const text = $from.parent.textContent
        const { lineStart, remove } = outdentAt(text, $from.parentOffset)
        if (remove === 0) return true // stay in the block, nothing to remove
        const from = $from.start() + lineStart
        return editor.commands.deleteRange({ from, to: from + remove })
      },
    }
  },
})
