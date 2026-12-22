import { expect, test } from "@playwright/test";

test.beforeEach(async ({ page }) => {
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
});

test("log history shows original bodies, repair links and sources without writes", async ({ page }, testInfo) => {
  const before = await (await page.request.get("/api/palimpsest/api/diary/2026-09-15")).json();
  const writes: string[] = [];
  page.on("request", request => {
    if (request.url().includes("/api/palimpsest/") && !["GET", "HEAD"].includes(request.method())) writes.push(request.url());
  });
  await page.getByRole("button", { name: "日志", exact: true }).click();
  await page.getByText("历史日志 · 只读追溯", { exact: true }).click();
  const history = page.getByRole("region", { name: "当天历史日志" });
  await expect(history).toContainText("当前有效");
  await expect(history).toContainText("来源失效");
  await expect(history).toContainText("语义更新");
  await expect(history.locator("time").first()).toHaveAttribute("datetime", /\d{4}-/);
  await history.getByRole("button", { name: /语义更新/ }).click();
  await expect(history.getByLabel("历史日志正文")).toContainText("只是举例的旧判断");
  await expect(history).toContainText("举例、转述或否定语境");
  await expect(history).toContainText("修复记录");
  await history.scrollIntoViewIfNeeded();
  await page.screenshot({ path: `../data/reports/execution03/e2e-${testInfo.project.name}-history.png` });
  await history.getByLabel("历史日志正文").getByRole("button", { name: /查看出处/ }).click();
  await expect(page.getByLabel("所选原始出处")).toBeVisible();
  await expect(page.getByLabel("来源与日记")).toContainText("哈希");
  await page.getByTitle("关闭原始记录").click();
  await history.getByRole("button", { name: /查看替代日志/ }).click();
  await expect(history.getByLabel("历史日志版本说明")).toContainText("当前有效");
  await history.getByRole("button", { name: /来源失效/ }).click();
  await expect(history).toContainText("来源归属已修正");
  await expect(history.getByRole("button", { name: /恢复|生成|保存/ })).toHaveCount(0);
  const after = await (await page.request.get("/api/palimpsest/api/diary/2026-09-15")).json();
  expect(after).toEqual(before);
  expect(writes).toEqual([]);
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
});

test("history has an explicit retry and empty state", async ({ page }) => {
  await page.route("**/api/log-history/*", route => route.fulfill({ status: 503, body: "unavailable" }));
  await page.getByRole("button", { name: "日志", exact: true }).click();
  await page.getByText("历史日志 · 只读追溯", { exact: true }).click();
  const history = page.getByRole("region", { name: "当天历史日志" });
  await expect(history.getByRole("alert")).toContainText("读取失败");
  await page.unroute("**/api/log-history/*");
  await page.route("**/api/log-history/*", route => route.fulfill({ json: { items: [], current_draft_id: null } }));
  await history.getByRole("button", { name: "重试读取" }).click();
  await expect(history).toContainText("这一天没有历史日志");
});

test("switching day discards a pending historical response", async ({ page }) => {
  await page.route("**/api/days?**", async route => {
    const response = await route.fetch();
    const data = await response.json();
    await route.fulfill({ response, json: { ...data, items: [...data.items, { day: "2026-09-14", count: 0 }] } });
  });
  await page.reload();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  let release: () => void = () => {};
  const held = new Promise<void>(resolve => { release = resolve; });
  await page.route("**/api/log-history/2026-09-15?**", async route => {
    const response = await route.fetch();
    await held;
    await route.fulfill({ response }).catch(() => {});
  });
  await page.getByRole("button", { name: "日志", exact: true }).click();
  const requested = page.waitForRequest("**/api/log-history/2026-09-15?**");
  await page.getByText("历史日志 · 只读追溯", { exact: true }).click();
  await requested;
  await page.locator(".day-row").filter({ hasText: "2026-09-14" }).click();
  await expect(page.getByRole("region", { name: "当天历史日志" })).toHaveCount(0);
  await page.getByText("历史日志 · 只读追溯", { exact: true }).click();
  const history = page.getByRole("region", { name: "当天历史日志" });
  await expect(history).toContainText("这一天没有历史日志");
  release();
  await expect(history).toContainText("2026-09-14");
  await expect(history).not.toContainText("只是举例的旧判断");
});
