import fs from "node:fs";
import path from "node:path";
import os from "node:os";
import http from "node:http";
import { fileURLToPath } from "node:url";
import { CdpSession, listCdpTargets, getCdpVersion } from "./cdp.mjs";
import { getAntigravityProcessInfo, restartWithDebugPort, launchWithDebugPort } from "./launcher.mjs";
import { buildInjectedScript } from "./injector.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PROJECT_ROOT = path.resolve(__dirname, "..");
const DICT_DIR = path.join(PROJECT_ROOT, "dict");
const USER_CONFIG_DIR = path.join(os.homedir(), ".config", "antigravity-zh");
const USER_CUSTOM_DICT = path.join(USER_CONFIG_DIR, "custom.json");
const USER_STATE_FILE = path.join(USER_CONFIG_DIR, "state.json");
const USER_UNTRANSLATED_FILE = path.join(USER_CONFIG_DIR, "untranslated.json");
const PID_FILE = path.join(USER_CONFIG_DIR, "engine.pid");

const CDP_PORT = Number(process.env.AGY_ZH_CDP_PORT || 19222);
const API_PORT = Number(process.env.AGY_ZH_API_PORT || 18923);

fs.mkdirSync(USER_CONFIG_DIR, { recursive: true });

function readJsonSafe(filePath, fallback) {
  try {
    return JSON.parse(fs.readFileSync(filePath, "utf-8"));
  } catch {
    return fallback;
  }
}

function writeJsonSafe(filePath, data) {
  try {
    fs.writeFileSync(filePath, JSON.stringify(data, null, 2) + "\n", "utf-8");
  } catch (err) {
    console.error(`[antigravity-zh] 写入失败 ${filePath}:`, err.message);
  }
}

// 写入当前引擎 PID，退出时清理
function recordPid() {
  try { fs.writeFileSync(PID_FILE, String(process.pid), "utf-8"); } catch {}
}
function cleanupPid() {
  try {
    if (fs.existsSync(PID_FILE) && fs.readFileSync(PID_FILE, "utf-8").trim() === String(process.pid)) {
      fs.unlinkSync(PID_FILE);
    }
  } catch {}
}

if (!fs.existsSync(USER_CUSTOM_DICT)) {
  writeJsonSafe(USER_CUSTOM_DICT, {
    _comment: "在此添加或覆盖自定义翻译，例如 {\"Turbo\": \"极速自动\"}，保存后在菜单栏点击「重载词库」即可生效",
  });
}

const persistedState = readJsonSafe(USER_STATE_FILE, {
  enabled: true,
  autoTakeover: true,
});

const state = {
  enabled: persistedState.enabled !== false,
  autoTakeover: persistedState.autoTakeover !== false,
  cdpPort: CDP_PORT,
  apiPort: API_PORT,
  antigravityRunning: false,
  antigravityHasDebugPort: false,
  cdpConnected: false,
  cdpBrowser: "",
  attachedTargets: new Map(), // targetId -> { id, session, title, url, scriptId, stats }
  seenUnpatchedPids: new Set(),
  lastAutoTakeoverAt: 0,
  dictCount: 0,
  patternCount: 0,
  dictVersion: 1,
};

function saveState() {
  writeJsonSafe(USER_STATE_FILE, {
    enabled: state.enabled,
    autoTakeover: state.autoTakeover,
  });
}

function loadDictionary() {
  const base = readJsonSafe(path.join(DICT_DIR, "base.json"), {});
  const patterns = readJsonSafe(path.join(DICT_DIR, "patterns.json"), []);
  const customRaw = readJsonSafe(USER_CUSTOM_DICT, {});
  const custom = {};
  for (const [k, v] of Object.entries(customRaw)) {
    if (k.startsWith("_")) continue;
    if (typeof v === "string") custom[k] = v;
  }
  const merged = { ...base, ...custom };
  state.dictCount = Object.keys(merged).length;
  state.patternCount = Array.isArray(patterns) ? patterns.length : 0;
  return { dict: merged, patterns };
}

let cachedDict = loadDictionary();
let cachedScript = buildInjectedScript({
  ...cachedDict,
  enabled: state.enabled,
  version: `2.0.${state.dictVersion}`,
});

function rebuildScript() {
  cachedDict = loadDictionary();
  state.dictVersion++;
  cachedScript = buildInjectedScript({
    ...cachedDict,
    enabled: state.enabled,
    version: `2.0.${state.dictVersion}`,
  });
}

/**
 * 严格判定目标是否为 Antigravity 自身界面（彻底排除 data: 占位页、devtools、公网浏览页）
 */
export function isTargetInjectable(t) {
  if (!t || !t.webSocketDebuggerUrl) return false;
  if (t.type !== "page" && t.type !== "webview" && t.type !== "iframe") return false;
  const url = t.url || "";
  if (!url) return false;
  if (url.startsWith("data:") || url.startsWith("about:") || url.startsWith("devtools://")) {
    return false;
  }
  if (/^https?:\/\/(127\.0\.0\.1|localhost)(:\d+)?(\/|$)/i.test(url)) return true;
  if (/^(file|app|plugin|agy-[a-z0-9-]+):\/\//i.test(url)) return true;
  return false;
}

async function registerOnNewDocument(entry) {
  if (!entry.session?.connected) return;
  if (entry.scriptId) {
    await entry.session
      .send("Page.removeScriptToEvaluateOnNewDocument", { identifier: entry.scriptId })
      .catch(() => {});
    entry.scriptId = null;
  }
  const res = await entry.session
    .send("Page.addScriptToEvaluateOnNewDocument", { source: cachedScript })
    .catch(() => null);
  if (res?.identifier) {
    entry.scriptId = res.identifier;
  }
}

async function attachTarget(target) {
  if (state.attachedTargets.has(target.id)) return;

  const entry = {
    id: target.id,
    title: target.title || "",
    url: target.url || "",
    session: null,
    scriptId: null,
    connecting: true,
    stats: null,
  };
  state.attachedTargets.set(target.id, entry);

  const session = new CdpSession(target.webSocketDebuggerUrl, {
    onClose: () => {
      state.attachedTargets.delete(target.id);
    },
    onError: () => {},
  });
  entry.session = session;

  try {
    await session.connect();
    entry.connecting = false;
    await session.send("Page.enable").catch(() => {});
    await session.send("Runtime.enable").catch(() => {});
    await registerOnNewDocument(entry);
    const evalRes = await session.send("Runtime.evaluate", {
      expression: cachedScript,
      returnByValue: true,
    });
    if (evalRes?.result?.value) {
      entry.stats = evalRes.result.value;
      if (entry.stats.title) entry.title = entry.stats.title;
    }
    console.log(`[antigravity-zh] 已接管窗口: ${entry.title || entry.url}`);
  } catch (err) {
    console.error(`[antigravity-zh] 接管窗口失败 (${entry.url}):`, err?.message || err);
    session.close();
    state.attachedTargets.delete(target.id);
  }
}

async function refreshAllStats() {
  const tasks = [];
  for (const [id, entry] of state.attachedTargets) {
    if (entry.connecting) continue;
    if (!entry.session?.connected) {
      state.attachedTargets.delete(id);
      continue;
    }
    tasks.push(
      Promise.race([
        entry.session.send("Runtime.evaluate", {
          expression: `window.__ANTIGRAVITY_ZH__ ? window.__ANTIGRAVITY_ZH__.getStats() : null`,
          returnByValue: true,
        }),
        new Promise((r) => setTimeout(() => r(null), 800)),
      ])
        .then((res) => {
          const v = res?.result?.value;
          if (v && typeof v === "object") {
            entry.stats = v;
            if (v.title) entry.title = v.title;
          }
        })
        .catch(() => {})
    );
  }
  await Promise.all(tasks);
}

async function pushToAllTargets({ reloadDict = false } = {}) {
  if (reloadDict) {
    rebuildScript();
  } else {
    // 切换中英状态时也同步更新 cachedScript，确保新打开或刷新的页面沿用最新开关状态
    cachedScript = buildInjectedScript({
      ...cachedDict,
      enabled: state.enabled,
      version: `2.0.${state.dictVersion}`,
    });
  }

  const tasks = [];
  for (const [, entry] of state.attachedTargets) {
    if (!entry.session?.connected) continue;
    tasks.push(
      (async () => {
        await registerOnNewDocument(entry);
        const expr = reloadDict
          ? cachedScript
          : `window.__ANTIGRAVITY_ZH__ ? window.__ANTIGRAVITY_ZH__.setEnabled(${JSON.stringify(state.enabled)}) : null`;
        const res = await entry.session
          .send("Runtime.evaluate", { expression: expr, returnByValue: true })
          .catch(() => null);
        if (res?.result?.value) {
          entry.stats = res.result.value;
          if (entry.stats.title) entry.title = entry.stats.title;
        }
      })()
    );
  }
  await Promise.all(tasks);
}

async function collectUntranslated() {
  const existing = new Set(readJsonSafe(USER_UNTRANSLATED_FILE, []));
  const knownLower = new Set(Object.keys(cachedDict.dict || {}).map((k) => k.toLowerCase()));
  const compiledPats = (cachedDict.patterns || []).map((p) => {
    try { return new RegExp(p.pattern, p.flags !== undefined ? p.flags : "i"); } catch { return null; }
  }).filter(Boolean);

  const isCovered = (str) => knownLower.has(str.toLowerCase()) || compiledPats.some((re) => re.test(str));
  let changed = false;

  // 清理已经被精确词典或动态正则覆盖的历史待补词条
  for (const item of Array.from(existing)) {
    if (isCovered(item)) {
      existing.delete(item);
      changed = true;
    }
  }

  for (const [, entry] of state.attachedTargets) {
    if (!entry.session?.connected) continue;
    try {
      const res = await entry.session.send("Runtime.evaluate", {
        expression: `window.__ANTIGRAVITY_ZH__ ? window.__ANTIGRAVITY_ZH__.drainUntranslated() : []`,
        returnByValue: true,
      });
      const list = res?.result?.value;
      if (Array.isArray(list)) {
        for (const item of list) {
          if (typeof item === "string" && !isCovered(item) && !existing.has(item)) {
            existing.add(item);
            changed = true;
          }
        }
      }
    } catch {}
  }

  if (changed) {
    writeJsonSafe(USER_UNTRANSLATED_FILE, Array.from(existing).sort());
  }
}

async function pollLoop() {
  const proc = await getAntigravityProcessInfo();
  state.antigravityRunning = proc.running;
  state.antigravityHasDebugPort = proc.hasDebugPort;

  const ver = await getCdpVersion(CDP_PORT);
  if (ver) {
    state.cdpConnected = true;
    state.cdpBrowser = ver.Browser || "";
    const targets = await listCdpTargets(CDP_PORT);
    const liveIds = new Set(targets.map((t) => t.id));

    // 清理已关闭或不再合法的旧 target
    for (const [id, entry] of state.attachedTargets) {
      if (!liveIds.has(id)) {
        entry.session?.close();
        state.attachedTargets.delete(id);
      }
    }

    const attachTasks = [];
    for (const t of targets) {
      if (isTargetInjectable(t) && !state.attachedTargets.has(t.id)) {
        attachTasks.push(attachTarget(t));
      }
    }
    if (attachTasks.length > 0) {
      await Promise.all(attachTasks);
    }

    await refreshAllStats();
  } else {
    state.cdpConnected = false;
    state.cdpBrowser = "";
    for (const [, entry] of state.attachedTargets) {
      entry.session?.close();
    }
    state.attachedTargets.clear();

    // 智能冷启动自动接管：首次发现新启动且无调试端口的进程（< 30 秒），平滑接管一次，绝不打断已运行中的长对话
    const now = Date.now();
    if (
      process.env.AGY_ZH_NO_AUTO_TAKEOVER !== "1" &&
      state.autoTakeover &&
      proc.running &&
      proc.pid &&
      !proc.hasDebugPort &&
      proc.uptimeSeconds > 0 &&
      proc.uptimeSeconds < 30 &&
      !state.seenUnpatchedPids.has(proc.pid) &&
      now - state.lastAutoTakeoverAt > 20000
    ) {
      state.seenUnpatchedPids.add(proc.pid);
      state.lastAutoTakeoverAt = now;
      console.log(`[antigravity-zh] 检测到 Antigravity 冷启动 (PID ${proc.pid}) 且无调试端口，自动平滑接管...`);
      restartWithDebugPort(CDP_PORT).catch((e) => {
        console.error("[antigravity-zh] 自动接管失败:", e.message);
      });
    }
  }
}

function getStatusSnapshot() {
  let translatedNodes = 0;
  let translatedAttrs = 0;
  const windows = [];
  for (const [, e] of state.attachedTargets) {
    translatedNodes += e.stats?.translatedNodes || 0;
    translatedAttrs += e.stats?.translatedAttrs || 0;
    windows.push({ id: e.id, title: e.title, url: e.url, stats: e.stats });
  }
  return {
    enabled: state.enabled,
    autoTakeover: state.autoTakeover,
    antigravityRunning: state.antigravityRunning,
    antigravityHasDebugPort: state.antigravityHasDebugPort,
    cdpConnected: state.cdpConnected,
    cdpPort: state.cdpPort,
    cdpBrowser: state.cdpBrowser,
    attachedCount: state.attachedTargets.size,
    translatedNodes,
    translatedAttrs,
    dictCount: state.dictCount,
    patternCount: state.patternCount,
    customDictPath: USER_CUSTOM_DICT,
    untranslatedPath: USER_UNTRANSLATED_FILE,
    windows,
  };
}

function sendJson(res, code, body) {
  res.writeHead(code, { "Content-Type": "application/json; charset=utf-8" });
  res.end(JSON.stringify(body));
}

const server = http.createServer(async (req, res) => {
  const url = new URL(req.url || "/", `http://127.0.0.1:${API_PORT}`);

  if (req.method === "GET" && url.pathname === "/status") {
    if (state.cdpConnected) await refreshAllStats();
    return sendJson(res, 200, getStatusSnapshot());
  }

  if (req.method === "POST" && url.pathname === "/toggle") {
    state.enabled = !state.enabled;
    saveState();
    await pushToAllTargets({ reloadDict: false });
    return sendJson(res, 200, getStatusSnapshot());
  }

  if (req.method === "POST" && url.pathname === "/enable") {
    state.enabled = true;
    saveState();
    await pushToAllTargets({ reloadDict: false });
    return sendJson(res, 200, getStatusSnapshot());
  }

  if (req.method === "POST" && url.pathname === "/disable") {
    state.enabled = false;
    saveState();
    await pushToAllTargets({ reloadDict: false });
    return sendJson(res, 200, getStatusSnapshot());
  }

  if (req.method === "POST" && url.pathname === "/auto-takeover/toggle") {
    state.autoTakeover = !state.autoTakeover;
    saveState();
    return sendJson(res, 200, getStatusSnapshot());
  }

  if (req.method === "POST" && url.pathname === "/reload") {
    await pushToAllTargets({ reloadDict: true });
    await collectUntranslated();
    return sendJson(res, 200, getStatusSnapshot());
  }

  if (req.method === "POST" && url.pathname === "/takeover") {
    state.lastAutoTakeoverAt = Date.now();
    const proc = await getAntigravityProcessInfo();
    const result = proc.running
      ? await restartWithDebugPort(CDP_PORT)
      : await launchWithDebugPort(CDP_PORT);
    await pollLoop();
    return sendJson(res, 200, { ok: true, result, ...getStatusSnapshot() });
  }

  if (req.method === "POST" && url.pathname === "/launch") {
    await launchWithDebugPort(CDP_PORT);
    return sendJson(res, 200, { ok: true, port: CDP_PORT });
  }

  if (req.method === "POST" && url.pathname === "/shutdown") {
    sendJson(res, 200, { ok: true, message: "引擎即将退出" });
    setTimeout(() => {
      cleanupPid();
      process.exit(0);
    }, 100);
    return;
  }

  sendJson(res, 404, { error: "Not Found" });
});

server.on("error", (err) => {
  if (err.code === "EADDRINUSE") {
    console.error(`[antigravity-zh] 端口 ${API_PORT} 已被占用，说明已有引擎实例运行，当前进程退出。`);
    process.exit(0);
  }
  console.error("[antigravity-zh] HTTP 服务错误:", err);
  process.exit(1);
});

process.on("SIGTERM", () => { cleanupPid(); process.exit(0); });
process.on("SIGINT", () => { cleanupPid(); process.exit(0); });

// 仅在直接作为主入口运行时启动监听（使用 realpathSync 兼容 macOS /tmp -> /private/tmp 等软链路径）
const isMain = (() => {
  if (!process.argv[1]) return false;
  try {
    return fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url));
  } catch {
    return path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
  }
})();
if (isMain) {
  server.listen(API_PORT, "127.0.0.1", () => {
    recordPid();
    console.log(`[antigravity-zh] 引擎 v2 已启动 | API: http://127.0.0.1:${API_PORT} | CDP: ${CDP_PORT} | 词库: ${state.dictCount} 词条 + ${state.patternCount} 条动态规则`);
    pollLoop();
    setInterval(pollLoop, 2500);
    setInterval(collectUntranslated, 15000);
  });
}
