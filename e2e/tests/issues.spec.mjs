import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

test("I? turns a note into an issue; the list labels it and can filter to issues and to-dos", async ({ page }) => {
  await openNewNote(page);
  await page.locator("#note-title").fill("Share link wraps on small phones");
  await typeBody(page, "Seen on a Pixel 4a.");
  await page.keyboard.press("Enter");
  await page.evaluate(() => {
    window.__log = [];
    const pm = document.querySelector("#note-body .ProseMirror");
    pm.addEventListener("focusout", (e) => window.__log.push(["focusout", performance.now() | 0, e.relatedTarget?.id || e.relatedTarget?.tagName || null]));
    pm.addEventListener("focusin", () => window.__log.push(["focusin", performance.now() | 0]));
    new MutationObserver((ms) => ms.forEach((m) => m.removedNodes.forEach((n) => n.contains?.(pm) && window.__log.push(["editor removed!", performance.now() | 0])))).observe(document.body, { childList: true, subtree: true });
  });
  await page.keyboard.insertText("I?");
  await page.keyboard.press("Enter");
  await expect(page.locator("#status-open")).toHaveAttribute("aria-pressed", "true");
  await expect(body(page)).not.toContainText("I?"); // the trigger line is consumed
  await page.waitForTimeout(800);
  console.log("LOG:", JSON.stringify(await page.evaluate(() => window.__log)), "PM same?", await page.evaluate(() => !!document.querySelector("#note-body .ProseMirror")));
  // and the writer can carry on typing (focus stays in the note)
  await expect(body(page)).toBeFocused();
  await page.keyboard.insertText("T? fix the panel width");
  await page.keyboard.press("Enter");
  await expect(body(page).locator('ul[data-type="taskList"] li p')).toHaveText("fix the panel width");
  await page.locator("#status-doing").click();
  await expect(page.locator("#status-doing")).toHaveAttribute("aria-pressed", "true");
  await settled(page);
  await shot(page, "78-issue-note");

  await page.locator("#back-link").click();
  await page.waitForURL(/\/\?filter=issues$/); // back to where the issue is listed
  const row = page.locator("#notes li", { hasText: "Share link wraps on small phones" });

  await expect(row.locator(".lyre-status.is-doing")).toHaveText("Doing");
  await expect(row.locator(".lyre-todo-count")).toHaveText("☐ 0/1");
  await expect(page.locator("#note-filter")).toBeVisible();
  await shot(page, "79-issue-list");

  await page.locator("#issue-filter-doing").click();
  await expect(page).toHaveURL(/filter=issues&status=doing/);
  await expect(row).toBeVisible();
  await shot(page, "80-issue-filter-doing");
  await page.locator("#issue-filter-done").click();
  await expect(row).toHaveCount(0);
  await expect(page.locator("#none-shown")).toBeVisible();

  // plain notes are the default, and leave issues out
  await page.locator("#filter-notes").click();
  await expect(page).toHaveURL(/\/$/);
  await expect(row).toHaveCount(0);
  await expect(page.locator("#issue-filter")).toHaveCount(0);
  await page.locator("#filter-all").click();
  await expect(page).toHaveURL(/filter=all/);
  await expect(row).toBeVisible();
});
