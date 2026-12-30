// Tracks whether the server has every edit made in this editor.
//
// Each local Yjs update is pushed to the server as one "yjs" message, and the
// server answers each with "synced" once it has applied it, so
// pending = edits sent - acks received. Edits made while offline are re-sent
// during the reconnect handshake (which isn't acked per message), so after a
// reconnect we wait for an explicit server flush before calling them saved.
export class SaveTracker {
  constructor(onChange = () => {}) {
    this.pending = 0
    this.online = true
    this.awaitingFlush = false
    this.onChange = onChange
    this.state = "saved"
  }

  edited() { this.pending += 1; this.#update() }
  acked() { this.pending = Math.max(0, this.pending - 1); this.#update() }
  disconnected() { this.online = false; this.#update() }
  reconnected() { this.online = true; this.awaitingFlush = this.pending > 0; this.#update() }
  flushed() { this.pending = 0; this.awaitingFlush = false; this.#update() }

  get settled() { return this.online && this.pending === 0 }

  #update() {
    const next = !this.online ? "offline" : this.pending > 0 || this.awaitingFlush ? "saving" : "saved"
    if (next !== this.state) {
      this.state = next
      this.onChange(next)
    }
  }
}
