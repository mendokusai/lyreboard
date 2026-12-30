import { describe, it, expect } from "vitest"
import { toMarkdown } from "../js/editor/markdown.js"

const t = (text, marks) => ({ type: "text", text, ...(marks ? { marks } : {}) })
const p = (...content) => ({ type: "paragraph", content })
const doc = (...content) => ({ type: "doc", content })

describe("toMarkdown", () => {
  it("title, paragraphs and inline marks", () => {
    const md = toMarkdown(
      doc(p(t("Use "), t("mix test", [{ type: "code" }]), t(" and "), t("docs", [{ type: "link", attrs: { href: "https://x.org" } }]))),
      { title: "Plan" },
    )
    expect(md).toBe("# Plan\n\nUse `mix test` and [docs](https://x.org)\n")
  })

  it("to-dos become task-list items", () => {
    const md = toMarkdown(
      doc({
        type: "taskList",
        content: [
          { type: "taskItem", attrs: { checked: true }, content: [p(t("book ferry"))] },
          { type: "taskItem", attrs: { checked: false }, content: [p(t("buy prawns"))] },
        ],
      }),
    )
    expect(md).toBe("- [x] book ferry\n- [ ] buy prawns\n")
  })

  it("code blocks keep their language and text exactly", () => {
    const md = toMarkdown(doc({ type: "codeBlock", attrs: { language: "elixir" }, content: [t("def a do\n  :ok\nend")] }))
    expect(md).toBe("```elixir\ndef a do\n  :ok\nend\n```\n")
  })

  it("lists, headings, findings and images", () => {
    const md = toMarkdown(
      doc(
        { type: "heading", attrs: { level: 2 }, content: [t("Bugs")] },
        { type: "bulletList", content: [{ type: "listItem", content: [p(t("one"))] }] },
        { type: "finding", attrs: { title: "ponies" }, content: [p(t("Small horses."))] },
        { type: "image", attrs: { src: "/images/abc", alt: "" } },
      ),
      { origin: "https://lb.app" },
    )
    expect(md).toBe("## Bugs\n\n- one\n\n> **Margin · ponies**\n>\n> Small horses.\n\n![](https://lb.app/images/abc)\n")
  })

  it("escapes Markdown in plain text", () => {
    expect(toMarkdown(doc(p(t("a_b *c*"))))).toBe("a\\_b \\*c\\*\n")
  })
})
