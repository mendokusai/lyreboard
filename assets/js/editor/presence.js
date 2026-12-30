// Who's here: everyone editing a note gets a name and a colour, shown on
// their caret and selection (TipTap's CollaborationCaret over Yjs awareness)
// and as a small "with …" list in the note's meta line. The owner is
// "Owner"; guests and demo visitors get a Tasmanian animal so two of them
// can be told apart. Each tab keeps its identity across reloads.
export const ANIMALS = ["Quoll", "Wombat", "Pademelon", "Echidna", "Platypus", "Wallaby", "Possum", "Bandicoot", "Potoroo", "Devil"]

// Readable on the light and dark timbers, distinct from each other.
export const COLORS = ["#c0392b", "#2e6da4", "#7d3c98", "#1e8449", "#b9770e", "#a93273", "#117a8b", "#6e4b1f"]

export function identityFor(role, seed) {
  const n = Math.abs(seed) || 0
  const animal = ANIMALS[n % ANIMALS.length]
  const color = COLORS[Math.floor(n / ANIMALS.length) % COLORS.length]
  if (role === "owner") return { name: "Owner", color: COLORS[1] }
  return { name: `${role === "demo" ? "Visitor" : "Guest"} · ${animal}`, color }
}

// A per-tab random seed (sessionStorage), so a reload keeps the same name.
export function tabSeed(storage = window.sessionStorage) {
  let seed = Number(storage.getItem("lyreboard:presence"))
  if (!seed) {
    seed = 1 + Math.floor(Math.random() * 10_000)
    storage.setItem("lyreboard:presence", String(seed))
  }
  return seed
}

// The other people in the note, from awareness states (not this client).
export function others(states, selfId) {
  const seen = new Map()
  for (const [id, state] of states) {
    if (id === selfId || !state?.user?.name) continue
    seen.set(state.user.name, state.user)
  }
  return [...seen.values()]
}

// A caret for another person. The name is drawn by CSS from data-name, so it
// is never part of the note's text (copying, reading or counting the page).
export function renderCaret(user) {
  const caret = document.createElement("span")
  caret.className = "collaboration-carets__caret"
  caret.style.borderColor = user.color
  caret.setAttribute("aria-hidden", "true")
  const label = document.createElement("span")
  label.className = "collaboration-carets__label"
  label.style.backgroundColor = user.color
  label.dataset.name = user.name
  // word joiners keep the line from breaking where the caret sits
  caret.append(document.createTextNode("\u2060"), label, document.createTextNode("\u2060"))
  return caret
}
