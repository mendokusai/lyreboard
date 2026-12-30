import { describe, it, expect } from "vitest"
import { picturesNear, taskListNode } from "../js/editor/pictures_near.js"

// A minimal stand-in for a ProseMirror doc: top-level nodes with positions.
const doc = (nodes) => {
  let pos = 0
  const placed = nodes.map((n) => {
    const p = { ...n, pos }
    pos += 10
    return p
  })
  return {
    content: { size: pos },
    descendants: (fn) =>
      placed.forEach((n) =>
        fn({ type: { name: n.kind }, attrs: { src: n.src }, textContent: n.text ?? "" }, n.pos),
      ),
  }
}

describe("picturesNear", () => {
  const d = doc([
    { kind: "image", src: "/images/a" },
    { kind: "paragraph", text: "Shopping" },
    { kind: "image", src: "/images/b" },
    { kind: "paragraph", text: "Q? make these to-dos" },
    { kind: "image", src: "/images/c" },
    { kind: "image", src: "/images/d" },
  ])

  it("prefers the pictures just above the line, then below", () => {
    expect(picturesNear(d, "Q? make these to-dos")).toEqual(["/images/b", "/images/a"])
    expect(picturesNear(d, "Q? make these to-dos", 3)).toEqual(["/images/b", "/images/a", "/images/c"])
  })
  it("no pictures, nothing", () => {
    expect(picturesNear(doc([{ kind: "paragraph", text: "Q? hi" }]), "Q? hi")).toEqual([])
  })
})

describe("taskListNode", () => {
  it("one unticked item per entry", () => {
    const node = taskListNode(["Milk", "Eggs"])
    expect(node.type).toBe("taskList")
    expect(node.content.map((i) => i.content[0].content[0].text)).toEqual(["Milk", "Eggs"])
    expect(node.content.every((i) => i.attrs.checked === false)).toBe(true)
  })
})
