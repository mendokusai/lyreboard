import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled, fromMenu } from "./helpers.mjs";

test("Copy puts the note on the clipboard as Markdown, to-dos and all", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  await openNewNote(page);
  await page.locator("#note-title").fill("Bugs to fix");
  await typeBody(page, "Found while dogfooding.");
  await page.keyboard.press("Enter");
  await page.keyboard.insertText("T? the share link wraps badly");
  await page.keyboard.press("Enter");
  await expect(body(page).locator('ul[data-type="taskList"] li p')).toHaveText("the share link wraps badly");
  await settled(page);

  await fromMenu(page, "#copy-note");
  await expect(page.locator("#copy-note")).toHaveText("Copied");
  await expect(page.locator("#note-menu")).toBeHidden(); // folds away after a moment
  const md = await page.evaluate(() => navigator.clipboard.readText());
  expect(md).toContain("# Bugs to fix");
  expect(md).toContain("Found while dogfooding.");
  expect(md).toContain("- [ ] the share link wraps badly");
});
