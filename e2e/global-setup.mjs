// Sign in once as the owner (through the dev-only login the e2e server
// enables) and save that session, with the theme on a this-season "Match
// phone" choice, for every test to start from.
import { chromium } from "@playwright/test";
import { mkdirSync } from "node:fs";

export const STATE = new URL("./.auth/owner.json", import.meta.url).pathname;

export default async function globalSetup(config) {
  const { baseURL } = config.projects[0].use;
  const now = new Date();
  const season = String(now.getMonth() === 0 ? now.getFullYear() - 1 : now.getFullYear());

  mkdirSync(new URL("./.auth/", import.meta.url).pathname, { recursive: true });
  const browser = await chromium.launch();
  const page = await browser.newPage({ baseURL });
  const res = await page.goto("/dev/login");
  if (!res.ok()) throw new Error(`dev login failed (${res.status()}); is LYREBOARD_DEV_LOGIN=1 set?`);
  await page.evaluate((season) => {
    localStorage.setItem("lyreboard:timber", "system");
    localStorage.setItem("lyreboard:timber-season", season);
  }, season);
  await page.context().storageState({ path: STATE });
  await browser.close();
}
