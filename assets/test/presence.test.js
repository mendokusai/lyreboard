import { describe, it, expect } from "vitest"
import { identityFor, others, tabSeed, renderCaret, ANIMALS } from "../js/editor/presence.js"

describe("presence", () => {
  it("the owner is Owner; guests and visitors get an animal and a colour", () => {
    expect(identityFor("owner", 5).name).toBe("Owner")
    expect(identityFor("guest", 1).name).toBe(`Guest · ${ANIMALS[1]}`)
    expect(identityFor("demo", 2).name).toBe(`Visitor · ${ANIMALS[2]}`)
    expect(identityFor("guest", 1).color).toMatch(/^#[0-9a-f]{6}$/)
  })
  it("different seeds tell guests apart", () => {
    expect(identityFor("guest", 1).name).not.toBe(identityFor("guest", 2).name)
  })
  it("a tab keeps its seed", () => {
    const store = new Map()
    const storage = { getItem: (k) => store.get(k) ?? null, setItem: (k, v) => store.set(k, v) }
    expect(tabSeed(storage)).toBe(tabSeed(storage))
  })
  it("lists the other people, once each, not me", () => {
    const states = new Map([
      [1, { user: { name: "Owner", color: "#000000" } }],
      [2, { user: { name: "Guest · Quoll", color: "#111111" } }],
      [3, { user: { name: "Guest · Quoll", color: "#111111" } }],
      [4, {}],
    ])
    expect(others(states, 1).map((u) => u.name)).toEqual(["Guest · Quoll"])
  })

  it("a caret carries the name as data, not text", () => {
    const fake = {
      createElement: () => ({ style: {}, dataset: {}, append() {}, setAttribute() {} }),
      createTextNode: (t) => ({ nodeValue: t }),
    }
    globalThis.document = fake
    const caret = renderCaret({ name: "Guest · Quoll", color: "#c0392b" })
    expect(caret.textContent ?? "").toBe("")
    expect(caret.style.borderColor).toBe("#c0392b")
  })
})
