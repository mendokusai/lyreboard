// Records the S1 demo: two people typing into one note. Not a test of its own
// (collab.spec covers behaviour); run with DEMO=1 to regenerate the GIF.
import { test, expect, devices } from "@playwright/test";
import { body, connected, openNewNote } from "./helpers.mjs";

test.skip(!process.env.DEMO, "demo recording only");

const { viewport } = devices["Pixel 7"];

test("demo: two people, one note", async ({ browser }) => {
  const make = (dir) =>
    browser.newContext({ ...devices["Pixel 7"], recordVideo: { dir, size: viewport } });
  const ctxA = await make("videos/demo-a");
  const ctxB = await make("videos/demo-b");
  const a = await ctxA.newPage();
  const b = await ctxB.newPage();

  await openNewNote(a);
  await b.goto(a.url());
  await connected(b);
  await expect(body(b)).toBeVisible();

  await a.locator("#note-title").pressSequentially("Picnic", { delay: 90 });
  await body(a).click();
  await a.keyboard.type("Saturday at the falls. Bring a rug.", { delay: 55 });
  await expect(body(b)).toContainText("Bring a rug.");

  await body(b).locator("p").last().click();
  await b.keyboard.press("End");
  await b.keyboard.press("Enter");
  await b.keyboard.type("I'll make the lyrebird cake!", { delay: 55 });

  await body(a).locator("p").last().click();
  await a.keyboard.press("End");
  await a.keyboard.press("Enter");
  // Both typing at once.
  await Promise.all([
    a.keyboard.type("Thermos of tea", { delay: 70 }),
    (async () => {
      await b.waitForTimeout(250);
      await body(b).locator("p").first().click();
      await b.keyboard.press("End");
      await b.keyboard.type(" And plates.", { delay: 70 });
    })(),
  ]);
  await a.waitForTimeout(1500);
  await ctxA.close();
  await ctxB.close();
});
