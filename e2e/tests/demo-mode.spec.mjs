import { test, expect } from "@playwright/test";
import { shot } from "./shot.mjs";

// A judge's first visit: no account, straight into a sandbox of their own.
test.describe("a stranger trying the demo", () => {
  test.use({ storageState: { cookies: [], origins: [] } });

  test("Try the demo → own seeded sandbox → the margin agent is already waiting", async ({ page }) => {
    await page.goto("/");
    await expect(page).toHaveURL(/\/welcome$/);
    await shot(page, "96-welcome");
    await page.locator("#examples").scrollIntoViewIfNeeded();
    await page.waitForTimeout(300);
    await shot(page, "96b-welcome-examples");
    await page.locator("#example-picture").scrollIntoViewIfNeeded();
    await shot(page, "96c-welcome-picture");
    await page.locator("#try-demo button").click();

    await expect(page).toHaveURL(/\/$/);
    await expect(page.locator("#demo-banner")).toContainText("your own sandbox");
    await expect(page.locator("#notes")).toContainText("Weekend plans");
    await expect(page.locator("#notes")).toContainText("Start here");
    await shot(page, "97-demo-list");

    await page.locator("#notes a", { hasText: "Weekend plans" }).click();
    const card = page.locator(".lyre-margin");
    // a fresh sandbox's first open can be slow under load
    await expect(card).toHaveAttribute("data-status", "offered", { timeout: 12000 });
    await expect(page.locator(".lyre-margin-line")).toContainText("not sure if the ferry");
    // spelling runs for real (fake companion in e2e) on the seeded typo
    await expect(page.locator(".lyre-spell-chip", { hasText: "receive" })).toBeVisible({ timeout: 8000 });
    await page.waitForTimeout(500);
    await shot(page, "98-demo-note");

    // Yes → the agent thinks it through (budget allowing)
    await card.locator("[data-margin-action=yes]").click();
    await expect(card).toHaveAttribute("data-status", "proposed", { timeout: 8000 });
  });
});
