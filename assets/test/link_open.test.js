import { describe, it, expect } from "vitest"
import { hostOf } from "../js/editor/link_open.js"

describe("hostOf", () => {
  it("shows the host, without www", () => {
    expect(hostOf("https://www.fly.io/docs/sprites")).toBe("fly.io")
    expect(hostOf("https://example.org:8080/x")).toBe("example.org:8080")
  })
  it("falls back to the text for odd hrefs", () => {
    expect(hostOf("not a url")).toBe("not a url")
  })
})
