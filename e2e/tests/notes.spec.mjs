import { test, expect } from "@playwright/test";
import { shot } from "./shot.mjs";
import { body, connected, openNewNote, typeBody, settled } from "./helpers.mjs";

test("write a note, come back to it later", async ({ page }) => {
  await page.goto("/");
  await page.waitForSelector("[data-phx-main].phx-connected");
  await shot(page, "01-note-list");

  await page.locator("#new-note").click();
  await expect(page).toHaveURL(/\/notes\/\d+/);
  await connected(page);

  await page.locator("#note-title").fill("Lyrebirds");
  await typeBody(
    page,
    "The superb lyrebird can mimic almost any sound it hears: chainsaws, camera shutters, other birds.\n\nA writing companion should do the same with my vocabulary."
  );
  await settled(page);
  await shot(page, "02-editor");

  // Reload proves it's persisted, not just in the DOM.
  await page.reload();
  await page.waitForSelector("[data-phx-main].phx-connected");
  await expect(page.locator("#note-title")).toHaveValue("Lyrebirds");
  await expect(body(page)).toContainText("same with my vocabulary.");
  await expect(body(page).locator("p")).toHaveCount(2); // paragraphs survive

  await page.locator("#back-link").click();
  await expect(page.locator("#notes [data-role=note-title]").first()).toHaveText("Lyrebirds");
  await expect(page.locator("#notes li").first()).toContainText("The superb lyrebird");
  await shot(page, "03-note-list-with-note");
});

test("is installable: manifest and service worker are live", async ({ page }) => {
  await page.goto("/");
  const manifest = await (await page.request.get("/manifest.webmanifest")).json();
  expect(manifest.display).toBe("standalone");

  // "ready" can resolve while the worker is still "activating"; wait for it.
  await expect
    .poll(() => page.evaluate(async () => (await navigator.serviceWorker.ready).active?.state))
    .toBe("activated");
});

test("Install app appears in the menu only when the browser offers installing", async ({ page }) => {
  await page.goto("/");
  await page.locator("#timber-button").click();
  await expect(page.locator("#install-app")).toBeHidden();
  await page.keyboard.press("Escape");

  // Chrome fires this when the app can be installed; stand in for it.
  await page.evaluate(() => {
    const e = new Event("beforeinstallprompt", { cancelable: true });
    e.prompt = () => { window.__prompted = (window.__prompted || 0) + 1; };
    e.userChoice = Promise.resolve({ outcome: "accepted" });
    window.dispatchEvent(e);
  });
  await page.locator("#timber-button").click();
  await page.locator("#install-app").click();
  await expect.poll(() => page.evaluate(() => window.__prompted)).toBe(1);
  await expect(page.locator("#timber-menu")).toBeHidden();
  await page.locator("#timber-button").click();
  await expect(page.locator("#install-app")).toBeHidden();
});

test("leaving straight after typing keeps the last words", async ({ page }) => {
  await openNewNote(page);

  const words = `typed then left immediately ${Date.now()}`;
  await typeBody(page, words);
  await page.locator("#back-link").click(); // no waiting for the debounce

  await expect(page.locator("#notes li", { hasText: words })).toHaveCount(1);
});

test("typing the instant a note opens still saves (edits sent during the channel join)", async ({ page }) => {
  // Reliable reproduction: a second note opened in the same session, typed
  // into immediately. The first keystrokes go out in the join handshake rather
  // than as acked updates; the flush safety net must still confirm them.
  await openNewNote(page);
  await typeBody(page, "The superb lyrebird mimics. The superb lyrebird sings.");
  await settled(page);

  await openNewNote(page);
  await typeBody(page, "Today the superb lyr");
  await settled(page);

  await page.reload();
  await expect(body(page)).toContainText("Today the superb lyr");
});

test("an empty note invites you in, casually", async ({ page }) => {
  await openNewNote(page);
  const placeholder = await page.locator("#note-body .ProseMirror p").first().getAttribute("data-placeholder");
  expect(placeholder).toMatch(/When you're ready|What shall we work on today|Whatever's on your mind|A thought, a list|Go on, jot it down/);
});
