import { expect, test } from "@playwright/test";

test("offline authorization uses fixed server expiry", async ({ page }) => {
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  const session = await page.evaluate(async () => ({
    server: await (await fetch("/api/palimpsest/auth/session")).json(),
    saved: JSON.parse(localStorage.getItem("palimpsest:active-session")!)
  }));
  expect(session.saved.expires).toBe(Date.parse(session.server.expires_at));
  await page.reload();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  expect(await page.evaluate(() => JSON.parse(localStorage.getItem("palimpsest:active-session")!).expires)).toBe(session.saved.expires);
});

test("offline logout stays logged out after reconnect and revokes cookie", async ({ page, context }) => {
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  await context.setOffline(true);
  await page.getByRole("button", { name: "退出并清除本机记录" }).click();
  await expect(page.getByLabel("访问口令")).toBeVisible();
  await expect(page.getByRole("button", { name: "翻开留白" })).toBeEnabled();
  await context.setOffline(false);
  await page.reload();
  await expect(page.getByLabel("访问口令")).toBeVisible();
  await expect(page.getByRole("button", { name: "翻开留白" })).toBeEnabled();
  expect((await context.request.get("/api/palimpsest/api/days")).status()).toBe(401);
  await expect(page.getByLabel("日记阅读页")).toHaveCount(0);
});

test("anonymous proxy and wrong-Origin writes fail closed", async ({ request }) => {
  for (const path of ["/api/days", "/api/coverage", "/api/artifacts/2026-09-15", "/api/source/1", "/api/knowledge", "/api/review/2026", "/api/export", "/api/versions/2026-09-15"]) {
    expect((await request.get(`/api/palimpsest${path}`)).status()).toBe(401);
  }
  expect((await request.post("/api/palimpsest/auth/login", {
    headers: { Origin: "https://evil.invalid" }, data: { token: "fixture-access" }
  })).status()).toBe(403);
});

test("revoked online session cannot fall back to populated offline cache", async ({ page, context }) => {
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  await page.getByRole("button", { name: "允许离线保存" }).click();
  await expect(page.getByText(/离线已保存/)).toBeVisible();
  const prior = await page.evaluate(() => localStorage.getItem("palimpsest:active-session"));
  await context.clearCookies();
  await page.reload();
  await expect(page.getByLabel("访问口令")).toBeVisible();
  await expect(page.getByLabel("日记阅读页")).toHaveCount(0);
  expect(await page.evaluate(() => Object.keys(localStorage).filter(key => key.startsWith("palimpsest:")).length)).toBe(0);
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  expect(await page.evaluate(() => localStorage.getItem("palimpsest:active-session"))).not.toBe(prior);
});

test("login logout and 401 clear private content and all cache namespaces", async ({ page, context }) => {
  await page.goto("/");
  await expect(page.getByLabel("访问口令")).toBeVisible();
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  const cookies = await context.cookies();
  expect(cookies.find(cookie => cookie.name === "palimpsest_session")?.httpOnly).toBe(true);
  expect(cookies.find(cookie => cookie.name === "palimpsest_session")?.sameSite).toBe("Strict");
  await page.getByRole("button", { name: "允许离线保存" }).click();
  await expect.poll(() => page.evaluate(() => Object.keys(localStorage).filter(key => key.startsWith("palimpsest:day:")).length)).toBeGreaterThan(0);
  await page.getByRole("button", { name: "退出并清除本机记录" }).click();
  await expect(page.getByLabel("访问口令")).toBeVisible();
  await expect.poll(() => page.evaluate(() => Object.keys(localStorage).filter(key => key.startsWith("palimpsest:")).length)).toBe(0);
  await expect(page.getByLabel("日记阅读页")).toHaveCount(0);
  expect((await context.request.get("/api/palimpsest/api/days")).status()).toBe(401);
  await page.reload();
  await expect(page.getByLabel("访问口令")).toBeVisible();
});
