import { test, expect, devices } from "@playwright/test";
import { body, docText, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

test("two people in a note see each other's coloured caret, name, and a 'with' list", async ({ page, browser, baseURL }) => {
  test.setTimeout(60_000);
  await openNewNote(page);
  await typeBody(page, "Picnic on Saturday at the gardens.");
  await settled(page);

  // A visitor in another browser, with a different identity (a demo space
  // can't open the owner's note, so this is the owner's second device).
  const ctx = await browser.newContext({ ...devices["Pixel 7"], baseURL, storageState: "./.auth/owner.json" });
  const other = await ctx.newPage();
  await other.addInitScript(() => sessionStorage.setItem("lyreboard:presence", "3"));
  await other.goto(page.url());
  await expect(body(other)).toContainText("Picnic on Saturday");
  await body(other).click();
  await other.keyboard.press("End");

  const caret = page.locator(".collaboration-carets__caret");
  await expect(caret).toHaveCount(1, { timeout: 6000 });
  await expect(caret.locator(".collaboration-carets__label")).toHaveAttribute("data-name", "Owner");
  // the name is drawn by CSS, never part of the note's text
  await expect.poll(() => docText(page)).toBe("Picnic on Saturday at the gardens.");
  await expect(page.locator("#presence")).toContainText("with Owner");
  // the label is drawn in the person's colour
  const bg = await caret.locator(".collaboration-carets__label").evaluate((el) => getComputedStyle(el).backgroundColor);
  expect(bg).not.toBe("rgba(0, 0, 0, 0)");

  // their selection shows too
  await other.keyboard.down("Shift");
  for (let i = 0; i < 7; i++) await other.keyboard.press("ArrowLeft");
  await other.keyboard.up("Shift");
  await expect(page.locator(".ProseMirror-yjs-selection")).toHaveCount(1, { timeout: 6000 });
  await shot(page, "77-presence");

  // when they leave, their caret goes (straight away, not after Yjs's 30s)
  await other.goto("about:blank");
  await expect(caret).toHaveCount(0, { timeout: 8000 });
  await expect(page.locator("#presence")).toHaveText("");
  await ctx.close();
});
