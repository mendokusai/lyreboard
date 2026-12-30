import { describe, it, expect } from "vitest"
import { pictureText } from "../js/editor/picture_slot.js"

describe("P?", () => {
  it("recognises P? lines and keeps the words as the description", () => {
    expect(pictureText("P?")).toBe("")
    expect(pictureText("  p?  ")).toBe("")
    expect(pictureText("P? the compost heap after the storm")).toBe("the compost heap after the storm")
  })
  it("leaves other lines alone", () => {
    expect(pictureText("PS? no")).toBe(null)
    expect(pictureText("Q? what is this")).toBe(null)
    expect(pictureText("I? and P?")).toBe(null)
  })
})
