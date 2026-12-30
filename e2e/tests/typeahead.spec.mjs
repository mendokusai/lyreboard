import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

const ghost = (page) => page.locator("#note-body .lyre-ghost");

// The companion learns from saved notes (rebuilt ~2s after a save).
async function teach(page, text) {
  await openNewNote(page);
  await typeBody(page, text);
  await settled(page);
  await page.waitForTimeout(2600);
}

test("type-ahead finishes my words, and Tab or a tap accepts", async ({ page }) => {
  await teach(page, "The superb lyrebird mimics chainsaws. The superb lyrebird sings at dawn.");

  await openNewNote(page);
  await typeBody(page, "Today the superb lyr");
  await expect(ghost(page)).toHaveText("ebird");
  await shot(page, "60-typeahead-ghost");

  // Tab accepts…
  await page.keyboard.press("Tab");
  await expect(body(page)).toHaveText("Today the superb lyrebird");
  await expect(ghost(page)).toHaveCount(0);

  // …typing something else simply replaces the suggestion…
  await page.keyboard.insertText(" mim");
  await expect(ghost(page)).toHaveText("ics");
  await page.keyboard.insertText("e");
  await expect(ghost(page)).toHaveCount(0);
  await expect(body(page)).toHaveText("Today the superb lyrebird mime");

  // …and a tap on the ghost accepts it (the phone gesture).
  await page.keyboard.press("Backspace");
  await expect(ghost(page)).toHaveText("ics");
  await ghost(page).tap();
  await expect(body(page)).toHaveText("Today the superb lyrebird mimics");
  await settled(page);
});

test("after a space it suggests the word I usually write next", async ({ page }) => {
  await teach(page, "Huon pine smells sweet. Planed Huon pine glows. Old Huon pine lasts.");

  await openNewNote(page);
  await typeBody(page, "Fresh Huon ");
  await expect(ghost(page)).toHaveText("pine");
  await shot(page, "61-typeahead-next-word");
});

test("no suggestion mid-sentence, and none for words I've never written", async ({ page }) => {
  await teach(page, "Quolls hunt at night. Quolls are spotted.");

  await openNewNote(page);
  await typeBody(page, "zebr");
  await page.waitForTimeout(500);
  await expect(ghost(page)).toHaveCount(0);

  // Caret in the middle of a paragraph: stay quiet.
  await page.keyboard.insertText(" and quo");
  await expect(ghost(page)).toHaveText("lls");
  await page.keyboard.press("Home");
  await page.waitForTimeout(500);
  await expect(ghost(page)).toHaveCount(0);
});
