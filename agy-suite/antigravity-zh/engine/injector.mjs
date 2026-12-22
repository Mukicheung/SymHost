/**
 * 生成注入到 Antigravity Electron 渲染层的运行时汉化脚本（v2 深度加固版）。
 * 修复与特性：
 * - 精准隔离用户气泡、AI 思考/回复正文、代码块、编辑器、侧边栏用户对话标题与模型原名
 * - 放行用户消息工具栏（Copy / Undo / 时间）与 AI 回复工具栏（Worked for / Good/Bad response）
 * - origTextMap + appliedTextMap 双映射彻底解决 React 复用 DOM 节点导致的译文串台
 * - MutationObserver 入口级跳过隔离区，保障 AI 流式输出 0 卡顿
 * - 支持作用域限定正则（status-time），防止 3d / 2m 误翻
 * - 支持 document.title 无损翻译与 0 秒还原
 * - 实时精确统计当前 DOM 活跃译文节点数，并持续收集真实未翻译 UI 短词与属性
 */

export function buildInjectedScript({ dict, patterns, enabled = true, version = "2.2.0" }) {
  const payload = JSON.stringify({ dict, patterns, enabled, version });
  return `(() => {
  const CONFIG = ${payload};
  const GLOBAL_KEY = "__ANTIGRAVITY_ZH__";
  const RUNTIME_VERSION = 4;

  const SKIP_TAGS = new Set([
    "SCRIPT", "STYLE", "NOSCRIPT", "PRE", "CODE", "KBD", "SAMP", "VAR",
    "TEXTAREA", "SVG", "MATH", "CANVAS", "IFRAME", "OBJECT", "EMBED"
  ]);

  // 严格只隔离「正文 / 代码 / 编辑器 / 用户输入 / 模型原名」，绝不宽泛匹配包含操作按钮的外层容器
  const SKIP_ANCESTOR_SELECTOR = [
    "pre",
    "code",
    ".monaco-editor",
    ".cm-editor",
    ".xterm",
    "[contenteditable='true']",
    "[contenteditable='plaintext-only']",
    ".prose",
    ".markdown-body",
    "[data-testid='user-message-content']",
    "[data-testid='user-message-bubble']",
    "[data-testid='planner-response-text']",
    "[data-testid='model-selector-trigger-label']",
    "[data-testid='agent-response'] .select-text",
    "div.leading-relaxed.select-text",
    "[class*='code-block']",
    "[class*='CodeBlock']",
    "[class*='diff-line']",
    "[class*='DiffLine']",
    "[data-ag-zh-skip='1']"
  ].join(",");

  // 侧边栏用户对话标题（避免把用户自己起的英文对话名误翻）
  const SIDEBAR_TITLE_SELECTOR = "[data-testid='conversation-row-sidebar'] a";

  // 极短时间（5m / 1h / 2d）仅在这些状态时间容器内翻译，避免误翻 3D/2m 等正文单位
  const STATUS_TIME_SELECTOR = ".agy-row-status, [data-testid='user-message-actions'], time";

  const UI_HINT_SELECTOR = [
    "button", "a", "label", "h1", "h2", "h3", "h4", "summary", "th",
    "nav", "header", "aside", "p",
    "[role='button']", "[role='menuitem']", "[role='tab']",
    "[role='option']", "[role='heading']", "[role='dialog']",
    "[role='tooltip']", "[role='switch']", "[role='checkbox']",
    "[data-testid]", "[class*='agy-']"
  ].join(",");

  const TRANSLATABLE_ATTRS = ["placeholder", "title", "aria-label"];

  function compileRuntime(cfg) {
    const exactMap = new Map();
    const lowerMap = new Map();
    for (const [k, v] of Object.entries(cfg.dict || {})) {
      if (!k || typeof v !== "string") continue;
      exactMap.set(k, v);
      const lk = k.toLowerCase();
      if (!lowerMap.has(lk)) lowerMap.set(lk, v);
    }
    const compiledPatterns = [];
    for (const item of cfg.patterns || []) {
      try {
        compiledPatterns.push({
          re: new RegExp(item.pattern, item.flags !== undefined ? item.flags : "i"),
          replace: item.replace,
          scope: item.scope || "global",
          needsDigit: item.pattern.includes("\\\\d") || item.pattern.includes("\\d"),
        });
      } catch {}
    }
    return { exactMap, lowerMap, compiledPatterns };
  }

  function looksLikeCodeOrPath(s) {
    if (!s) return true;
    if (s.length > 200) return true;
    if (/^[0-9.,:%+\\-–—/\\s]+$/.test(s)) return true;
    if (/^(https?:\\/\\/|file:\\/\\/|ws:\\/\\/|wss:\\/\\/)/i.test(s)) return true;
    if (/^(\\/|~\\/|\\.\\/|\\.\\.\\/|[A-Za-z]:\\\\)/.test(s)) return true;
    if (/[{}\\[\\];<>\\\`]/.test(s)) return true;
    if (/^[a-zA-Z0-9_.-]+\\.(js|mjs|cjs|ts|tsx|jsx|py|go|rs|swift|json|md|yml|yaml|sh|css|html|toml|lock|txt|png|jpg|svg|pb|db)$/i.test(s)) {
      return true;
    }
    if (!/[A-Za-z]/.test(s)) return true;
    return false;
  }

  if (window[GLOBAL_KEY]) {
    if (window[GLOBAL_KEY].runtimeVersion === RUNTIME_VERSION) {
      window[GLOBAL_KEY].updateConfig(CONFIG);
      return window[GLOBAL_KEY].getStats();
    }
    // 旧版运行时热升级：先无损还原原文；若有 destroy 则彻底断开；若为早期 v1 则清空其词库并置空壳态彻底防打架
    try { window[GLOBAL_KEY].setEnabled(false); } catch {}
    try {
      if (typeof window[GLOBAL_KEY].destroy === "function") {
        window[GLOBAL_KEY].destroy();
      } else if (typeof window[GLOBAL_KEY].updateConfig === "function") {
        window[GLOBAL_KEY].updateConfig({ dict: {}, patterns: [], enabled: true, version: "retired" });
      }
    } catch {}
    try { delete window[GLOBAL_KEY]; } catch {}
  }

  const origTextMap = new WeakMap();
  const appliedTextMap = new WeakMap();
  const origAttrMap = new WeakMap();
  const appliedAttrMap = new WeakMap();
  const nodeFuseHistory = new WeakMap(); // node -> { count, windowStart }
  const fusedNodes = new WeakSet();
  const untranslated = new Set();

  let origDocTitle = null;
  let appliedDocTitle = null;
  let internalMutationDepth = 0;
  let activeTranslatedNodes = 0;
  let activeTranslatedAttrs = 0;
  let fusedCount = 0;
  let inFullRefresh = false;

  function checkCircuitBreaker(node) {
    if (fusedNodes.has(node)) return true;
    const now = Date.now();
    let rec = nodeFuseHistory.get(node);
    if (!rec || now - rec.windowStart > 1000) {
      rec = { count: 1, windowStart: now };
      nodeFuseHistory.set(node, rec);
      return false;
    }
    rec.count++;
    if (rec.count > 4) {
      fusedNodes.add(node);
      fusedCount++;
      return true;
    }
    return false;
  }

  let state = {
    enabled: Boolean(CONFIG.enabled),
    version: CONFIG.version,
    ...compileRuntime(CONFIG),
  };

  function isSidebarConversationTitle(el) {
    if (!el || !el.closest) return false;
    const link = el.closest(SIDEBAR_TITLE_SELECTOR);
    if (!link) return false;
    // 允许翻译侧边栏行内右侧时间状态与操作按钮，只跳过对话标题本身
    if (el.closest(".agy-row-status, .agy-row-actions, button")) return false;
    return true;
  }

  // 子树级严格跳过（整棵子树均为正文/代码/编辑器，可直接剪枝以保证流式输出 0 卡顿）
  function isSkippedSubtree(el) {
    if (!el || el.nodeType !== 1) return true;
    if (SKIP_TAGS.has(el.tagName)) return true;
    if (el.isContentEditable) return true;
    if (el.closest && el.closest(SKIP_ANCESTOR_SELECTOR)) return true;
    return false;
  }

  // 文本节点级跳过（额外保护侧边栏对话标题，但不剪枝 <a> 内嵌套的 .agy-row-status 和操作按钮）
  function isSkippedElement(el) {
    if (isSkippedSubtree(el)) return true;
    if (isSidebarConversationTitle(el)) return true;
    return false;
  }

  function isStatusTimeContext(el) {
    return Boolean(el && el.closest && el.closest(STATUS_TIME_SELECTOR));
  }

  function translateString(raw, allowCollect, el, isAttr = false) {
    if (!raw || typeof raw !== "string") return null;
    const match = raw.match(/^(\\s*)([\\s\\S]*?)(\\s*)$/);
    if (!match) return null;
    const [, lead, core, trail] = match;
    if (!core) return null;

    // 1. 精确命中（最高优先级）
    if (state.exactMap.has(core)) {
      return lead + state.exactMap.get(core) + trail;
    }
    const lower = core.toLowerCase();
    // 对 "now" 仅在状态时间容器里触发，避免正文误伤
    if (lower === "now" && !isStatusTimeContext(el)) {
      return null;
    }
    if (state.lowerMap.has(lower)) {
      return lead + state.lowerMap.get(lower) + trail;
    }

    if (looksLikeCodeOrPath(core)) return null;

    // 2. 动态正则规则（含 scope 作用域保护 + 数字快速短路）
    if (core.length <= 140) {
      const inStatusTime = isStatusTimeContext(el);
      const hasDigit = /\\d/.test(core);
      for (const p of state.compiledPatterns) {
        if (p.scope === "status-time" && !inStatusTime) continue;
        if (p.needsDigit && !hasDigit) continue;
        if (p.re.test(core)) {
          const out = core.replace(p.re, p.replace);
          if (out !== core) {
            return lead + out + trail;
          }
        }
      }
    }

    // 3. 收集未命中的疑似 UI 短文案（最多保留 300 条，排除对话标题和含中文文本）
    if (
      allowCollect &&
      untranslated.size < 300 &&
      core.length >= 2 &&
      core.length <= 64 &&
      !/[\\u4e00-\\u9fff]/.test(core) &&
      /^[A-Za-z0-9][A-Za-z0-9\\s\\-&/+.()':!?,@]+$/.test(core) &&
      /[A-Za-z]{2,}/.test(core) &&
      el &&
      !isSidebarConversationTitle(el) &&
      (isAttr || (el.closest && el.closest(UI_HINT_SELECTOR)))
    ) {
      untranslated.add(core);
    }

    return null;
  }

  function processTextNode(node) {
    if (!node || node.nodeType !== 3) return;
    if (fusedNodes.has(node)) return;
    const parent = node.parentElement;
    if (!parent || isSkippedElement(parent)) return;

    const current = node.nodeValue || "";
    const lastApplied = appliedTextMap.get(node);
    const isCurrentlyOurs = lastApplied !== undefined && current === lastApplied;

    if (!state.enabled) {
      if (isCurrentlyOurs && origTextMap.has(node)) {
        const orig = origTextMap.get(node);
        internalMutationDepth++;
        try {
          node.nodeValue = orig;
        } finally {
          internalMutationDepth--;
        }
        appliedTextMap.delete(node);
      }
      return;
    }

    // 如果当前文本就是我们上次写入的译文，则以保存的原文为准（用于词库热更新）；
    // 否则说明 React 写入了全新原文，直接更新原文！彻底杜绝 React 复用节点串台！
    const sourceText = isCurrentlyOurs ? (origTextMap.get(node) ?? current) : current;
    const translated = translateString(sourceText, true, parent, false);

    if (translated && translated !== current) {
      if (checkCircuitBreaker(node)) return;
      origTextMap.set(node, sourceText);
      appliedTextMap.set(node, translated);
      if (inFullRefresh || !isCurrentlyOurs) activeTranslatedNodes++;
      internalMutationDepth++;
      try {
        node.nodeValue = translated;
      } finally {
        internalMutationDepth--;
      }
    } else if (translated && translated === current && isCurrentlyOurs) {
      if (inFullRefresh) activeTranslatedNodes++;
    } else if (!translated && isCurrentlyOurs && origTextMap.has(node)) {
      // 词库热重载删除了某词条时，自动还原回原文
      const orig = origTextMap.get(node);
      internalMutationDepth++;
      try {
        node.nodeValue = orig;
      } finally {
        internalMutationDepth--;
      }
      appliedTextMap.delete(node);
      if (!inFullRefresh && activeTranslatedNodes > 0) activeTranslatedNodes--;
    }
  }

  function processElementAttrs(el) {
    if (!el || el.nodeType !== 1 || SKIP_TAGS.has(el.tagName)) return;
    if (fusedNodes.has(el)) return;
    // 侧边栏对话链接的 aria-label 是用户对话标题，绝不翻译
    if (el.tagName === "A" && el.closest && el.closest("[data-testid='conversation-row-sidebar']")) {
      return;
    }
    for (const attr of TRANSLATABLE_ATTRS) {
      if (!el.hasAttribute(attr)) continue;
      const curVal = el.getAttribute(attr) || "";
      let origMap = origAttrMap.get(el);
      let appMap = appliedAttrMap.get(el);
      const isOurs = appMap && appMap.has(attr) && appMap.get(attr) === curVal;

      if (!state.enabled) {
        if (isOurs && origMap && origMap.has(attr)) {
          internalMutationDepth++;
          try {
            el.setAttribute(attr, origMap.get(attr));
          } finally {
            internalMutationDepth--;
          }
          appMap.delete(attr);
        }
        continue;
      }

      const sourceVal = isOurs && origMap && origMap.has(attr) ? origMap.get(attr) : curVal;
      const translated = translateString(sourceVal, true, el, true);

      if (translated && translated !== curVal) {
        if (checkCircuitBreaker(el)) continue;
        if (!origMap) { origMap = new Map(); origAttrMap.set(el, origMap); }
        if (!appMap) { appMap = new Map(); appliedAttrMap.set(el, appMap); }
        origMap.set(attr, sourceVal);
        appMap.set(attr, translated);
        if (inFullRefresh || !isOurs) activeTranslatedAttrs++;
        internalMutationDepth++;
        try {
          el.setAttribute(attr, translated);
        } finally {
          internalMutationDepth--;
        }
      } else if (translated && translated === curVal && isOurs) {
        if (inFullRefresh) activeTranslatedAttrs++;
      } else if (!translated && isOurs && origMap && origMap.has(attr)) {
        internalMutationDepth++;
        try {
          el.setAttribute(attr, origMap.get(attr));
        } finally {
          internalMutationDepth--;
        }
        appMap.delete(attr);
        if (!inFullRefresh && activeTranslatedAttrs > 0) activeTranslatedAttrs--;
      }
    }
  }

  function processDocumentTitle() {
    const cur = document.title || "";
    const isOurs = appliedDocTitle !== null && cur === appliedDocTitle;
    if (!state.enabled) {
      if (isOurs && origDocTitle !== null) {
        document.title = origDocTitle;
        appliedDocTitle = null;
      }
      return;
    }
    const source = isOurs && origDocTitle !== null ? origDocTitle : cur;
    if (!source) return;
    let next = source.replace(/\\bOutside of Project\\b/g, "项目外对话");
    if (next !== cur) {
      origDocTitle = source;
      appliedDocTitle = next;
      document.title = next;
    }
  }

  function walkAndProcess(root) {
    if (!root) return;
    if (root.nodeType === 3) {
      processTextNode(root);
      return;
    }
    if (root.nodeType === 1) {
      processElementAttrs(root);
      if (isSkippedSubtree(root)) return;
    }

    const shadowRoots = [];
    const walker = document.createTreeWalker(
      root,
      NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT,
      {
        acceptNode(n) {
          if (n.nodeType === 1) {
            processElementAttrs(n);
            if (isSkippedSubtree(n)) return NodeFilter.FILTER_REJECT;
            if (n.shadowRoot) shadowRoots.push(n.shadowRoot);
            return NodeFilter.FILTER_SKIP;
          }
          return NodeFilter.FILTER_ACCEPT;
        },
      }
    );

    let current;
    while ((current = walker.nextNode())) {
      processTextNode(current);
    }

    for (const sr of shadowRoots) {
      walkAndProcess(sr);
    }
  }

  function computeLiveStats() {
    return {
      enabled: state.enabled,
      version: state.version,
      title: document.title || "",
      translatedNodes: activeTranslatedNodes,
      translatedAttrs: activeTranslatedAttrs,
      fusedCount,
      untranslatedCount: untranslated.size,
    };
  }

  let scheduled = false;
  const pendingRoots = new Set();
  const pendingTexts = new Set();
  const pendingAttrs = new Set();

  function ensureFlushScheduled() {
    if (scheduled) return;
    scheduled = true;
    const run = () => {
      scheduled = false;
      const texts = Array.from(pendingTexts);
      const attrs = Array.from(pendingAttrs);
      const roots = Array.from(pendingRoots);
      pendingTexts.clear();
      pendingAttrs.clear();
      pendingRoots.clear();

      for (const t of texts) {
        if (t && t.isConnected) processTextNode(t);
      }
      for (const el of attrs) {
        if (el && el.isConnected) processElementAttrs(el);
      }
      for (const r of roots) {
        if (r && (r === document || r.isConnected || r.host)) {
          walkAndProcess(r);
        }
      }
      processDocumentTitle();
    };
    if (typeof requestAnimationFrame === "function") {
      requestAnimationFrame(run);
    } else {
      setTimeout(run, 16);
    }
  }

  function scheduleWalk(target) {
    if (!target) return;
    // 流式输出性能护盾：若新节点位于隔离正文/代码子树，直接 O(1) 丢弃不入队
    if (target.nodeType === 1 && isSkippedSubtree(target)) return;
    if (target.nodeType === 3 && (!target.parentElement || isSkippedElement(target.parentElement))) return;
    pendingRoots.add(target);
    ensureFlushScheduled();
  }

  // 所有 DOM 变更统一异步合批处理，彻底消除同步微任务递归风暴
  const observer = new MutationObserver((mutations) => {
    if (internalMutationDepth > 0) return;
    for (const m of mutations) {
      if (m.type === "characterData") {
        const parent = m.target.parentElement;
        if (!parent || isSkippedElement(parent)) continue;
        pendingTexts.add(m.target);
        ensureFlushScheduled();
      } else if (m.type === "attributes") {
        if (m.target && m.target.nodeType === 1 && !SKIP_TAGS.has(m.target.tagName)) {
          pendingAttrs.add(m.target);
          ensureFlushScheduled();
        }
      } else if (m.type === "childList") {
        if (m.target && m.target.nodeType === 1 && isSkippedSubtree(m.target)) continue;
        for (const node of m.addedNodes) {
          scheduleWalk(node);
        }
      }
    }
  });

  function startObserver() {
    const target = document.documentElement || document.body;
    if (!target) return;
    observer.observe(target, {
      subtree: true,
      childList: true,
      characterData: true,
      attributes: true,
      attributeFilter: TRANSLATABLE_ATTRS,
    });
  }

  function fullRefresh() {
    activeTranslatedNodes = 0;
    activeTranslatedAttrs = 0;
    inFullRefresh = true;
    try {
      if (document.documentElement) {
        walkAndProcess(document.documentElement);
      }
      processDocumentTitle();
    } finally {
      inFullRefresh = false;
    }
  }

  window[GLOBAL_KEY] = {
    runtimeVersion: RUNTIME_VERSION,
    version: state.version,
    destroy() {
      try { observer.disconnect(); } catch {}
      state.enabled = false;
      fullRefresh();
    },
    setEnabled(flag) {
      state.enabled = Boolean(flag);
      fullRefresh();
      return this.getStats();
    },
    updateConfig(newCfg) {
      const compiled = compileRuntime(newCfg);
      state.exactMap = compiled.exactMap;
      state.lowerMap = compiled.lowerMap;
      state.compiledPatterns = compiled.compiledPatterns;
      if (typeof newCfg.enabled === "boolean") {
        state.enabled = newCfg.enabled;
      }
      state.version = newCfg.version || state.version;
      fullRefresh();
      return this.getStats();
    },
    getStats() {
      return computeLiveStats();
    },
    drainUntranslated() {
      const arr = Array.from(untranslated);
      untranslated.clear();
      return arr;
    },
  };

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => {
      startObserver();
      fullRefresh();
    }, { once: true });
  } else {
    startObserver();
    fullRefresh();
  }

  return window[GLOBAL_KEY].getStats();
})();`;
}
