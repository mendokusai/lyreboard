import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";
import { fileURLToPath } from "node:url";

const FEATHER = fileURLToPath(new URL("../../test/support/fixtures/feather.png", import.meta.url));
const box = (loc) => loc.evaluate((el) => el.getBoundingClientRect().toJSON());

test("make an image small and text flows beside it; flip sides; full width; drag to resize; it all sticks", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Garden notes.");
  await page.keyboard.press("Enter");
  await page.locator("#image-input").setInputFiles(FEATHER);
  const img = body(page).locator("img.lyre-image");
  await expect(img).toHaveAttribute("src", /^\/images\//);
  await page.keyboard.press("End");
  await page.keyboard.press("Enter");
  await page.keyboard.insertText("The feather turned up by the compost heap, next to the old rake and a pile of leaves.");
  const para = body(page).locator("p", { hasText: "The feather turned up" });

  // Full width: the text sits below the image
  await img.click();
  await expect(page.locator("#image-bar")).toBeVisible();
  expect((await box(para)).top).toBeGreaterThanOrEqual((await box(img)).bottom - 1);

  // Small: text flows on its right
  await page.locator("#image-size-small").click();
  await expect(img).toHaveAttribute("data-flow", "left");
  await expect(page.locator("#image-size-small")).toHaveAttribute("aria-pressed", "true");
  const editorWidth = (await box(body(page))).width;
  expect((await box(img)).width / editorWidth).toBeCloseTo(0.33, 1);
  await expect.poll(async () => (await box(para)).top < (await box(img)).bottom).toBe(true);
  await shot(page, "92-image-small-flow");

  // Right: the image moves right, text flows on its left
  await page.locator("#image-align-right").click();
  await expect(img).toHaveAttribute("data-flow", "right");
  expect((await box(img)).right).toBeGreaterThan(editorWidth * 0.9);

  // Full: no flow, the side buttons go away
  await page.locator("#image-size-full").click();
  await expect(img).not.toHaveAttribute("data-flow");
  await expect(page.locator("#image-align-left")).toBeHidden();

  // Drag the corner handle to about 40%
  await img.click();
  const h = await box(page.locator("#image-handle"));
  const target = (await box(body(page))).left + editorWidth * 0.4;
  await page.mouse.move(h.x + h.width / 2, h.y + h.height / 2);
  await page.mouse.down();
  await page.mouse.move(target, h.y + h.height / 2, { steps: 8 });
  await page.mouse.up();
  await expect(img).toHaveAttribute("data-width", "40");
  await expect(img).toHaveAttribute("data-flow", "left");
  await settled(page);

  // It sticks
  await page.reload();
  await expect(body(page).locator("img.lyre-image")).toHaveAttribute("data-width", "40");
  await expect(body(page).locator("img.lyre-image")).toHaveAttribute("data-flow", "left");
});
