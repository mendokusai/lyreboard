import { test, expect } from "@playwright/test";
import { openNewNote, typeBody, settled } from "./helpers.mjs";

test.describe("signed out", () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  test("the notes are behind the front door", async ({ page }) => {
    await page.goto("/");
    await expect(page).toHaveURL(/\/welcome$/);
    await expect(page.locator("#welcome")).toBeVisible();
    await expect(page.locator('meta[name="socket-token"]')).toHaveCount(0);
  });
});

test("a demo visitor never sees the owner's notes", async ({ page, browser, baseURL }) => {
  await openNewNote(page);
  await page.locator("#note-title").fill("Owner only");
  await typeBody(page, "the zanzibarquokka plan");
  await settled(page);
  const ownerUrl = page.url();

  const demo = await browser.newContext({ baseURL, storageState: { cookies: [], origins: [] } });
  const visitor = await demo.newPage();
  await visitor.goto("/dev/login?space=demo:e2e-visitor");
  await expect(visitor).toHaveURL(/\/$/);
  await expect(visitor.locator("body")).not.toContainText("Owner only");
  const res = await visitor.goto(ownerUrl);
  expect(res.status()).toBe(404);
  await demo.close();
});
