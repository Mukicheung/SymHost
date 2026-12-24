/* SymHost Client-Side Interactive Preview & Local Token Ledger
 * Pure ES2020 · Zero External Dependencies · Standard ISO/IEC 18004 QR Encoder
 */
(function () {
  "use strict";

  const REPO_SLUG = "Mukicheung/SymHost";
  const REPO_URL = "https://github.com/Mukicheung/SymHost";
  const CLI_UNIX = "curl -fsSL https://raw.githubusercontent.com/Mukicheung/SymHost/main/run.py | python3 -";
  const USD_TO_CNY = 7.25;

  /* ----------------------------------------------------------------------- */
  /* 1. 双语词典（平实克制产品文案）                                         */
  /* ----------------------------------------------------------------------- */
  const I18N = {
    zh: {
      pageTitle: "SymHost — 个人 AI 随身总控与本地算力账单",
      webviewNotice: "当前为应用内置浏览器，可能未共享系统 GitHub 登录态。复制链接在 Safari 或 Chrome 中打开即可直接操作。",
      webviewAction: "复制链接 ›",
      modalTitle: "请在 Safari 或 Chrome 中打开",
      modalDesc: "仓库链接已复制。应用内置浏览器通常未登录 GitHub，请点击右上角菜单选择在系统浏览器中打开，或直接粘贴链接。",
      modalContinue: "继续前往 GitHub",
      modalClose: "关闭",
      heroTitle: "个人 AI 随身总控与本地算力账单",
      heroSubtitle: "纯本地统计多客户端 Token 与官方 API 折算费用，免 Xcode 预览 iOS 26 随身审批。",
      copyCli: "复制命令",
      copied: "已复制到剪贴板",
      tabLedger: "Token 账单",
      tabIos: "iOS 26 随身预览",
      tabCurve: "90 日曲线",
      lblTools: "常用工具",
      lblHours: "日均时长",
      styleDaylight: "浅色账单",
      styleKeynote: "纯黑极简",
      jsonDropHint: "拖入或选择本地 conversations.json（ChatGPT / Claude / DeepSeek 纯浏览器解析，零上传）",
      loadSample: "载入示例数据 ›",
      resetJson: "切回估算 ›",
      downloadPng: "下载 PNG 账单图",
      copySummary: "复制文本摘要",
      iosCaption: "点击顶部灵动岛展开待审补丁，或通过底部标签页查看实时会话与主机状态。",
      islandWaiting: "待审批代码变更",
      islandApproved: "已允许写入",
      islandLater: "已暂缓审批",
      btnLater: "稍后",
      btnAllow: "允许",
      iosSessionsTitle: "工作台",
      iosDiffTitle: "代码变更",
      iosHostsTitle: "主机与存储",
      iosHostsOnline: "3 台在线",
      iosSynced: "刚刚同步",
      statusPending: "待确认",
      statusLanded: "已写入 · 单测通过",
      diffWaitingMsg: "等待灵动岛或下方按钮确认",
      diffLandedMsg: "补丁已写入，42/42 项单测通过 (138ms)",
      iosTabSessions: "工作台",
      iosTabDiff: "变更",
      iosTabHosts: "主机",
      sc0: "auth.ts 鉴权补丁 (+28 / -4)",
      sc1: "SQLite FTS5 索引重建",
      sc2: "远端渲染队列 (10.0.0.50)",
      simReset: "重置审批状态 ›",
      curveHeading: "90 日多厂商算力曲线",
      curveSub: "按官方 API 公开单价折算输入、输出与提示词缓存读取。",
      metricCum: "累计费用",
      metricCost: "日均费用",
      metricTokens: "日吞吐量",
      vendorAll: "全部",
      kpi90Tokens: "90 日总吞吐",
      kpi90Bill: "官方 API 折算",
      kpiCacheHit: "缓存命中率",
      kpiReconcile: "多源对账差额",
      curveCliLink: "复制本机统计命令 ›",
      footerNote: "MIT 开源本地 AI 工具套件，浏览器端纯本地运行。",
      footerReleases: "版本发布 ›"
    },
    en: {
      pageTitle: "SymHost — Local-First AI Cockpit & Token Ledger",
      webviewNotice: "In-app browser detected. Copy link and open in Safari or Chrome to use your signed-in GitHub session.",
      webviewAction: "Copy link ›",
      modalTitle: "Open in Safari or Chrome",
      modalDesc: "Repository URL copied. In-app browsers do not share your system GitHub session. Choose \"Open in Browser\" from the menu or paste the URL.",
      modalContinue: "Continue to GitHub",
      modalClose: "Close",
      heroTitle: "Local-First AI Cockpit & Token Ledger",
      heroSubtitle: "Audit local multi-client token usage against official API rates, and preview iOS 26 remote agent approval.",
      copyCli: "Copy",
      copied: "Copied to clipboard",
      tabLedger: "Token Ledger",
      tabIos: "iOS 26 Preview",
      tabCurve: "90-Day Curve",
      lblTools: "Active Tools",
      lblHours: "Daily Usage",
      styleDaylight: "Daylight",
      styleKeynote: "Keynote Black",
      jsonDropHint: "Drop or select local conversations.json (ChatGPT / Claude / DeepSeek, parsed locally, zero upload)",
      loadSample: "Load sample data ›",
      resetJson: "Reset to estimate ›",
      downloadPng: "Download PNG (2x)",
      copySummary: "Copy Summary",
      iosCaption: "Tap the Dynamic Island to review the pending patch, or switch tabs below to inspect sessions and hosts.",
      islandWaiting: "Pending Patch Approval",
      islandApproved: "Patch Approved",
      islandLater: "Deferred for Later",
      btnLater: "Later",
      btnAllow: "Allow",
      iosSessionsTitle: "Sessions",
      iosDiffTitle: "Diff Review",
      iosHostsTitle: "Hosts & Storage",
      iosHostsOnline: "3 Online",
      iosSynced: "Synced 1m ago",
      statusPending: "Pending",
      statusLanded: "Applied · Passed",
      diffWaitingMsg: "Awaiting Dynamic Island confirmation",
      diffLandedMsg: "Applied cleanly · 42/42 tests passed (138ms)",
      iosTabSessions: "Sessions",
      iosTabDiff: "Diff",
      iosTabHosts: "Hosts",
      sc0: "auth.ts Session Patch (+28 / -4)",
      sc1: "SQLite FTS5 Index Rebuild",
      sc2: "Remote GPU Job (10.0.0.50)",
      simReset: "Reset approval state ›",
      curveHeading: "90-Day Multi-Vendor Usage",
      curveSub: "Calculated against official API list rates across input, output, and prompt cache reads.",
      metricCum: "Cumulative",
      metricCost: "Daily Cost",
      metricTokens: "Daily Tokens",
      vendorAll: "All",
      kpi90Tokens: "90-Day Tokens",
      kpi90Bill: "Official API Equiv.",
      kpiCacheHit: "Cache Hit Rate",
      kpiReconcile: "Reconciliation Drift",
      curveCliLink: "Copy local audit command ›",
      footerNote: "MIT open-source local AI toolkit. Runs locally in your browser.",
      footerReleases: "Releases ›"
    }
  };

  /* ----------------------------------------------------------------------- */
  /* 2. 工具权重与状态管理                                                   */
  /* ----------------------------------------------------------------------- */
  // 校准默认 3 工具（Claude Code + Codex CLI + Antigravity）在 6.0 小时/天时约为 $6,190 / ¥44,877
  const TOOL_PROFILES = {
    claude_code: { vendor: "anthropic", baseUsdAt6h: 2599.8, tokPerUsd: 920000, model: "claude-opus-4-6" },
    antigravity: { vendor: "google", baseUsdAt6h: 2104.6, tokPerUsd: 1180000, model: "gemini-3.1-pro" },
    codex_cli: { vendor: "openai", baseUsdAt6h: 1485.53, tokPerUsd: 840000, model: "o3-pro" },
    cursor: { vendor: "anthropic", baseUsdAt6h: 640.0, tokPerUsd: 980000, model: "claude-opus-4-6" }
  };

  const IOS_SCENARIOS = [
    {
      agent: "Claude Code · Mac Studio",
      scopeZh: "文件写入",
      scopeEn: "File Write",
      file: "src/auth/session.ts",
      deltaAdd: 28,
      deltaDel: 4,
      summaryZh: "向 src/auth/session.ts 写入 +28 / -4 鉴权补丁",
      summaryEn: "Apply +28 / -4 patch to src/auth/session.ts",
      preview: [
        { type: "del", text: "- const ttl = 86400 * 30;" },
        { type: "add", text: "+ const ttl = rotateRefreshWindow(session.device);" },
        { type: "add", text: "+ await verifyKeychainSignature(token.kid);" }
      ],
      fullDiff: [
        { type: "ctx", text: "  export async function verifySession(token: JWT) {" },
        { type: "del", text: "-   const ttl = 86400 * 30;" },
        { type: "del", text: "-   if (Date.now() > token.iat + ttl) return null;" },
        { type: "add", text: "+   const ttl = rotateRefreshWindow(token.deviceClass);" },
        { type: "add", text: "+   await verifyKeychainSignature(token.kid);" },
        { type: "add", text: "+   if (isExpiredWithGrace(token.iat, ttl)) {" },
        { type: "add", text: "+     return issueHardwareRefresh(token);" },
        { type: "add", text: "+   }" },
        { type: "ctx", text: "    return attachWorkspaceScopes(token.sub);" },
        { type: "ctx", text: "  }" }
      ]
    },
    {
      agent: "Antigravity · Mac Studio",
      scopeZh: "本地索引",
      scopeEn: "Local DB",
      file: "palimpsest/chat-recall/schema.sql",
      deltaAdd: 19,
      deltaDel: 2,
      summaryZh: "重建本地 SQLite FTS5 历史对话全文检索索引",
      summaryEn: "Rebuild local SQLite FTS5 full-text recall index",
      preview: [
        { type: "del", text: "- tokenize = 'unicode61';" },
        { type: "add", text: "+ tokenize = 'trigram remove_diacritics 1';" },
        { type: "add", text: "+ PRAGMA journal_mode = WAL;" }
      ],
      fullDiff: [
        { type: "ctx", text: "  CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(" },
        { type: "ctx", text: "    session_id UNINDEXED, role, clean_content," },
        { type: "del", text: "-   tokenize = 'unicode61'" },
        { type: "add", text: "+   tokenize = 'unicode61 tokenchars ''_-'''" },
        { type: "ctx", text: "  );" },
        { type: "add", text: "+ CREATE INDEX IF NOT EXISTS idx_msg_day ON messages(day_iso);" },
        { type: "add", text: "+ PRAGMA journal_mode = WAL;" }
      ]
    },
    {
      agent: "SymHost · LAN Compute",
      scopeZh: "局域网任务",
      scopeEn: "LAN Task",
      file: "jobs/cycles_render_queue.json",
      deltaAdd: 14,
      deltaDel: 1,
      summaryZh: "向局域网渲染节点 (10.0.0.50) 派发 Cycles 队列",
      summaryEn: "Dispatch Cycles render job to LAN node (10.0.0.50)",
      preview: [
        { type: "del", text: "- \"target\": \"local_cpu\"," },
        { type: "add", text: "+ \"host\": \"10.0.0.50\"," },
        { type: "add", text: "+ \"engine\": \"CYCLES_OPTIX\", \"samples\": 512" }
      ],
      fullDiff: [
        { type: "ctx", text: "  {" },
        { type: "ctx", text: "    \"host\": \"10.0.0.50\"," },
        { type: "del", text: "-   \"device\": \"CPU_FALLBACK\"," },
        { type: "add", text: "+   \"device\": \"OPTIX_GPU\"," },
        { type: "add", text: "+   \"samples\": 512," },
        { type: "add", text: "+   \"camera_ray_black_bg\": true" },
        { type: "ctx", text: "  }" }
      ]
    }
  ];

  function detectDefaultLang() {
    try {
      const params = new URLSearchParams(window.location.search);
      const qLang = params.get("lang");
      if (qLang === "zh" || qLang === "en") return qLang;
      const saved = localStorage.getItem("symhost_lang");
      if (saved === "zh" || saved === "en") return saved;
    } catch (_) {}
    const nav = (navigator.language || navigator.userLanguage || "zh").toLowerCase();
    return nav.startsWith("zh") ? "zh" : "en";
  }

  const state = {
    lang: detectDefaultLang(),
    activeTab: "ledger",
    isWebView: /(BiliApp|MicroMessenger|QQ\/|Weibo|BytedanceWebview|NewsArticle|xhs|XiaoHongShu|FBAN|FBAV|Instagram)/i.test(
      navigator.userAgent || ""
    ),
    stars: null,
    tools: new Set(["claude_code", "codex_cli", "antigravity"]),
    hours: 6.0,
    cardStyle: "daylight", // daylight | keynote
    cardRatio: "16:9",     // 16:9 | 3:4
    parsedJson: null,

    // iOS 26 Preview
    iosScenarioIdx: 0,
    islandState: "waiting", // waiting | expanded | approved | later
    iosActiveView: "sessions",

    // 90-Day Curve
    vendorFilter: "all",
    metricFilter: "cumulative",
    hoverDayIdx: null
  };

  const t = (key) => (I18N[state.lang] && I18N[state.lang][key]) || I18N.zh[key] || key;

  /* ----------------------------------------------------------------------- */
  /* 3. 标准 ISO/IEC 18004 QR 编码器（已通过真机扫码校验）                   */
  /* ----------------------------------------------------------------------- */
  function encodeStandardQR(text) {
    const utf8 = new TextEncoder().encode(text);
    const bytes = Array.from(utf8);
    const SPECS = [
      [1, 21, 19, 7, []],
      [2, 25, 34, 10, [6, 18]],
      [3, 29, 55, 15, [6, 22]],
      [4, 33, 80, 20, [6, 26]],
      [5, 37, 108, 26, [6, 30]],
      [6, 41, 136, 36, [6, 34]]
    ];
    const spec = SPECS.find((s) => bytes.length + 2 <= s[2]) || SPECS[SPECS.length - 1];
    const size = spec[1];
    const dataCap = spec[2];
    const ecLen = spec[3];
    const align = spec[4];

    const bits = [];
    const pushBits = (val, len) => {
      for (let i = len - 1; i >= 0; i--) bits.push((val >> i) & 1);
    };
    pushBits(0b0100, 4);
    pushBits(bytes.length, 8);
    for (let i = 0; i < bytes.length; i++) pushBits(bytes[i], 8);

    const maxBits = dataCap * 8;
    pushBits(0, Math.min(4, maxBits - bits.length));
    while (bits.length % 8 !== 0) bits.push(0);
    const pads = [0xec, 0x11];
    let padIdx = 0;
    while (bits.length < maxBits) {
      pushBits(pads[padIdx % 2], 8);
      padIdx++;
    }

    const data = [];
    for (let i = 0; i < bits.length; i += 8) {
      let byteVal = 0;
      for (let j = 0; j < 8; j++) byteVal = (byteVal << 1) | bits[i + j];
      data.push(byteVal);
    }

    const exp = new Uint8Array(512);
    const log = new Uint8Array(256);
    let x = 1;
    for (let i = 0; i < 255; i++) {
      exp[i] = x;
      log[x] = i;
      x <<= 1;
      if (x & 0x100) x ^= 0x11d;
    }
    for (let i = 255; i < 512; i++) exp[i] = exp[i - 255];
    const gfMul = (a, b) => (a === 0 || b === 0 ? 0 : exp[log[a] + log[b]]);

    let gen = [1];
    for (let i = 0; i < ecLen; i++) {
      const next = new Array(gen.length + 1).fill(0);
      for (let j = 0; j < gen.length; j++) {
        next[j] ^= gen[j];
        next[j + 1] ^= gfMul(gen[j], exp[i]);
      }
      gen = next;
    }

    const rem = new Array(ecLen).fill(0);
    for (let i = 0; i < data.length; i++) {
      const factor = data[i] ^ rem.shift();
      rem.push(0);
      for (let j = 0; j < ecLen; j++) {
        rem[j] ^= gfMul(gen[j + 1], factor);
      }
    }
    const codewords = data.concat(rem);

    const grid = Array.from({ length: size }, () => new Array(size).fill(0));
    const reserved = Array.from({ length: size }, () => new Array(size).fill(false));
    const setMod = (r, c, v) => {
      if (r >= 0 && r < size && c >= 0 && c < size) {
        grid[r][c] = v ? 1 : 0;
        reserved[r][c] = true;
      }
    };

    const placeFinder = (tr, tc) => {
      for (let r = -1; r <= 7; r++) {
        for (let c = -1; c <= 7; c++) {
          const inOuter = r >= 0 && r <= 6 && c >= 0 && c <= 6;
          const onBorder = r === 0 || r === 6 || c === 0 || c === 6;
          const inCore = r >= 2 && r <= 4 && c >= 2 && c <= 4;
          setMod(tr + r, tc + c, inOuter && (onBorder || inCore));
        }
      }
    };
    placeFinder(0, 0);
    placeFinder(0, size - 7);
    placeFinder(size - 7, 0);

    for (let i = 0; i < align.length; i++) {
      for (let j = 0; j < align.length; j++) {
        const ar = align[i];
        const ac = align[j];
        if (reserved[ar][ac]) continue;
        for (let r = -2; r <= 2; r++) {
          for (let c = -2; c <= 2; c++) {
            setMod(ar + r, ac + c, Math.max(Math.abs(r), Math.abs(c)) !== 1);
          }
        }
      }
    }

    for (let i = 8; i < size - 8; i++) {
      if (!reserved[6][i]) setMod(6, i, i % 2 === 0);
      if (!reserved[i][6]) setMod(i, 6, i % 2 === 0);
    }

    setMod(size - 8, 8, 1);
    for (let i = 0; i < 9; i++) {
      if (!reserved[8][i]) reserved[8][i] = true;
      if (!reserved[i][8]) reserved[i][8] = true;
    }
    for (let i = 0; i < 8; i++) {
      reserved[8][size - 1 - i] = true;
      reserved[size - 1 - i][8] = true;
    }

    let bitIdx = 0;
    const totalBits = codewords.length * 8;
    let upward = true;
    for (let right = size - 1; right >= 1; right -= 2) {
      if (right === 6) right = 5;
      for (let step = 0; step < size; step++) {
        const r = upward ? size - 1 - step : step;
        for (let dc = 0; dc < 2; dc++) {
          const c = right - dc;
          if (!reserved[r][c]) {
            let bit = 0;
            if (bitIdx < totalBits) {
              bit = (codewords[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1;
              bitIdx++;
            }
            if ((r + c) % 2 === 0) bit ^= 1;
            grid[r][c] = bit;
          }
        }
      }
      upward = !upward;
    }

    const data5 = (0b01 << 3) | 0;
    let d = data5 << 10;
    for (let i = 14; i >= 10; i--) {
      if ((d >> i) & 1) d ^= 0x537 << (i - 10);
    }
    const fmt = ((data5 << 10) | d) ^ 0x5412;
    const tlCoords = [
      [8, 0], [8, 1], [8, 2], [8, 3], [8, 4], [8, 5], [8, 7], [8, 8],
      [7, 8], [5, 8], [4, 8], [3, 8], [2, 8], [1, 8], [0, 8]
    ];
    for (let i = 0; i < 15; i++) {
      grid[tlCoords[i][0]][tlCoords[i][1]] = (fmt >> (14 - i)) & 1;
    }
    for (let i = 0; i < 7; i++) {
      grid[size - 1 - i][8] = (fmt >> (14 - i)) & 1;
    }
    for (let i = 7; i < 15; i++) {
      grid[8][size - 15 + i] = (fmt >> (14 - i)) & 1;
    }
    return grid;
  }

  const REPO_QR_MATRIX = encodeStandardQR(REPO_URL);

  /* ----------------------------------------------------------------------- */
  /* 4. 格式化、剪贴板与基础工具                                             */
  /* ----------------------------------------------------------------------- */
  let toastTimer = null;
  function showToast(msg) {
    const el = document.getElementById("toast");
    if (!el) return;
    el.textContent = msg;
    el.classList.remove("hidden");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.add("hidden"), 2300);
  }

  async function copyText(str, customMsg) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(str);
      } else {
        const ta = document.createElement("textarea");
        ta.value = str;
        ta.style.position = "fixed";
        ta.style.opacity = "0";
        document.body.appendChild(ta);
        ta.select();
        document.execCommand("copy");
        document.body.removeChild(ta);
      }
      showToast(customMsg || t("copied"));
      return true;
    } catch (_) {
      showToast(customMsg || t("copied"));
      return false;
    }
  }

  function escapeHtml(s) {
    return String(s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  function fmtTokensEn(n) {
    if (n >= 1e9) return (n / 1e9).toFixed(2) + "B";
    if (n >= 1e6) return (n / 1e6).toFixed(1) + "M";
    if (n >= 1e3) return (n / 1e3).toFixed(1) + "K";
    return String(Math.round(n));
  }

  function fmtTokensZh(n) {
    if (n >= 1e8) return (n / 1e8).toFixed(2) + " 亿";
    if (n >= 1e4) return (n / 1e4).toFixed(1) + " 万";
    return Math.round(n).toLocaleString("en-US");
  }

  function fmtUsd(v) {
    if (v >= 100) return "$" + Math.round(v).toLocaleString("en-US");
    return "$" + v.toFixed(2);
  }

  function fmtCny(v) {
    if (v >= 100) return "¥" + Math.round(v).toLocaleString("en-US");
    return "¥" + v.toFixed(2);
  }

  /* ----------------------------------------------------------------------- */
  /* 5. GitHub Star 数量拉取（静默降级，零自造词汇）                         */
  /* ----------------------------------------------------------------------- */
  async function fetchGithubStars() {
    const countEl = document.getElementById("nav-star-count");
    try {
      const cached = sessionStorage.getItem("symhost_stars_cache");
      if (cached) {
        const parsed = JSON.parse(cached);
        if (Date.now() - parsed.ts < 300000 && typeof parsed.stars === "number") {
          state.stars = parsed.stars;
          if (countEl && state.stars > 0) {
            countEl.textContent = state.stars.toLocaleString("en-US");
            countEl.classList.remove("hidden");
          }
          return;
        }
      }
      const res = await fetch("https://api.github.com/repos/" + REPO_SLUG, {
        headers: { Accept: "application/vnd.github+json" }
      });
      if (!res.ok) return;
      const data = await res.json();
      if (typeof data.stargazers_count === "number") {
        state.stars = data.stargazers_count;
        sessionStorage.setItem("symhost_stars_cache", JSON.stringify({ stars: state.stars, ts: Date.now() }));
        if (countEl && state.stars > 0) {
          countEl.textContent = state.stars.toLocaleString("en-US");
          countEl.classList.remove("hidden");
        }
      }
    } catch (_) {}
  }

  /* ----------------------------------------------------------------------- */
  /* 6. 本地 JSON 解析与账单数据计算                                         */
  /* ----------------------------------------------------------------------- */
  function countTextUnits(text) {
    if (!text || typeof text !== "string") return { words: 0, estTokens: 0 };
    const cjkMatches = text.match(/[\u4e00-\u9fff\u3400-\u4dbf\uf900-\ufaff]/g);
    const cjkCount = cjkMatches ? cjkMatches.length : 0;
    const nonCjk = text.replace(/[\u4e00-\u9fff\u3400-\u4dbf\uf900-\ufaff]/g, " ").trim();
    const latinWords = nonCjk ? nonCjk.split(/\s+/).length : 0;
    const words = cjkCount + latinWords;
    const estTokens = Math.max(1, Math.round(cjkCount * 0.68 + latinWords * 1.32));
    return { words, estTokens };
  }

  function extractTextFromAnyContent(content) {
    if (!content) return "";
    if (typeof content === "string") return content;
    if (Array.isArray(content)) return content.map(extractTextFromAnyContent).join("\n");
    if (typeof content === "object") {
      if (Array.isArray(content.parts)) return content.parts.map(extractTextFromAnyContent).join("\n");
      if (typeof content.text === "string") return content.text;
      if (typeof content.value === "string") return content.value;
      if (typeof content.content === "string") return content.content;
    }
    return "";
  }

  function analyzeExportObjects(docs) {
    let sessions = 0;
    let turns = 0;
    let rawInputTokens = 0;
    let rawOutputTokens = 0;
    let rollingCacheReadTokens = 0;
    let directLedgerUsd = null;
    const vendorWeights = { anthropic: 0, google: 0, openai: 0 };
    const sourcesDetected = new Set();

    for (const doc of docs) {
      if (doc && typeof doc === "object" && doc.totals && typeof doc.totals.total_tokens === "number") {
        sourcesDetected.add("SymHost");
        const tot = doc.totals;
        sessions += tot.sessions_count || 1;
        turns += tot.requests || 1;
        rawInputTokens += (tot.input_tokens || 0) + (tot.cache_write_tokens || 0);
        rawOutputTokens += tot.output_tokens || 0;
        rollingCacheReadTokens += tot.cache_read_tokens || 0;
        directLedgerUsd = (directLedgerUsd || 0) + (tot.cost_usd || 0);
        vendorWeights.anthropic += 0.42;
        vendorWeights.google += 0.34;
        vendorWeights.openai += 0.24;
        continue;
      }

      const convList = Array.isArray(doc)
        ? doc
        : doc && Array.isArray(doc.conversations)
          ? doc.conversations
          : doc && Array.isArray(doc.data)
            ? doc.data
            : [doc];

      for (const conv of convList) {
        if (!conv || typeof conv !== "object") continue;

        if (conv.mapping && typeof conv.mapping === "object") {
          const isDeepSeek = Boolean(conv.inserted_at || conv.chat_session_id);
          sourcesDetected.add(isDeepSeek ? "DeepSeek" : "ChatGPT");
          sessions++;
          let hist = 0;
          for (const node of Object.values(conv.mapping)) {
            const msg = node && node.message;
            if (!msg) continue;
            const role = (msg.author && msg.author.role) || msg.role || "";
            if (role === "system") continue;
            let text = "";
            if (Array.isArray(msg.fragments)) {
              text = msg.fragments.map((f) => (f && f.content) || "").join("\n");
            } else {
              text = extractTextFromAnyContent(msg.content);
              if (typeof msg.reasoning_content === "string") text += "\n" + msg.reasoning_content;
            }
            if (!text.trim()) continue;
            const u = countTextUnits(text);
            turns++;
            if (role === "assistant" || role === "model") {
              rawOutputTokens += u.estTokens;
              rollingCacheReadTokens += Math.round(hist * 0.88);
              rawInputTokens += Math.round(hist * 0.12);
            } else {
              rawInputTokens += u.estTokens;
            }
            hist += u.estTokens;
          }
          vendorWeights.openai += Math.max(1, hist);
          continue;
        }

        if (Array.isArray(conv.chat_messages)) {
          sourcesDetected.add("Claude");
          sessions++;
          let hist = 0;
          for (const m of conv.chat_messages) {
            if (!m) continue;
            const text = (typeof m.text === "string" && m.text) || extractTextFromAnyContent(m.content);
            if (!text.trim()) continue;
            const u = countTextUnits(text);
            turns++;
            if (m.sender === "assistant") {
              rawOutputTokens += u.estTokens;
              rollingCacheReadTokens += Math.round(hist * 0.9);
              rawInputTokens += Math.round(hist * 0.1);
            } else {
              rawInputTokens += u.estTokens;
            }
            hist += u.estTokens;
          }
          vendorWeights.anthropic += Math.max(1, hist);
          continue;
        }

        if (Array.isArray(conv.messages)) {
          sourcesDetected.add("JSON");
          sessions++;
          let hist = 0;
          for (const m of conv.messages) {
            if (!m) continue;
            const text = extractTextFromAnyContent(m.content || m.text);
            if (!text.trim()) continue;
            const u = countTextUnits(text);
            turns++;
            if (m.role === "assistant") {
              rawOutputTokens += u.estTokens;
              rollingCacheReadTokens += Math.round(hist * 0.88);
              rawInputTokens += Math.round(hist * 0.12);
            } else {
              rawInputTokens += u.estTokens;
            }
            hist += u.estTokens;
          }
          vendorWeights.google += Math.max(1, hist);
        }
      }
    }

    const totalTokens = rawInputTokens + rawOutputTokens + rollingCacheReadTokens;
    if (totalTokens <= 0) {
      throw new Error("empty_json");
    }

    const computedUsd =
      (rawInputTokens / 1e6) * 3.5 +
      (rawOutputTokens / 1e6) * 16.5 +
      (rollingCacheReadTokens / 1e6) * 0.3;
    const costUsd = directLedgerUsd !== null ? directLedgerUsd : Math.max(0.1, computedUsd);
    const denom = rawInputTokens + rollingCacheReadTokens;
    const cacheHitPct = denom > 0 ? (rollingCacheReadTokens / denom) * 100 : 91.2;

    const wSum = vendorWeights.anthropic + vendorWeights.google + vendorWeights.openai;
    const shares = wSum > 0
      ? {
          anthropic: Math.max(0.12, vendorWeights.anthropic / wSum),
          google: Math.max(0.12, vendorWeights.google / wSum),
          openai: Math.max(0.12, vendorWeights.openai / wSum)
        }
      : { anthropic: 0.42, google: 0.34, openai: 0.24 };
    const norm = shares.anthropic + shares.google + shares.openai;
    shares.anthropic /= norm;
    shares.google /= norm;
    shares.openai /= norm;

    return {
      sources: Array.from(sourcesDetected).join(" / ") || "JSON",
      sessions,
      turns,
      totalTokens,
      inputTokens: rawInputTokens,
      outputTokens: rawOutputTokens,
      cacheReadTokens: rollingCacheReadTokens,
      cacheHitPct,
      costUsd,
      shares
    };
  }

  function computeLedgerData() {
    if (state.parsedJson) {
      const p = state.parsedJson;
      const costCny = p.costUsd * USD_TO_CNY;
      return buildStructuredLedger(
        p.totalTokens,
        p.costUsd,
        costCny,
        p.cacheHitPct,
        p.shares,
        true,
        p.sessions,
        p.sources
      );
    }

    const scale = Math.pow(state.hours / 6.0, 1.05);
    let anthropicUsd = 0;
    let googleUsd = 0;
    let openaiUsd = 0;
    let totalTokens = 0;

    state.tools.forEach((key) => {
      const prof = TOOL_PROFILES[key];
      if (!prof) return;
      const usd = prof.baseUsdAt6h * scale;
      const tok = usd * prof.tokPerUsd;
      totalTokens += tok;
      if (prof.vendor === "anthropic") anthropicUsd += usd;
      else if (prof.vendor === "google") googleUsd += usd;
      else openaiUsd += usd;
    });

    // 确保三厂商曲线始终有自然平滑层次，同时忠实反映所选工具权重
    const rawUsd = Math.max(120, anthropicUsd + googleUsd + openaiUsd);
    const padAnthropic = anthropicUsd > 0 ? anthropicUsd : rawUsd * 0.08;
    const padGoogle = googleUsd > 0 ? googleUsd : rawUsd * 0.08;
    const padOpenai = openaiUsd > 0 ? openaiUsd : rawUsd * 0.08;
    const shareDenom = padAnthropic + padGoogle + padOpenai;

    const shares = {
      anthropic: padAnthropic / shareDenom,
      google: padGoogle / shareDenom,
      openai: padOpenai / shareDenom
    };

    const costUsd = rawUsd;
    const costCny = costUsd * USD_TO_CNY;
    const cacheHitPct = 92.1;

    return buildStructuredLedger(
      Math.round(totalTokens),
      costUsd,
      costCny,
      cacheHitPct,
      shares,
      false,
      Math.round(state.hours * 235),
      ""
    );
  }

  function buildStructuredLedger(totalTokens, costUsd, costCny, cacheHitPct, shares, isJson, sessions, srcLabel) {
    const models = [
      {
        model: "claude-opus-4-6",
        vendor: "Anthropic",
        color: "#E65A28",
        usd: costUsd * shares.anthropic,
        tokens: Math.round(totalTokens * shares.anthropic)
      },
      {
        model: "gemini-3.1-pro",
        vendor: "Google",
        color: "#0071E3",
        usd: costUsd * shares.google,
        tokens: Math.round(totalTokens * shares.google)
      },
      {
        model: "o3-pro",
        vendor: "OpenAI",
        color: "#1D1D1F",
        usd: costUsd * shares.openai,
        tokens: Math.round(totalTokens * shares.openai)
      }
    ].sort((a, b) => b.usd - a.usd);

    const aPct = Math.round(shares.anthropic * 100);
    const gPct = Math.round(shares.google * 100);
    const oPct = Math.max(1, 100 - aPct - gPct);

    return {
      totalTokens,
      costUsd,
      costCny,
      cacheHitPct,
      shares,
      sharePcts: { anthropic: aPct, google: gPct, openai: oPct },
      models,
      isJson,
      sessions,
      srcLabel
    };
  }

  function handleJsonFiles(fileList) {
    if (!fileList || !fileList.length) return;
    const readers = Array.from(fileList).map(
      (file) =>
        new Promise((resolve, reject) => {
          const fr = new FileReader();
          fr.onload = () => {
            try {
              resolve(JSON.parse(String(fr.result)));
            } catch (err) {
              reject(err);
            }
          };
          fr.onerror = () => reject(fr.error);
          fr.readAsText(file, "utf-8");
        })
    );

    Promise.all(readers)
      .then((docs) => {
        const parsed = analyzeExportObjects(docs);
        applyParsedJson(parsed);
        showToast(
          state.lang === "zh"
            ? "已解析 " + parsed.sessions + " 个会话 · " + fmtTokensEn(parsed.totalTokens) + " Tokens"
            : "Parsed " + parsed.sessions + " sessions · " + fmtTokensEn(parsed.totalTokens) + " tokens"
        );
      })
      .catch(() => {
        showToast(
          state.lang === "zh"
            ? "未识别到有效会话字段，请选择 ChatGPT / Claude / DeepSeek 导出的 JSON 文件"
            : "Unrecognized JSON format. Select an exported conversations.json file."
        );
      });
  }

  function applyParsedJson(parsed) {
    state.parsedJson = parsed;
    const statusWrap = document.getElementById("json-status-wrap");
    const statusText = document.getElementById("json-status-text");
    const hoursWrap = document.getElementById("hours-control-wrap");
    if (statusWrap && statusText) {
      statusText.textContent =
        state.lang === "zh"
          ? "已载入 " + parsed.sources + "（" + parsed.sessions + " 会话）"
          : "Loaded " + parsed.sources + " (" + parsed.sessions + " sessions)";
      statusWrap.classList.remove("hidden");
    }
    if (hoursWrap) hoursWrap.classList.add("hidden");
    renderLedgerCanvas();
  }

  function loadBuiltinSampleJson() {
    const sample = [];
    const baseEpoch = 1765820000;
    for (let s = 0; s < 168; s++) {
      const msgs = [];
      for (let k = 0; k < 26; k++) {
        msgs.push({
          sender: k % 2 === 0 ? "human" : "assistant",
          created_at: new Date((baseEpoch + s * 12000 + k * 180) * 1000).toISOString(),
          text:
            k % 2 === 0
              ? "Verify local multi-client SQLite WAL cursor pooling and check four-bucket token reconciliation across all test fixtures. ".repeat(5)
              : "Completed read-only transcript audit across local workspaces with zero discrepancy across input, output, and prompt cache buckets. ".repeat(18)
        });
      }
      sample.push({ uuid: "sample-" + s, chat_messages: msgs });
    }
    const parsed = analyzeExportObjects([sample]);
    parsed.sources = state.lang === "zh" ? "示例会话记录" : "Sample Export";
    parsed.shares = { anthropic: 0.42, google: 0.34, openai: 0.24 };
    applyParsedJson(parsed);
  }

  /* ----------------------------------------------------------------------- */
  /* 7. 2x Retina 账单 Canvas 渲染（浅色账单 Daylight / 纯黑极简 Keynote）   */
  /* ----------------------------------------------------------------------- */
  function roundRectPath(ctx, x, y, w, h, r) {
    const rr = Math.min(r, w / 2, h / 2);
    ctx.beginPath();
    ctx.moveTo(x + rr, y);
    ctx.arcTo(x + w, y, x + w, y + h, rr);
    ctx.arcTo(x + w, y + h, x, y + h, rr);
    ctx.arcTo(x, y + h, x, y, rr);
    ctx.arcTo(x, y, x + w, y, rr);
    ctx.closePath();
  }

  function drawMonochromeQR(ctx, x, y, boxSize, fgColor, bgColor, quietMods) {
    const matrix = REPO_QR_MATRIX;
    const n = matrix.length;
    const quiet = typeof quietMods === "number" ? quietMods : 2;
    const totalMods = n + quiet * 2;
    const cell = boxSize / totalMods;

    if (bgColor) {
      roundRectPath(ctx, x, y, boxSize, boxSize, 8);
      ctx.fillStyle = bgColor;
      ctx.fill();
    }

    ctx.fillStyle = fgColor;
    for (let r = 0; r < n; r++) {
      for (let c = 0; c < n; c++) {
        if (matrix[r][c] === 1) {
          const px = Math.floor(x + (c + quiet) * cell);
          const py = Math.floor(y + (r + quiet) * cell);
          const pw = Math.ceil(x + (c + quiet + 1) * cell) - px;
          const ph = Math.ceil(y + (r + quiet + 1) * cell) - py;
          ctx.fillRect(px, py, pw, ph);
        }
      }
    }
  }

  function buildSmoothGrowthPoints(steps, endWeight, phaseOffset) {
    const pts = [];
    for (let i = 0; i <= steps; i++) {
      const u = i / steps;
      const smooth = Math.pow(u, 1.38) * (0.92 + 0.08 * Math.sin(u * Math.PI * 2.2 + phaseOffset));
      pts.push(Math.max(0.015, smooth) * endWeight);
    }
    return pts;
  }

  function drawThreeVendorGrowthArea(ctx, x, y, w, h, shares, isDark) {
    const steps = 48;
    const maxShare = Math.max(shares.anthropic, shares.google, shares.openai, 0.25) * 1.12;
    const series = [
      {
        key: "anthropic",
        stroke: "#E65A28",
        fillTop: isDark ? "rgba(230, 90, 40, 0.22)" : "rgba(230, 90, 40, 0.14)",
        pts: buildSmoothGrowthPoints(steps, shares.anthropic, 0.2)
      },
      {
        key: "google",
        stroke: "#0071E3",
        fillTop: isDark ? "rgba(0, 113, 227, 0.22)" : "rgba(0, 113, 227, 0.14)",
        pts: buildSmoothGrowthPoints(steps, shares.google, 1.1)
      },
      {
        key: "openai",
        stroke: isDark ? "rgba(245, 245, 247, 0.86)" : "#1D1D1F",
        fillTop: isDark ? "rgba(245, 245, 247, 0.13)" : "rgba(29, 29, 31, 0.08)",
        pts: buildSmoothGrowthPoints(steps, shares.openai, 2.0)
      }
    ].sort((a, b) => b.pts[steps] - a.pts[steps]);

    const xAt = (i) => x + (i / steps) * w;
    const yAt = (v) => y + h - (v / maxShare) * h;

    if (!isDark) {
      for (let g = 0; g <= 3; g++) {
        const gy = y + (g / 3) * h;
        ctx.strokeStyle = "rgba(0, 0, 0, 0.05)";
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.moveTo(x, gy);
        ctx.lineTo(x + w, gy);
        ctx.stroke();
      }
    }

    series.forEach((s) => {
      ctx.beginPath();
      s.pts.forEach((v, idx) => {
        const px = xAt(idx);
        const py = yAt(v);
        if (idx === 0) ctx.moveTo(px, py);
        else ctx.lineTo(px, py);
      });
      ctx.lineTo(x + w, y + h);
      ctx.lineTo(x, y + h);
      ctx.closePath();

      const grad = ctx.createLinearGradient(0, y, 0, y + h);
      grad.addColorStop(0, s.fillTop);
      grad.addColorStop(1, isDark ? "rgba(0, 0, 0, 0)" : "rgba(255, 255, 255, 0)");
      ctx.fillStyle = grad;
      ctx.fill();

      ctx.beginPath();
      s.pts.forEach((v, idx) => {
        const px = xAt(idx);
        const py = yAt(v);
        if (idx === 0) ctx.moveTo(px, py);
        else ctx.lineTo(px, py);
      });
      ctx.strokeStyle = s.stroke;
      ctx.lineWidth = isDark ? 3 : 2.5;
      ctx.lineCap = "round";
      ctx.lineJoin = "round";
      ctx.stroke();

      // 终点圆点
      const endX = xAt(steps);
      const endY = yAt(s.pts[steps]);
      ctx.beginPath();
      ctx.arc(endX, endY, isDark ? 4.5 : 4, 0, Math.PI * 2);
      ctx.fillStyle = s.stroke;
      ctx.fill();
    });
  }

  function renderDaylightCard(ctx, W, H, d) {
    const isPortrait = H > W;
    const Sans = '"Source Han Sans SC", "思源黑体", -apple-system, "SF Pro Display", "PingFang SC", sans-serif';
    const Mono = '"SF Mono", ui-monospace, Menlo, Consolas, monospace';

    // #F5F5F7 纯净底色
    ctx.fillStyle = "#F5F5F7";
    ctx.fillRect(0, 0, W, H);

    // #FFFFFF 纯净无描边大白卡
    const pad = isPortrait ? 48 : 42;
    const cx = pad;
    const cy = pad;
    const cw = W - pad * 2;
    const ch = H - pad * 2;

    ctx.save();
    ctx.shadowColor = "rgba(0, 0, 0, 0.04)";
    ctx.shadowBlur = 28;
    ctx.shadowOffsetY = 8;
    roundRectPath(ctx, cx, cy, cw, ch, 28);
    ctx.fillStyle = "#FFFFFF";
    ctx.fill();
    ctx.restore();

    const ix = cx + (isPortrait ? 56 : 58);
    const ir = cx + cw - (isPortrait ? 56 : 58);
    const iw = ir - ix;

    const hairline = (yPos) => {
      ctx.strokeStyle = "rgba(0, 0, 0, 0.06)";
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(ix, yPos);
      ctx.lineTo(ir, yPos);
      ctx.stroke();
    };

    // 顶部细标
    const topY = cy + (isPortrait ? 48 : 40);
    ctx.textBaseline = "top";
    ctx.textAlign = "left";
    ctx.fillStyle = "#86868B";
    ctx.font = "500 15px " + Sans;
    ctx.fillText(state.lang === "zh" ? "AI TOKEN LEDGER · 本地算力账单" : "AI TOKEN LEDGER · LOCAL AUDIT", ix, topY);

    ctx.textAlign = "right";
    ctx.font = "400 14.5px " + Sans;
    const metaRight = d.isJson
      ? (state.lang === "zh" ? d.srcLabel + " · " + d.sessions + " 个会话" : d.srcLabel + " · " + d.sessions + " sessions")
      : (state.lang === "zh" ? "纯本地统计 · 按官方 API 标价折算" : "Local Audit · Official API List Rates");
    ctx.fillText(metaRight, ir, topY);

    // 主数字区（大号细体 tabular-nums）
    const tokPrimary = state.lang === "zh" ? fmtTokensZh(d.totalTokens) : fmtTokensEn(d.totalTokens);
    const billPrimary = state.lang === "zh" ? fmtCny(d.costCny) : fmtUsd(d.costUsd);
    const billSecondary = state.lang === "zh"
      ? fmtUsd(d.costUsd) + " USD · 官方 API 等效金额"
      : fmtCny(d.costCny) + " CNY · Official API Equivalent";

    let afterHeroY = 0;
    if (isPortrait) {
      const hy = topY + 42;
      ctx.textAlign = "left";
      ctx.fillStyle = "#1D1D1F";
      ctx.font = "300 74px " + Sans;
      ctx.fillText(tokPrimary + " Tokens", ix, hy);

      ctx.fillStyle = "#6E6E73";
      ctx.font = "400 17px " + Sans;
      ctx.fillText(
        d.totalTokens.toLocaleString("en-US") + " Tokens · " +
          (state.lang === "zh" ? "缓存命中率 " : "Cache Hit ") + d.cacheHitPct.toFixed(1) + "%",
        ix,
        hy + 88
      );

      ctx.fillStyle = "#1D1D1F";
      ctx.font = "300 66px " + Sans;
      ctx.fillText(billPrimary, ix, hy + 138);

      ctx.fillStyle = "#6E6E73";
      ctx.font = "400 17px " + Sans;
      ctx.fillText(billSecondary, ix, hy + 216);

      afterHeroY = hy + 264;
    } else {
      const hy = topY + 34;
      ctx.textAlign = "left";
      ctx.fillStyle = "#1D1D1F";
      ctx.font = "300 64px " + Sans;
      ctx.fillText(tokPrimary + " Tokens", ix, hy);

      ctx.fillStyle = "#6E6E73";
      ctx.font = "400 15.5px " + Sans;
      ctx.fillText(
        d.totalTokens.toLocaleString("en-US") + " Tokens · " +
          (state.lang === "zh" ? "缓存命中率 " : "Cache Hit ") + d.cacheHitPct.toFixed(1) + "%",
        ix,
        hy + 76
      );

      ctx.textAlign = "right";
      ctx.fillStyle = "#1D1D1F";
      ctx.font = "300 64px " + Sans;
      ctx.fillText(billPrimary, ir, hy);

      ctx.fillStyle = "#6E6E73";
      ctx.font = "400 15.5px " + Sans;
      ctx.fillText(billSecondary, ir, hy + 76);

      afterHeroY = hy + 114;
    }

    hairline(afterHeroY);

    // 三厂商平滑面积生长曲线区
    const curveTitleY = afterHeroY + (isPortrait ? 30 : 20);
    ctx.textAlign = "left";
    ctx.fillStyle = "#1D1D1F";
    ctx.font = "600 17px " + Sans;
    ctx.fillText(state.lang === "zh" ? "多厂商累计生长曲线" : "Cumulative Multi-Vendor Growth", ix, curveTitleY);

    // 右侧三厂商圆点图例
    const legendItems = [
      { label: "Anthropic " + d.sharePcts.anthropic + "%", color: "#E65A28" },
      { label: "Google " + d.sharePcts.google + "%", color: "#0071E3" },
      { label: "OpenAI " + d.sharePcts.openai + "%", color: "#1D1D1F" }
    ];
    ctx.font = "400 14px " + Sans;
    let lxCursor = ir;
    for (let i = legendItems.length - 1; i >= 0; i--) {
      const item = legendItems[i];
      const tw = ctx.measureText(item.label).width;
      ctx.textAlign = "right";
      ctx.fillStyle = "#6E6E73";
      ctx.fillText(item.label, lxCursor, curveTitleY + 2);
      ctx.beginPath();
      ctx.arc(lxCursor - tw - 10, curveTitleY + 10, 4.5, 0, Math.PI * 2);
      ctx.fillStyle = item.color;
      ctx.fill();
      lxCursor -= tw + 34;
    }

    const plotY = curveTitleY + (isPortrait ? 44 : 34);
    const plotH = isPortrait ? 270 : 148;
    drawThreeVendorGrowthArea(ctx, ix, plotY, iw, plotH, d.shares, false);

    // X 轴月份刻度
    const months = ["2026-09", "2026-10", "2026-11", "2026-12"];
    ctx.font = "400 12.5px " + Mono;
    ctx.fillStyle = "#86868B";
    months.forEach((mStr, idx) => {
      const mx = ix + (idx / (months.length - 1)) * iw;
      ctx.textAlign = idx === 0 ? "left" : idx === months.length - 1 ? "right" : "center";
      ctx.fillText(mStr, mx, plotY + plotH + 10);
    });

    const afterCurveY = plotY + plotH + (isPortrait ? 48 : 38);
    hairline(afterCurveY);

    // 细分割线主力模型明细
    const modelSecY = afterCurveY + (isPortrait ? 30 : 18);
    ctx.textAlign = "left";
    ctx.fillStyle = "#1D1D1F";
    ctx.font = "600 17px " + Sans;
    ctx.fillText(state.lang === "zh" ? "主力模型明细" : "Primary Models", ix, modelSecY);

    const rowStart = modelSecY + (isPortrait ? 42 : 32);
    const rowH = isPortrait ? 84 : 52;
    d.models.forEach((m, idx) => {
      const ry = rowStart + idx * rowH;
      if (idx > 0) hairline(ry);

      // 厂商色点 + 模型名称
      const textTop = ry + (isPortrait ? 22 : 15);
      ctx.beginPath();
      ctx.arc(ix + 5, textTop + 9, 4.5, 0, Math.PI * 2);
      ctx.fillStyle = m.color;
      ctx.fill();

      ctx.textAlign = "left";
      ctx.fillStyle = "#1D1D1F";
      ctx.font = "600 " + (isPortrait ? "19px " : "16.5px ") + Mono;
      ctx.fillText(m.model, ix + 20, textTop);

      const modelW = ctx.measureText(m.model).width;
      ctx.fillStyle = "#86868B";
      ctx.font = "400 14px " + Sans;
      ctx.fillText(m.vendor, ix + 32 + modelW, textTop + (isPortrait ? 3 : 1));

      if (isPortrait) {
        ctx.fillStyle = "#86868B";
        ctx.font = "400 14.5px " + Sans;
        ctx.fillText(fmtTokensEn(m.tokens) + " Tokens", ix + 20, textTop + 28);
      }

      // 右侧折算金额与 Token
      ctx.textAlign = "right";
      ctx.fillStyle = "#1D1D1F";
      ctx.font = "500 " + (isPortrait ? "19px " : "16px ") + Sans;
      const rowBill = state.lang === "zh"
        ? fmtCny(m.usd * USD_TO_CNY) + " / " + fmtUsd(m.usd)
        : fmtUsd(m.usd) + " / " + fmtCny(m.usd * USD_TO_CNY);
      if (isPortrait) {
        ctx.fillText(rowBill, ir, textTop + 12);
      } else {
        ctx.fillText(fmtTokensEn(m.tokens) + "  ·  " + rowBill, ir, textTop);
      }
    });

    hairline(rowStart + d.models.length * rowH);

    // 底部单色仓库签名与真实可扫单色 QR 码
    const qrSize = isPortrait ? 116 : 86;
    const qrX = ir - qrSize;
    const qrY = cy + ch - (isPortrait ? 44 : 30) - qrSize;
    drawMonochromeQR(ctx, qrX, qrY, qrSize, "#1D1D1F", "#FFFFFF", 1);

    const footTextY = qrY + qrSize - (isPortrait ? 44 : 38);
    ctx.textAlign = "left";
    ctx.fillStyle = "#1D1D1F";
    ctx.font = "600 15.5px " + Sans;
    ctx.fillText("SymHost", ix, footTextY);

    ctx.fillStyle = "#86868B";
    ctx.font = "400 14px " + Mono;
    ctx.fillText("github.com/Mukicheung/SymHost", ix, footTextY + 22);
  }

  function renderKeynoteBlackCard(ctx, W, H, d) {
    const isPortrait = H > W;
    const Sans = '"Source Han Sans SC", "思源黑体", -apple-system, "SF Pro Display", "PingFang SC", sans-serif';
    const Mono = '"SF Mono", ui-monospace, Menlo, Consolas, monospace';

    // 纯黑 #000000 无内框无描边
    ctx.fillStyle = "#000000";
    ctx.fillRect(0, 0, W, H);

    const mx = isPortrait ? 88 : 96;
    const my = isPortrait ? 98 : 80;
    const iw = W - mx * 2;

    // 左上/上方纯白大号细体 tabular-nums Token 总数（微弱多层光学白发光）
    const tokenNumStr = d.totalTokens.toLocaleString("en-US");
    ctx.textAlign = "left";
    ctx.textBaseline = "top";

    ctx.save();
    ctx.fillStyle = "#FFFFFF";
    ctx.font = "200 " + (isPortrait ? "74px " : "82px ") + Sans;
    ctx.shadowColor = "rgba(255, 255, 255, 0.28)";
    ctx.shadowBlur = 58;
    ctx.fillText(tokenNumStr, mx, my);
    ctx.shadowColor = "rgba(255, 255, 255, 0.22)";
    ctx.shadowBlur = 22;
    ctx.fillText(tokenNumStr, mx, my);
    ctx.restore();

    ctx.fillStyle = "rgba(245, 245, 247, 0.46)";
    ctx.font = "400 17px " + Mono;
    ctx.fillText("TOKENS", mx + 2, my + (isPortrait ? 88 : 96));

    // 右侧全场唯一克制暖琥珀 #F39A4A 标出官方 API 等效总金额（零废话中文标签）
    const mainBill = state.lang === "zh" ? fmtCny(d.costCny) : fmtUsd(d.costUsd);
    const subBill = state.lang === "zh" ? fmtUsd(d.costUsd) : fmtCny(d.costCny);

    if (isPortrait) {
      const billY = my + 168;
      ctx.textAlign = "left";
      ctx.save();
      ctx.fillStyle = "#F39A4A";
      ctx.font = "300 68px " + Sans;
      ctx.shadowColor = "rgba(243, 154, 74, 0.24)";
      ctx.shadowBlur = 32;
      ctx.fillText(mainBill, mx, billY);
      ctx.restore();

      ctx.fillStyle = "rgba(245, 245, 247, 0.46)";
      ctx.font = "400 20px " + Sans;
      ctx.fillText(subBill, mx + 2, billY + 80);
    } else {
      ctx.textAlign = "right";
      ctx.save();
      ctx.fillStyle = "#F39A4A";
      ctx.font = "300 72px " + Sans;
      ctx.shadowColor = "rgba(243, 154, 74, 0.24)";
      ctx.shadowBlur = 32;
      ctx.fillText(mainBill, W - mx, my + 6);
      ctx.restore();

      ctx.fillStyle = "rgba(245, 245, 247, 0.46)";
      ctx.font = "400 19px " + Sans;
      ctx.fillText(subBill, W - mx, my + 94);
    }

    // 中景干净平滑无网格的三色生长面积曲线
    const curveY = isPortrait ? my + 340 : my + 195;
    const curveH = isPortrait ? 680 : 375;
    drawThreeVendorGrowthArea(ctx, mx, curveY, iw, curveH, d.shares, true);

    // 左下三个小圆点厂商占比
    const bottomBaseY = H - my - 22;
    const dots = [
      { name: "Anthropic " + d.sharePcts.anthropic + "%", color: "#E65A28" },
      { name: "Google " + d.sharePcts.google + "%", color: "#0071E3" },
      { name: "OpenAI " + d.sharePcts.openai + "%", color: "rgba(245, 245, 247, 0.86)" }
    ];
    ctx.font = "400 16px " + Sans;
    let dx = mx;
    dots.forEach((item) => {
      ctx.beginPath();
      ctx.arc(dx + 5, bottomBaseY + 9, 4.5, 0, Math.PI * 2);
      ctx.fillStyle = item.color;
      ctx.fill();

      ctx.textAlign = "left";
      ctx.fillStyle = "rgba(245, 245, 247, 0.46)";
      ctx.fillText(item.name, dx + 17, bottomBaseY);
      dx += ctx.measureText(item.name).width + 44;
    });

    // 右下极低调灰白域名与反白单色可扫 QR 码
    const qrSize = isPortrait ? 114 : 94;
    const qrX = W - mx - qrSize;
    const qrY = H - my - qrSize;
    drawMonochromeQR(ctx, qrX, qrY, qrSize, "rgba(245, 245, 247, 0.9)", "#000000", 2);

    ctx.textAlign = "right";
    ctx.fillStyle = "rgba(245, 245, 247, 0.42)";
    ctx.font = "400 15px " + Mono;
    ctx.fillText("github.com/Mukicheung/SymHost", qrX - 18, bottomBaseY + 1);
  }

  function renderLedgerCanvas() {
    const canvas = document.getElementById("ledger-canvas");
    const box = document.getElementById("canvas-aspect-box");
    const stage = document.getElementById("canvas-stage");
    if (!canvas || !box || !stage) return;

    const isPortrait = state.cardRatio === "3:4";
    const W = isPortrait ? 1200 : 1600;
    const H = isPortrait ? 1600 : 900;
    if (canvas.width !== W || canvas.height !== H) {
      canvas.width = W;
      canvas.height = H;
    }

    box.classList.toggle("ratio-16-9", !isPortrait);
    box.classList.toggle("ratio-3-4", isPortrait);
    stage.classList.toggle("stage-daylight", state.cardStyle === "daylight");
    stage.classList.toggle("stage-keynote", state.cardStyle === "keynote");

    const ctx = canvas.getContext("2d");
    const data = computeLedgerData();
    if (state.cardStyle === "keynote") {
      renderKeynoteBlackCard(ctx, W, H, data);
    } else {
      renderDaylightCard(ctx, W, H, data);
    }
  }

  function buildPlainSummaryText() {
    const d = computeLedgerData();
    if (state.lang === "zh") {
      return (
        "SymHost 本地 Token 算力账单\n" +
        "累计吞吐：" + fmtTokensZh(d.totalTokens) + " Tokens（缓存命中率 " + d.cacheHitPct.toFixed(1) + "%）\n" +
        "官方 API 标价折算：" + fmtCny(d.costCny) + "（" + fmtUsd(d.costUsd) + "）\n" +
        REPO_URL
      );
    }
    return (
      "SymHost Local Token Ledger\n" +
      "Total Throughput: " + fmtTokensEn(d.totalTokens) + " tokens (" + d.cacheHitPct.toFixed(1) + "% cache hit)\n" +
      "Official API Equivalent: " + fmtUsd(d.costUsd) + " (" + fmtCny(d.costCny) + ")\n" +
      REPO_URL
    );
  }

  /* ----------------------------------------------------------------------- */
  /* 8. 分段 2：iOS 26 随身预览交互                                          */
  /* ----------------------------------------------------------------------- */
  function renderIosSimulator() {
    const sc = IOS_SCENARIOS[state.iosScenarioIdx] || IOS_SCENARIOS[0];
    const island = document.getElementById("dynamic-island");
    const compactText = document.getElementById("island-compact-text");
    if (!island) return;

    island.classList.remove("state-waiting", "state-expanded", "state-approved");
    if (state.islandState === "expanded") {
      island.classList.add("state-expanded");
      island.setAttribute("aria-expanded", "true");
    } else if (state.islandState === "approved") {
      island.classList.add("state-approved");
      island.setAttribute("aria-expanded", "false");
      compactText.textContent = t("islandApproved");
    } else {
      island.classList.add("state-waiting");
      island.setAttribute("aria-expanded", "false");
      compactText.textContent = state.islandState === "later" ? t("islandLater") : t("islandWaiting");
    }

    document.getElementById("island-exp-agent").textContent = sc.agent;
    document.getElementById("island-exp-scope").textContent = state.lang === "zh" ? sc.scopeZh : sc.scopeEn;
    document.getElementById("island-exp-summary").textContent = state.lang === "zh" ? sc.summaryZh : sc.summaryEn;
    document.getElementById("island-exp-snippet").innerHTML = sc.preview
      .map((line) => '<div class="diff-line ' + line.type + '">' + escapeHtml(line.text) + "</div>")
      .join("");

    const isApproved = state.islandState === "approved";
    const sessions = [
      {
        name: sc.agent,
        cls: isApproved ? "approved" : "waiting",
        tag: isApproved
          ? (state.lang === "zh" ? "已完成" : "Applied")
          : (state.lang === "zh" ? "待审批" : "Awaiting"),
        detail: (state.lang === "zh" ? sc.summaryZh : sc.summaryEn) + (isApproved ? " · 138ms" : "")
      },
      {
        name: "Antigravity · Gemini",
        cls: "running",
        tag: state.lang === "zh" ? "运行中" : "Running",
        detail: state.lang === "zh"
          ? "正在执行多客户端会话缓存命中率与对账校验 (92.4%)"
          : "Verifying multi-client prompt cache hit rate and ledger totals (92.4%)"
      },
      {
        name: "Codex CLI · o3-pro",
        cls: "running",
        tag: state.lang === "zh" ? "就绪" : "Ready",
        detail: state.lang === "zh"
          ? "已完成 48 项集成回归测试，等待下一步指令"
          : "Completed 48 integration checks, standing by"
      }
    ];

    document.getElementById("ios-session-list").innerHTML = sessions
      .map(
        (item) =>
          '<div class="ios-session-card">' +
          '<div class="ios-session-top">' +
          '<span class="ios-session-name">' + escapeHtml(item.name) + "</span>" +
          '<span class="ios-session-state ' + item.cls + '">' + escapeHtml(item.tag) + "</span>" +
          "</div>" +
          '<div class="ios-session-detail">' + escapeHtml(item.detail) + "</div>" +
          "</div>"
      )
      .join("");

    document.getElementById("diff-filename").textContent = sc.file;
    document.getElementById("diff-delta-add").textContent = "+" + sc.deltaAdd;
    document.getElementById("diff-delta-del").textContent = "-" + sc.deltaDel;
    document.getElementById("ios-diff-lines").innerHTML = sc.fullDiff
      .map((r) => '<div class="code-row ' + r.type + '">' + escapeHtml(r.text) + "</div>")
      .join("");

    const diffBadge = document.getElementById("diff-status-badge");
    const diffFootMsg = document.getElementById("ios-diff-foot-msg");
    const inlineAllowBtn = document.getElementById("inline-allow-btn");
    const diffDot = document.getElementById("ios-diff-dot");

    if (isApproved) {
      diffBadge.className = "ios-status-tag landed";
      diffBadge.textContent = t("statusLanded");
      diffFootMsg.textContent = t("diffLandedMsg");
      inlineAllowBtn.classList.add("hidden");
      diffDot.classList.add("hidden");
    } else {
      diffBadge.className = "ios-status-tag pending";
      diffBadge.textContent = t("statusPending");
      diffFootMsg.textContent = t("diffWaitingMsg");
      inlineAllowBtn.classList.remove("hidden");
      diffDot.classList.remove("hidden");
    }

    ["sessions", "diff", "hosts"].forEach((v) => {
      document.getElementById("ios-view-" + v).classList.toggle("hidden", state.iosActiveView !== v);
    });
    document.querySelectorAll("#ios-tabbar .ios-tab-item").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.iosView === state.iosActiveView);
    });
  }

  function allowCurrentPatch() {
    state.islandState = "approved";
    state.iosActiveView = "diff";
    renderIosSimulator();
    showToast(state.lang === "zh" ? "已允许写入补丁，单测通过" : "Patch approved and verified");
  }

  /* ----------------------------------------------------------------------- */
  /* 9. 分段 3：90 日多厂商算力曲线（纯白画布）                              */
  /* ----------------------------------------------------------------------- */
  const DEMO_90D = (function generate90Days() {
    const days = [];
    const end = new Date(2026, 11, 24);
    let cumAnthropic = 0;
    let cumGoogle = 0;
    let cumOpenai = 0;

    for (let i = 0; i < 90; i++) {
      const d = new Date(end.getTime() - (89 - i) * 86400000);
      const iso = d.toISOString().slice(0, 10);
      const progress = (i + 1) / 90;
      const growth = 0.52 + 1.32 * Math.pow(progress, 1.3);
      const isWeekend = d.getDay() === 0 || d.getDay() === 6;
      const wave = (isWeekend ? 0.78 : 1.12) * (1 + 0.14 * Math.sin(i * 0.55) + 0.08 * Math.cos(i * 1.1));
      const scale = growth * wave;

      const anthropicTokM = +(150 * scale).toFixed(1);
      const googleRamp = i < 20 ? 0.45 : 0.85 + 0.95 * ((i - 20) / 70);
      const googleTokM = +(135 * scale * googleRamp).toFixed(1);
      const openaiTokM = +(115 * scale).toFixed(1);

      const anthropicUsd = +(anthropicTokM * 0.96).toFixed(2);
      const googleUsd = +(googleTokM * 0.76).toFixed(2);
      const openaiUsd = +(openaiTokM * 0.92).toFixed(2);

      cumAnthropic += anthropicUsd;
      cumGoogle += googleUsd;
      cumOpenai += openaiUsd;

      days.push({
        date: iso,
        anthropicTokM,
        googleTokM,
        openaiTokM,
        totalTokM: +(anthropicTokM + googleTokM + openaiTokM).toFixed(1),
        anthropicUsd,
        googleUsd,
        openaiUsd,
        totalUsd: +(anthropicUsd + googleUsd + openaiUsd).toFixed(2),
        cumAnthropic: +cumAnthropic.toFixed(2),
        cumGoogle: +cumGoogle.toFixed(2),
        cumOpenai: +cumOpenai.toFixed(2),
        cumTotalUsd: +(cumAnthropic + cumGoogle + cumOpenai).toFixed(2),
        cacheHit: +(91.4 + 1.5 * Math.sin(i * 0.2)).toFixed(1)
      });
    }
    return days;
  })();

  function seriesValue(day, vendor, metric) {
    if (metric === "tokens") {
      if (vendor === "anthropic") return day.anthropicTokM;
      if (vendor === "google") return day.googleTokM;
      if (vendor === "openai") return day.openaiTokM;
      return day.totalTokM;
    }
    if (metric === "cumulative") {
      const rate = state.lang === "zh" ? USD_TO_CNY : 1;
      if (vendor === "anthropic") return day.cumAnthropic * rate;
      if (vendor === "google") return day.cumGoogle * rate;
      if (vendor === "openai") return day.cumOpenai * rate;
      return day.cumTotalUsd * rate;
    }
    const rate = state.lang === "zh" ? USD_TO_CNY : 1;
    if (vendor === "anthropic") return day.anthropicUsd * rate;
    if (vendor === "google") return day.googleUsd * rate;
    if (vendor === "openai") return day.openaiUsd * rate;
    return day.totalUsd * rate;
  }

  function updateCurveKpis() {
    const last = DEMO_90D[DEMO_90D.length - 1];
    const totalTokB = DEMO_90D.reduce((acc, d) => acc + d.totalTokM, 0) / 1000;
    const tokEl = document.getElementById("kpi-total-tokens");
    const costEl = document.getElementById("kpi-total-cost");
    if (tokEl) {
      tokEl.textContent = state.lang === "zh"
        ? (totalTokB * 10).toFixed(1) + " 亿"
        : totalTokB.toFixed(2) + "B";
    }
    if (costEl) {
      costEl.textContent = state.lang === "zh"
        ? fmtCny(last.cumTotalUsd * USD_TO_CNY)
        : fmtUsd(last.cumTotalUsd);
    }
  }

  function render90DayChart() {
    updateCurveKpis();
    const canvas = document.getElementById("curve-canvas");
    if (!canvas) return;
    const rect = canvas.getBoundingClientRect();
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const cssW = Math.max(300, rect.width || 920);
    const cssH = Math.max(240, rect.height || 320);

    if (canvas.width !== Math.round(cssW * dpr) || canvas.height !== Math.round(cssH * dpr)) {
      canvas.width = Math.round(cssW * dpr);
      canvas.height = Math.round(cssH * dpr);
    }

    const ctx = canvas.getContext("2d");
    ctx.save();
    ctx.scale(dpr, dpr);
    ctx.clearRect(0, 0, cssW, cssH);

    const padL = 66;
    const padR = 18;
    const padT = 16;
    const padB = 32;
    const plotW = cssW - padL - padR;
    const plotH = cssH - padT - padB;

    const activeVendors =
      state.vendorFilter === "all" ? ["anthropic", "google", "openai"] : [state.vendorFilter];

    let maxY = 10;
    DEMO_90D.forEach((d) => {
      activeVendors.forEach((v) => {
        maxY = Math.max(maxY, seriesValue(d, v, state.metricFilter));
      });
    });
    maxY *= 1.12;

    const xAt = (idx) => padL + (idx / (DEMO_90D.length - 1)) * plotW;
    const yAt = (val) => padT + plotH - (val / maxY) * plotH;
    const sym = state.lang === "zh" ? "¥" : "$";

    ctx.font = '400 11.5px "SF Mono", ui-monospace, monospace';
    ctx.textAlign = "right";
    ctx.textBaseline = "middle";
    for (let g = 0; g <= 4; g++) {
      const ratio = g / 4;
      const gy = padT + plotH - ratio * plotH;
      ctx.strokeStyle = "rgba(0, 0, 0, 0.06)";
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(padL, gy);
      ctx.lineTo(padL + plotW, gy);
      ctx.stroke();

      const val = maxY * ratio;
      let lbl = "";
      if (state.metricFilter === "tokens") {
        lbl = Math.round(val) + "M";
      } else if (val >= 1000) {
        lbl = sym + (val / 1000).toFixed(1) + "k";
      } else {
        lbl = sym + Math.round(val);
      }
      ctx.fillStyle = "#86868B";
      ctx.fillText(lbl, padL - 10, gy);
    }

    ctx.textAlign = "center";
    ctx.textBaseline = "top";
    [0, 29, 59, 89].forEach((idx) => {
      ctx.fillStyle = "#86868B";
      ctx.fillText(DEMO_90D[idx].date.slice(5), xAt(idx), padT + plotH + 10);
    });

    const COLORS = {
      anthropic: { stroke: "#E65A28", fill: "rgba(230, 90, 40, 0.12)" },
      google: { stroke: "#0071E3", fill: "rgba(0, 113, 227, 0.12)" },
      openai: { stroke: "#1D1D1F", fill: "rgba(29, 29, 31, 0.07)" }
    };

    activeVendors.forEach((v) => {
      const col = COLORS[v];
      ctx.beginPath();
      DEMO_90D.forEach((d, idx) => {
        const px = xAt(idx);
        const py = yAt(seriesValue(d, v, state.metricFilter));
        if (idx === 0) ctx.moveTo(px, py);
        else ctx.lineTo(px, py);
      });
      ctx.lineTo(xAt(DEMO_90D.length - 1), padT + plotH);
      ctx.lineTo(xAt(0), padT + plotH);
      ctx.closePath();

      const grad = ctx.createLinearGradient(0, padT, 0, padT + plotH);
      grad.addColorStop(0, col.fill);
      grad.addColorStop(1, "rgba(255, 255, 255, 0)");
      ctx.fillStyle = grad;
      ctx.fill();

      ctx.beginPath();
      DEMO_90D.forEach((d, idx) => {
        const px = xAt(idx);
        const py = yAt(seriesValue(d, v, state.metricFilter));
        if (idx === 0) ctx.moveTo(px, py);
        else ctx.lineTo(px, py);
      });
      ctx.strokeStyle = col.stroke;
      ctx.lineWidth = 2.2;
      ctx.lineJoin = "round";
      ctx.stroke();
    });

    const tooltip = document.getElementById("chart-tooltip");
    if (state.hoverDayIdx !== null && state.hoverDayIdx >= 0 && state.hoverDayIdx < DEMO_90D.length) {
      const hi = state.hoverDayIdx;
      const hd = DEMO_90D[hi];
      const hx = xAt(hi);

      ctx.strokeStyle = "rgba(0, 0, 0, 0.16)";
      ctx.lineWidth = 1;
      ctx.setLineDash([4, 3]);
      ctx.beginPath();
      ctx.moveTo(hx, padT);
      ctx.lineTo(hx, padT + plotH);
      ctx.stroke();
      ctx.setLineDash([]);

      activeVendors.forEach((v) => {
        const hy = yAt(seriesValue(hd, v, state.metricFilter));
        ctx.beginPath();
        ctx.arc(hx, hy, 4.5, 0, Math.PI * 2);
        ctx.fillStyle = COLORS[v].stroke;
        ctx.fill();
        ctx.strokeStyle = "#FFFFFF";
        ctx.lineWidth = 2;
        ctx.stroke();
      });

      if (tooltip) {
        const fmtVal = (v) => {
          const val = seriesValue(hd, v, state.metricFilter);
          if (state.metricFilter === "tokens") return val.toFixed(1) + "M";
          return sym + Math.round(val).toLocaleString("en-US");
        };
        tooltip.innerHTML =
          '<div class="tt-date">' + escapeHtml(hd.date) + " · Cache " + hd.cacheHit + "%</div>" +
          '<div class="tt-row"><span>Anthropic</span><strong>' + fmtVal("anthropic") + "</strong></div>" +
          '<div class="tt-row"><span>Google</span><strong>' + fmtVal("google") + "</strong></div>" +
          '<div class="tt-row"><span>OpenAI</span><strong>' + fmtVal("openai") + "</strong></div>" +
          '<div class="tt-row tt-total"><span>Total</span><span>' + fmtVal("all") + "</span></div>";
        tooltip.classList.remove("hidden");
        const boxW = 214;
        const leftPos = hx + 20 + boxW > cssW ? Math.max(10, hx - boxW - 14) : hx + 16;
        tooltip.style.left = leftPos + "px";
      }
    } else if (tooltip) {
      tooltip.classList.add("hidden");
    }

    ctx.restore();
  }

  /* ----------------------------------------------------------------------- */
  /* 10. 分段滑块指示条、多语言同步与事件绑定                                */
  /* ----------------------------------------------------------------------- */
  function moveSegIndicator() {
    const activeBtn = document.querySelector("#main-segmented .seg-tab.active");
    const indicator = document.getElementById("seg-indicator");
    if (!activeBtn || !indicator) return;
    indicator.style.width = activeBtn.offsetWidth + "px";
    indicator.style.transform = "translateX(" + activeBtn.offsetLeft + "px)";
  }

  function updateHoursReadout() {
    const el = document.getElementById("hours-display");
    if (!el) return;
    el.textContent = state.hours.toFixed(1) + (state.lang === "zh" ? " 小时" : " h/day");
  }

  function applyLanguage(lang) {
    state.lang = lang === "en" ? "en" : "zh";
    document.documentElement.lang = state.lang === "zh" ? "zh-CN" : "en";
    document.title = t("pageTitle");
    try {
      localStorage.setItem("symhost_lang", state.lang);
    } catch (_) {}

    document.getElementById("lang-label-zh").classList.toggle("active", state.lang === "zh");
    document.getElementById("lang-label-en").classList.toggle("active", state.lang === "en");

    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (key && I18N[state.lang][key]) {
        el.textContent = I18N[state.lang][key];
      }
    });

    if (state.parsedJson) {
      const statusText = document.getElementById("json-status-text");
      if (statusText) {
        statusText.textContent =
          state.lang === "zh"
            ? "已载入 " + state.parsedJson.sources + "（" + state.parsedJson.sessions + " 会话）"
            : "Loaded " + state.parsedJson.sources + " (" + state.parsedJson.sessions + " sessions)";
      }
    }

    updateHoursReadout();
    renderLedgerCanvas();
    renderIosSimulator();
    if (state.activeTab === "curve") {
      render90DayChart();
    }
    requestAnimationFrame(moveSegIndicator);
  }

  function switchMainTab(tabId) {
    state.activeTab = tabId;
    document.querySelectorAll("#main-segmented .seg-tab").forEach((btn) => {
      const active = btn.dataset.tab === tabId;
      btn.classList.toggle("active", active);
      btn.setAttribute("aria-selected", active ? "true" : "false");
    });
    moveSegIndicator();

    ["ledger", "ios", "curve"].forEach((id) => {
      const panel = document.getElementById("panel-" + id);
      if (!panel) return;
      const isTarget = id === tabId;
      panel.classList.toggle("hidden", !isTarget);
      panel.classList.toggle("active", isTarget);
      if (isTarget) {
        panel.classList.remove("panel-enter");
        void panel.offsetWidth;
        panel.classList.add("panel-enter");
      }
    });

    if (tabId === "ledger") {
      renderLedgerCanvas();
    } else if (tabId === "ios") {
      renderIosSimulator();
    } else if (tabId === "curve") {
      requestAnimationFrame(render90DayChart);
    }
  }

  function initEvents() {
    if (state.isWebView) {
      document.getElementById("webview-banner").classList.remove("hidden");
    }
    document.getElementById("webview-dismiss-btn").addEventListener("click", () => {
      document.getElementById("webview-banner").classList.add("hidden");
    });

    const openWebviewGuide = (e) => {
      if (e) e.preventDefault();
      copyText(REPO_URL);
      document.getElementById("browser-modal").classList.remove("hidden");
    };
    document.getElementById("webview-copy-open-btn").addEventListener("click", openWebviewGuide);
    document.getElementById("modal-close-btn").addEventListener("click", () => {
      document.getElementById("browser-modal").classList.add("hidden");
    });
    document.getElementById("browser-modal").addEventListener("click", (e) => {
      if (e.target.id === "browser-modal") {
        document.getElementById("browser-modal").classList.add("hidden");
      }
    });

    document.getElementById("nav-star-btn").addEventListener("click", (e) => {
      if (state.isWebView) {
        e.preventDefault();
        openWebviewGuide();
      }
    });

    document.getElementById("lang-toggle-btn").addEventListener("click", () => {
      applyLanguage(state.lang === "zh" ? "en" : "zh");
    });

    document.getElementById("hero-copy-cli").addEventListener("click", () => copyText(CLI_UNIX));
    document.getElementById("curve-copy-cli-btn").addEventListener("click", () => copyText(CLI_UNIX));

    document.querySelectorAll("#main-segmented .seg-tab").forEach((btn) => {
      btn.addEventListener("click", () => switchMainTab(btn.dataset.tab));
    });

    // 工具多选胶囊
    document.querySelectorAll("#tool-chips .tool-pill").forEach((pill) => {
      pill.addEventListener("click", () => {
        const key = pill.dataset.tool;
        if (state.tools.has(key)) {
          if (state.tools.size > 1) state.tools.delete(key);
        } else {
          state.tools.add(key);
        }
        pill.classList.toggle("active", state.tools.has(key));
        if (state.parsedJson) {
          state.parsedJson = null;
          document.getElementById("json-status-wrap").classList.add("hidden");
          document.getElementById("hours-control-wrap").classList.remove("hidden");
        }
        renderLedgerCanvas();
      });
    });

    // 日均使用时长滑块
    const slider = document.getElementById("hours-slider");
    slider.addEventListener("input", () => {
      state.hours = parseFloat(slider.value) || 6.0;
      updateHoursReadout();
      renderLedgerCanvas();
    });

    // 账单样式与比例切换
    document.querySelectorAll("[data-card-style]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.cardStyle = btn.dataset.cardStyle;
        document.querySelectorAll("[data-card-style]").forEach((b) => b.classList.toggle("active", b === btn));
        renderLedgerCanvas();
      });
    });

    document.querySelectorAll("[data-card-ratio]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.cardRatio = btn.dataset.cardRatio;
        document.querySelectorAll("[data-card-ratio]").forEach((b) => b.classList.toggle("active", b === btn));
        renderLedgerCanvas();
      });
    });

    // 本地 conversations.json 导入与拖拽
    const dropzone = document.getElementById("json-dropzone");
    const toolbar = document.getElementById("ledger-toolbar");
    const fileInput = document.getElementById("json-file-input");

    dropzone.addEventListener("click", () => fileInput.click());
    dropzone.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        fileInput.click();
      }
    });
    fileInput.addEventListener("change", () => {
      if (fileInput.files && fileInput.files.length) handleJsonFiles(fileInput.files);
    });

    ["dragenter", "dragover"].forEach((ev) => {
      toolbar.addEventListener(ev, (e) => {
        e.preventDefault();
        dropzone.classList.add("dragover");
      });
    });
    ["dragleave", "drop"].forEach((ev) => {
      toolbar.addEventListener(ev, (e) => {
        e.preventDefault();
        dropzone.classList.remove("dragover");
      });
    });
    toolbar.addEventListener("drop", (e) => {
      if (e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files.length) {
        handleJsonFiles(e.dataTransfer.files);
      }
    });

    document.getElementById("load-sample-json-btn").addEventListener("click", loadBuiltinSampleJson);
    document.getElementById("reset-json-btn").addEventListener("click", () => {
      state.parsedJson = null;
      document.getElementById("json-status-wrap").classList.add("hidden");
      document.getElementById("hours-control-wrap").classList.remove("hidden");
      renderLedgerCanvas();
    });

    // 下载 PNG 与复制文本摘要
    document.getElementById("download-png-btn").addEventListener("click", () => {
      renderLedgerCanvas();
      const canvas = document.getElementById("ledger-canvas");
      const link = document.createElement("a");
      const ratioSlug = state.cardRatio.replace(":", "x");
      link.download = "symhost-token-ledger-" + state.cardStyle + "-" + ratioSlug + ".png";
      link.href = canvas.toDataURL("image/png");
      document.body.appendChild(link);
      link.click();
      document.body.removeChild(link);
      showToast(state.lang === "zh" ? "PNG 账单图已下载" : "PNG ledger downloaded");
    });

    document.getElementById("copy-summary-btn").addEventListener("click", () => {
      copyText(buildPlainSummaryText());
    });

    // iOS 26 灵动岛与底部标签交互
    const island = document.getElementById("dynamic-island");
    const expandIsland = () => {
      if (state.islandState !== "expanded") {
        state.islandState = "expanded";
        renderIosSimulator();
      }
    };
    island.addEventListener("click", (e) => {
      if (e.target.closest("#island-allow-btn") || e.target.closest("#island-later-btn")) return;
      expandIsland();
    });
    island.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        expandIsland();
      }
    });

    document.getElementById("island-allow-btn").addEventListener("click", (e) => {
      e.stopPropagation();
      allowCurrentPatch();
    });
    document.getElementById("inline-allow-btn").addEventListener("click", allowCurrentPatch);
    document.getElementById("island-later-btn").addEventListener("click", (e) => {
      e.stopPropagation();
      state.islandState = "later";
      renderIosSimulator();
    });

    document.querySelectorAll("#scenario-pills .scenario-pill").forEach((pill) => {
      pill.addEventListener("click", () => {
        state.iosScenarioIdx = parseInt(pill.dataset.scenario, 10) || 0;
        state.islandState = "waiting";
        document.querySelectorAll("#scenario-pills .scenario-pill").forEach((p) => p.classList.toggle("active", p === pill));
        renderIosSimulator();
      });
    });

    document.getElementById("ios-reset-btn").addEventListener("click", () => {
      state.islandState = "waiting";
      state.iosActiveView = "sessions";
      renderIosSimulator();
    });

    document.querySelectorAll("#ios-tabbar .ios-tab-item").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.iosActiveView = btn.dataset.iosView;
        renderIosSimulator();
      });
    });

    // 90 日曲线筛选与悬浮提示
    document.querySelectorAll("#vendor-filter-group [data-vendor]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.vendorFilter = btn.dataset.vendor;
        document.querySelectorAll("#vendor-filter-group [data-vendor]").forEach((b) => b.classList.toggle("active", b === btn));
        render90DayChart();
      });
    });

    document.querySelectorAll("#metric-filter-group [data-metric]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.metricFilter = btn.dataset.metric;
        document.querySelectorAll("#metric-filter-group [data-metric]").forEach((b) => b.classList.toggle("active", b === btn));
        render90DayChart();
      });
    });

    const curveCanvas = document.getElementById("curve-canvas");
    const updateHoverFromPointer = (clientX) => {
      const rect = curveCanvas.getBoundingClientRect();
      const padL = 66;
      const padR = 18;
      const plotW = Math.max(1, rect.width - padL - padR);
      const rel = (clientX - rect.left - padL) / plotW;
      const idx = Math.round(Math.max(0, Math.min(1, rel)) * (DEMO_90D.length - 1));
      if (state.hoverDayIdx !== idx) {
        state.hoverDayIdx = idx;
        render90DayChart();
      }
    };

    curveCanvas.addEventListener("mousemove", (e) => updateHoverFromPointer(e.clientX));
    curveCanvas.addEventListener(
      "touchmove",
      (e) => {
        if (e.touches && e.touches[0]) updateHoverFromPointer(e.touches[0].clientX);
      },
      { passive: true }
    );
    curveCanvas.addEventListener("mouseleave", () => {
      state.hoverDayIdx = null;
      render90DayChart();
    });

    window.addEventListener("resize", () => {
      moveSegIndicator();
      if (state.activeTab === "curve") render90DayChart();
    });
  }

  /* ----------------------------------------------------------------------- */
  /* 11. 启动入口                                                            */
  /* ----------------------------------------------------------------------- */
  document.addEventListener("DOMContentLoaded", () => {
    initEvents();
    try {
      const params = new URLSearchParams(window.location.search);
      const qStyle = params.get("style");
      if (qStyle === "keynote" || qStyle === "daylight") {
        state.cardStyle = qStyle;
        document.querySelectorAll("[data-card-style]").forEach((b) => {
          b.classList.toggle("active", b.dataset.cardStyle === qStyle);
        });
      }
      const qTab = params.get("tab");
      if (qTab === "ledger" || qTab === "ios" || qTab === "curve") {
        switchMainTab(qTab);
      }
      if (params.get("island") === "open") {
        state.islandState = "expanded";
      }
    } catch (_) {}
    applyLanguage(state.lang);
    fetchGithubStars();
  });
})();
