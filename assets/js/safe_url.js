// Addresses we'll follow or load, whoever wrote them into a note (a
// collaborator, an agent over MCP, a web search result).

// Links: the web and email only (never javascript:, data: and the like).
export function safeLink(href) {
  if (typeof href !== "string") return null
  try {
    const url = new URL(href, globalThis.location?.origin ?? "http://localhost")
    return ["http:", "https:", "mailto:"].includes(url.protocol) ? url.href : null
  } catch (_e) {
    return null
  }
}

// Pictures: only ones uploaded to this Lyreboard (no tracking pixels).
export const safePicture = (src) => (typeof src === "string" && /^\/images\/[0-9a-f-]{36}$/i.test(src) ? src : null)
