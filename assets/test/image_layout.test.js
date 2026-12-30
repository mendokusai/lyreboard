import { describe, it, expect } from "vitest"
import { layoutFor, snapWidth, SIZES, FLOW_MAX } from "../js/editor/image_layout.js"

describe("image layout", () => {
  it("full width by default, no text flow", () => {
    expect(layoutFor(null)).toEqual({ width: 100, flow: null })
    expect(layoutFor(100, "right")).toEqual({ width: 100, flow: null })
  })
  it("narrow images let text flow, on the left unless asked for the right", () => {
    expect(layoutFor(SIZES.small)).toEqual({ width: 33, flow: "left" })
    expect(layoutFor(SIZES.medium, "right")).toEqual({ width: 50, flow: "right" })
    expect(layoutFor(FLOW_MAX + 5).flow).toBe(null)
  })
  it("never vanishingly small", () => {
    expect(layoutFor(3).width).toBe(20)
  })
  it("drag widths snap to 5% steps within 20–100%", () => {
    expect(snapWidth(123, 400)).toBe(30)
    expect(snapWidth(10, 400)).toBe(20)
    expect(snapWidth(900, 400)).toBe(100)
  })
})
