// Saves a named screenshot for change reports, only when asked for:
//   SHOTS_DIR=s4c npx playwright test   →   e2e/screenshots/s4c/<name>.png
// Routine runs skip them: they're pictures for PRs, not assertions, and
// screenshotting an always-animating page (the holiday theme's snow, lights
// and tinsel) is the slowest, flakiest step. When taken, CSS animations are
// frozen and a stall fails after 10s instead of hanging the run.
export async function shot(page, name) {
  const dir = process.env.SHOTS_DIR;
  if (!dir) return;
  await page.screenshot({
    path: `screenshots/${dir}/${name}.png`,
    fullPage: false,
    animations: "disabled",
    caret: "hide",
    timeout: 10_000,
  });
}
