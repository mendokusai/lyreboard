import { test, expect } from "@playwright/test";
import { shot } from "./shot.mjs";
import { body, openNewNote, typeBody, settled } from "./helpers.mjs";

async function pickHoliday(page) {
  await page.goto("/");
  await page.locator("#timber-button").click();
  await page.locator("[data-timber-choice=holiday]").click();
  await expect(page.locator("html")).toHaveAttribute("data-timber", "holiday");
}

test.describe("a device that never chose a timber", () => {
  test.beforeEach(async ({ page }) => {
    await page.addInitScript(() => {
      if (sessionStorage.getItem("seeded")) return;
      sessionStorage.setItem("seeded", "1");
      localStorage.removeItem("lyreboard:timber");
      localStorage.removeItem("lyreboard:timber-season");
    });
  });

  test("gets Xmas cheer to the max by default in season", async ({ page }) => {
    await page.goto("/");
    await expect(page.locator("html")).toHaveAttribute("data-timber", "holiday");
    await page.locator("#timber-button").click();
    await expect(page.locator("[data-timber-choice=holiday]")).toContainText("Xmas cheer to the max");
  });
});

test.describe("a device that chose another timber before the season", () => {
  test.beforeEach(async ({ page }) => {
    await page.addInitScript(() => {
      if (sessionStorage.getItem("seeded")) return;
      sessionStorage.setItem("seeded", "1");
      localStorage.setItem("lyreboard:timber", "huon");
      localStorage.removeItem("lyreboard:timber-season"); // chosen before this season
    });
  });

  test("still starts the season on Xmas cheer to the max; a choice made in season sticks", async ({ page }) => {
    await page.goto("/");
    await expect(page.locator("html")).toHaveAttribute("data-timber", "holiday");

    await page.locator("#timber-button").click();
    await page.locator("[data-timber-choice=huon]").click();
    await expect(page.locator("html")).toHaveAttribute("data-timber", "huon");
    await page.reload();
    await expect(page.locator("html")).toHaveAttribute("data-timber", "huon");
  });
});

test("Holiday goes all out in the chrome: jumper, lights, Santa hat, bauble, presents, snow", async ({ page }) => {
  await openNewNote(page);
  await page.locator("#note-title").fill("Christmas lunch");
  await typeBody(page, "Pavlova, prawns and cherries.\n\nQ? how long do prawns keep in an esky");
  await settled(page);
  await pickHoliday(page);

  await expect(page.locator(".holiday-lights span").first()).toBeVisible();
  await expect(page.locator("#home-link .wordmark-hat")).toBeVisible(); // on the L, not the feather
  await expect(page.locator("#holiday-snow")).toHaveCount(1);
  await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute("content", "#17472b");
  await page.waitForTimeout(800);
  await shot(page, "90-holiday-list");

  await page.locator("#notes a").first().click();
  await expect(body(page)).toBeVisible();
  await page.waitForTimeout(800);
  await shot(page, "91-holiday-editor");

  // Survives a reload; Match phone turns it all off again.
  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("data-timber", "holiday");
  await page.goto("/");
  await page.locator("#timber-button").click();
  await page.locator("[data-timber-choice=system]").click();
  await expect(page.locator("#holiday-snow")).toHaveCount(0);
  await expect(page.locator(".holiday-lights")).toBeHidden();
  await expect(page.locator("#home-link .wordmark-hat")).toBeHidden();
});

test("the writing stays readable: no snow over the text, none at all with reduced motion", async ({ page }) => {
  await pickHoliday(page);
  const z = await page.evaluate(() => ({
    snow: getComputedStyle(document.getElementById("holiday-snow")).zIndex,
    main: getComputedStyle(document.querySelector("main")).zIndex,
  }));
  expect(Number(z.main)).toBeGreaterThan(Number(z.snow));

  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.reload();
  await expect(page.locator("#holiday-snow")).toHaveCount(0);
});

test("the odd falling feather is the lyrebird's feather, not a blob", async ({ page }) => {
  await page.addInitScript(() => { window.__lyreboardFeatherRate = 1; }); // all feathers
  await page.goto("/");
  await page.locator("#timber-button").click();
  await page.locator("[data-timber-choice=holiday]").click();
  await expect(page.locator("#holiday-snow")).toHaveCount(1);
  await page.waitForTimeout(600);
  await shot(page, "92-holiday-feathers");
});

test("in season the welcome page's examples are festive too", async ({ page, browser, baseURL }) => {
  const ctx = await browser.newContext({ baseURL, storageState: { cookies: [], origins: [] } });
  const visitor = await ctx.newPage();
  await visitor.goto("/welcome");
  await expect(visitor.locator("html")).toHaveAttribute("data-timber", "holiday");
  const look = await visitor.evaluate(() => {
    const ex = document.querySelector("#example-margin");
    return {
      yes: getComputedStyle(ex.querySelector(".lyre-margin-btn.is-primary")).backgroundImage,
      stripe: getComputedStyle(ex.querySelector(".lyre-margin"), "::before").backgroundImage,
    };
  });
  expect(look.yes).toContain("repeating-linear-gradient"); // candy-cane Yes
  expect(look.stripe).toContain("repeating-linear-gradient"); // candy-cane edge
  await visitor.locator("#examples").scrollIntoViewIfNeeded();
  await shot(visitor, "93-holiday-welcome-examples");
  await ctx.close();
});

test("the welcome page is festive in season even if this device chose another theme", async ({ page }) => {
  await page.goto("/");
  await page.locator("#timber-button").click();
  await page.locator("[data-timber-choice=huon]").click(); // chosen this season
  await expect(page.locator("html")).toHaveAttribute("data-timber", "huon");
  await page.goto("/welcome");
  await expect(page.locator("html")).toHaveAttribute("data-timber", "holiday");
  await page.goto("/");
  await expect(page.locator("html")).toHaveAttribute("data-timber", "huon"); // the choice stands elsewhere
});
