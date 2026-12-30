import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";
import { fileURLToPath } from "node:url";

const FEATHER = fileURLToPath(new URL("../../test/support/fixtures/feather.png", import.meta.url));

test("P? opens the picker and puts the picture where the line was, described by its words", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Before the picture.");
  await page.keyboard.press("Enter");
  const chooser = page.waitForEvent("filechooser");
  await page.keyboard.insertText("P? the feather by the compost heap");
  await page.keyboard.press("Enter");
  await (await chooser).setFiles(FEATHER);

  const img = body(page).locator("img.lyre-image");
  await expect(img).toHaveAttribute("src", /^\/images\//);
  await expect(img).toHaveAttribute("alt", "the feather by the compost heap");
  await expect(body(page)).not.toContainText("P?");
  // in place: after the line above it
  const order = await body(page).evaluate((el) => [...el.children].map((c) => c.tagName + ":" + c.textContent.trim()));
  expect(order[0]).toBe("P:Before the picture.");
  expect(order[1]).toMatch(/^IMG/);
  await expect(page.locator("#add-image")).toHaveText("Picture");
  await settled(page);
});

test("if the picker didn't open, the chip opens it; × gives up", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Notes.");
  await page.keyboard.press("Enter");
  const first = page.waitForEvent("filechooser");
  await page.keyboard.insertText("P?");
  await page.keyboard.press("Enter");
  await first; // as if the browser had blocked it: we never choose
  const chip = body(page).locator(".lyre-picture-add");
  await expect(chip).toHaveText("Add a picture");
  await shot(page, "94-picture-slot");

  const second = page.waitForEvent("filechooser");
  await chip.click();
  await (await second).setFiles(FEATHER);
  await expect(body(page).locator("img.lyre-image")).toHaveAttribute("src", /^\/images\//);
  await expect(body(page).locator(".lyre-picture-slot")).toHaveCount(0);

  // another one, dismissed
  await body(page).locator("p").last().click();
  await page.keyboard.press("End");
  await page.keyboard.press("Enter");
  const third = page.waitForEvent("filechooser");
  await page.keyboard.insertText("P?");
  await page.keyboard.press("Enter");
  await third;
  await body(page).locator(".lyre-picture-dismiss").click();
  await expect(body(page).locator(".lyre-picture-slot")).toHaveCount(0);
  await expect(body(page).locator("img.lyre-image")).toHaveCount(1);
});
