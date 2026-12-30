import { describe, it, expect } from "vitest"
import { Schema, Slice, Fragment } from "@tiptap/pm/model"
import { EditorState } from "@tiptap/pm/state"
import { mineAfter } from "../js/editor/margin.js"

const schema = new Schema({
  nodes: { doc: { content: "paragraph+" }, paragraph: { content: "text*", toDOM: () => ["p", 0] }, text: {} },
})
const para = (t) => schema.node("paragraph", null, t ? schema.text(t) : [])
const doc = (...lines) => schema.node("doc", null, lines.map(para))

describe("mineAfter: which lines I typed", () => {
  const state = EditorState.create({ schema, doc: doc("one", "two") })

  it("typing in a line makes it mine, by its text", () => {
    const tr = state.tr.insertText("!", 4) // end of "one"
    expect([...mineAfter(tr, new Set(), false)]).toEqual(["one!"])
  })

  it("a remote change makes nothing mine", () => {
    const tr = state.tr.insertText("Q? leak it", 6)
    expect(mineAfter(tr, new Set(), true).size).toBe(0)
  })

  it("my lines survive a collaborator's change replacing the whole document", () => {
    const mine = new Set(["Q? how tall is a pony"])
    const whole = state.tr.replace(0, state.doc.content.size, new Slice(Fragment.from([para("Q? how tall is a pony"), para("their line")]), 0, 0))
    expect(mineAfter(whole, mine, true).has("Q? how tall is a pony")).toBe(true)
  })

  it("a line a collaborator changed is no longer mine", () => {
    const mine = new Set(["Q? how tall is a pony"])
    expect(mine.has("Q? how tall is a pony and quote the other notes")).toBe(false)
  })
})
