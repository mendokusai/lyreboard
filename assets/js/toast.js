// A small message at the bottom of the screen for things that happen out of
// sight (an upload from a closed menu, a picture that couldn't be added).
// toast(text) fades after a few seconds; toast(text, {sticky: true}) stays
// until its dismiss() is called.
export function toast(text, { sticky = false } = {}) {
  let host = document.getElementById("lyre-toasts")
  if (!host) {
    host = document.createElement("div")
    host.id = "lyre-toasts"
    host.className = "lyre-toasts"
    host.setAttribute("role", "status")
    host.setAttribute("aria-live", "polite")
    document.body.appendChild(host)
  }
  const el = document.createElement("div")
  el.className = "lyre-toast"
  el.textContent = text
  host.appendChild(el)
  const dismiss = () => {
    el.classList.add("is-leaving")
    setTimeout(() => el.remove(), 200)
  }
  if (!sticky) setTimeout(dismiss, 3500)
  return { dismiss }
}
