import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

test("a typed web address becomes a link, and the cursor in it offers Open", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Docs at https://fly.io/docs/sprites");
  await page.keyboard.type(" for later"); // finishing the address links it
  const link = body(page).locator("a", { hasText: "https://fly.io/docs/sprites" });
  await expect(link).toHaveAttribute("href", "https://fly.io/docs/sprites");
  await expect(link).toHaveAttribute("rel", /noopener/);

  await link.click(); // tapping puts the cursor in the link
  const open = page.locator("#link-open");
  await expect(open).toBeVisible();
  await expect(open).toContainText("fly.io");
  await shot(page, "60-link-open");

  const [popup] = await Promise.all([page.waitForEvent("popup"), open.click()]);
  await expect.poll(() => popup.url()).toContain("fly.io");
  await popup.close();

  await page.keyboard.press("End"); // cursor out of the link: chip goes
  await body(page).locator("p").click({ position: { x: 5, y: 5 } });
  await expect(open).toBeHidden();
  await settled(page);
});

test("pasting an address over selected words links them", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  await openNewNote(page);
  await typeBody(page, "Read the release notes today");
  await body(page).getByText("Read the release notes today").dblclick({ position: { x: 90, y: 10 } });
  const selected = (await page.evaluate(() => window.getSelection().toString())).trim();
  await page.evaluate(async () => {
    const data = new DataTransfer();
    data.setData("text/plain", "https://example.org/notes");
    document.querySelector("#note-body .ProseMirror").dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }));
  });
  const link = body(page).locator("a[href='https://example.org/notes']");
  await expect(link).toHaveText(selected);
  await expect(body(page)).toHaveText("Read the release notes today");
  await settled(page);
});

test("javascript: addresses never become links", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "javascript:alert(1) is not a link");
  await page.keyboard.type(" ok");
  await expect(body(page).locator("a")).toHaveCount(0);
});
