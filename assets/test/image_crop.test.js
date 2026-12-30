import { describe, it, expect } from "vitest"
import { resizeRect, moveRect, isFull, parseCrop, FULL, MIN } from "../js/editor/image_crop.js"

const close = (a, b) => Object.keys(b).forEach((k) => expect(a[k]).toBeCloseTo(b[k], 6))

describe("crop box", () => {
  it("a corner moves its two edges; the opposite corner stays put", () => {
    close(resizeRect(FULL, "nw", 0.2, 0.1), { x: 0.2, y: 0.1, w: 0.8, h: 0.9 })
    close(resizeRect(FULL, "se", -0.3, -0.5), { x: 0, y: 0, w: 0.7, h: 0.5 })
  })
  it("an edge midpoint moves only its edge", () => {
    close(resizeRect(FULL, "w", 0.5, 0.4), { x: 0.5, y: 0, w: 0.5, h: 1 })
    close(resizeRect(FULL, "s", 0.3, -0.25), { x: 0, y: 0, w: 1, h: 0.75 })
  })
  it("never goes outside the image or below the minimum size", () => {
    close(resizeRect(FULL, "e", 0.5, 0), FULL)
    const tiny = resizeRect(FULL, "w", 2, 0)
    expect(tiny.w).toBeCloseTo(MIN, 6)
    expect(tiny.x + tiny.w).toBeCloseTo(1, 6)
  })
  it("moving keeps the box inside the image", () => {
    const half = { x: 0, y: 0, w: 0.5, h: 0.5 }
    close(moveRect(half, 0.8, 0.8), { x: 0.5, y: 0.5, w: 0.5, h: 0.5 })
    close(moveRect(half, -1, 0.1), { x: 0, y: 0.1, w: 0.5, h: 0.5 })
  })
  it("knows a full box, and reads a stored crop safely", () => {
    expect(isFull(FULL)).toBe(true)
    expect(isFull({ x: 0.5, y: 0, w: 0.5, h: 1 })).toBe(false)
    close(parseCrop('{"x":0.5,"y":0,"w":0.5,"h":1}'), { x: 0.5, y: 0, w: 0.5, h: 1 })
    close(parseCrop("nonsense"), FULL)
  })
})
