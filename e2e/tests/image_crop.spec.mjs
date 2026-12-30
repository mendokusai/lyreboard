import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";
import { fileURLToPath } from "node:url";

// red on the left half, blue on the right
const HALVES = fileURLToPath(new URL("../../test/support/fixtures/halves.png", import.meta.url));
const box = (loc) => loc.evaluate((el) => el.getBoundingClientRect().toJSON());
const centrePixel = (img) =>
  img.evaluate(async (el) => {
    await el.decode();
    const c = document.createElement("canvas");
    c.width = el.naturalWidth;
    c.height = el.naturalHeight;
    const g = c.getContext("2d");
    g.drawImage(el, 0, 0);
    const [r, , b] = g.getImageData(c.width / 2, c.height / 2, 1, 1).data;
    return { w: el.naturalWidth, h: el.naturalHeight, colour: b > r ? "blue" : "red" };
  });

async function drag(page, handle, toX) {
  const h = await box(handle);
  await page.mouse.move(h.x + h.width / 2, h.y + h.height / 2);
  await page.mouse.down();
  await page.mouse.move(toX, h.y + h.height / 2, { steps: 8 });
  await page.mouse.up();
}

test("crop an image from its edges; crop again from the original; reset", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Two colours.");
  await page.keyboard.press("Enter");
  await page.locator("#image-input").setInputFiles(HALVES);
  const img = body(page).locator("img.lyre-image");
  await expect(img).toHaveAttribute("src", /^\/images\//);
  const original = await img.getAttribute("src");
  expect(await centrePixel(img)).toMatchObject({ w: 200, h: 100 });

  // Cancel changes nothing
  await img.click();
  await page.locator("#image-crop").click();
  await expect(page.locator("#image-cropper")).toBeVisible();
  await page.locator("#crop-cancel").click();
  await expect(page.locator("#image-cropper")).toHaveCount(0);
  await expect(img).toHaveAttribute("src", original);

  // Drag the left edge's midpoint to the middle: keep the blue half
  await img.click();
  await page.locator("#image-crop").click();
  const stage = await box(page.locator(".lyre-cropper-stage"));
  await drag(page, page.locator("#crop-w"), stage.x + stage.width / 2);
  await shot(page, "93-crop");
  await page.locator("#crop-done").click();
  await expect(img).not.toHaveAttribute("src", original);
  await expect(img).toHaveAttribute("data-original", original);
  await expect.poll(() => centrePixel(img)).toMatchObject({ w: 100, h: 100, colour: "blue" });

  // Cropping again starts from the original with the box where it was
  await img.click();
  await page.locator("#image-crop").click();
  await expect(page.locator(".lyre-cropper-stage img")).toHaveAttribute("src", original);
  const left = await page.locator("#crop-box").evaluate((el) => el.style.left);
  expect(Number.parseFloat(left)).toBeCloseTo(50, 0);

  // Reset brings back the whole picture
  await page.locator("#crop-reset").click();
  await page.locator("#crop-done").click();
  await expect(img).toHaveAttribute("src", original);
  await expect(img).not.toHaveAttribute("data-crop");
  await settled(page);

  await page.reload();
  await expect.poll(() => centrePixel(body(page).locator("img.lyre-image"))).toMatchObject({ w: 200, h: 100 });
});
