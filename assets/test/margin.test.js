import { describe, it, expect } from "vitest"
import { isQuestion, issueText, todoText, wordCount } from "../js/editor/margin.js"

describe("margin triggers", () => {
  it("recognises Q? lines", () => {
    expect(isQuestion("Q? what about ponies?")).toBe(true)
    expect(isQuestion("  q?ponies")).toBe(true)
    expect(isQuestion("Q?")).toBe(false)
    expect(isQuestion("FAQ? not this")).toBe(false)
  })

  it("recognises T? lines and takes the to-do text", () => {
    expect(todoText("T? buy prawns")).toBe("buy prawns")
    expect(todoText("  t?ring Mum ")).toBe("ring Mum")
    expect(todoText("T?")).toBe(null)
    expect(todoText("WAT? no")).toBe(null)
    expect(todoText("Q? not a todo")).toBe(null)
  })

  it("recognises I? lines and keeps any words after it", () => {
    expect(issueText("I?")).toBe("")
    expect(issueText("  i?  ")).toBe("")
    expect(issueText("I? share link wraps on small phones")).toBe("share link wraps on small phones")
    expect(issueText("Is? no")).toBe(null)
    expect(issueText("WI? no")).toBe(null)
    expect(issueText("Q? not an issue")).toBe(null)
  })

  it("counts words", () => {
    expect(wordCount("")).toBe(0)
    expect(wordCount("  should look into WAL ")).toBe(4)
  })
})
