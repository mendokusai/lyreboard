import { test, expect } from "@playwright/test";
import { shot } from "./shot.mjs";
import { body } from "./helpers.mjs";

async function newNote(page) {
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("lyreboard:timber", "huon"));
  await page.goto("/");
  await page.waitForSelector("[data-phx-main].phx-connected");
  await page.locator("#new-note").click();
  await page.waitForURL(/\/notes\/\d+/);
  await page.waitForSelector("[data-phx-main].phx-connected");
  await expect(body(page)).toBeVisible();
}

test("an empty note shows readable placeholders", async ({ page }) => {
  await newNote(page);
  await expect(page.locator("#note-title")).toHaveAttribute("placeholder", "Title");
  await shot(page, "40-editor-empty");
});

test("a long title wraps instead of clipping, and Enter moves to the body", async ({ page }) => {
  await newNote(page);
  const title = page.locator("#note-title");
  await title.fill("Things to fix in the garage before the 3D printer arrives");
  const box = await title.boundingBox();
  expect(box.height).toBeGreaterThan(60); // more than one 30px line
  await title.press("Enter");
  await expect(body(page)).toBeFocused();
  await expect(title).not.toHaveValue(/\n/);
  await shot(page, "41-editor-long-title");
});

test("an invalid title shows the error in the header and under the title", async ({ page }) => {
  await newNote(page);
  await page.locator("#note-title").fill("x".repeat(201));
  await expect(page.locator("#save-pending")).toBeHidden();
  await expect(page.locator("#save-status")).toBeVisible();
  await expect(page.locator("#save-status")).toHaveText("Not saved");
  await expect(page.getByText("Titles can be up to 200 characters")).toBeVisible();
  await page.locator("#note-title").evaluate((el) => el.blur());
  await shot(page, "42-editor-error");
});

// WCAG AA: 18px body placeholder needs 4.5:1; the 30px bold title counts as large text (3:1).
test("placeholders meet contrast in every timber", async ({ page }) => {
  await newNote(page);
  for (const t of ["huon", "myrtle", "celerytop", "blackwood", "holiday"]) {
    await page.evaluate((t) => localStorage.setItem("lyreboard:timber", t), t);
    await page.reload();
    await expect(body(page)).toBeVisible();
    const [title, bodyRatio] = await page.evaluate(() => {
      const toRGBA = (css) => {
        const c = document.createElement("canvas"); c.width = c.height = 1;
        const x = c.getContext("2d"); x.fillStyle = css; x.fillRect(0, 0, 1, 1);
        const d = x.getImageData(0, 0, 1, 1).data; return [d[0], d[1], d[2], d[3] / 255];
      };
      const lum = (rgb) => rgb.map((c) => { c /= 255; return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4; })
        .reduce((s, v, i) => s + v * [0.2126, 0.7152, 0.0722][i], 0);
      const pageBg = toRGBA(getComputedStyle(document.body).backgroundColor);
      const placeholderColor = (sel) =>
        sel === "#note-title"
          ? getComputedStyle(document.querySelector(sel), "::placeholder").color
          : getComputedStyle(document.querySelector("#note-body p.is-editor-empty"), "::before").color;
      return ["#note-title", "#note-body"].map((sel) => {
        const [r, g, b, a] = toRGBA(placeholderColor(sel));
        const fg = [r, g, b].map((v, i) => v * a + pageBg[i] * (1 - a));
        const [hi, lo] = [lum(fg), lum(pageBg.slice(0, 3))].sort((x, y) => y - x);
        return (hi + 0.05) / (lo + 0.05);
      });
    });
    expect(title, `${t} title placeholder`).toBeGreaterThanOrEqual(3);
    expect(bodyRatio, `${t} body placeholder`).toBeGreaterThanOrEqual(4.5);
  }
  await page.evaluate(() => localStorage.removeItem("lyreboard:timber"));
});
