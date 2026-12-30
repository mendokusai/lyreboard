// The pictures a Q? is most likely about: the ones nearest its line,
// preferring those just above it (you photograph, then ask).
export function picturesNear(doc, line, max = 2) {
  const wanted = (line ?? "").trim()
  let at = null
  const pictures = []
  doc.descendants((node, pos) => {
    if (node.type.name === "image" && node.attrs.src) pictures.push({ pos, src: node.attrs.src })
    if (node.type.name === "paragraph" && node.textContent.trim() === wanted) at = pos
  })
  if (!pictures.length) return []
  if (at === null) at = doc.content.size
  const above = pictures.filter((p) => p.pos < at).sort((a, b) => b.pos - a.pos)
  const below = pictures.filter((p) => p.pos > at).sort((a, b) => a.pos - b.pos)
  return [...above, ...below].slice(0, max).map((p) => p.src)
}

// A checklist node holding `items`, for inserting into the note.
export function taskListNode(items) {
  return {
    type: "taskList",
    content: items.map((text) => ({
      type: "taskItem",
      attrs: { checked: false },
      content: [{ type: "paragraph", content: [{ type: "text", text }] }],
    })),
  }
}
