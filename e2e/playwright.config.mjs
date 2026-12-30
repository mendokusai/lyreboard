import { defineConfig, devices } from "@playwright/test";

const PORT = 4100;

export default defineConfig({
  testDir: "./tests",
  globalSetup: "./global-setup.mjs",
  fullyParallel: false,
  workers: 1, // one shared server + DB: tests must not interleave
  retries: process.env.CI ? 1 : 0,
  reporter: [["list"], ["html", { open: "never", outputFolder: "report" }]],
  use: {
    baseURL: `http://127.0.0.1:${PORT}`,
    // Every test starts signed in as the owner, on a this-season "Match
    // phone" theme choice (see global-setup.mjs).
    storageState: "./.auth/owner.json",
    ...devices["Pixel 7"],
    trace: "retain-on-failure",
  },
  projects: [{ name: "pixel7", use: { ...devices["Pixel 7"], storageState: "./.auth/owner.json" } }],
  webServer: {
    cwd: "..",
    command:
      "mix do ecto.drop --quiet --force-drop + ecto.create --quiet + ecto.migrate --quiet + assets.build + phx.server",
    env: {
      MIX_ENV: "dev",
      PORT: String(PORT),
      DATABASE_PATH: "_build/e2e.db",
      LYREBOARD_FAKE_COMPANION: "1", // deterministic stand-in for Claude
      LYREBOARD_HOLIDAY: "on", // in season, so the holiday theme is on offer
      LYREBOARD_DEV_LOGIN: "1", // lets global-setup sign in as the owner
    },
    url: `http://127.0.0.1:${PORT}`,
    timeout: 180_000,
    reuseExistingServer: !process.env.CI,
  },
});
