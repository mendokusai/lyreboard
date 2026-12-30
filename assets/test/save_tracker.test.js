import { describe, it, expect } from "vitest"
import { SaveTracker } from "../js/editor/save_tracker.js"

const make = () => {
  const states = []
  const t = new SaveTracker((s) => states.push(s))
  return { t, states, last: () => states.at(-1) }
}

describe("SaveTracker", () => {
  it("starts saved with nothing pending", () => {
    const { t } = make()
    expect(t.state).toBe("saved")
  })

  it("is saving while edits are unacknowledged, saved once every edit is acked", () => {
    const { t, last } = make()
    t.edited(); t.edited()
    expect(last()).toBe("saving")
    t.acked()
    expect(last()).toBe("saving")
    t.acked()
    expect(last()).toBe("saved")
  })

  it("never goes below zero on stray acks", () => {
    const { t } = make()
    t.acked(); t.acked()
    t.edited()
    expect(t.state).toBe("saving")
  })

  it("shows offline while disconnected, and keeps pending edits", () => {
    const { t, last } = make()
    t.edited()
    t.disconnected()
    expect(last()).toBe("offline")
    t.edited()
    expect(last()).toBe("offline")
  })

  it("after reconnecting, only a server-confirmed flush clears edits made offline", () => {
    const { t, last } = make()
    t.edited()
    t.disconnected()
    t.reconnected()
    expect(last()).toBe("saving") // handshake re-sent them, not yet confirmed
    t.flushed()
    expect(last()).toBe("saved")
  })

  it("reports offline with nothing pending as offline too (no false 'Saved')", () => {
    const { t } = make()
    t.disconnected()
    expect(t.state).toBe("offline")
  })

  it("only notifies on changes", () => {
    const { t, states } = make()
    t.edited(); t.edited(); t.edited()
    expect(states).toEqual(["saving"])
  })
})
