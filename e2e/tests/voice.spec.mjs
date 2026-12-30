import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled, fromMenu } from "./helpers.mjs";
import { shot } from "./shot.mjs";

// (the e2e server's fake transcriber always hears the same shopping list)
const HEARD = "Shopping list. We need eggs, sourdough and bin bags.";

// A microphone for the test: a quiet tone from Web Audio, recorded for real
// by MediaRecorder (headless Chrome's fake capture device can hang on macOS).
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const tone = ctx.createOscillator();
      const out = ctx.createMediaStreamDestination();
      tone.connect(out);
      tone.start();
      return out.stream;
    };
  });
});

test("V? records a voice note and the words land where it was", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Notes from the walk home:");
  await page.keyboard.press("Enter");
  await page.keyboard.insertText("V?");
  await page.keyboard.press("Enter");

  const chip = body(page).locator(".lyre-voice-slot");
  await expect(chip).toHaveAttribute("data-state", "recording");
  await expect(body(page).locator("p", { hasText: /^V\?$/ })).toHaveCount(0);
  await expect(chip.locator(".lyre-voice-status")).toHaveText(/0:0[1-9]/, { timeout: 5000 });
  await shot(page, "95-voice-recording");

  await chip.locator(".lyre-voice-done").click();
  await expect(body(page).locator("p", { hasText: HEARD })).toBeVisible({ timeout: 10000 });
  await expect(chip).toHaveCount(0);
  // the words sit right after the line above, where V? was
  const texts = await body(page).locator("p").allTextContents();
  expect(texts.indexOf(HEARD)).toBe(texts.indexOf("Notes from the walk home:") + 1);
  await settled(page);
});

test("Voice note from the note menu; × throws a recording away", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "Ideas.");
  await fromMenu(page, "#voice-note");
  const chip = body(page).locator(".lyre-voice-slot");
  await expect(chip).toHaveAttribute("data-state", "recording");
  await chip.locator(".lyre-voice-cancel").click();
  await expect(chip).toHaveCount(0);
  await expect(body(page).locator("p", { hasText: HEARD })).toHaveCount(0);
});
