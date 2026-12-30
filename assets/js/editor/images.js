// Images in notes: from the Image button (camera or gallery on a phone), or
// pasted or dropped. Photos are resized on the device first (longest side
// 1600px, re-encoded as JPEG) so uploads stay small on mobile data; GIFs keep
// their animation. The server stores them privately to the note's space.
const MAX_SIDE = 1600
const SMALL_ENOUGH = 1.5 * 1024 * 1024

export const isImageFile = (file) => /^image\/(png|jpeg|gif|webp)$/.test(file?.type ?? "")

export function scaleFor(width, height, max = MAX_SIDE) {
  return Math.min(1, max / Math.max(width, height))
}

export async function prepare(file) {
  if (file.type === "image/gif") return file
  const bitmap = await createImageBitmap(file, { imageOrientation: "from-image" })
  const scale = scaleFor(bitmap.width, bitmap.height)
  if (scale === 1 && file.size <= SMALL_ENOUGH) return file
  const canvas = document.createElement("canvas")
  canvas.width = Math.round(bitmap.width * scale)
  canvas.height = Math.round(bitmap.height * scale)
  canvas.getContext("2d").drawImage(bitmap, 0, 0, canvas.width, canvas.height)
  return new Promise((resolve) => canvas.toBlob((blob) => resolve(blob ?? file), "image/jpeg", 0.85))
}

export async function upload(noteId, file) {
  const body = new FormData()
  body.append("image", await prepare(file), file.name || "image")
  const csrf = document.querySelector('meta[name="csrf-token"]')?.content
  const res = await fetch(`/notes/${noteId}/images`, {
    method: "POST",
    body,
    headers: { "x-csrf-token": csrf },
    credentials: "same-origin",
  })
  const json = await res.json().catch(() => ({}))
  // the server may explain in words (a limit, say); show that
  if (!res.ok) throw new Error(json.message || json.error || `upload failed (${res.status})`)
  return json.url
}

export const errorText = (reason) =>
  ({
    too_large: "That image is too big.",
    not_an_image: "That isn't an image Lyreboard can show.",
  })[reason] ?? (reason?.includes(" ") ? reason : "Couldn't add that picture.")
