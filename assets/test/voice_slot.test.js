import { describe, it, expect } from "vitest"
import { voiceText, clock, recordingType, MAX_SECONDS } from "../js/editor/voice_slot.js"

describe("voiceText", () => {
  it("V? on its own line", () => {
    expect(voiceText("V?")).toBe(true)
    expect(voiceText("  v? ")).toBe(true)
  })
  it("not inside other text", () => {
    expect(voiceText("V? and more")).toBe(false)
    expect(voiceText("is it V?")).toBe(false)
    expect(voiceText("")).toBe(false)
  })
})

describe("clock", () => {
  it("minutes and seconds", () => {
    expect(clock(0)).toBe("0:00")
    expect(clock(7.9)).toBe("0:07")
    expect(clock(MAX_SECONDS)).toBe("2:00")
  })
})

describe("recordingType", () => {
  it("prefers webm/opus, falls back to Safari's mp4", () => {
    expect(recordingType(() => true)).toBe("audio/webm;codecs=opus")
    expect(recordingType((t) => t === "audio/mp4")).toBe("audio/mp4")
    expect(recordingType(() => false)).toBe("")
  })
})
