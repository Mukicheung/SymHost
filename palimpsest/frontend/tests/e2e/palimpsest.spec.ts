import { expect, test } from "@playwright/test";

test.beforeEach(async ({ page }) => {
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
});

test("citation shows its full original inside the drawer even without a loaded timeline", async ({ page }) => {
  await page.route("**/api/palimpsest/api/timeline?**", async route => {
    const response = await route.fetch();
    await route.fulfill({ response, json: { ...(await response.json()), items: [], next_cursor: null } });
  });
  await page.reload();
  await expect(page.getByLabel("日记阅读页").locator(".citation").first()).toBeVisible();
  const received = page.waitForResponse(response => /\/api\/(evidence|source)\//.test(response.url()));
  await page.getByLabel("日记阅读页").locator(".citation").first().click();
  const detail = await (await received).json();
  const selected = page.getByLabel("所选原始出处");
  await expect(selected).toBeVisible();
  await expect(selected).toContainText(detail.message.content_text);
  await expect(selected).toContainText(detail.raw_event.raw_sha256);
  await expect(selected).toBeInViewport();
  await expect(page.getByLabel("消息时间线")).not.toContainText("这一天还没有可读消息");
});

test("selected draft reading does not wait for the archival timeline", async ({ page }) => {
  await page.route("**/api/palimpsest/api/timeline?**", async route => {
    await new Promise(resolve => setTimeout(resolve, 5000));
    await route.continue().catch(() => {});
  });
  const timeline = page.waitForResponse(response => response.url().includes("/api/timeline?"));
  await page.reload();
  await expect(page.getByLabel("日记阅读页")).toContainText(/(?:我把留白做成了日记入口|今天把留白做成一个本地日记入口)/, { timeout: 2500 });
  await page.getByLabel("日记阅读页").locator(".citation").first().click();
  await expect(page.getByLabel("来源与日记")).toContainText("哈希");
  await timeline;
  await expect(page.getByLabel("加载中")).toHaveCount(0);
  await expect(page.getByLabel("来源与日记")).toContainText("哈希");
});

test("loads source reading, search, edit and empty states", async ({ page }, testInfo) => {
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "留白" })).toBeVisible();
  await expect(page.getByLabel("日期与覆盖状态")).toContainText("覆盖");
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  await expect(page.getByRole("heading", { name: "2026-09-15" }).first()).toBeVisible();
  await expect(page.getByRole("button", { name: "日记" })).toHaveAttribute("aria-pressed", "true");
  await expect(page.getByRole("button", { name: "日志", exact: true })).toBeVisible();
  await expect(page.getByLabel("消息时间线")).toBeHidden();
  await page.screenshot({
    path: `../data/reports/playwright-${testInfo.project.name}.png`,
    fullPage: true
  });

  await page.getByRole("button", { name: "日志", exact: true }).click();
  await expect(page.getByRole("button", { name: "日志", exact: true })).toHaveAttribute("aria-pressed", "true");
  await expect(page.getByLabel("日志阅读页")).toContainText("确定性日志");
  await page.screenshot({
    path: `../data/reports/playwright-log-${testInfo.project.name}.png`
  });

  await page.getByRole("button", { name: "日记" }).click();
  await expect(page.getByRole("button", { name: "日记" })).toHaveAttribute("aria-pressed", "true");
  await expect(page.getByLabel("日记阅读页")).toBeVisible();

  await page.getByRole("button", { name: "动效 关" }).click();
  await expect(page.locator("body")).toHaveAttribute("data-motion", "off");
  await page.screenshot({
    path: `../data/reports/playwright-reduced-motion-${testInfo.project.name}.png`,
    fullPage: true
  });

  await page.getByRole("button", { name: "查看原始记录" }).click();
  await expect(page.getByLabel("消息时间线")).toBeVisible();

  await page.getByLabel("搜索本地证据").fill("unlikely-palimpstest-empty-state");
  await expect(page.getByText("没有匹配结果")).toBeVisible();

  await page.getByLabel("搜索本地证据").fill("留白");
  await expect(page.getByLabel("消息时间线").locator("article").first()).toBeVisible();
  await page.getByRole("button", { name: "来源" }).first().click();
  await expect(page.getByLabel("来源与日记")).toContainText("哈希");

  const editor = page.getByLabel("日记草稿编辑");
  if (!(await editor.inputValue()).includes("不是文学性 AI 日记")) {
    await page.getByRole("button", { name: "生成摘录" }).click();
    await expect(editor).toHaveValue(/不是文学性 AI 日记/);
  }
  await editor.fill("# Playwright edit state\n\n本地编辑态验证。");

  await page.screenshot({
    path: `../data/reports/playwright-source-${testInfo.project.name}.png`,
    fullPage: true
  });
});

test("offline opt-in keeps cached day readable", async ({ page, context }, testInfo) => {
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "留白" })).toBeVisible();
  await page.evaluate(() => navigator.serviceWorker.ready);
  await page.reload();
  await expect(page.getByRole("heading", { name: "2026-09-15" }).first()).toBeVisible();
  await page.getByRole("button", { name: "允许离线保存" }).click();
  await expect(page.getByText(/离线已保存/)).toBeVisible();
  await page.getByRole("button", { name: "日志", exact: true }).click();
  await expect(page.getByLabel("日志阅读页")).toContainText("确定性日志");

  await context.setOffline(true);
  await page.reload();
  await expect(page.locator(".offline-line").getByText("离线", { exact: true })).toBeVisible();
  await expect(page.getByLabel("日志阅读页")).toContainText("确定性日志");
  await page.locator(".citation").first().click();
  await expect(page.getByLabel("来源与日记")).toContainText("哈希");
  await page.getByTitle("关闭原始记录").click();
  await page.screenshot({
    path: `../data/reports/playwright-offline-${testInfo.project.name}.png`
  });
  await context.setOffline(false);
});
