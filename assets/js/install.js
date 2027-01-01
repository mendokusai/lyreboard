// "Install app" in the menu. Chrome (and Edge, Samsung Internet) fire
// beforeinstallprompt when the app can be installed and isn't yet; we keep
// that event and mark <html data-installable>, which reveals #install-app.
// Browsers without it (Safari, Firefox) never show the item.
export function setupInstall(win = window, doc = document) {
  let deferred = null
  const root = doc.documentElement
  const clear = () => {
    deferred = null
    delete root.dataset.installable
  }

  win.addEventListener("beforeinstallprompt", (e) => {
    e.preventDefault() // we offer it from the menu instead of a mini-bar
    deferred = e
    root.dataset.installable = "true"
  })
  win.addEventListener("appinstalled", clear)

  win.addEventListener("lyreboard:install", async () => {
    doc.getElementById("timber-menu")?.hidePopover?.()
    if (!deferred) return
    const prompt = deferred
    clear() // a prompt can only be shown once
    prompt.prompt()
    const { outcome } = await prompt.userChoice
    // Dismissed: Chrome fires beforeinstallprompt again later, which re-shows it.
    return outcome
  })
}
