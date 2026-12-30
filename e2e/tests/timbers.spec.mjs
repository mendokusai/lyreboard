import { test, expect } from "@playwright/test";
import { shot } from "./shot.mjs";
import { openNewNote, typeBody, settled } from "./helpers.mjs";

const NOTE_BODY =
  "Six days to ship. The agent lives on a Sprite and learns how I write, so the type-ahead stops guessing like a stranger.\n\nFirst the skeleton, then live co-editing so a friend can receive a link and just start typing.";

async function newNote(page) {
  await openNewNote(page);
  await page.locator("#note-title").fill("Hack-mas plan");
  await typeBody(page, NOTE_BODY);
  await settled(page);
}

async function pickTimber(page, id) {
  await page.locator("#back-link").click();
  await page.waitForSelector("#timber-button");
  await page.locator("#timber-button").click();
  await page.locator(`[data-timber-choice=${id}]`).click();
}

test("choosing a timber re-themes the app and survives a reload", async ({ page }) => {
  await newNote(page);
  await pickTimber(page, "blackwood");
  await expect(page.locator("html")).toHaveAttribute("data-timber", "blackwood");
  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("data-timber", "blackwood");
  // Status bar colour follows the shell.
  await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute("content", "#150d08");

  await page.locator("#timber-button").click();
  await page.locator("[data-timber-choice=system]").click();
  await expect(page.locator("html")).not.toHaveAttribute("data-timber", /.+/);
});

test("captures: every timber, list and editor", async ({ page }) => {
  await newNote(page);
  await page.locator("#back-link").click();
  await page.locator("#timber-button").click();
  await expect(page.locator("#timber-menu")).toBeVisible();
  await page.waitForTimeout(300); // let the open animation finish
  await shot(page, "10-timber-menu");
  await page.keyboard.press("Escape");

  for (const t of ["huon", "myrtle", "celerytop", "blackwood"]) {
    await page.evaluate((t) => { localStorage.setItem("lyreboard:timber", t); }, t);
    await page.goto("/");
    await page.waitForSelector("[data-phx-main].phx-connected");
    await shot(page, `20-list-${t}`);
    await page.locator("#notes li a").first().click();
    await page.waitForSelector("#note-body .ProseMirror");
    await shot(page, `30-editor-${t}`);
  }
  await page.evaluate(() => localStorage.removeItem("lyreboard:timber"));
});
