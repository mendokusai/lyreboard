import { describe, it, expect } from "vitest"
import { PROMPTS, promptFor } from "../js/editor/prompts.js"

describe("empty-note prompts", () => {
  it("each note keeps the same prompt", () => {
    expect(promptFor("7")).toBe(promptFor(7))
  })
  it("notes get different prompts", () => {
    expect(new Set([1, 2, 3, 4, 5].map(promptFor)).size).toBe(PROMPTS.length)
  })
  it("never the old 'Start writing.'", () => {
    expect(PROMPTS).not.toContain("Start writing.")
  })
  it("copes with odd ids", () => {
    expect(PROMPTS).toContain(promptFor(undefined))
  })
})
