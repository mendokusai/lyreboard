import { test, expect, devices } from "@playwright/test";
import crypto from "node:crypto";
import { shot } from "./shot.mjs";

// What Claude Code does, step by step: discover, register, send the person
// to approve, exchange the code (PKCE), call tools, refresh.
test("an agent connects over OAuth: a signed-out visitor picks a demo sandbox, approves, and the agent works there", async ({ browser, request, baseURL }) => {
  const unauth = await request.post(`${baseURL}/mcp`, { data: { jsonrpc: "2.0", id: 1, method: "tools/list" } });
  expect(unauth.status()).toBe(401);
  const metaUrl = unauth.headers()["www-authenticate"].match(/resource_metadata="([^"]+)"/)[1];
  const prm = await (await request.get(metaUrl)).json();
  const as = await (await request.get(`${prm.authorization_servers[0]}/.well-known/oauth-authorization-server`)).json();

  const redirect = "http://localhost:59999/callback";
  const reg = await (await request.post(as.registration_endpoint, {
    data: { client_name: "Claude Code (e2e)", redirect_uris: [redirect], token_endpoint_auth_method: "none" },
  })).json();

  const verifier = crypto.randomBytes(32).toString("base64url");
  const challenge = crypto.createHash("sha256").update(verifier).digest("base64url");
  const authUrl = `${as.authorization_endpoint}?${new URLSearchParams({
    response_type: "code", client_id: reg.client_id, redirect_uri: redirect, code_challenge: challenge,
    code_challenge_method: "S256", state: "s1", scope: "notes", resource: prm.resource,
  })}`;

  // A stranger's browser (not signed in)
  const ctx = await browser.newContext({ ...devices["Pixel 7"], baseURL, storageState: { cookies: [], origins: [] } });
  const page = await ctx.newPage();
  // The approval redirects to the agent's local callback; read it from the
  // redirect (nothing listens on that port here).
  let landed = null;
  page.on("response", (r) => {
    if (r.status() === 302 && r.url().includes("/oauth/authorize")) landed = r.headers()["location"];
  });
  await page.goto(authUrl);
  await expect(page.locator("#oauth-signed-out")).toBeVisible();
  await page.locator("#oauth-try-demo button").click();
  await expect(page.locator("#oauth-consent")).toBeVisible();
  await expect(page.locator("#oauth-client")).toHaveText("Claude Code (e2e)");
  await expect(page.locator("#oauth-consent")).toContainText("this demo sandbox");
  await shot(page, "90-oauth-consent");
  await page.locator("#oauth-allow").click();
  await expect.poll(() => landed).not.toBeNull();
  const back = new URL(landed);
  expect(back.searchParams.get("state")).toBe("s1");
  expect(back.searchParams.get("iss")).toBe(as.issuer);

  const tokens = await (await request.post(as.token_endpoint, {
    form: { grant_type: "authorization_code", code: back.searchParams.get("code"), client_id: reg.client_id, redirect_uri: redirect, code_verifier: verifier, resource: prm.resource },
  })).json();
  const call = async (access) =>
    (await request.post(`${baseURL}/mcp`, {
      headers: { Authorization: `Bearer ${access}` },
      data: { jsonrpc: "2.0", id: 2, method: "tools/call", params: { name: "list_issues", arguments: {} } },
    })).json();
  expect((await call(tokens.access_token)).result.content[0].text).toContain("Porch light flickers");

  const refreshed = await (await request.post(as.token_endpoint, {
    form: { grant_type: "refresh_token", refresh_token: tokens.refresh_token, client_id: reg.client_id },
  })).json();
  expect((await call(refreshed.access_token)).result.isError).toBe(false);

  // The visitor sees the agent on the Agents page and can disconnect it
  // (same host as the OAuth pages: the server's own address, so the
  // visitor's cookie applies)
  await page.goto(`${as.issuer}/agents`);
  await expect(page.locator("#grants li")).toContainText("Claude Code (e2e)");
  await shot(page, "91-oauth-connected");
  await ctx.close();
});
