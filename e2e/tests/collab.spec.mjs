import { test, expect } from "@playwright/test";
import { body, connected, openNewNote, typeBody, settled, docText } from "./helpers.mjs";
import { shot } from "./shot.mjs";

// Two separate browsers (no shared storage) editing the same note.
test("two people co-edit one note live", async ({ browser }) => {
  const ctxA = await browser.newContext({ recordVideo: process.env.RECORD ? { dir: "videos/a", size: { width: 412, height: 915 } } : undefined });
  const ctxB = await browser.newContext({ recordVideo: process.env.RECORD ? { dir: "videos/b", size: { width: 412, height: 915 } } : undefined });
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await openNewNote(a);
  await a.locator("#note-title").fill("Picnic");
  await typeBody(a, "Bring a rug.");
  await settled(a);

  await b.goto(a.url());
  await connected(b);
  await expect.poll(() => docText(b)).toContain("Bring a rug.");

  // B adds a line; A sees it without reloading.
  // (Click to place the caret: Ctrl+Home/End aren't portable across OS keymaps.)
  await body(b).locator("p").last().click();
  await b.keyboard.press("End");
  await b.keyboard.press("Enter");
  await b.keyboard.insertText("And the lyrebird cake.");
  await expect.poll(() => docText(a)).toContain("And the lyrebird cake.");

  // A types at the same time as B: both edits survive (CRDT merge).
  await body(a).locator("p").first().click({ position: { x: 1, y: 8 } });
  await Promise.all([a.keyboard.insertText("Saturday. "), b.keyboard.insertText(" Plates!")]);
  for (const page of [a, b]) {
    await expect.poll(() => docText(page)).toContain("Saturday. Bring a rug.");
    await expect.poll(() => docText(page)).toContain("Plates!");
  }
  await settled(a);
  await settled(b);
  await shot(a, "50-collab-a");
  await shot(b, "51-collab-b");

  // Word counts agree, including the edit each received from the other.
  for (const page of [a, b]) await expect(page.locator("#note-meta")).toContainText("9 words");

  // Both see the same document, and it persisted.
  // (Compare paragraphs, not rendered text: each screen shows the *other*
  // person's caret, which isn't part of the document.)
  const paragraphs = (page) =>
    body(page).evaluate((el) =>
      [...el.querySelectorAll("p")].map((p) => p.textContent.replaceAll("\u2060", "")).join("\n"),
    );
  const textA = await paragraphs(a);
  expect(await paragraphs(b)).toBe(textA);
  await a.reload();
  await expect(body(a)).toBeVisible();
  await expect.poll(() => paragraphs(a)).toBe(textA); // same paragraphs after reload

  await ctxA.close();
  await ctxB.close();
});

test("a note written before co-editing opens with its text intact", async ({ page, request }) => {
  // Notes saved by S0 have a body but no collaborative state yet.
  await openNewNote(page);
  await typeBody(page, "Seeded once, not twice.");
  await settled(page);
  await page.reload();
  await expect(body(page)).toHaveText("Seeded once, not twice.");
  await expect(body(page).locator("p")).toHaveCount(1);
});
