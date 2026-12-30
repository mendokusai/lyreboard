import { expect } from "@playwright/test";

export const body = (page) => page.locator("#note-body .ProseMirror");

export async function connected(page) {
  await page.waitForSelector("[data-phx-main].phx-connected");
}

export async function openNewNote(page) {
  await page.goto("/");
  await connected(page);
  await page.locator("#new-note").click();
  await page.waitForURL(/\/notes\/\d+/);
  await connected(page);
  await expect(body(page)).toBeVisible(); // editor mounted
}

// Type into the collaborative editor; blank lines start new paragraphs.
export async function typeBody(page, text) {
  await body(page).click();
  const paragraphs = text.split("\n\n");
  for (const [i, p] of paragraphs.entries()) {
    if (i > 0) await page.keyboard.press("Enter");
    await page.keyboard.insertText(p);
  }
}

export async function settled(page) {
  await expect(page.locator("#save-pending")).toBeHidden();
  await expect(page.locator("#save-status")).toHaveText("Saved");
}

// The note's text without other people's caret markers (invisible U+2060
// word joiners that keep lines from breaking at a caret).
export const docText = (page) =>
  body(page).evaluate((el) => el.textContent.replaceAll("\u2060", ""));

// The note's actions live in the lyrebird menu (top right): open it, then
// tap the item.
export async function fromMenu(page, itemSelector) {
  await page.locator("#note-menu-button").click();
  await page.locator(itemSelector).click();
}
