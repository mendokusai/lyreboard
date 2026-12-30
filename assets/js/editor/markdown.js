// The note as Markdown (from the editor's JSON), for copying out: into a
// GitHub issue, a chat, or an agent. Headings, lists, to-dos ("- [ ]"),
// code blocks, quotes, findings, links and images keep their shape.
const esc = (text) => text.replace(/([\\`*_[\]])/g, "\\$1")

function inline(nodes = [], origin = "") {
  return nodes
    .map((n) => {
      if (n.type === "hardBreak") return "  \n"
      if (n.type === "image") return image(n, origin)
      if (n.type !== "text") return ""
      const marks = n.marks ?? []
      if (marks.some((m) => m.type === "code")) return "`" + n.text + "`"
      let t = esc(n.text)
      for (const m of marks) {
        if (m.type === "bold") t = `**${t}**`
        else if (m.type === "italic") t = `_${t}_`
        else if (m.type === "strike") t = `~~${t}~~`
        else if (m.type === "link") t = `[${t}](${m.attrs?.href ?? ""})`
      }
      return t
    })
    .join("")
}

function image(n, origin) {
  const src = n.attrs?.src ?? ""
  return `![${n.attrs?.alt ?? ""}](${src.startsWith("/") ? origin + src : src})`
}

const indent = (text, pad) =>
  text
    .split("\n")
    .map((line, i) => (i === 0 || line === "" ? line : pad + line))
    .join("\n")

function block(n, origin) {
  const kids = (list) => (list ?? []).map((c) => block(c, origin)).join("\n\n")
  switch (n.type) {
    case "paragraph":
      return inline(n.content, origin)
    case "heading":
      return "#".repeat(n.attrs?.level ?? 1) + " " + inline(n.content, origin)
    case "codeBlock": {
      const code = (n.content ?? []).map((c) => c.text ?? "").join("")
      return "```" + (n.attrs?.language ?? "") + "\n" + code + "\n```"
    }
    case "blockquote":
      return kids(n.content)
        .split("\n")
        .map((l) => (l ? "> " + l : ">"))
        .join("\n")
    case "finding":
      return `> **${(n.attrs?.title ?? "").startsWith("Agent · ") ? n.attrs.title : `Margin · ${n.attrs?.title ?? "finding"}`}**\n>\n` +
        kids(n.content)
          .split("\n")
          .map((l) => (l ? "> " + l : ">"))
          .join("\n")
    case "bulletList":
      return (n.content ?? []).map((li) => "- " + indent(kids(li.content), "  ")).join("\n")
    case "orderedList": {
      const start = n.attrs?.start ?? 1
      return (n.content ?? []).map((li, i) => `${start + i}. ` + indent(kids(li.content), "   ")).join("\n")
    }
    case "taskList":
      return (n.content ?? [])
        .map((li) => `- [${li.attrs?.checked ? "x" : " "}] ` + indent(kids(li.content), "  "))
        .join("\n")
    case "horizontalRule":
      return "---"
    case "image":
      return image(n, origin)
    default:
      return kids(n.content)
  }
}

export function toMarkdown(doc, { title = "", origin = "" } = {}) {
  const body = (doc?.content ?? [])
    .map((n) => block(n, origin))
    .join("\n\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim()
  return (title.trim() ? `# ${title.trim()}\n\n` : "") + body + "\n"
}
