import { describe, it, expect, vi, beforeEach } from "vitest"
import { setupInstall } from "../js/install.js"

function fakeWorld() {
  const win = new EventTarget()
  const root = { dataset: {} }
  const menu = { hidePopover: vi.fn() }
  const doc = { documentElement: root, getElementById: (id) => (id === "timber-menu" ? menu : null) }
  return { win, doc, root, menu }
}

function installEvent(outcome = "accepted") {
  const e = new Event("beforeinstallprompt", { cancelable: true })
  e.prompt = vi.fn()
  e.userChoice = Promise.resolve({ outcome })
  return e
}

describe("Install app", () => {
  let w
  beforeEach(() => {
    w = fakeWorld()
    setupInstall(w.win, w.doc)
  })

  it("stays hidden until the browser says the app is installable", () => {
    expect(w.root.dataset.installable).toBeUndefined()
  })

  it("shows once beforeinstallprompt fires, and keeps Chrome's own mini-bar away", () => {
    const e = installEvent()
    w.win.dispatchEvent(e)
    expect(w.root.dataset.installable).toBe("true")
    expect(e.defaultPrevented).toBe(true)
  })

  it("tapping it shows the browser's install prompt once, closes the menu, and hides the item", async () => {
    const e = installEvent()
    w.win.dispatchEvent(e)
    w.win.dispatchEvent(new Event("lyreboard:install"))
    await Promise.resolve()
    expect(e.prompt).toHaveBeenCalledTimes(1)
    expect(w.menu.hidePopover).toHaveBeenCalled()
    expect(w.root.dataset.installable).toBeUndefined()
    w.win.dispatchEvent(new Event("lyreboard:install"))
    expect(e.prompt).toHaveBeenCalledTimes(1)
  })

  it("hides once the app is installed", () => {
    w.win.dispatchEvent(installEvent())
    w.win.dispatchEvent(new Event("appinstalled"))
    expect(w.root.dataset.installable).toBeUndefined()
  })
})
