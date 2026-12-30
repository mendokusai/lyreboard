import { describe, it, expect } from "vitest"
import { isImageFile, scaleFor, errorText } from "../js/editor/images.js"

describe("images", () => {
  it("accepts the image types the server does", () => {
    expect(isImageFile({ type: "image/png" })).toBe(true)
    expect(isImageFile({ type: "image/webp" })).toBe(true)
    expect(isImageFile({ type: "image/svg+xml" })).toBe(false)
    expect(isImageFile({ type: "text/plain" })).toBe(false)
  })
  it("scales the longest side down to 1600, never up", () => {
    expect(scaleFor(4000, 3000)).toBeCloseTo(0.4)
    expect(scaleFor(800, 600)).toBe(1)
  })
  it("explains failures plainly", () => {
    expect(errorText("too_large")).toMatch(/too big/)
    expect(errorText("weird")).toBe("Couldn't add that picture.")
    // the server's own words (a limit, say) are shown as they are
    expect(errorText("That's your share of pictures for today.")).toBe("That's your share of pictures for today.")
  })
})
