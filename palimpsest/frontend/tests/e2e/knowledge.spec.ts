import { expect, test } from "@playwright/test";

test("portable export prepares asynchronously and downloads without a browser blob", async ({ page }) => {
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  await page.getByText("导出档案", { exact: true }).click();
  const prepared = page.waitForResponse(response => response.url().endsWith("/api/exports") && response.request().method() === "POST", { timeout: 5000 });
  const downloaded = page.waitForEvent("download");
  await page.getByRole("button", { name: "导出所选日期与附件" }).click();
  expect((await prepared).status()).toBe(202);
  const download = await downloaded;
  expect(download.url()).toContain("/api/palimpsest/api/exports/");
  expect(download.url()).not.toContain("blob:");
  expect(await download.failure()).toBeNull();
  const partial = await page.request.get(download.url(), { headers: { Range: "bytes=0-15" } });
  expect(partial.status()).toBe(206);
  expect((await partial.body()).length).toBe(16);
  await expect(page.getByRole("link", { name: "下载已准备的档案" })).toBeVisible();
});

test("large annual reviews remain readable in complete expandable batches", async ({ page }) => {
  await page.route("**/api/palimpsest/api/review/2026", async route => {
    const response = await route.fetch();
    const review = await response.json();
    review.claims = Array.from({ length: 5413 }, (_, index) => ({
      ...review.claims[0], id: index + 10000, statement: `完整原话编号${index}：没有删除任何记录。`
    }));
    await route.fulfill({ response, json: review });
  });
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  await page.getByRole("button", { name: "知识与回顾", exact: true }).click();
  await page.getByRole("button", { name: "年度回顾", exact: true }).click();
  await expect(page.locator(".claim-entry")).toHaveCount(50);
  await expect(page.getByLabel("演变与回顾")).toContainText("50 / 5413");
  await page.getByRole("button", { name: "继续阅读后50条原话", exact: true }).click();
  await expect(page.locator(".claim-entry")).toHaveCount(100);
  await expect(page.getByLabel("演变与回顾")).toContainText("完整原话编号99");
  await page.getByLabel("问一问自己的档案").fill("日志和散文应该分开吗？");
  await page.getByRole("button", { name: "月度回顾", exact: true }).click();
  await expect(page.getByLabel("演变与回顾")).toContainText("月度回顾");
  await expect(page.getByRole("button", { name: "继续阅读后50条原话", exact: true })).toHaveCount(0);
});

test("long project names cannot push review controls beyond the viewport", async ({ page }) => {
  await page.route("**/api/palimpsest/api/knowledge", async route => {
    const response = await route.fetch();
    const graph = await response.json();
    graph.projects.push({ id: 99999, name: "VeryLongActualSourceDirectoryName".repeat(12) });
    await route.fulfill({ response, json: graph });
  });
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  await page.getByRole("button", { name: "知识与回顾", exact: true }).click();
  await expect(page.getByLabel("知识与回顾")).toContainText("VeryLongActualSourceDirectoryName");
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth + 1)).toBe(true);
  await page.getByRole("button", { name: "年度回顾", exact: true }).click();
  await expect(page.getByLabel("演变与回顾")).toContainText("年度回顾");
});

test("cited reading, history, knowledge, reviews and portable download", async ({ page }) => {
  await page.goto("/");
  await page.getByLabel("访问口令").fill("fixture-access");
  await page.getByRole("button", { name: "翻开留白" }).click();
  await expect(page.getByLabel("日记阅读页")).toBeVisible();
  await page.locator(".citation").first().click();
  await expect(page.getByLabel("来源与日记")).toContainText("哈希");
  await page.getByTitle("关闭原始记录").click();
  await page.getByText("版本历史 · 原稿始终保留").click();
  await expect(page.getByLabel("历史版本").locator("option")).not.toHaveCount(1);
  await page.getByRole("button", { name: "知识与回顾", exact: true }).click();
  await expect(page.getByLabel("知识与回顾")).toContainText("本地语义索引");
  await page.getByRole("button", { name: "月度回顾", exact: true }).click();
  await expect(page.getByLabel("演变与回顾")).toContainText("留白");
  await page.getByRole("button", { name: "年度回顾", exact: true }).click();
  await expect(page.getByLabel("演变与回顾")).toContainText("2026");
  await page.getByLabel("问一问自己的档案").fill("留白日记是什么？");
  await page.getByRole("button", { name: "从原话中寻找答案" }).click();
  await expect(page.getByLabel("引用问答")).toContainText("查看原话");
  await page.getByText("导出档案", { exact: true }).click();
  const downloaded = page.waitForEvent("download");
  await page.getByRole("button", { name: "导出所选日期与附件" }).click();
  const download = await downloaded;
  expect(download.suggestedFilename()).toMatch(/\.zip$/);
  expect(await download.failure()).toBeNull();
});
