import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";
import { fileURLToPath } from "node:url";

const FEATHER = fileURLToPath(new URL("../../test/support/fixtures/feather.png", import.meta.url));

test("add an image from the Image button; it loads, saves and survives a reload", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Found this feather on the track.");
  await page.locator("#image-input").setInputFiles(FEATHER);
  const img = body(page).locator("img.lyre-image");
  await expect(img).toHaveAttribute("src", /^\/images\/[0-9a-f-]{36}$/);
  await expect.poll(() => img.evaluate((el) => el.naturalWidth)).toBeGreaterThan(0);
  await expect(page.locator("#add-image")).toHaveText("Picture");
  await shot(page, "65-image");
  await settled(page);

  await page.reload();
  await expect.poll(() => body(page).locator("img.lyre-image").evaluate((el) => el.naturalWidth)).toBeGreaterThan(0);
});

test("a file that isn't an image is turned away politely", async ({ page }) => {
  await openNewNote(page);
  await page.locator("#image-input").setInputFiles({ name: "notes.txt", mimeType: "text/plain", buffer: Buffer.from("hi") });
  await expect(body(page).locator("img")).toHaveCount(0);
  await expect(page.locator("#add-image")).toHaveText("Picture"); // ignored (not an image type)
});
