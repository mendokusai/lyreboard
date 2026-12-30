import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

test("the menu button (top right, beside the save status) opens the note's actions", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Field notes.");
  await settled(page);
  await expect(page.locator("#save-status")).toHaveText("Saved");
  await expect(page.locator("#note-meta")).not.toContainText("Agent work"); // the old link row is gone
  await shot(page, "95-menu-closed");

  await page.locator("#note-menu-button").click();
  const menu = page.locator("#note-menu");
  await expect(menu).toBeVisible();
  for (const id of ["#work-link", "#add-image", "#copy-note", "#share-button", "#delete-note"]) await expect(menu.locator(id)).toBeVisible();
  await page.waitForTimeout(400);
  await shot(page, "96-menu-open");

  // touch targets
  for (const h of await menu.locator(".note-menu-item").evaluateAll((els) => els.map((e) => e.getBoundingClientRect().height)))
    expect(h).toBeGreaterThanOrEqual(44);
  expect((await page.locator("#note-menu-button").boundingBox()).height).toBeGreaterThanOrEqual(44);

  // Escape folds it away
  await page.keyboard.press("Escape");
  await expect(menu).toBeHidden();

  // keyboard: focus the bird, Enter opens, items are reachable
  await page.locator("#note-menu-button").focus();
  await page.keyboard.press("Enter");
  await expect(menu).toBeVisible();
  await page.keyboard.press("Escape");
});

test("Share from the menu opens the share panel and the menu folds away", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Picnic.");
  await settled(page);
  await page.locator("#note-menu-button").click();
  await page.locator("#share-button").click();
  await expect(page.locator("#share-panel")).toBeVisible();
  await expect(page.locator("#note-menu")).toBeHidden();
});
