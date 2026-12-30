import { test, expect } from "@playwright/test";
import { body, openNewNote, settled } from "./helpers.mjs";
import { shot } from "./shot.mjs";

test("code blocks: ``` starts one, Tab indents, Shift-Tab outdents, and it's highlighted", async ({ page }) => {
  await openNewNote(page);
  await body(page).click();
  await page.keyboard.type("```js ");
  const code = body(page).locator("pre.lyre-code");
  await expect(code).toHaveCount(1);

  await page.keyboard.type("function add(a, b) {");
  await page.keyboard.press("Enter");
  await page.keyboard.press("Tab");
  await page.keyboard.type("return a + b // sum");
  await page.keyboard.press("Enter");
  await page.keyboard.type("}");
  await expect(code).toHaveText("function add(a, b) {\n  return a + b // sum\n}");
  await expect(code.locator(".hljs-keyword").first()).toHaveText("function");
  await expect(code.locator(".hljs-comment")).toHaveText("// sum");
  await expect(page.locator("#note-title")).not.toBeFocused(); // Tab stayed in the code
  await shot(page, "68-code-block");

  // Shift-Tab on the indented line takes the indent back out
  await code.getByText("return").click();
  await page.keyboard.press("Shift+Tab");
  await expect(code).toHaveText("function add(a, b) {\nreturn a + b // sum\n}");
  await settled(page);
});

test("outside code, Tab doesn't add spaces to a paragraph", async ({ page }) => {
  await openNewNote(page);
  await body(page).click();
  await page.keyboard.type("plain");
  await page.keyboard.press("Tab");
  await expect(body(page).locator("p").first()).toHaveText("plain");
});
