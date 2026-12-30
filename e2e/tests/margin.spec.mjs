import { test, expect } from "@playwright/test";
import { body, openNewNote, settled, fromMenu } from "./helpers.mjs";
import { shot } from "./shot.mjs";

// The e2e server runs deterministic fake agents (LYREBOARD_FAKE_COMPANION):
// lines with "look into" / "not sure" get a margin note; thinking and research
// return fixed text.
const card = (page) => page.locator(".lyre-margin");

async function finishLine(page, text) {
  await body(page).click();
  await page.keyboard.press("End");
  await page.keyboard.insertText(text);
  await page.keyboard.press("Enter"); // finishing the line is the trigger
}

test("a finished line gets a margin note; To-do adds a checklist item", async ({ page }) => {
  await openNewNote(page);
  await finishLine(page, "should look into SQLite WAL mode");
  await expect(card(page)).toHaveAttribute("data-status", "offered", { timeout: 6000 });
  await expect(card(page).locator(".lyre-margin-say")).toHaveText("look into that?");
  await expect(page.locator(".lyre-margin-line")).toHaveText("should look into SQLite WAL mode");
  await shot(page, "80-margin-offered");

  await card(page).locator("[data-margin-action=todo]").click();
  await expect(card(page)).toHaveCount(0);
  await expect(page.locator('ul[data-type="taskList"] li p')).toHaveText("Look into SQLite WAL mode");
  await shot(page, "81-margin-todo");
  await settled(page);
});

test("ordinary lines are left alone; No dismisses", async ({ page }) => {
  await openNewNote(page);
  await finishLine(page, "bought milk and bread today");
  await finishLine(page, "not sure if the cache is warm");
  await expect(card(page)).toHaveCount(1, { timeout: 6000 });
  await expect(page.locator(".lyre-margin-line")).toHaveText("not sure if the cache is warm");
  await card(page).locator("[data-margin-action=no]").click();
  await expect(card(page)).toHaveCount(0);
  await settled(page);
});

test("Q? asks the agent: it thinks, proposes searches, researches what I approve, and I insert it", async ({ page }) => {
  await openNewNote(page);
  await finishLine(page, "Q? what about ponies?");
  await expect(card(page)).toHaveAttribute("data-status", "proposed", { timeout: 8000 });
  await expect(card(page).locator(".lyre-margin-answer")).toContainText("Ponies are small horses");
  await expect(card(page).locator(".lyre-margin-query")).toHaveCount(2);
  await page.waitForTimeout(700); // let the word count catch up for the picture
  await shot(page, "82-margin-proposed");

  await card(page).locator(".lyre-margin-query input").nth(1).uncheck(); // approve only the first
  await card(page).locator("[data-margin-action=search]").click();
  await expect(card(page)).toHaveAttribute("data-status", "answered", { timeout: 8000 });
  await expect(card(page).locator(".lyre-margin-sources a")).toHaveText("Pony (example)");
  await shot(page, "83-margin-answered");

  await card(page).locator("[data-margin-action=insert]").click();
  await expect(card(page)).toHaveCount(0);
  const finding = body(page).locator("aside[data-finding]");
  await expect(finding.locator(".lyre-finding-toggle")).toHaveText("Margin · what about ponies?");
  await expect(finding).toContainText("A pony is under 14.2 hands");
  await expect(finding.locator("a")).toHaveAttribute("href", "https://example.org/ponies");
  await page.waitForTimeout(700);
  await shot(page, "84-margin-inserted");
  await settled(page);
});

test("research keeps going when I leave; the answer is waiting when I return", async ({ page }) => {
  await openNewNote(page);
  const url = page.url();
  await finishLine(page, "Q? what about ponies?");
  await expect(card(page)).toHaveAttribute("data-status", "proposed", { timeout: 8000 });
  await card(page).locator("[data-margin-action=search]").click();
  await page.goto("/"); // leave straight away
  await page.goto(url);
  await expect(card(page)).toHaveAttribute("data-status", "answered", { timeout: 8000 });
});

test("fixing a typo in the line keeps its margin note, across a reload", async ({ page }) => {
  await openNewNote(page);
  await finishLine(page, "should look into SQLite WAL mdoe");
  await expect(card(page)).toHaveAttribute("data-status", "offered", { timeout: 6000 });

  // fix the typo at the end of the line
  await page.locator(".lyre-margin-line").click();
  await page.keyboard.press("End");
  for (let i = 0; i < 4; i++) await page.keyboard.press("Backspace");
  await page.keyboard.insertText("mode");
  await expect(card(page)).toHaveAttribute("data-status", "offered");
  await expect(page.locator(".lyre-margin-line")).toHaveText("should look into SQLite WAL mode");

  await page.waitForTimeout(1200); // the new line text reaches the server
  await settled(page);
  await page.reload();
  await expect(card(page)).toHaveAttribute("data-status", "offered", { timeout: 6000 });
  await expect(page.locator(".lyre-margin-line")).toHaveText("should look into SQLite WAL mode");
});

test("select text and ask the margin about it", async ({ page }) => {
  await openNewNote(page);
  await finishLine(page, "the lyrebird can mimic chainsaws apparently");
  await body(page).getByText("the lyrebird can mimic chainsaws apparently").locator("xpath=.").dblclick({ position: { x: 230, y: 10 } });
  const ask = page.locator("#margin-ask");
  await expect(ask).toBeVisible();
  const focus = (await page.evaluate(() => window.getSelection().toString())).trim();
  await shot(page, "85-margin-select-ask");
  await ask.click();
  await expect(ask).toBeHidden();
  await expect(card(page)).toHaveAttribute("data-status", "proposed", { timeout: 8000 });
  await expect(card(page).locator(".lyre-margin-focus mark")).toHaveText(focus);
  await expect(page.locator(".lyre-margin-line")).toHaveText("the lyrebird can mimic chainsaws apparently");
  await settled(page);
});

test("show your work: a dismissed finding is kept, and can be brought back", async ({ page }) => {
  await openNewNote(page);
  const noteUrl = page.url();
  await finishLine(page, "Q? what about ponies?");
  await expect(card(page)).toHaveAttribute("data-status", "proposed", { timeout: 8000 });
  await card(page).locator("[data-margin-action=search]").click();
  await expect(card(page)).toHaveAttribute("data-status", "answered", { timeout: 8000 });
  await card(page).locator("[data-margin-action=dismiss]").click();
  await expect(card(page)).toHaveCount(0);
  await settled(page);

  await fromMenu(page, "#work-link");
  await page.waitForURL(/\/work$/);
  const item = page.locator("#work li.lyre-work").first();
  await expect(item.locator("[data-role=status]")).toHaveText("Dismissed");
  await expect(item.locator("[data-role=thought]")).toContainText("Ponies are small horses");
  await expect(item.locator("[data-role=research]")).toContainText("A pony is under 14.2 hands");
  await expect(item.locator("a")).toHaveText("Pony (example)");
  await shot(page, "86-show-your-work");

  await item.getByRole("button", { name: "Bring it back" }).click();
  await expect(item.locator("[data-role=status]")).toHaveText("Answered");
  await page.locator("#back-to-note").click();
  await page.waitForURL(noteUrl);
  await expect(card(page)).toHaveAttribute("data-status", "answered", { timeout: 6000 });
});

test("a finding folds to one line and stays in my note", async ({ page }) => {
  await openNewNote(page);
  await finishLine(page, "Q? what about ponies?");
  await expect(card(page)).toHaveAttribute("data-status", "proposed", { timeout: 8000 });
  await card(page).locator("[data-margin-action=insert]").click();
  const finding = body(page).locator("aside[data-finding]");
  await expect(finding.locator(".lyre-finding-body")).toBeVisible();

  await finding.locator(".lyre-finding-toggle").click();
  await expect(finding.locator(".lyre-finding-body")).toBeHidden();
  await expect(finding).toHaveAttribute("data-collapsed", "true");
  await page.waitForTimeout(700);
  await shot(page, "87-finding-folded");
  await settled(page);

  await page.reload(); // still folded, still in the note
  const again = body(page).locator("aside[data-finding]");
  await expect(again).toHaveAttribute("data-collapsed", "true", { timeout: 6000 });
  await expect(again.locator(".lyre-finding-body")).toHaveText(/Ponies are small horses/, { useInnerText: false });
  await again.locator(".lyre-finding-toggle").click();
  await expect(again.locator(".lyre-finding-body")).toBeVisible();
});

test("T? turns a line into a to-do; T? lines in a row share one list", async ({ page }) => {
  await openNewNote(page);
  await finishLine(page, "T? buy prawns");
  const items = page.locator('ul[data-type="taskList"] li p');
  await expect(items).toHaveText(["buy prawns"]);
  await page.keyboard.insertText("T? ring Mum about lunch");
  await page.keyboard.press("Enter");
  await expect(items).toHaveText(["buy prawns", "ring Mum about lunch"]);
  await expect(page.locator('ul[data-type="taskList"]')).toHaveCount(1);
  await expect(body(page)).not.toContainText("T?");
  await expect(card(page)).toHaveCount(0); // no agent involved
  await settled(page);
  await page.reload();
  await expect(items).toHaveText(["buy prawns", "ring Mum about lunch"]);
});
