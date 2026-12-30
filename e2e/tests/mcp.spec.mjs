import { test, expect } from "@playwright/test";
import { body, connected, openNewNote, typeBody, settled, docText } from "./helpers.mjs";
import { shot } from "./shot.mjs";

test("an agent connected over MCP works on an open note, live, and its writing is labelled", async ({ page, request, baseURL }) => {
  // Connect an agent: create a token on the Agents page
  await page.goto("/agents");
  await connected(page);
  await page.locator("#token-fallback summary").click(); // tokens are the fallback to OAuth
  await page.locator("#new-token button").click();
  const command = await page.locator("#token-command").innerText();
  const token = command.match(/Bearer (lb_[A-Za-z0-9_-]+)/)[1];
  await shot(page, "88-agents-token");

  // Open a note to watch
  await openNewNote(page);
  await page.locator("#note-title").fill("Share link wraps on small phones");
  await typeBody(page, "Seen on a Pixel 4a.");
  await settled(page);
  const noteId = Number(page.url().match(/notes\/(\d+)/)[1]);

  const mcp = (method, params = {}) =>
    request.post(`${baseURL}/mcp`, {
      headers: { Authorization: `Bearer ${token}`, "MCP-Protocol-Version": "2025-11-25", Accept: "application/json, text/event-stream" },
      data: { jsonrpc: "2.0", id: 1, method, params },
    });
  const tool = async (name, args) => (await (await mcp("tools/call", { name, arguments: args })).json()).result;

  const init = await (await mcp("initialize", { protocolVersion: "2025-11-25", capabilities: {}, clientInfo: { name: "e2e" } })).json();
  expect(init.result.serverInfo.name).toBe("lyreboard");

  // The agent finds the note, adds a finding, makes it an issue with a task
  expect((await tool("search_notes", { query: "Pixel" })).content[0].text).toContain("Share link wraps");
  expect((await tool("append_to_note", { id: noteId, text: "Cause: the share panel has a fixed width." })).isError).toBe(false);
  expect((await tool("set_issue_status", { id: noteId, status: "doing" })).isError).toBe(false);
  expect((await tool("add_todo", { note_id: noteId, text: "make the panel width fluid" })).isError).toBe(false);

  // …and it all appears in the open note, live
  const block = body(page).locator("aside[data-finding]");
  await expect(block.locator(".lyre-finding-toggle")).toHaveText("Agent · Claude Code", { timeout: 6000 });
  await expect.poll(() => docText(page)).toContain("Cause: the share panel has a fixed width.");
  await expect(body(page).locator('ul[data-type="taskList"] li p')).toHaveText("make the panel width fluid");
  await expect(page.locator("#status-doing")).toHaveAttribute("aria-pressed", "true", { timeout: 6000 });
  await shot(page, "89-agent-live");
});
