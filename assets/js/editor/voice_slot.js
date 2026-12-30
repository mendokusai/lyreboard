// "V?" records a voice note where the line was. Finishing the line removes it
// and leaves a small recording chip in its place: a pulsing dot, the time,
// Done and ×. Done sends the recording to be written up (Deepgram, through
// the Fly connector) and the words land right there. If the browser won't
// start the microphone without a direct tap, the chip's "Record" is that tap.
//
// Like the picture slot, the chip is a widget decoration, not part of the
// note: only the person recording sees it, and it follows the text as anyone
// edits around it.
import { Extension } from "@tiptap/core"
import { Plugin, PluginKey } from "@tiptap/pm/state"
import { Decoration, DecorationSet } from "@tiptap/pm/view"

export const voiceKey = new PluginKey("lyreVoiceSlot")

export const voiceText = (text) => /^\s*V\?\s*$/i.test(text)

// The longest note we'll record, in seconds (Deepgram's gateway allows 2 minutes of waiting).
export const MAX_SECONDS = 120

export const clock = (seconds) => {
  const s = Math.max(0, Math.floor(seconds))
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`
}

// The best recording format this browser offers (Chrome: webm/opus; Safari: mp4).
export function recordingType(isSupported = (t) => globalThis.MediaRecorder?.isTypeSupported?.(t)) {
  return ["audio/webm;codecs=opus", "audio/webm", "audio/mp4", "audio/ogg;codecs=opus"].find((t) => isSupported(t)) ?? ""
}

// Words → paragraphs to insert: one per blank-line-separated chunk.
export function transcriptNodes(schema, text) {
  return text
    .split(/\n\s*\n/)
    .map((p) => p.trim())
    .filter(Boolean)
    .map((p) => schema.nodes.paragraph.create(null, schema.text(p)))
}

let nextId = 1
const live = new Map() // id → { recorder, stream, timer, started }

export const VoiceSlot = Extension.create({
  name: "lyreVoiceSlot",

  addOptions() {
    return { transcribe: null, onMessage: () => {} }
  },

  addCommands() {
    return {
      // Replace the V? paragraph at blockPos with a voice slot, and start.
      voiceAt:
        (blockPos) =>
        ({ tr, dispatch, view }) => {
          const node = tr.doc.nodeAt(blockPos)
          if (!node || node.type.name !== "paragraph" || !voiceText(node.textContent)) return false
          if (!dispatch) return true
          const id = nextId++
          tr.delete(blockPos, blockPos + node.nodeSize).setMeta(voiceKey, { add: { id, pos: blockPos } })
          // once this transaction is applied
          setTimeout(() => start(view, id, this.options), 0)
          return true
        },
      // A voice slot after the block holding the cursor (from the note menu).
      voiceHere:
        () =>
        ({ tr, dispatch, view }) => {
          if (!dispatch) return true
          const $from = tr.selection.$from
          const pos = $from.depth > 0 ? $from.after(1) : tr.doc.content.size
          const id = nextId++
          tr.setMeta(voiceKey, { add: { id, pos } })
          // (straight away: a tap from the menu lets the microphone open, even on iPhones)
          queueMicrotask(() => start(view, id, this.options))
          return true
        },
    }
  },

  addProseMirrorPlugins() {
    const options = this.options
    return [
      new Plugin({
        key: voiceKey,
        state: {
          init: () => DecorationSet.empty,
          apply(tr, set) {
            set = set.map(tr.mapping, tr.doc)
            const meta = tr.getMeta(voiceKey)
            if (meta?.add) {
              const { id, pos } = meta.add
              set = set.add(tr.doc, [Decoration.widget(pos, (view) => chip(view, id, options), { id, side: -1, key: `voice-${id}` })])
            }
            if (meta?.remove) set = set.remove(set.find(undefined, undefined, (spec) => spec.id === meta.remove))
            return set
          },
        },
        props: { decorations: (state) => voiceKey.getState(state) },
        view: () => ({ destroy: () => [...live.keys()].forEach(stopStream) }),
      }),
    ]
  },
})

function slotPos(view, id) {
  const [d] = voiceKey.getState(view.state).find(undefined, undefined, (spec) => spec.id === id)
  return d ? d.from : null
}

function remove(view, id) {
  stopStream(id)
  if (!view.isDestroyed) view.dispatch(view.state.tr.setMeta(voiceKey, { remove: id }))
}

function stopStream(id) {
  const r = live.get(id)
  if (!r) return
  clearInterval(r.timer)
  r.stream?.getTracks().forEach((t) => t.stop())
  live.delete(id)
}

const el = (view, id) => view.dom.querySelector(`.lyre-voice-slot[data-slot="${id}"]`)

function chip(view, id, options) {
  const wrap = document.createElement("div")
  wrap.className = "lyre-voice-slot"
  wrap.contentEditable = "false"
  wrap.dataset.slot = String(id)
  wrap.dataset.state = live.get(id)?.recorder ? "recording" : "idle"
  wrap.setAttribute("role", "group")
  wrap.setAttribute("aria-label", "Voice note")

  const dot = document.createElement("span")
  dot.className = "lyre-voice-dot"
  dot.setAttribute("aria-hidden", "true")
  const status = document.createElement("span")
  status.className = "lyre-voice-status"
  status.setAttribute("aria-live", "polite")
  status.textContent = live.get(id)?.recorder ? clock((Date.now() - live.get(id).started) / 1000) : "Voice note"

  const button = (cls, label, onClick, aria) => {
    const b = document.createElement("button")
    b.type = "button"
    b.className = cls
    b.textContent = label
    if (aria) b.setAttribute("aria-label", aria)
    b.addEventListener("pointerdown", (e) => e.preventDefault())
    b.addEventListener("click", onClick)
    return b
  }
  const record = button("lyre-voice-record", "Record", () => start(view, id, options))
  const done = button("lyre-voice-done", "Done", () => finish(view, id))
  const cancel = button("lyre-voice-cancel", "×", () => remove(view, id), "Cancel voice note")
  wrap.append(dot, status, record, done, cancel)
  return wrap
}

function show(view, id, state, text) {
  const w = el(view, id)
  if (!w) return
  w.dataset.state = state
  if (text !== undefined) w.querySelector(".lyre-voice-status").textContent = text
}

async function start(view, id, options) {
  if (live.get(id)?.recorder) return
  if (!navigator.mediaDevices?.getUserMedia || !globalThis.MediaRecorder) {
    options.onMessage("This browser can't record voice notes.")
    return remove(view, id)
  }
  let stream
  try {
    stream = await navigator.mediaDevices.getUserMedia({ audio: true })
  } catch (e) {
    // Blocked without a tap (the chip's Record is that tap), or refused.
    if (e?.name === "NotAllowedError" && slotPos(view, id) !== null) {
      show(view, id, "idle", "Tap Record to start")
      if (e.message && !/gesture|activation/i.test(e.message)) options.onMessage("Lyreboard needs the microphone for voice notes.")
    } else {
      options.onMessage("Couldn't start the microphone.")
      remove(view, id)
    }
    return
  }
  if (slotPos(view, id) === null) return stream.getTracks().forEach((t) => t.stop())

  const type = recordingType()
  const recorder = new MediaRecorder(stream, type ? { mimeType: type } : undefined)
  const chunks = []
  recorder.addEventListener("dataavailable", (e) => e.data.size && chunks.push(e.data))
  const started = Date.now()
  const timer = setInterval(() => {
    const seconds = (Date.now() - started) / 1000
    show(view, id, "recording", clock(seconds))
    if (seconds >= MAX_SECONDS) finish(view, id)
  }, 250)
  live.set(id, { recorder, stream, timer, started, chunks, type: recorder.mimeType || type || "audio/webm", options })
  recorder.start(1000)
  show(view, id, "recording", "0:00")
}

function finish(view, id) {
  const r = live.get(id)
  if (!r?.recorder) return
  clearInterval(r.timer)
  r.recorder.addEventListener(
    "stop",
    async () => {
      const blob = new Blob(r.chunks, { type: r.type })
      stopStream(id)
      show(view, id, "working", "Writing it up…")
      let reply
      try {
        reply = await r.options.transcribe(blob)
      } catch (_e) {
        reply = { error: "Couldn't hear that one. Try again?" }
      }
      const at = slotPos(view, id)
      if (at === null || view.isDestroyed) return
      const text = (reply?.text ?? "").trim()
      if (!text) {
        r.options.onMessage(reply?.resting ?? reply?.error ?? "Didn't catch any words that time.")
        return remove(view, id)
      }
      const nodes = transcriptNodes(view.state.schema, text)
      view.dispatch(view.state.tr.insert(at, nodes).setMeta(voiceKey, { remove: id }))
    },
    { once: true },
  )
  r.recorder.stop()
}
