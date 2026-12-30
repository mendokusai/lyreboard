// Cropping an image in a note. Tap the image, then Crop: a box over the
// image with handles on its corners and edge midpoints; drag a handle to
// resize, drag inside to move. Done crops on the device and uploads the
// result; the note keeps the original and the box, so cropping again starts
// from the whole picture (and Reset brings it back).
//
// Rectangles are fractions of the original image: {x, y, w, h} in 0..1.

export const FULL = Object.freeze({ x: 0, y: 0, w: 1, h: 1 })
export const MIN = 0.05
export const HANDLES = ["nw", "n", "ne", "e", "se", "s", "sw", "w"]

const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v))

// Drag a handle by (dx, dy), keeping the opposite edges where they are.
export function resizeRect(r, handle, dx, dy, min = MIN) {
  let { x, y, w, h } = r
  if (handle.includes("w")) {
    const right = x + w
    x = clamp(x + dx, 0, right - min)
    w = right - x
  }
  if (handle.includes("e")) w = clamp(w + dx, min, 1 - x)
  if (handle.includes("n")) {
    const bottom = y + h
    y = clamp(y + dy, 0, bottom - min)
    h = bottom - y
  }
  if (handle.includes("s")) h = clamp(h + dy, min, 1 - y)
  return { x, y, w, h }
}

// Drag the whole box, staying inside the image.
export function moveRect(r, dx, dy) {
  return { ...r, x: clamp(r.x + dx, 0, 1 - r.w), y: clamp(r.y + dy, 0, 1 - r.h) }
}

export const isFull = (r) => r.x <= 0.001 && r.y <= 0.001 && r.w >= 0.999 && r.h >= 0.999

export function parseCrop(value) {
  try {
    const r = typeof value === "string" ? JSON.parse(value) : value
    if (r && [r.x, r.y, r.w, r.h].every(Number.isFinite)) return resizeRect(r, "", 0, 0)
  } catch (_bad) {}
  return { ...FULL }
}

// Show the cropper for `src`, starting from `start`. Resolves to
// {rect, blob, type} on Done, {rect: FULL} if the box covers everything, or
// null on Cancel.
export function openCropper(src, start = FULL) {
  return new Promise((resolve) => {
    let rect = { ...start }
    const root = document.createElement("div")
    root.id = "image-cropper"
    root.className = "lyre-cropper"
    root.innerHTML = `
      <div class="lyre-cropper-stage">
        <img alt="" draggable="false" />
        <div class="lyre-crop-shade"><div class="lyre-crop-hole"></div></div>
        <div class="lyre-crop-box" id="crop-box">
          ${HANDLES.map((h) => `<span class="lyre-crop-handle is-${h}" data-h="${h}" id="crop-${h}"></span>`).join("")}
        </div>
      </div>
      <div class="lyre-cropper-actions">
        <button type="button" id="crop-cancel">Cancel</button>
        <button type="button" id="crop-reset">Reset</button>
        <button type="button" id="crop-done" class="is-primary">Done</button>
      </div>`
    document.body.appendChild(root)
    const stage = root.querySelector(".lyre-cropper-stage")
    const img = root.querySelector("img")
    const box = root.querySelector("#crop-box")
    const hole = root.querySelector(".lyre-crop-hole")
    img.src = src

    // Fit the picture to the screen, scaling small ones up so the handles
    // are easy to grab.
    const fit = () => {
      if (!img.naturalWidth) return
      const s = Math.min((window.innerWidth * 0.92) / img.naturalWidth, (window.innerHeight * 0.68) / img.naturalHeight, 900 / img.naturalWidth)
      img.style.width = `${Math.round(img.naturalWidth * s)}px`
      img.style.height = `${Math.round(img.naturalHeight * s)}px`
    }
    img.addEventListener("load", fit)
    fit()

    const render = () => {
      const at = { left: `${rect.x * 100}%`, top: `${rect.y * 100}%`, width: `${rect.w * 100}%`, height: `${rect.h * 100}%` }
      Object.assign(box.style, at)
      Object.assign(hole.style, at)
    }
    render()

    box.addEventListener("pointerdown", (e) => {
      e.preventDefault()
      const handle = e.target.dataset.h ?? "move"
      const from = { ...rect }
      const sx = e.clientX
      const sy = e.clientY
      const { width, height } = stage.getBoundingClientRect()
      box.setPointerCapture(e.pointerId)
      const move = (ev) => {
        const dx = (ev.clientX - sx) / width
        const dy = (ev.clientY - sy) / height
        rect = handle === "move" ? moveRect(from, dx, dy) : resizeRect(from, handle, dx, dy)
        render()
      }
      const up = () => {
        box.removeEventListener("pointermove", move)
        box.removeEventListener("pointerup", up)
        box.removeEventListener("pointercancel", up)
      }
      box.addEventListener("pointermove", move)
      box.addEventListener("pointerup", up)
      box.addEventListener("pointercancel", up)
    })

    const close = (value) => {
      document.removeEventListener("keydown", onKey)
      root.remove()
      resolve(value)
    }
    const onKey = (e) => e.key === "Escape" && close(null)
    document.addEventListener("keydown", onKey)

    root.querySelector("#crop-cancel").addEventListener("click", () => close(null))
    root.querySelector("#crop-reset").addEventListener("click", () => {
      rect = { ...FULL }
      render()
    })
    root.querySelector("#crop-done").addEventListener("click", async () => {
      if (isFull(rect)) return close({ rect: { ...FULL } })
      await img.decode().catch(() => {})
      const sw = Math.max(1, Math.round(rect.w * img.naturalWidth))
      const sh = Math.max(1, Math.round(rect.h * img.naturalHeight))
      const canvas = document.createElement("canvas")
      canvas.width = sw
      canvas.height = sh
      canvas.getContext("2d").drawImage(img, rect.x * img.naturalWidth, rect.y * img.naturalHeight, sw, sh, 0, 0, sw, sh)
      // keep PNG for PNGs (transparency); JPEG otherwise
      const type = await sniffType(src)
      canvas.toBlob((blob) => close(blob ? { rect, blob, type } : null), type, 0.9)
    })
  })
}

async function sniffType(src) {
  try {
    const res = await fetch(src, { method: "HEAD", credentials: "same-origin" })
    return res.headers.get("content-type") === "image/png" ? "image/png" : "image/jpeg"
  } catch (_e) {
    return "image/jpeg"
  }
}
