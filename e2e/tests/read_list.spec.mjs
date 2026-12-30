import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";
import { fileURLToPath } from "node:url";

// (the e2e server's fake companion reads every picture as milk, eggs, bread)
const LIST = fileURLToPath(new URL("../../test/support/fixtures/feather.png", import.meta.url));
const items = (page) => body(page).locator('ul[data-type="taskList"] li p');

test("Read list: a picture of a list becomes to-dos right below it", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Shopping, from the fridge door.");
  await page.keyboard.press("Enter");
  await page.locator("#image-input").setInputFiles(LIST);
  const img = body(page).locator("img.lyre-image");
  await expect(img).toHaveAttribute("src", /^\/images\//);

  await img.click();
  // agent options live behind ✦ in the picture bar
  await page.locator("#image-agent").click();
  await expect(page.locator("#image-agent-menu")).toBeVisible();
  await shot(page, "96-agent-options");
  await page.locator("#image-read-list").click();
  await expect(page.locator("#image-agent-menu")).toBeHidden();
  await expect(items(page)).toHaveText(["Milk", "Eggs", "Bread"], { timeout: 10000 });
  await expect(page.locator(".lyre-toast")).toContainText("Added 3 to-dos from the picture");
  // below the picture
  const order = await body(page).evaluate((el) => [...el.children].map((c) => c.tagName));
  expect(order.indexOf("UL")).toBeGreaterThan(order.indexOf("IMG"));
  await shot(page, "97-read-list");
  await settled(page);
});

test("Q? sees the pictures near it, and its card can add the to-dos", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "From the fridge door:");
  await page.keyboard.press("Enter");
  await page.locator("#image-input").setInputFiles(LIST);
  await expect(body(page).locator("img.lyre-image")).toHaveAttribute("src", /^\/images\//);
  // carry on typing below the picture
  await page.keyboard.press("End");
  await page.keyboard.press("Enter");
  await page.keyboard.insertText("Q? turn the list in this photo into to-dos");
  await page.keyboard.press("Enter");

  const card = page.locator(".lyre-margin", { hasText: "shopping list" });
  await expect(card).toBeVisible({ timeout: 10000 });
  await card.locator("button", { hasText: "Add 3 to-dos" }).click();
  await expect(items(page)).toHaveText(["Milk", "Eggs", "Bread"]);
  await shot(page, "98-q-picture");
});

test("agent options: Describe sets the picture's alt text; Ask starts a Q? below it", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "The fridge door.");
  await page.keyboard.press("Enter");
  await page.locator("#image-input").setInputFiles(LIST);
  const img = body(page).locator("img.lyre-image");
  await expect(img).toHaveAttribute("src", /^\/images\//);

  await img.click();
  await page.locator("#image-agent").click();
  await page.locator("#image-describe").click();
  await expect(img).toHaveAttribute("alt", /shopping list/, { timeout: 10000 });
  await expect(page.locator(".lyre-toast")).toContainText("Described:");

  await img.click();
  await page.locator("#image-agent").click();
  // keyboard: arrows move through the menu, Escape closes it
  await page.keyboard.press("ArrowDown");
  await expect(page.locator("#image-ask")).toBeFocused();
  await page.keyboard.press("Escape");
  await expect(page.locator("#image-agent-menu")).toBeHidden();

  await img.click();
  await page.locator("#image-agent").click();
  await page.locator("#image-ask").click();
  await page.keyboard.insertText("what's on it");
  const after = body(page).locator("img.lyre-image + p");
  await expect(after).toHaveText("Q? what's on it");
});
