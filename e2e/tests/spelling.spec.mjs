import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

// The e2e server runs a deterministic fake companion (LYREBOARD_FAKE_COMPANION).
const chip = (page, text) => page.locator(".lyre-spell-chip", { hasText: text });
const review = (page) => page.locator("#spell-review-button");

test("the correction floats above the word; tapping it substitutes", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "I will recieve the kubectl logs tomorrow.");
  await expect(chip(page, "receive")).toBeVisible({ timeout: 6000 });
  await expect(page.locator(".lyre-spell")).toHaveText("recieve");
  await shot(page, "70-spelling-suggestion");

  // Technical terms are left alone.
  await expect(chip(page, "kubectl")).toHaveCount(0);

  await chip(page, "receive").tap();
  await expect(body(page)).toHaveText("I will receive the kubectl logs tomorrow.");
  await expect(page.locator(".lyre-spell")).toHaveCount(0);
  await settled(page);
});

test("ignored corrections fade, and 'Check spelling' brings them back to fix or leave", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "This is a wierd and seperate idea.");
  await expect(chip(page, "weird")).toBeVisible({ timeout: 6000 });

  // Ignore them: they fade away on their own…
  await expect(chip(page, "weird")).toHaveCount(0, { timeout: 12000 });
  await expect(review(page)).toHaveText("Check spelling (2)");
  await shot(page, "71-spelling-faded");

  // …and come back in review mode.
  await review(page).click();
  await expect(chip(page, "weird")).toBeVisible();
  await expect(chip(page, "separate")).toBeVisible();
  await shot(page, "72-spelling-review");

  await chip(page, "separate").locator(".lyre-spell-leave").tap(); // leave this one
  await expect(chip(page, "separate")).toHaveCount(0);
  await chip(page, "weird").tap(); // fix this one
  await expect(body(page)).toHaveText("This is a weird and seperate idea.");

  await review(page).click(); // done
  await expect(review(page)).toBeHidden();
  await settled(page);
});
