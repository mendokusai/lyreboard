import { test, expect, devices } from "@playwright/test";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { body, openNewNote, typeBody } from "./helpers.mjs";

// Every limit warning, as people see it. Fakes today's usage in the e2e
// database only, and cleans up after itself. SHOTS_DIR=name saves screenshots.
const DB = fileURLToPath(new URL("../../_build/e2e.db", import.meta.url));
const FEATHER = fileURLToPath(new URL("../../test/support/fixtures/feather.png", import.meta.url));
const sql = (q) => execFileSync("sqlite3", [DB, q]).toString().trim();
const today = new Date().toISOString().slice(0, 10);
import { shot } from "./shot.mjs";
const cleanup = () => {
  sql("delete from agent_calls");
  sql(`delete from agent_usage where day = '${today}'`);
};

test.beforeAll(cleanup);
test.afterAll(cleanup);
test.setTimeout(120_000);

async function demo(browser, baseURL) {
  const ctx = await browser.newContext({ ...devices["Pixel 7"], baseURL, storageState: { cookies: [], origins: [] } });
  const page = await ctx.newPage();
  await page.goto("/welcome");
  await page.locator("#try-demo button").click();
  await expect(page.locator("#demo-banner")).toBeVisible();
  const space = sql("select space from notes where space like 'demo:%' order by id desc limit 1");
  const visitor = "addr:" + space.slice(5).split(".")[0];
  return { ctx, page, visitor };
}

test("everyone's allowance: banner, Q? card, spelling toast", async ({ browser, baseURL }) => {
  const { ctx, page } = await demo(browser, baseURL);
  sql("insert into agent_calls (agent, model, scope, cost_usd, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, web_searches, inserted_at) values ('spelling','m','demo',0.6,0,0,0,0,0,strftime('%Y-%m-%dT%H:%M:%fZ','now')), ('think','m','demo',2.5,0,0,0,0,0,strftime('%Y-%m-%dT%H:%M:%fZ','now'))");
  await page.reload();
  await expect(page.locator("#reduced-banner")).toContainText("Features reduced due to popularity");
  await shot(page, "1-everyone-banner");

  await openNewNote(page);
  await typeBody(page, "Bird notes from the walk.");
  await page.keyboard.press("Enter");
  await page.keyboard.insertText("Q? what does a lyrebird eat");
  await page.keyboard.press("Enter");
  const card = page.locator(".lyre-margin", { hasText: "Sorry friend" });
  await expect(card).toBeVisible({ timeout: 15000 });
  await card.scrollIntoViewIfNeeded();
  await shot(page, "2-everyone-q-card");

  await page.keyboard.insertText("Teh birds were singing in teh garden this morning.");
  await page.keyboard.press("Enter");
  await expect(page.locator(".lyre-toast")).toBeVisible({ timeout: 15000 });
  await shot(page, "3-spelling-toast");
  await ctx.close();
  sql("delete from agent_calls");
});

test("a visitor's own share: banner, picture toast, new sandbox refused", async ({ browser, baseURL }) => {
  const { ctx, page, visitor } = await demo(browser, baseURL);
  sql(`insert into agent_usage (day, scope, agent, count) values ('${today}','${visitor}','research',3), ('${today}','${visitor}','image',15)`);
  await page.reload();
  await expect(page.locator("#reduced-banner")).toContainText("You've used today's share");
  await shot(page, "4-yours-banner");

  await openNewNote(page);
  await typeBody(page, "Trying to add a picture.");
  await page.locator("#image-input").setInputFiles(FEATHER);
  await expect(page.locator(".lyre-toast", { hasText: "share" })).toBeVisible({ timeout: 15000 });
  await shot(page, "5-picture-toast");

  sql(`insert into agent_usage (day, scope, agent, count) values ('${today}','${visitor}','sandbox',6) on conflict(day, scope, agent) do update set count = 6`);
  const fresh = await browser.newContext({ ...devices["Pixel 7"], baseURL, storageState: { cookies: [], origins: [] } });
  const p2 = await fresh.newPage();
  await p2.goto("/welcome");
  await p2.locator("#try-demo button").click();
  await expect(p2.locator("#flash-group")).toContainText("share", { timeout: 10000 });
  await shot(p2, "6-sandbox-refused");
  await fresh.close();
  await ctx.close();
});

test("the owner's seatbelt banner", async ({ page }) => {
  sql("insert into agent_calls (agent, model, scope, cost_usd, input_tokens, output_tokens, cache_read_tokens, cache_write_tokens, web_searches, inserted_at) values ('think','m','owner',5.5,0,0,0,0,0,strftime('%Y-%m-%dT%H:%M:%fZ','now'))");
  await page.goto("/");
  await expect(page.locator("#reduced-banner")).toContainText("Agents paused");
  await shot(page, "7-owner-seatbelt");
});
