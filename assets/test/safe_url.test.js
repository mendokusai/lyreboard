import { describe, it, expect } from "vitest"
import { safeLink, safePicture } from "../js/safe_url.js"

describe("safeLink", () => {
  it("keeps web and email links", () => {
    expect(safeLink("https://example.com/a?b=1")).toBe("https://example.com/a?b=1")
    expect(safeLink("http://example.com")).toBe("http://example.com/")
    expect(safeLink("mailto:me@example.com")).toBe("mailto:me@example.com")
  })
  it("refuses scripts and other schemes", () => {
    for (const bad of ["javascript:alert(1)", " JaVaScRiPt:alert(1)", "data:text/html,<b>x</b>", "vbscript:x", "file:///etc/passwd", null, 3]) {
      expect(safeLink(bad)).toBeNull()
    }
  })
})

describe("safePicture", () => {
  it("only this Lyreboard's uploads", () => {
    const id = "3422f9a4-ab6f-4d1d-aa5d-e5708c8fc135"
    expect(safePicture(`/images/${id}`)).toBe(`/images/${id}`)
    for (const bad of ["https://evil.example/p.gif", `//evil.example/images/${id}`, `/images/${id}/../x`, "/s/token", "data:image/png;base64,AA", ""]) {
      expect(safePicture(bad)).toBeNull()
    }
  })
})
