// Holiday mode's snow: a Tasmanian summer Christmas, so naturally it snows.
// Flakes (and the odd lyrebird feather) drift behind the text on a canvas
// that ignores the pointer. Off when not in Holiday, when the tab is
// hidden, or when the phone asks for reduced motion.
const reduced = () => window.matchMedia("(prefers-reduced-motion: reduce)").matches
const holiday = () => document.documentElement.dataset.timber === "holiday"

let canvas, ctx, flakes, frame, last

// The logo's feather (same paths as the brand mark, 512×512 space).
const VANE = new Path2D(
  "M132 420 C 128 330, 168 250, 236 186 C 290 136, 346 104, 384 92 C 420 82, 438 104, 420 132 C 404 158, 372 166, 352 156 C 336 190, 300 240, 250 290 C 210 330, 172 380, 150 432 Z",
)
const NOTCHES = new Path2D(
  "M140 352 q 40 4 78 -12 M168 296 q 44 6 86 -10 M204 246 q 46 6 90 -10 M246 204 q 44 4 86 -12 M292 168 q 40 2 72 -14",
)
const QUILL = new Path2D("M112 474 C 132 380, 170 290, 232 222 C 292 158, 350 120, 396 108")

function drawFeather(x, y, size, angle) {
  const s = size / 512
  ctx.save()
  ctx.translate(x, y)
  ctx.rotate(angle)
  ctx.scale(s, s)
  ctx.translate(-256, -256)
  ctx.globalAlpha = 0.85
  ctx.fillStyle = "#d9a92e"
  ctx.fill(VANE)
  ctx.save()
  ctx.clip(VANE)
  ctx.strokeStyle = "#fbf3e0" // notches cut in the page colour
  ctx.lineWidth = 14
  ctx.lineCap = "round"
  ctx.stroke(NOTCHES)
  ctx.restore()
  ctx.strokeStyle = "#b8860b"
  ctx.lineWidth = 12
  ctx.lineCap = "round"
  ctx.stroke(QUILL)
  ctx.restore()
}

function spawn(w, h, anywhere) {
  // window.__lyreboardFeatherRate lets the e2e suite see one on demand.
  const feather = Math.random() < (window.__lyreboardFeatherRate ?? 0.04)
  return {
    x: Math.random() * w,
    y: anywhere ? Math.random() * h : -20,
    r: feather ? 26 + Math.random() * 8 : 7 + Math.random() * 13, // size in px
    vy: feather ? 14 + Math.random() * 10 : 22 + Math.random() * 38,
    sway: Math.random() * Math.PI * 2,
    spin: Math.random() * Math.PI,
    feather,
  }
}

function resize() {
  const dpr = window.devicePixelRatio || 1
  canvas.width = innerWidth * dpr
  canvas.height = innerHeight * dpr
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0)
}

function draw(t) {
  const dt = Math.min(0.05, (t - (last ?? t)) / 1000)
  last = t
  const w = innerWidth
  const h = innerHeight
  ctx.clearRect(0, 0, w, h)
  for (const f of flakes) {
    f.y += f.vy * dt
    f.sway += dt * (f.feather ? 1.2 : 0.8)
    f.spin += dt * 0.9
    const x = f.x + Math.sin(f.sway) * (f.feather ? 26 : 12)
    if (f.y > h + 20) Object.assign(f, spawn(w, h, false))
    if (f.feather) {
      drawFeather(x, f.y, f.r, Math.sin(f.spin) * 0.6 - 0.3)
    } else {
      ctx.save()
      ctx.translate(x, f.y)
      ctx.rotate(f.spin * 0.6)
      ctx.font = `${f.r * 1.6}px system-ui, sans-serif`
      ctx.textAlign = "center"
      ctx.textBaseline = "middle"
      ctx.fillStyle = "rgba(120, 165, 200, 0.6)"
      ctx.fillText("❄", 0, 0)
      ctx.restore()
    }
  }
  frame = requestAnimationFrame(draw)
}

function start() {
  if (canvas || reduced() || !holiday()) return
  canvas = document.createElement("canvas")
  canvas.id = "holiday-snow"
  canvas.setAttribute("aria-hidden", "true")
  document.body.prepend(canvas)
  ctx = canvas.getContext("2d")
  resize()
  const count = Math.round(Math.min(110, (innerWidth * innerHeight) / 5500))
  flakes = Array.from({ length: count }, () => spawn(innerWidth, innerHeight, true))
  last = undefined
  frame = requestAnimationFrame(draw)
}

function stop() {
  cancelAnimationFrame(frame)
  canvas?.remove()
  canvas = ctx = flakes = null
}

const sync = () => (holiday() && !document.hidden ? start() : stop())

export function initHoliday() {
  window.addEventListener("lyreboard:timber", sync)
  window.addEventListener("resize", () => canvas && resize())
  document.addEventListener("visibilitychange", sync)
  window.addEventListener("phx:page-loading-stop", sync)
  sync()
}
