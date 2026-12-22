import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";
import { buildInjectedScript } from "../engine/injector.mjs";
import { parseEtime } from "../engine/launcher.mjs";
import { isTargetInjectable } from "../engine/server.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");
const baseDict = JSON.parse(fs.readFileSync(path.join(ROOT, "dict/base.json"), "utf-8"));
const patterns = JSON.parse(fs.readFileSync(path.join(ROOT, "dict/patterns.json"), "utf-8"));

function createMockDom() {
  class MockNode {
    constructor(nodeType) {
      this.nodeType = nodeType;
      this.parentElement = null;
      this.childNodes = [];
      this.isConnected = true;
    }
  }

  class MockText extends MockNode {
    constructor(val) {
      super(3);
      this.nodeValue = val;
    }
  }

  class MockElement extends MockNode {
    constructor(tag, attrs = {}) {
      super(1);
      this.tagName = tag.toUpperCase();
      this.attrs = new Map(Object.entries(attrs));
      this.isContentEditable = attrs.contenteditable === "true";
    }
    appendChild(child) {
      child.parentElement = this;
      this.childNodes.push(child);
      return child;
    }
    hasAttribute(k) { return this.attrs.has(k); }
    getAttribute(k) { return this.attrs.get(k) ?? null; }
    setAttribute(k, v) { this.attrs.set(k, String(v)); }

    matchSingle(p) {
      // 支持复合选择器如 div.leading-relaxed.select-text 或 [data-testid='x']
      const tokens = p.match(/(\[[^\]]+\]|\.[A-Za-z0-9_-]+|[A-Za-z0-9_-]+)/g) || [];
      const clsList = (this.attrs.get("class") || "").split(/\s+/).filter(Boolean);
      for (const tok of tokens) {
        if (tok.startsWith(".")) {
          if (!clsList.includes(tok.slice(1))) return false;
        } else if (tok.startsWith("[")) {
          const m = tok.match(/^\[([A-Za-z0-9_-]+)(?:(\*?=)['"]?([^'"\]]+)['"]?)?\]$/);
          if (!m) return false;
          const [, attr, op, val] = m;
          const actual = this.attrs.get(attr);
          if (!op) {
            if (!this.attrs.has(attr)) return false;
          } else if (op === "=") {
            if (actual !== val) return false;
          } else if (op === "*=") {
            if (!actual || !actual.includes(val)) return false;
          }
        } else {
          if (tok.toUpperCase() !== this.tagName) return false;
        }
      }
      return tokens.length > 0;
    }

    matches(sel) {
      for (const rawPart of sel.split(",")) {
        const part = rawPart.trim();
        if (!part) continue;
        // 支持简单后代选择器 "A B"
        const segments = part.split(/\s+/);
        if (segments.length === 1) {
          if (this.matchSingle(segments[0])) return true;
        } else if (segments.length === 2) {
          if (this.matchSingle(segments[1])) {
            let anc = this.parentElement;
            while (anc) {
              if (anc.matchSingle && anc.matchSingle(segments[0])) return true;
              anc = anc.parentElement;
            }
          }
        }
      }
      return false;
    }

    closest(sel) {
      let cur = this;
      while (cur) {
        if (cur.matches && cur.matches(sel)) return cur;
        cur = cur.parentElement;
      }
      return null;
    }
    querySelectorAll() { return []; }
  }

  const root = new MockElement("div");
  const document = {
    readyState: "complete",
    title: "测试对话 - Outside of Project - Antigravity",
    documentElement: root,
    body: root,
    createTreeWalker(start, _what, filter) {
      const stack = [];
      function collect(node) {
        for (const c of node.childNodes) {
          if (c.nodeType === 1) {
            const verdict = filter ? filter.acceptNode(c) : 1;
            if (verdict === 2) continue;
            if (verdict === 1) stack.push(c);
            collect(c);
          } else if (c.nodeType === 3) {
            stack.push(c);
          }
        }
      }
      collect(start);
      let idx = 0;
      return { nextNode: () => (idx < stack.length ? stack[idx++] : null) };
    },
    addEventListener() {},
  };

  class MockMutationObserver {
    observe() {}
    disconnect() {}
  }

  const windowObj = {
    document,
    NodeFilter: { SHOW_ELEMENT: 1, SHOW_TEXT: 4, FILTER_ACCEPT: 1, FILTER_REJECT: 2, FILTER_SKIP: 3 },
    MutationObserver: MockMutationObserver,
    requestAnimationFrame: (fn) => fn(),
  };
  windowObj.window = windowObj;

  return { root, document, MockElement, MockText, windowObj };
}

test("parseEtime 正确解析 ps 耗时格式", () => {
  assert.equal(parseEtime("00:08"), 8);
  assert.equal(parseEtime("02:15"), 135);
  assert.equal(parseEtime("01:02:03"), 3723);
  assert.equal(parseEtime("2-01:00:00"), 176400);
});

test("isTargetInjectable 严格过滤 data: 占位页与公网页面，放行本地与内置协议", () => {
  assert.equal(isTargetInjectable({ type: "page", url: "data:text/html,<html></html>", webSocketDebuggerUrl: "ws://1" }), false);
  assert.equal(isTargetInjectable({ type: "page", url: "about:blank", webSocketDebuggerUrl: "ws://1" }), false);
  assert.equal(isTargetInjectable({ type: "page", url: "devtools://devtools/bundled/inspector.html", webSocketDebuggerUrl: "ws://1" }), false);
  assert.equal(isTargetInjectable({ type: "webview", url: "https://github.com/test", webSocketDebuggerUrl: "ws://1" }), false);
  assert.equal(isTargetInjectable({ type: "page", url: "http://127.0.0.1:49888/c/abc", webSocketDebuggerUrl: "ws://1" }), true);
  assert.equal(isTargetInjectable({ type: "iframe", url: "plugin://demo/index.html", webSocketDebuggerUrl: "ws://1" }), true);
  assert.equal(isTargetInjectable({ type: "webview", url: "agy-mcp-app://panel", webSocketDebuggerUrl: "ws://1" }), true);
});

test("注入脚本 v2 全面回归：精准隔离、放行操作栏、防 React 节点复用串台、作用域时间保护与热切", () => {
  const { root, document, MockElement, MockText, windowObj } = createMockDom();

  // 1. 普通导航按钮与输入框
  const navBtn = new MockElement("button");
  const navText = new MockText("  New Conversation  ");
  navBtn.appendChild(navText);

  const promptHint = new MockElement("p");
  const promptText = new MockText("Ask anything, @ to mention, / for actions");
  promptHint.appendChild(promptText);

  // 2. 用户消息外层：气泡内容隔离，但 actions 里的 Copy 按钮与 8m ago 必须放行翻译（修复 Bug I1）
  const userMsg = new MockElement("div", { "data-testid": "user-message" });
  const userBubble = new MockElement("div", { "data-testid": "user-message-content" });
  const userText = new MockText("Settings");
  userBubble.appendChild(userText);

  const userActions = new MockElement("div", { "data-testid": "user-message-actions" });
  const copyBtn = new MockElement("button", { "aria-label": "Copy" });
  const undoBtn = new MockElement("button", { "aria-label": "Undo to this point" });
  const timeSpan = new MockElement("span");
  const timeText = new MockText("8m ago");
  timeSpan.appendChild(timeText);
  userActions.appendChild(copyBtn);
  userActions.appendChild(undoBtn);
  userActions.appendChild(timeSpan);
  userMsg.appendChild(userBubble);
  userMsg.appendChild(userActions);

  // 3. AI 回复正文隔离（修复 Bug I2），而 Worked for 16s 按钮必须翻译
  const agentResp = new MockElement("div", { "data-testid": "agent-response" });
  const workedBtn = new MockElement("button", { "data-testid": "worked-for-collapsible" });
  const workedText = new MockText("Worked for 16s");
  workedBtn.appendChild(workedText);
  const replyBody = new MockElement("div", { class: "leading-relaxed select-text" });
  const replyP = new MockElement("p");
  const replyText = new MockText("Settings");
  replyP.appendChild(replyText);
  replyBody.appendChild(replyP);
  agentResp.appendChild(workedBtn);
  agentResp.appendChild(replyBody);

  // 4. 侧边栏对话行：用户英文标题必须免疫，同行右侧状态时间 3d / now 必须翻译
  const sidebarRow = new MockElement("div", { "data-testid": "conversation-row-sidebar" });
  const convLink = new MockElement("a", { "aria-label": "Settings" });
  const convTitleSpan = new MockElement("span", { class: "truncate" });
  const convTitleText = new MockText("Settings");
  convTitleSpan.appendChild(convTitleText);
  const rowStatus = new MockElement("div", { class: "agy-row-status" });
  const rowTimeSpan = new MockElement("span");
  const rowTimeText = new MockText("3d");
  rowTimeSpan.appendChild(rowTimeText);
  rowStatus.appendChild(rowTimeSpan);
  convLink.appendChild(convTitleSpan);
  convLink.appendChild(rowStatus);
  sidebarRow.appendChild(convLink);

  // 5. 普通区域的 3d 绝不能被 status-time 规则误翻
  const normalSpan = new MockElement("span");
  const normal3dText = new MockText("3d");
  normalSpan.appendChild(normal3dText);

  // 6. React 节点复用测试目标
  const statusBadge = new MockElement("span");
  const statusText = new MockText("Running");
  statusBadge.appendChild(statusText);

  root.appendChild(navBtn);
  root.appendChild(promptHint);
  root.appendChild(userMsg);
  root.appendChild(agentResp);
  root.appendChild(sidebarRow);
  root.appendChild(normalSpan);
  root.appendChild(statusBadge);

  const script = buildInjectedScript({ dict: baseDict, patterns, enabled: true });
  vm.runInNewContext(script, windowObj);

  assert.equal(navText.nodeValue, "  新建对话  ");
  assert.equal(promptText.nodeValue, "输入任何问题，输入 @ 引用上下文，输入 / 调用命令");
  assert.equal(document.title, "测试对话 - 项目外对话 - Antigravity");

  // Bug I1 & I2 验证
  assert.equal(userText.nodeValue, "Settings");
  assert.equal(copyBtn.getAttribute("aria-label"), "复制");
  assert.equal(undoBtn.getAttribute("aria-label"), "撤销到此步骤");
  assert.equal(timeText.nodeValue, "8 分钟前");
  assert.equal(workedText.nodeValue, "已处理 16 秒");
  assert.equal(replyText.nodeValue, "Settings");

  // 侧边栏标题免疫 + 状态时间作用域验证
  assert.equal(convTitleText.nodeValue, "Settings");
  assert.equal(convLink.getAttribute("aria-label"), "Settings");
  assert.equal(rowTimeText.nodeValue, "3天");
  assert.equal(normal3dText.nodeValue, "3d");

  // React 复用 TextNode 防串台验证（修复 Bug I3）
  assert.equal(statusText.nodeValue, "运行中");
  statusText.nodeValue = "Idle"; // 模拟 React 直接覆盖原节点文本
  windowObj.__ANTIGRAVITY_ZH__.setEnabled(true);
  assert.equal(statusText.nodeValue, "空闲");

  // 0 秒切回英文全量无损还原验证
  windowObj.__ANTIGRAVITY_ZH__.setEnabled(false);
  assert.equal(navText.nodeValue, "  New Conversation  ");
  assert.equal(copyBtn.getAttribute("aria-label"), "Copy");
  assert.equal(statusText.nodeValue, "Idle");
  assert.equal(document.title, "测试对话 - Outside of Project - Antigravity");

  // 统计值实时性验证
  windowObj.__ANTIGRAVITY_ZH__.setEnabled(true);
  const stats = windowObj.__ANTIGRAVITY_ZH__.getStats();
  assert.ok(stats.translatedNodes >= 6, `expected >= 6 translated nodes, got ${stats.translatedNodes}`);
  assert.ok(stats.translatedAttrs >= 2, `expected >= 2 translated attrs, got ${stats.translatedAttrs}`);
});

test("高频互殴熔断器：同一节点 1 秒内反复被外部改回超过 4 次后自动熔断，杜绝死循环", () => {
  const { root, MockElement, MockText, windowObj } = createMockDom();
  const btn = new MockElement("button");
  const txt = new MockText("Settings");
  btn.appendChild(txt);
  root.appendChild(btn);

  const script = buildInjectedScript({ dict: baseDict, patterns, enabled: true });
  vm.runInNewContext(script, windowObj);
  assert.equal(txt.nodeValue, "设置");

  // 模拟冲突脚本连续 6 次把节点强行改回英文并触发重刷
  for (let i = 0; i < 6; i++) {
    txt.nodeValue = "Settings";
    windowObj.__ANTIGRAVITY_ZH__.setEnabled(true);
  }
  const stats = windowObj.__ANTIGRAVITY_ZH__.getStats();
  assert.equal(stats.fusedCount, 1);
  // 熔断后不再跟外部互殴，保持外部值不死循环
  assert.equal(txt.nodeValue, "Settings");
});
