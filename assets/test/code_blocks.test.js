import { describe, it, expect } from "vitest"
import { outdentAt } from "../js/editor/code_blocks.js"

describe("Shift-Tab outdent", () => {
  it("finds the start of the current line and its indent", () => {
    const text = "def a do\n  :ok\nend"
    expect(outdentAt(text, 13)).toEqual({ lineStart: 9, remove: 2 })
  })
  it("removes at most one indent step", () => {
    expect(outdentAt("      deep", 8)).toEqual({ lineStart: 0, remove: 2 })
  })
  it("nothing to remove on an unindented line", () => {
    expect(outdentAt("end", 2)).toEqual({ lineStart: 0, remove: 0 })
  })
})
