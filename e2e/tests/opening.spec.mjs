import { test, expect } from "@playwright/test";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

const TEXT = "First paragraph of the note.\n\nSecond paragraph here.\n\nThird one to finish.";

// A phone on mobile data: every message from the server on the collaboration
// socket arrives 600ms late.
async function slowCollab(page) {
  await page.routeWebSocket(/\/socket\/websocket/, (ws) => {
    const server = ws.connectToServer();
    ws.onMessage((m) => server.send(m));
    server.onMessage((m) => setTimeout(() => ws.send(m), 600));
  });
}

async function recordOpening(page) {
  await page.evaluate(() => {
    window.__frames = [];
    const t0 = performance.now();
    const snap = () => {
      const b = document.querySelector("#note-body");
      if (b) {
        const visible = [...b.querySelectorAll(".lyre-prose")].filter((el) => el.offsetParent !== null);
        window.__frames.push({
          t: Math.round(performance.now() - t0),
          text: visible.map((el) => el.innerText).join(" ").replace(/\s+/g, " ").trim(),
        });
      }
      if (performance.now() - t0 < 3000) requestAnimationFrame(snap);
    };
    requestAnimationFrame(snap);
  });
}

test("opening a note never flashes blank, even on a slow connection", async ({ page }) => {
  await openNewNote(page);
  await page.locator("#note-title").fill("Opening");
  await typeBody(page, TEXT);
  await settled(page);
  const url = page.url();

  await slowCollab(page);
  await page.goto("/");
  await page.waitForSelector("[data-phx-main].phx-connected");
  await recordOpening(page);
  await page.locator("#notes a").first().click();
  await page.waitForURL(url);
  await page.waitForTimeout(400);
  await shot(page, "95-opening-waiting");
  await expect(body(page)).toBeVisible({ timeout: 6000 }); // the live editor arrives
  await expect(body(page)).toContainText("Third one to finish.");

  const frames = await page.evaluate(() => window.__frames);
  const blank = frames.filter((f) => f.text === "");
  expect(blank, `blank frames: ${JSON.stringify(blank.slice(0, 3))}`).toEqual([]);
  expect(frames.length).toBeGreaterThan(10);
});

test("the editor works as soon as it appears", async ({ page }) => {
  await openNewNote(page);
  await typeBody(page, "typed straight away");
  await settled(page);
  await page.reload();
  await expect(body(page)).toHaveText("typed straight away");
  await body(page).click();
  await page.keyboard.press("End");
  await page.keyboard.insertText(", and again");
  await settled(page);
  await page.reload();
  await expect(body(page)).toHaveText("typed straight away, and again");
});
