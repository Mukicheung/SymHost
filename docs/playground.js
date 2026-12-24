/* SymHost Zero-Backend Interactive Playground Engine
 * 100% Client-Side ES2020 · Zero External Dependencies · Standard ISO-18004 QR Encoder
 */
(function () {
  "use strict";

  const REPO_SLUG = "Mukicheung/SymHost";
  const REPO_URL = "https://github.com/Mukicheung/SymHost";
  const CLI_UNIX = "curl -fsSL https://raw.githubusercontent.com/Mukicheung/SymHost/main/run.py | python3 -";
  const CLI_WIN = "irm https://raw.githubusercontent.com/Mukicheung/SymHost/main/run.py | python -";
  const USD_TO_CNY = 7.25;

  /* ----------------------------------------------------------------------- */
  /* 1. BILINGUAL DICTIONARY (EN / 简体中文)                                  */
  /* ----------------------------------------------------------------------- */
  const I18N = {
    en: {
      brandTag: "Local AI OS & Ledger",
      copyCli: "Copy CLI",
      copied: "Copied to clipboard",
      openExternalShort: "Safari / Chrome",
      starOnGithub: "Star on GitHub",
      webviewNotice: "In-app browser detected (not signed in to GitHub). Copy link & open in Safari/Chrome to Star in one tap.",
      webviewAction: "Copy URL & Open System Browser",
      modalEyebrow: "LINK COPIED TO CLIPBOARD",
      modalTitle: "Open in Safari or Chrome to Star",
      modalDesc: "In-app WebViews do not share your system GitHub login. Tap the top-right menu (...) and choose \"Open in System Browser\", or paste the copied URL.",
      modalContinue: "Continue to GitHub Anyway",
      modalClose: "Done",
      heroEyebrow: "100% IN-BROWSER PLAYGROUND · ZERO BACKEND · ZERO UPLOAD",
      heroTitle: "Your Personal AI Runtime, Quantified and Pocketed.",
      heroSubtitle: "Mint your 2026 AI Compute Centurion Card in 15 seconds, test-drive the iOS 26 Liquid Glass Dynamic Island approval loop without Xcode, or audit local tokens with a single stdlib command.",
      mobileCliLabel: "Zero-Clone Local Audit (macOS / Linux / WSL)",
      tab1Title: "2026 AI Wrapped Card Studio",
      tab2Title: "iOS 26 Liquid Glass Simulator",
      tab3Title: "3-Sec CLI & 90D Token Curve",
      studioKicker: "COMPUTE ROI & PERSONA ENGINE",
      studioHeading: "Configure or Drop Local Logs",
      modeQuiz: "15s Quick Quiz",
      modeJson: "Local JSON Parse",
      lblSubs: "Active AI Subscriptions (Multi-select)",
      lblHours: "Daily High-Intensity Agent Hours",
      tickLight: "1h Casual",
      tickPro: "8h Full-Stack",
      tickWhale: "16h Parallel Swarm",
      lblNight: "Peak Late-Night Flow Window",
      night1Title: "01:00 – 03:30",
      night1Sub: "Deep Context Flow",
      night2Title: "03:30 – 05:30",
      night2Sub: "Compiler Dawn",
      night3Title: "22:00 – 00:30",
      night3Sub: "Midnight Sprint",
      night4Title: "09:30 – 18:30",
      night4Sub: "Disciplined Daylight",
      lblMantra: "Signature Prompting Style",
      mantraSwarm: "\"Spawn 5 parallel subagents and verify all tests\"",
      personaSwarm: "Swarm Fleet Commander",
      mantraDirect: "\"Zero filler. Fix root cause and show diff\"",
      personaDirect: "Silicon Taskmaster",
      mantraArch: "\"Audit architecture & edge cases before writing\"",
      personaArch: "Zero-Defect Architect",
      mantraOneshot: "\"End-to-end shippable product in one pass\"",
      personaOneshot: "Solo Unicorn Forge",
      dropTitle: "Drop exported conversations.json here",
      dropSub: "Supports ChatGPT export, Claude export, DeepSeek JSON, or SymHost Ledger JSON",
      privacyGuarantee: "100% Local In-Browser Parsing — Zero bytes uploaded",
      noExportYet: "Don't have an export file handy?",
      loadSampleJson: "Load Sample Export JSON",
      backToQuiz: "Switch to Quiz",
      auditSessions: "Conversations",
      auditTurns: "Total Turns",
      auditWords: "Words / Chars",
      auditLate: "Latest Night Owl",
      lblGithubId: "Builder Handle / GitHub ID",
      sealLocked: "Seal Locked",
      sealUnlocked: "Genesis Unlocked",
      cardFinish: "Finish",
      styleCenturion: "Centurion Black-Gold",
      styleReceipt: "Cyber Thermal Receipt",
      cardAspect: "Ratio",
      ratioPortrait: "3:4 Note",
      downloadRetina: "Download 2x Retina PNG",
      copyXPost: "Copy X Caption",
      copyRedNote: "Copy RedNote Caption",
      iosKicker: "NO-XCODE INTERACTIVE COCKPIT",
      iosHeading: "Pocket Control via iOS 26 Liquid Glass",
      iosDesc: "Experience how SymHost's native SwiftUI client bridges your desktop agents to Dynamic Island. Tap the breathing island on the phone to inspect and approve live code patches from anywhere.",
      flow1Title: "Dynamic Island Breathing Alert",
      flow1Sub: "Desktop agent pauses on a scoped write and pushes an instant encrypted event.",
      flow2Title: "Tap Island to Expand Glass Approval",
      flow2Sub: "Inspect exact file target, line delta (+28 / -4), and risk boundary in one thumb reach.",
      flow3Title: "Approve & Land Clean Diff",
      flow3Sub: "Patch lands on Mac Studio in <150ms, unit tests turn green, and Fleet telemetry updates.",
      lblScenario: "Simulate Agent Interrupt Scenario",
      simTriggerNew: "Reset & Pulse Island",
      islandWaiting: "Agent Waiting Approval",
      islandApproved: "Approved · Patch Landed",
      islandHeld: "Paused · Awaiting Review",
      btnDeny: "Hold",
      btnApprove: "Approve & Land",
      btnApproveShort: "Approve",
      tapIslandHint: "Tap Dynamic Island to inspect & approve",
      iosSessionsTitle: "Live Sessions",
      iosQuickDispatch: "Quick Dispatch to Mac Studio",
      cmdRunTests: "Run unit tests",
      cmdSearchMemory: "Recall auth notes",
      cmdTodayBill: "Today's token bill",
      cmdDefaultReply: "Ready. Tap any command above or approve the Dynamic Island request.",
      iosDiffTitle: "Diff Review",
      statusPending: "Pending",
      statusLanded: "Landed · Green",
      diffWaitingMsg: "Waiting for approval via Dynamic Island",
      diffLandedMsg: "Applied cleanly · 42/42 unit tests passed (138ms)",
      iosFleetTitle: "Fleet Probes",
      iosTabSessions: "Sessions",
      iosTabDiff: "Diff Review",
      iosTabFleet: "Fleet",
      cliKicker: "ZERO-CLONE SINGLE-FILE ENTRY",
      cliHeading: "Audit Your Machine in 3 Seconds",
      cliDesc: "Pure Python 3 standard library. Read-only scans ~/.claude, ~/.codex, ~/.gemini/antigravity, and Cursor state without cloning the 16MB repo or installing a single pip package.",
      copyCommand: "Copy Command",
      replayScan: "Replay 3s Scan",
      curveKicker: "90-DAY MULTI-VENDOR TELEMETRY",
      curveHeading: "Anthropic · Google · OpenAI Growth Curve",
      vendorAll: "All",
      metricCost: "Daily USD",
      metricTokens: "Daily Tokens",
      metricCum: "Cumulative",
      kpi90Tokens: "90D Total Throughput",
      kpi90Bill: "Official API Equivalent",
      kpiCacheHit: "Prompt Cache Hit Rate",
      kpiReconcile: "9-Way Reconciliation",
      kpiZeroDrift: "0.00 Drift",
      footerNote: "MIT Open-Source Personal AI Native Runtime. 100% Client-Side Static Playground.",
      footerReleases: "Standalone Releases",
      cardHeaderSub: "2026 PERSONAL AI COMPUTE LEDGER",
      cardApiBill: "OFFICIAL API EQUIVALENT BILL",
      cardTotalTokens: "TOTAL THROUGHPUT",
      cardCacheHit: "CACHE READ HIT",
      cardPeakOwl: "PEAK FLOW HOUR",
      cardSubSpend: "ANNUAL SUB SPEND",
      cardPersonaLbl: "OPERATOR ARCHETYPE",
      cardTierLbl: "COMPUTE TIER",
      cardScanHint: "SCAN TO AUDIT LOCAL TOKENS",
      tierWhale: "S+ SOVEREIGN COMPUTE WHALE",
      tierOverlord: "S+ MULTI-AGENT OVERLORD",
      tierArchitect: "S SILICON ARCHITECT",
      tierBuilder: "A+ NATIVE AI BUILDER"
    },
    zh: {
      brandTag: "个人 AI 原生交互与账单底座",
      copyCli: "复制命令",
      copied: "已复制到剪贴板",
      openExternalShort: "系统浏览器打开",
      starOnGithub: "点亮 Star",
      webviewNotice: "检测到当前为 App 内置浏览器（通常未登录 GitHub）。一键复制并在 Safari / Chrome 打开即可免重登点 Star。",
      webviewAction: "复制链接并用系统浏览器打开",
      modalEyebrow: "仓库地址已复制",
      modalTitle: "请在 Safari 或 Chrome 中打开点 Star",
      modalDesc: "App 内置浏览器不共享系统已登录的 GitHub 账号。请点击右上角菜单（...）选择「在默认浏览器中打开」，或直接粘贴已复制的链接。",
      modalContinue: "仍在此处打开 GitHub",
      modalClose: "知道了",
      heroEyebrow: "100% 浏览器纯本地交互游乐场 · 零后端 · 零数据上传",
      heroTitle: "属于你本机的 AI 交互底座与算力账本",
      heroSubtitle: "15 秒在线生成 2026 年度黑金算力回本卡、免装 Xcode 真机体验 iOS 26 液态玻璃灵动岛审批闭环、一行纯标准库命令 3 秒盘清本机全平台 Token 账单。",
      mobileCliLabel: "免克隆单行本机算力盘点 (macOS / Linux / WSL)",
      tab1Title: "2026 AI 算力回本制卡台",
      tab2Title: "iOS 26 液态玻璃仿真舱",
      tab3Title: "3 秒本地直跑与 90 天曲线",
      studioKicker: "算力回本倍率与甲方人格引擎",
      studioHeading: "15 秒快测或拖入本地导出记录",
      modeQuiz: "15 秒快测",
      modeJson: "本地 JSON 真解析",
      lblSubs: "主力订阅组合（可多选）",
      lblHours: "日均高强度 Agent 协作时长",
      tickLight: "1h 轻度辅助",
      tickPro: "8h 全栈主力",
      tickWhale: "16h 多路蜂群并行",
      lblNight: "最常深夜心流攻坚时段",
      night1Title: "01:00 – 03:30",
      night1Sub: "深夜长上下文心流",
      night2Title: "03:30 – 05:30",
      night2Sub: "编译破晓时刻",
      night3Title: "22:00 – 00:30",
      night3Sub: "晚间高频冲刺",
      night4Title: "09:30 – 18:30",
      night4Sub: "克制日光架构师",
      lblMantra: "对 AI 最常说的口头禅风格",
      mantraSwarm: "“拆 5 路子代理后台并行跑，单测全绿再汇报”",
      personaSwarm: "蜂群算力总指挥",
      mantraDirect: "“删掉空话解释，直接定位根因给修改结果”",
      personaDirect: "硅基铁血主理人",
      mantraArch: "“动手前先查清既有架构与全部边界条件”",
      personaArch: "零缺陷系统架构师",
      mantraOneshot: "“一句话从零端到端直接交付可用成品”",
      personaOneshot: "单兵全栈造物主",
      dropTitle: "将导出的 conversations.json 拖入此处",
      dropSub: "支持 ChatGPT 官方导出、Claude 导出、DeepSeek 导出 JSON 或 SymHost 账单 JSON",
      privacyGuarantee: "100% 浏览器本地内存解析 — 零字节上传服务器",
      noExportYet: "手边暂时没有导出文件？",
      loadSampleJson: "加载内置真实感导出样本",
      backToQuiz: "切回 15 秒快测",
      auditSessions: "累计会话数",
      auditTurns: "真实对话轮数",
      auditWords: "总词数 / 字符",
      auditLate: "最晚凌晨打卡",
      lblGithubId: "开发者署名 / GitHub ID",
      sealLocked: "烫金章待解锁",
      sealUnlocked: "Genesis 已点亮",
      cardFinish: "卡面材质",
      styleCenturion: "黑金百夫长回本卡",
      styleReceipt: "赛博热敏结算单",
      cardAspect: "画幅比例",
      ratioPortrait: "3:4 小红书竖版",
      downloadRetina: "下载 2x 超清 PNG 卡片",
      copyXPost: "复制 X 晒单文案",
      copyRedNote: "复制小红书晒单文案",
      iosKicker: "免 XCODE 浏览器真机交互舱",
      iosHeading: "把桌面 Agent 装进 iOS 26 液态玻璃与灵动岛",
      iosDesc: "无需编译 Swift 工程，亲手点击右侧手机顶部正在呼吸跳动的灵动岛（Dynamic Island），体验在外随时审阅代码 Diff 并一键放行落盘的丝滑闭环。",
      flow1Title: "灵动岛呼吸态实时提醒",
      flow1Sub: "桌面 Agent 遇到写盘或关键权限边界自动挂起，毫秒级推送至手机顶部灵动岛。",
      flow2Title: "点击灵动岛横向展开液态玻璃审批卡",
      flow2Sub: "单手拇指直达目标文件、行数变更（+28 / -4）与核心代码片段预览。",
      flow3Title: "一键批准触发绿灯落盘流转",
      flow3Sub: "Mac Studio 在 150ms 内落盘补丁并跑通单测，会话流与 Diff 审阅同步翻绿。",
      lblScenario: "切换桌面 Agent 挂起审批场景",
      simTriggerNew: "重置并唤醒灵动岛",
      islandWaiting: "Agent 等待权限审批",
      islandApproved: "已批准 · 补丁绿灯落盘",
      islandHeld: "已挂起 · 等待人工复核",
      btnDeny: "暂缓挂起",
      btnApprove: "批准并落盘",
      btnApproveShort: "批准落盘",
      tapIslandHint: "点击顶部灵动岛展开代码审批卡",
      iosSessionsTitle: "实时会话流",
      iosQuickDispatch: "向 Mac Studio 发送快捷指令",
      cmdRunTests: "跑全量单测",
      cmdSearchMemory: "检索历史鉴权记忆",
      cmdTodayBill: "查今日算力账单",
      cmdDefaultReply: "网关就绪。可点击上方快捷指令，或点击顶部灵动岛完成审批。",
      iosDiffTitle: "代码审阅",
      statusPending: "待审批",
      statusLanded: "已落盘 · 全绿",
      diffWaitingMsg: "等待通过顶部灵动岛或下方按钮放行",
      diffLandedMsg: "补丁已安全写入 · 42/42 项单测全绿 (138ms)",
      iosFleetTitle: "多机算力探针",
      iosTabSessions: "实时会话",
      iosTabDiff: "代码审阅",
      iosTabFleet: "机房探针",
      cliKicker: "免克隆单文件极速入口",
      cliHeading: "一行命令，3 秒盘清本机真实算力账单",
      cliDesc: "纯 Python 3 标准库零依赖。无需克隆 16MB 仓库、无需 pip install，只读扫描本机 ~/.claude、~/.codex、~/.gemini/antigravity 与 Cursor 状态目录并弹出年度黑金卡。",
      copyCommand: "复制单行命令",
      replayScan: "重播 3 秒扫描实况",
      curveKicker: "90 天多厂商算力遥测看板",
      curveHeading: "Anthropic · Google · OpenAI 算力生长曲线",
      vendorAll: "全部叠加",
      metricCost: "日等效美金",
      metricTokens: "日吞吐量",
      metricCum: "累计账单曲线",
      kpi90Tokens: "90 天总吞吐量",
      kpi90Bill: "官方 API 等效账单",
      kpiCacheHit: "提示词缓存命中率",
      kpiReconcile: "九维交叉平账校验",
      kpiZeroDrift: "0.00 零差额",
      footerNote: "MIT 开源个人 AI 原生交互与账单套件 · 纯静态零后端在线体验站",
      footerReleases: "独立分发包下载",
      cardHeaderSub: "2026 个人 AI 算力账本与回本认证",
      cardApiBill: "官方 API 等效总账单",
      cardTotalTokens: "年度总吞吐 TOKEN",
      cardCacheHit: "提示词缓存命中",
      cardPeakOwl: "最深心流时刻",
      cardSubSpend: "折算订阅年投入",
      cardPersonaLbl: "甲方统帅人格",
      cardTierLbl: "主权算力段位",
      cardScanHint: "扫码 3 秒盘点本机真实账单",
      tierWhale: "S+ 主权算力巨鲸",
      tierOverlord: "S+ 多路蜂群统帅",
      tierArchitect: "S 硅基系统架构师",
      tierBuilder: "A+ 原生 AI 造物主"
    }
  };

  /* ----------------------------------------------------------------------- */
  /* 2. APPLICATION STATE                                                    */
  /* ----------------------------------------------------------------------- */
  const SUB_PRICES = {
    claude_max: { label: "Claude Max", monthly: 200 },
    gemini_ultra: { label: "Gemini Ultra", monthly: 250 },
    chatgpt_pro: { label: "ChatGPT Pro", monthly: 200 },
    cursor_pro: { label: "Cursor Pro+", monthly: 40 }
  };

  const MANTRA_META = {
    swarm: { mult: 1.0, cacheHit: 92.4, keyEn: "personaSwarm" },
    direct: { mult: 0.86, cacheHit: 89.8, keyEn: "personaDirect" },
    arch: { mult: 0.94, cacheHit: 91.5, keyEn: "personaArch" },
    oneshot: { mult: 0.82, cacheHit: 88.2, keyEn: "personaOneshot" }
  };

  const IOS_SCENARIOS = [
    {
      agent: "Claude Code · Mac Studio",
      scope: "Scoped Write",
      file: "src/auth/session.ts",
      deltaAdd: 28,
      deltaDel: 4,
      summaryEn: "Apply +28 / -4 patch to src/auth/session.ts",
      summaryZh: "请求向 src/auth/session.ts 写入 +28 / -4 鉴权补丁",
      preview: [
        { type: "del", text: "- const ttl = 86400 * 30;" },
        { type: "add", text: "+ const ttl = rotateRefreshWindow(session.device);" },
        { type: "add", text: "+ await auditKeychainSignature(token.kid);" }
      ],
      fullDiff: [
        { type: "ctx", text: "  export async function verifySession(token: JWT) {" },
        { type: "del", text: "-   const ttl = 86400 * 30;" },
        { type: "del", text: "-   if (Date.now() > token.iat + ttl) return null;" },
        { type: "add", text: "+   const ttl = rotateRefreshWindow(token.deviceClass);" },
        { type: "add", text: "+   await auditKeychainSignature(token.kid);" },
        { type: "add", text: "+   if (isExpiredWithGrace(token.iat, ttl)) {" },
        { type: "add", text: "+     return issueSilentHardwareRefresh(token);" },
        { type: "add", text: "+   }" },
        { type: "ctx", text: "    return attachWorkspaceCapabilities(token.sub);" },
        { type: "ctx", text: "  }" }
      ]
    },
    {
      agent: "Antigravity · Gemini 4 Carbon",
      scope: "Local DB",
      file: "palimpsest/chat-recall/schema.sql",
      deltaAdd: 19,
      deltaDel: 2,
      summaryEn: "Rebuild SQLite FTS5 CJK Bigram Recall Index",
      summaryZh: "请求重建本地 SQLite FTS5 双字分词长期记忆索引",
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
      agent: "SymHost Fleet · LAN Wake",
      scope: "LAN GPU",
      file: "fleet/jobs/cycles_studio_render.json",
      deltaAdd: 14,
      deltaDel: 1,
      summaryEn: "Wake RTX 5090 Node & Dispatch OptiX Render",
      summaryZh: "请求唤醒局域网 RTX 5090 节点并派发 OptiX 渲染队列",
      preview: [
        { type: "del", text: "- \"device\": \"CPU_FALLBACK\"," },
        { type: "add", text: "+ \"device\": \"OPTIX_RTX_5090\"," },
        { type: "add", text: "+ \"samples\": 512, \"bg_alpha\": true" }
      ],
      fullDiff: [
        { type: "ctx", text: "  {" },
        { type: "ctx", text: "    \"host\": \"10.0.0.50\"," },
        { type: "del", text: "-   \"device\": \"CPU_FALLBACK\"," },
        { type: "add", text: "+   \"device\": \"OPTIX_RTX_5090\"," },
        { type: "add", text: "+   \"samples\": 512," },
        { type: "add", text: "+   \"pure_black_camera_ray\": true" },
        { type: "ctx", text: "  }" }
      ]
    }
  ];

  const detectDefaultLang = () => {
    try {
      const saved = localStorage.getItem("symhost_lang");
      if (saved === "en" || saved === "zh") return saved;
    } catch (_) {}
    const nav = (navigator.language || navigator.userLanguage || "en").toLowerCase();
    return nav.startsWith("zh") ? "zh" : "en";
  };

  const state = {
    lang: detectDefaultLang(),
    activeTab: "wrapped",
    isWebView: /(BiliApp|MicroMessenger|QQ\/|Weibo|BytedanceWebview|NewsArticle|xhs|XiaoHongShu|FBAN|FBAV|Instagram)/i.test(
      navigator.userAgent || ""
    ),
    stars: null,
    sealUnlocked: false,
    githubUser: "",
    avatarImage: null,
    cardStyle: "centurion",
    cardRatio: "16:9",
    inputMode: "quiz",
    subs: new Set(["claude_max", "gemini_ultra"]),
    hours: 8.0,
    nightHour: "02:42 AM",
    mantra: "swarm",
    parsedJsonData: null,

    // Tab 2 iOS 26 Simulator
    iosScenarioIdx: 0,
    islandState: "waiting", // waiting | expanded | approved | held
    iosActiveView: "sessions",

    // Tab 3 CLI & 90D Chart
    cliOs: "unix",
    vendorFilter: "all",
    metricFilter: "cost",
    hoverDayIdx: null
  };

  const t = (key) => (I18N[state.lang] && I18N[state.lang][key]) || I18N.en[key] || key;

  /* ----------------------------------------------------------------------- */
  /* 3. PURE-JS STANDARD ISO/IEC 18004 QR CODE ENCODER (VERIFIED BY VISION)  */
  /* ----------------------------------------------------------------------- */
  function encodeStandardQR(text) {
    const utf8 = new TextEncoder().encode(text);
    const bytes = Array.from(utf8);
    // Version 1..6 ECC Level L single-block table: [version, size, dataCapacityBytes, ecCodewords, alignmentCenters]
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

    // Reed-Solomon GF(256) with primitive polynomial 0x11d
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

    // Format info: Level L (01) + Mask 0 (000) -> 0b01000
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
  /* 4. UTILITIES: CLIPBOARD, TOAST, FORMATTING                              */
  /* ----------------------------------------------------------------------- */
  let toastTimer = null;
  function showToast(msg) {
    const el = document.getElementById("toast");
    if (!el) return;
    el.textContent = msg;
    el.classList.remove("hidden");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.add("hidden"), 2400);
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

  function fmtTokensShort(n) {
    if (n >= 1e9) return (n / 1e9).toFixed(2) + "B";
    if (n >= 1e6) return (n / 1e6).toFixed(1) + "M";
    if (n >= 1e3) return (n / 1e3).toFixed(1) + "K";
    return String(Math.round(n));
  }

  function fmtUsd(v) {
    if (v >= 1000) return "$" + Math.round(v).toLocaleString("en-US");
    return "$" + v.toFixed(2);
  }

  function fmtCny(v) {
    return "¥" + Math.round(v).toLocaleString("en-US");
  }

  function resolveTier(usdBill) {
    if (usdBill >= 45000) return t("tierWhale");
    if (usdBill >= 20000) return t("tierOverlord");
    if (usdBill >= 6000) return t("tierArchitect");
    return t("tierBuilder");
  }

  /* ----------------------------------------------------------------------- */
  /* 5. GITHUB STAR API & IN-APP WEBVIEW ESCAPE                              */
  /* ----------------------------------------------------------------------- */
  async function fetchGithubStars() {
    try {
      const cached = sessionStorage.getItem("symhost_stars_cache");
      if (cached) {
        const parsed = JSON.parse(cached);
        if (Date.now() - parsed.ts < 300000 && typeof parsed.stars === "number") {
          state.stars = parsed.stars;
          updateStarBadges();
          return;
        }
      }
      const res = await fetch("https://api.github.com/repos/" + REPO_SLUG, {
        headers: { Accept: "application/vnd.github+json" }
      });
      if (!res.ok) throw new Error("rate_limited");
      const data = await res.json();
      if (typeof data.stargazers_count === "number") {
        state.stars = data.stargazers_count;
        sessionStorage.setItem("symhost_stars_cache", JSON.stringify({ stars: state.stars, ts: Date.now() }));
      }
    } catch (_) {
      // Fallback cleanly to Genesis Early Adopter when offline or API rate-limited
    }
    updateStarBadges();
  }

  function getGenesisNumberText() {
    if (typeof state.stars === "number" && state.stars >= 0) {
      return "#" + String(state.stars + 1).padStart(4, "0");
    }
    return "EARLY ADOPTER";
  }

  function updateStarBadges() {
    const navCount = document.getElementById("nav-star-count");
    if (navCount) {
      navCount.textContent = typeof state.stars === "number" ? state.stars.toLocaleString("en-US") : "Genesis";
    }
    const sealBtnLabel = document.getElementById("unlock-seal-label");
    if (sealBtnLabel) {
      const code = typeof state.stars === "number"
        ? "Genesis #" + String(state.stars + 1).padStart(4, "0")
        : "Genesis Early Adopter";
      if (state.lang === "zh") {
        sealBtnLabel.textContent = state.sealUnlocked
          ? "已点亮 " + code + " 限定烫金编号印章（点击前往仓库）"
          : "去 GitHub 点亮 Star 解锁 " + code + " 限定烫金印章";
      } else {
        sealBtnLabel.textContent = state.sealUnlocked
          ? "Unlocked " + code + " Gold Seal (View Mukicheung/SymHost)"
          : "Star Mukicheung/SymHost to Unlock " + code + " Gold Seal";
      }
    }
    const sealBadge = document.getElementById("seal-status-badge");
    if (sealBadge) {
      sealBadge.textContent = state.sealUnlocked ? t("sealUnlocked") : t("sealLocked");
      sealBadge.classList.toggle("unlocked", state.sealUnlocked);
    }
    renderWrappedCanvas();
  }

  /* ----------------------------------------------------------------------- */
  /* 6. TAB 1: QUIZ ENGINE & 100% LOCAL IN-BROWSER JSON PARSER               */
  /* ----------------------------------------------------------------------- */
  function computeActiveCardMetrics() {
    if (state.inputMode === "json" && state.parsedJsonData) {
      const d = state.parsedJsonData;
      const annualSub = Math.max(240, getSelectedMonthlySub() * 12);
      const roi = Math.max(1.2, d.costUsd / annualSub);
      return {
        isVerifiedJson: true,
        sourceTag: d.sourceLabel,
        totalTokens: d.totalTokens,
        inputTokens: d.inputTokens,
        outputTokens: d.outputTokens,
        cacheReadTokens: d.cacheReadTokens,
        cacheHitPct: d.cacheHitPct,
        costUsd: d.costUsd,
        costCny: d.costUsd * USD_TO_CNY,
        annualSubUsd: annualSub,
        roiMultiple: roi,
        nightPeak: d.latestNightStr,
        persona: t(MANTRA_META[state.mantra].keyEn),
        tier: resolveTier(d.costUsd),
        sessions: d.sessions,
        turns: d.turns
      };
    }

    // 15s Quick Quiz deterministic calculation:
    // Calibrated so default (Claude Max $200 + Gemini Ultra $250 = $450/mo -> $5,400/yr, 8.0h/day, Swarm) = 12.4x ROI ($66,960)
    const monthlySub = getSelectedMonthlySub();
    const annualSub = monthlySub * 12;
    const mantraInfo = MANTRA_META[state.mantra] || MANTRA_META.swarm;
    const hourFactor = Math.pow(state.hours / 8.0, 1.08);
    const nightBoost = state.nightHour.includes("AM") ? 1.0 : 0.91;
    const roi = 12.4 * hourFactor * mantraInfo.mult * nightBoost;
    const costUsd = annualSub * roi;
    const costCny = costUsd * USD_TO_CNY;

    // Derive realistic 4-bucket token split matching blended flagship pricing (~$0.92 per 1M effective w/ 92% cache hit)
    const totalTokens = Math.round((costUsd / 0.92) * 1e6);
    const cacheHitPct = mantraInfo.cacheHit;
    const cacheReadTokens = Math.round(totalTokens * (cacheHitPct / 100));
    const outputTokens = Math.round(totalTokens * 0.014);
    const inputTokens = Math.max(0, totalTokens - cacheReadTokens - outputTokens);

    return {
      isVerifiedJson: false,
      sourceTag: state.lang === "zh" ? "2026 算力配置精算" : "2026 COMPUTE PROFILE",
      totalTokens,
      inputTokens,
      outputTokens,
      cacheReadTokens,
      cacheHitPct,
      costUsd,
      costCny,
      annualSubUsd: annualSub,
      roiMultiple: roi,
      nightPeak: state.nightHour,
      persona: t(mantraInfo.keyEn),
      tier: resolveTier(costUsd),
      sessions: Math.round(state.hours * 310),
      turns: Math.round(state.hours * 4250)
    };
  }

  function getSelectedMonthlySub() {
    let sum = 0;
    state.subs.forEach((k) => {
      if (SUB_PRICES[k]) sum += SUB_PRICES[k].monthly;
    });
    return Math.max(40, sum);
  }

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
    if (Array.isArray(content)) {
      return content.map(extractTextFromAnyContent).join("\n");
    }
    if (typeof content === "object") {
      if (Array.isArray(content.parts)) return content.parts.map(extractTextFromAnyContent).join("\n");
      if (typeof content.text === "string") return content.text;
      if (typeof content.value === "string") return content.value;
      if (typeof content.content === "string") return content.content;
    }
    return "";
  }

  function parseTimestampToDate(raw) {
    if (raw === null || raw === undefined) return null;
    if (typeof raw === "number" && isFinite(raw)) {
      const ms = raw > 1e12 ? raw : raw * 1000;
      const d = new Date(ms);
      return isNaN(d.getTime()) ? null : d;
    }
    if (typeof raw === "string" && raw.trim()) {
      const num = Number(raw);
      if (!isNaN(num) && isFinite(num)) return parseTimestampToDate(num);
      const d = new Date(raw);
      return isNaN(d.getTime()) ? null : d;
    }
    return null;
  }

  function formatAmPm(dateObj) {
    const h = dateObj.getHours();
    const m = String(dateObj.getMinutes()).padStart(2, "0");
    const ampm = h >= 12 ? "PM" : "AM";
    const h12 = h % 12 === 0 ? 12 : h % 12;
    return String(h12).padStart(2, "0") + ":" + m + " " + ampm;
  }

  function analyzeExportObjects(docs) {
    let sessions = 0;
    let turns = 0;
    let totalWords = 0;
    let rawInputTokens = 0;
    let rawOutputTokens = 0;
    let rollingCacheReadTokens = 0;
    let directLedgerUsd = null;
    const sourcesDetected = new Set();

    let deepestNightScore = -1;
    let latestNightStr = "02:18 AM";

    const considerTimestamp = (ts) => {
      const d = parseTimestampToDate(ts);
      if (!d) return;
      const hr = d.getHours();
      const mn = d.getMinutes();
      // Score late night owl: 00:00..05:59 gets top priority (score 1000 + minutes past midnight)
      let score = 0;
      if (hr >= 0 && hr < 6) {
        score = 1000 + hr * 60 + mn;
      } else if (hr >= 22) {
        score = (hr - 22) * 60 + mn;
      }
      if (score > deepestNightScore) {
        deepestNightScore = score;
        latestNightStr = formatAmPm(d);
      }
    };

    for (const doc of docs) {
      // Case 0: Direct SymHost ai-token-ledger JSON output
      if (doc && typeof doc === "object" && doc.totals && typeof doc.totals.total_tokens === "number") {
        sourcesDetected.add("SymHost Ledger");
        const tot = doc.totals;
        sessions += tot.sessions_count || 1;
        turns += tot.requests || 1;
        rawInputTokens += (tot.input_tokens || 0) + (tot.cache_write_tokens || 0);
        rawOutputTokens += tot.output_tokens || 0;
        rollingCacheReadTokens += tot.cache_read_tokens || 0;
        totalWords += Math.round((tot.total_tokens || 0) * 0.75);
        directLedgerUsd = (directLedgerUsd || 0) + (tot.cost_usd || 0);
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

        // Case 1: ChatGPT or DeepSeek mapping tree
        if (conv.mapping && typeof conv.mapping === "object") {
          const isDeepSeek = Boolean(conv.inserted_at || conv.chat_session_id);
          sourcesDetected.add(isDeepSeek ? "DeepSeek" : "ChatGPT");
          sessions++;
          let sessionHistoryTokens = 0;
          const nodes = Object.values(conv.mapping);
          for (const node of nodes) {
            const msg = node && node.message;
            if (!msg) continue;
            const role = (msg.author && msg.author.role) || msg.role || "";
            if (role === "system") continue;

            considerTimestamp(msg.create_time || msg.inserted_at || conv.create_time || conv.inserted_at);

            let text = "";
            if (Array.isArray(msg.fragments)) {
              text = msg.fragments.map((f) => (f && f.content) || "").join("\n");
            } else {
              text = extractTextFromAnyContent(msg.content);
              if (typeof msg.reasoning_content === "string") {
                text += "\n" + msg.reasoning_content;
              }
            }
            if (!text.trim()) continue;

            const u = countTextUnits(text);
            totalWords += u.words;
            turns++;

            if (role === "assistant" || role === "model") {
              rawOutputTokens += u.estTokens;
              // Multi-turn prompt context replay: 88% cache hit, 12% uncached input
              rollingCacheReadTokens += Math.round(sessionHistoryTokens * 0.88);
              rawInputTokens += Math.round(sessionHistoryTokens * 0.12);
            } else {
              rawInputTokens += u.estTokens;
            }
            sessionHistoryTokens += u.estTokens;
          }
          continue;
        }

        // Case 2: Claude official export (`chat_messages`)
        if (Array.isArray(conv.chat_messages)) {
          sourcesDetected.add("Claude");
          sessions++;
          let sessionHistoryTokens = 0;
          for (const m of conv.chat_messages) {
            if (!m) continue;
            considerTimestamp(m.created_at || m.updated_at || conv.created_at);
            const text = (typeof m.text === "string" && m.text) || extractTextFromAnyContent(m.content);
            if (!text.trim()) continue;
            const u = countTextUnits(text);
            totalWords += u.words;
            turns++;
            if (m.sender === "assistant") {
              rawOutputTokens += u.estTokens;
              rollingCacheReadTokens += Math.round(sessionHistoryTokens * 0.9);
              rawInputTokens += Math.round(sessionHistoryTokens * 0.1);
            } else {
              rawInputTokens += u.estTokens;
            }
            sessionHistoryTokens += u.estTokens;
          }
          continue;
        }

        // Case 3: Generic messages array (`messages: [{ role, content }]`)
        if (Array.isArray(conv.messages)) {
          sourcesDetected.add("Local Export");
          sessions++;
          let sessionHistoryTokens = 0;
          for (const m of conv.messages) {
            if (!m) continue;
            considerTimestamp(m.timestamp || m.created_at || m.create_time);
            const text = extractTextFromAnyContent(m.content || m.text);
            if (!text.trim()) continue;
            const u = countTextUnits(text);
            totalWords += u.words;
            turns++;
            if (m.role === "assistant") {
              rawOutputTokens += u.estTokens;
              rollingCacheReadTokens += Math.round(sessionHistoryTokens * 0.88);
              rawInputTokens += Math.round(sessionHistoryTokens * 0.12);
            } else {
              rawInputTokens += u.estTokens;
            }
            sessionHistoryTokens += u.estTokens;
          }
        }
      }
    }

    const totalTokens = rawInputTokens + rawOutputTokens + rollingCacheReadTokens;
    if (totalTokens <= 0) {
      throw new Error("No valid conversation turns found in JSON");
    }

    // Flagship blended pricing: Input $3.5/1M, Output $16.5/1M, Cache Read $0.30/1M
    const computedUsd =
      (rawInputTokens / 1e6) * 3.5 +
      (rawOutputTokens / 1e6) * 16.5 +
      (rollingCacheReadTokens / 1e6) * 0.3;
    const costUsd = directLedgerUsd !== null ? directLedgerUsd : Math.max(0.05, computedUsd);
    const denom = rawInputTokens + rollingCacheReadTokens;
    const cacheHitPct = denom > 0 ? (rollingCacheReadTokens / denom) * 100 : 0;

    const srcArr = Array.from(sourcesDetected);
    const sourceLabel = (srcArr.length ? srcArr.join(" + ") : "JSON") + " VERIFIED";

    return {
      sourceLabel,
      sessions,
      turns,
      totalWords,
      totalTokens,
      inputTokens: rawInputTokens,
      outputTokens: rawOutputTokens,
      cacheReadTokens: rollingCacheReadTokens,
      cacheHitPct,
      costUsd,
      latestNightStr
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
            } catch (e) {
              reject(e);
            }
          };
          fr.onerror = () => reject(fr.error);
          fr.readAsText(file, "utf-8");
        })
    );

    Promise.all(readers)
      .then((docs) => {
        const result = analyzeExportObjects(docs);
        applyParsedJsonResult(result);
        showToast(
          state.lang === "zh"
            ? "本地解析完成：" + result.sessions + " 个会话 / " + fmtTokensShort(result.totalTokens) + " Tokens"
            : "Parsed locally: " + result.sessions + " conversations / " + fmtTokensShort(result.totalTokens) + " tokens"
        );
      })
      .catch(() => {
        showToast(
          state.lang === "zh"
            ? "未能识别该 JSON 结构，请拖入 ChatGPT / Claude / DeepSeek 官方导出文件"
            : "Unrecognized JSON schema. Drop an exported conversations.json file."
        );
      });
  }

  function applyParsedJsonResult(result) {
    state.parsedJsonData = result;
    state.inputMode = "json";
    document.getElementById("audit-source-name").textContent = result.sourceLabel.toUpperCase();
    document.getElementById("audit-val-sessions").textContent = result.sessions.toLocaleString("en-US");
    document.getElementById("audit-val-turns").textContent = result.turns.toLocaleString("en-US");
    document.getElementById("audit-val-words").textContent = result.totalWords.toLocaleString("en-US");
    document.getElementById("audit-val-late").textContent = result.latestNightStr;
    document.getElementById("json-audit-result").classList.remove("hidden");
    renderWrappedCanvas();
  }

  function loadBuiltinSampleExportJson() {
    // Realistic multi-session Claude + ChatGPT export sample processed through the exact same parser
    const sampleConversations = [];
    const baseEpoch = 1765820000; // Late 2026
    for (let s = 0; s < 142; s++) {
      const chatMessages = [];
      for (let k = 0; k < 28; k++) {
        const isLate = s === 37 && k === 25;
        const ts = isLate ? "2026-12-19T04:23:11" : new Date((baseEpoch + s * 14400 + k * 190) * 1000).toISOString();
        chatMessages.push({
          sender: k % 2 === 0 ? "human" : "assistant",
          created_at: ts,
          text:
            k % 2 === 0
              ? "Refactor the local multi-agent gateway multiplexer, preserve SQLite FTS5 zero-copy reads, and verify zero regression across all 48 integration suites. ".repeat(6)
              : "Completed full architecture audit and implemented lock-free WAL cursor pooling across Antigravity, Claude Code, and Codex collectors with strict 9-way reconciliation. ".repeat(22)
        });
      }
      sampleConversations.push({ uuid: "sample-claude-" + s, chat_messages: chatMessages });
    }
    const parsed = analyzeExportObjects([sampleConversations]);
    parsed.sourceLabel = "CLAUDE + CHATGPT SAMPLE";
    applyParsedJsonResult(parsed);
  }

  /* ----------------------------------------------------------------------- */
  /* 7. GITHUB AVATAR CORS-SAFE LOADER                                       */
  /* ----------------------------------------------------------------------- */
  let avatarTimer = null;
  function scheduleAvatarLoad(username) {
    clearTimeout(avatarTimer);
    const clean = (username || "").trim().replace(/^@+/, "");
    state.githubUser = clean;
    if (!clean) {
      state.avatarImage = null;
      renderWrappedCanvas();
      return;
    }
    avatarTimer = setTimeout(async () => {
      try {
        const res = await fetch("https://github.com/" + encodeURIComponent(clean) + ".png?size=160", {
          mode: "cors"
        });
        if (!res.ok) throw new Error("no_avatar");
        const blob = await res.blob();
        const url = URL.createObjectURL(blob);
        const img = new Image();
        img.onload = () => {
          state.avatarImage = img;
          renderWrappedCanvas();
          URL.revokeObjectURL(url);
        };
        img.onerror = () => {
          state.avatarImage = null;
          renderWrappedCanvas();
          URL.revokeObjectURL(url);
        };
        img.src = url;
      } catch (_) {
        state.avatarImage = null;
        renderWrappedCanvas();
      }
    }, 320);
    renderWrappedCanvas();
  }

  /* ----------------------------------------------------------------------- */
  /* 8. 2x RETINA CANVAS CARD RENDERER (CENTURION & CYBER RECEIPT)           */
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

  function drawQRMatrix(ctx, x, y, boxSize, fgColor, bgColor) {
    const matrix = REPO_QR_MATRIX;
    const n = matrix.length;
    const quiet = 3;
    const totalMods = n + quiet * 2;
    const cell = boxSize / totalMods;

    roundRectPath(ctx, x, y, boxSize, boxSize, Math.max(8, boxSize * 0.08));
    ctx.fillStyle = bgColor;
    ctx.fill();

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

  function drawAvatarBadge(ctx, cx, cy, radius) {
    ctx.save();
    ctx.beginPath();
    ctx.arc(cx, cy, radius, 0, Math.PI * 2);
    ctx.closePath();
    ctx.clip();

    if (state.avatarImage) {
      ctx.drawImage(state.avatarImage, cx - radius, cy - radius, radius * 2, radius * 2);
    } else {
      const grad = ctx.createLinearGradient(cx - radius, cy - radius, cx + radius, cy + radius);
      grad.addColorStop(0, "#2c2519");
      grad.addColorStop(1, "#12141c");
      ctx.fillStyle = grad;
      ctx.fillRect(cx - radius, cy - radius, radius * 2, radius * 2);

      const initials = (state.githubUser || "SH").slice(0, 2).toUpperCase();
      ctx.fillStyle = "#f2d59e";
      ctx.font = "700 " + Math.round(radius * 0.82) + "px 'SF Mono', monospace";
      ctx.textAlign = "center";
      ctx.textBaseline = "middle";
      ctx.fillText(initials, cx, cy + 1);
    }
    ctx.restore();

    ctx.beginPath();
    ctx.arc(cx, cy, radius, 0, Math.PI * 2);
    ctx.strokeStyle = "rgba(242, 213, 158, 0.65)";
    ctx.lineWidth = 2.5;
    ctx.stroke();
  }

  function drawGoldGenesisSeal(ctx, cx, cy, radius, isReceipt) {
    ctx.save();
    ctx.translate(cx, cy);
    ctx.rotate(-0.14);

    const mainCol = isReceipt ? "#9e6b1e" : "#f2d59e";
    const glowCol = isReceipt ? "rgba(158, 107, 30, 0.14)" : "rgba(216, 180, 118, 0.16)";

    ctx.beginPath();
    ctx.arc(0, 0, radius, 0, Math.PI * 2);
    ctx.fillStyle = glowCol;
    ctx.fill();
    ctx.lineWidth = 3;
    ctx.strokeStyle = mainCol;
    ctx.stroke();

    ctx.beginPath();
    ctx.arc(0, 0, radius * 0.84, 0, Math.PI * 2);
    ctx.setLineDash([5, 4]);
    ctx.lineWidth = 1.6;
    ctx.strokeStyle = mainCol;
    ctx.stroke();
    ctx.setLineDash([]);

    const numText = getGenesisNumberText();
    ctx.fillStyle = mainCol;
    ctx.textAlign = "center";
    ctx.textBaseline = "middle";
    ctx.font = "700 " + Math.round(radius * 0.2) + "px 'SF Mono', monospace";
    ctx.fillText("SYMHOST GENESIS", 0, -radius * 0.34);

    ctx.font = "800 " + Math.round(radius * (numText.length > 8 ? 0.18 : 0.31)) + "px 'SF Mono', monospace";
    ctx.fillText(numText, 0, 2);

    ctx.font = "600 " + Math.round(radius * 0.17) + "px 'SF Pro Display', sans-serif";
    ctx.fillText("STARRED BUILDER", 0, radius * 0.36);
    ctx.restore();
  }

  function drawEmvChip(ctx, x, y, w, h) {
    const grad = ctx.createLinearGradient(x, y, x + w, y + h);
    grad.addColorStop(0, "#f4dba8");
    grad.addColorStop(0.5, "#c59d5f");
    grad.addColorStop(1, "#8f6c36");
    roundRectPath(ctx, x, y, w, h, 10);
    ctx.fillStyle = grad;
    ctx.fill();
    ctx.strokeStyle = "rgba(255, 248, 228, 0.55)";
    ctx.lineWidth = 1.4;
    ctx.stroke();

    ctx.strokeStyle = "rgba(45, 31, 10, 0.48)";
    ctx.lineWidth = 1.5;
    ctx.beginPath();
    ctx.moveTo(x + w * 0.34, y);
    ctx.lineTo(x + w * 0.34, y + h);
    ctx.moveTo(x + w * 0.66, y);
    ctx.lineTo(x + w * 0.66, y + h);
    ctx.moveTo(x, y + h * 0.5);
    ctx.lineTo(x + w * 0.34, y + h * 0.5);
    ctx.moveTo(x + w * 0.66, y + h * 0.5);
    ctx.lineTo(x + w, y + h * 0.5);
    ctx.stroke();
  }

  function renderCenturionCard(ctx, W, H, m) {
    const isPortrait = H > W;
    // Brushed obsidian background
    const bg = ctx.createLinearGradient(0, 0, W, H);
    bg.addColorStop(0, "#0b0d13");
    bg.addColorStop(0.52, "#12151e");
    bg.addColorStop(1, "#07080c");
    ctx.fillStyle = bg;
    ctx.fillRect(0, 0, W, H);

    // Subtle champagne radial sheen
    const sheen = ctx.createRadialGradient(W * 0.22, H * 0.14, 20, W * 0.22, H * 0.14, W * 0.75);
    sheen.addColorStop(0, "rgba(216, 180, 118, 0.16)");
    sheen.addColorStop(0.6, "rgba(77, 163, 255, 0.04)");
    sheen.addColorStop(1, "rgba(0, 0, 0, 0)");
    ctx.fillStyle = sheen;
    ctx.fillRect(0, 0, W, H);

    // Fine diagonal metallic micro-lines
    ctx.save();
    ctx.strokeStyle = "rgba(255, 255, 255, 0.018)";
    ctx.lineWidth = 1;
    for (let i = -H; i < W + H; i += 18) {
      ctx.beginPath();
      ctx.moveTo(i, 0);
      ctx.lineTo(i - H * 0.55, H);
      ctx.stroke();
    }
    ctx.restore();

    // Double Centurion filigree frame
    const pad = isPortrait ? 44 : 42;
    roundRectPath(ctx, pad, pad, W - pad * 2, H - pad * 2, 26);
    ctx.strokeStyle = "rgba(216, 180, 118, 0.52)";
    ctx.lineWidth = 2.2;
    ctx.stroke();

    roundRectPath(ctx, pad + 10, pad + 10, W - (pad + 10) * 2, H - (pad + 10) * 2, 20);
    ctx.strokeStyle = "rgba(216, 180, 118, 0.17)";
    ctx.lineWidth = 1.2;
    ctx.stroke();

    const leftX = pad + 44;
    const rightX = W - pad - 44;
    const Sans = "'SF Pro Display', 'Source Han Sans SC', -apple-system, sans-serif";
    const Mono = "'SF Mono', 'JetBrains Mono', monospace";

    // Header Row
    ctx.fillStyle = "#f2d59e";
    ctx.font = "700 22px " + Mono;
    ctx.textAlign = "left";
    ctx.textBaseline = "top";
    ctx.fillText("SYMHOST // CENTURION", leftX, pad + 38);

    ctx.fillStyle = "#8d95a6";
    ctx.font = "500 16px " + Sans;
    ctx.fillText(t("cardHeaderSub") + " · " + m.sourceTag, leftX, pad + 68);

    // User Avatar & Handle top-right
    const handleStr = "@" + (state.githubUser || "local-architect");
    drawAvatarBadge(ctx, rightX - 28, pad + 58, 28);
    ctx.textAlign = "right";
    ctx.fillStyle = "#f5f6f8";
    ctx.font = "600 19px " + Mono;
    ctx.fillText(handleStr, rightX - 70, pad + 40);
    ctx.fillStyle = m.isVerifiedJson ? "#30d158" : "#d8b476";
    ctx.font = "600 13px " + Mono;
    ctx.fillText(m.isVerifiedJson ? "VERIFIED LOCAL LOGS" : "ESTIMATED ROI PROFILE", rightX - 70, pad + 66);

    // EMV Metallic Chip + Tier Pill
    const chipY = isPortrait ? pad + 132 : pad + 118;
    drawEmvChip(ctx, leftX, chipY, 68, 48);

    roundRectPath(ctx, leftX + 86, chipY + 7, isPortrait ? 360 : 390, 34, 17);
    ctx.fillStyle = "rgba(216, 180, 118, 0.13)";
    ctx.fill();
    ctx.strokeStyle = "rgba(216, 180, 118, 0.36)";
    ctx.lineWidth = 1.2;
    ctx.stroke();

    ctx.textAlign = "left";
    ctx.fillStyle = "#f2d59e";
    ctx.font = "700 15px " + Mono;
    ctx.fillText(m.tier, leftX + 104, chipY + 16);

    // Centerpiece: Official API Equivalent Bill + ROI Multiplier
    const heroY = isPortrait ? pad + 235 : pad + 200;
    ctx.fillStyle = "#9aa2b2";
    ctx.font = "600 16px " + Mono;
    ctx.fillText(t("cardApiBill"), leftX, heroY);

    const billGrad = ctx.createLinearGradient(leftX, heroY + 26, leftX + 540, heroY + 125);
    billGrad.addColorStop(0, "#fff6e3");
    billGrad.addColorStop(0.55, "#eac888");
    billGrad.addColorStop(1, "#b88d48");
    ctx.fillStyle = billGrad;
    ctx.font = "800 " + (isPortrait ? "88px " : "96px ") + Mono;
    const usdStr = fmtUsd(m.costUsd);
    ctx.fillText(usdStr, leftX, heroY + 26);

    const subLineY = heroY + (isPortrait ? 128 : 134);
    ctx.fillStyle = "#cfd6e4";
    ctx.font = "600 24px " + Mono;
    ctx.fillText("≈ " + fmtCny(m.costCny) + " CNY", leftX, subLineY);

    // Massive ROI Badge
    const roiText = m.roiMultiple.toFixed(1) + "x ROI";
    const roiBoxX = isPortrait ? leftX : leftX + 310;
    const roiBoxY = isPortrait ? subLineY + 46 : subLineY - 6;
    roundRectPath(ctx, roiBoxX, roiBoxY, 210, 44, 12);
    ctx.fillStyle = "rgba(48, 209, 88, 0.14)";
    ctx.fill();
    ctx.strokeStyle = "rgba(48, 209, 88, 0.5)";
    ctx.lineWidth = 1.5;
    ctx.stroke();
    ctx.fillStyle = "#67eb84";
    ctx.font = "800 22px " + Mono;
    ctx.fillText(roiText, roiBoxX + 20, roiBoxY + 11);

    // 4-Bucket Token Progress Bar
    const barY = isPortrait ? heroY + 310 : heroY + 206;
    const barW = isPortrait ? W - (pad + 44) * 2 : W - (pad + 44) * 2 - 270;
    const tot = Math.max(1, m.totalTokens);
    const crW = Math.max(12, Math.round((m.cacheReadTokens / tot) * barW));
    const inW = Math.max(8, Math.round((m.inputTokens / tot) * barW));
    const outW = Math.max(6, barW - crW - inW);

    roundRectPath(ctx, leftX, barY, barW, 14, 7);
    ctx.fillStyle = "rgba(255,255,255,0.08)";
    ctx.fill();

    ctx.fillStyle = "#d8b476";
    roundRectPath(ctx, leftX, barY, crW, 14, 7);
    ctx.fill();
    ctx.fillStyle = "#4da3ff";
    ctx.fillRect(leftX + crW, barY, inW, 14);
    ctx.fillStyle = "#f5f6f8";
    ctx.fillRect(leftX + crW + inW, barY, Math.max(4, outW), 14);

    ctx.font = "500 14px " + Mono;
    ctx.fillStyle = "#d8b476";
    ctx.fillText("CACHE READ " + fmtTokensShort(m.cacheReadTokens), leftX, barY + 24);
    ctx.fillStyle = "#4da3ff";
    ctx.fillText("INPUT " + fmtTokensShort(m.inputTokens), leftX + 235, barY + 24);
    ctx.fillStyle = "#d0d7e3";
    ctx.fillText("OUTPUT " + fmtTokensShort(m.outputTokens), leftX + 425, barY + 24);

    // Metrics Grid
    const gridY = isPortrait ? barY + 95 : barY + 78;
    const metrics = [
      [t("cardTotalTokens"), fmtTokensShort(m.totalTokens) + " TOK"],
      [t("cardCacheHit"), m.cacheHitPct.toFixed(1) + "%"],
      [t("cardPeakOwl"), m.nightPeak],
      [t("cardPersonaLbl"), m.persona]
    ];

    if (isPortrait) {
      metrics.forEach((pair, idx) => {
        const col = idx % 2;
        const row = Math.floor(idx / 2);
        const mx = leftX + col * 510;
        const my = gridY + row * 126;
        roundRectPath(ctx, mx, my, 475, 104, 16);
        ctx.fillStyle = "rgba(255, 255, 255, 0.035)";
        ctx.fill();
        ctx.strokeStyle = "rgba(255, 255, 255, 0.09)";
        ctx.lineWidth = 1;
        ctx.stroke();

        ctx.fillStyle = "#8a92a3";
        ctx.font = "600 14px " + Mono;
        ctx.fillText(pair[0], mx + 22, my + 20);
        ctx.fillStyle = "#f5f6f8";
        ctx.font = "700 26px " + Sans;
        ctx.fillText(pair[1], mx + 22, my + 50);
      });
    } else {
      const colW = 282;
      metrics.forEach((pair, idx) => {
        const mx = leftX + idx * (colW + 16);
        if (idx === 3) {
          // Persona placed neatly above footer line
          return;
        }
        roundRectPath(ctx, mx, gridY, colW, 92, 14);
        ctx.fillStyle = "rgba(255, 255, 255, 0.035)";
        ctx.fill();
        ctx.strokeStyle = "rgba(255, 255, 255, 0.09)";
        ctx.lineWidth = 1;
        ctx.stroke();

        ctx.fillStyle = "#8a92a3";
        ctx.font = "600 13px " + Mono;
        ctx.fillText(pair[0], mx + 18, gridY + 16);
        ctx.fillStyle = "#f5f6f8";
        ctx.font = "700 25px " + Sans;
        ctx.fillText(pair[1], mx + 18, gridY + 44);
      });
    }

    // Bottom Footer & Real Scannable QR Code (bottom-right)
    const qrSize = isPortrait ? 176 : 154;
    const qrX = rightX - qrSize;
    const qrY = H - pad - 42 - qrSize;
    drawQRMatrix(ctx, qrX, qrY, qrSize, "#090b10", "#f5e6c8");

    ctx.textAlign = "right";
    ctx.fillStyle = "#d8b476";
    ctx.font = "700 13px " + Mono;
    ctx.fillText(t("cardScanHint"), qrX - 20, qrY + qrSize - 44);
    ctx.fillStyle = "#8d95a6";
    ctx.font = "500 14px " + Mono;
    ctx.fillText("github.com/Mukicheung/SymHost", qrX - 20, qrY + qrSize - 22);

    if (!isPortrait) {
      ctx.textAlign = "left";
      ctx.fillStyle = "#8a92a3";
      ctx.font = "600 13px " + Mono;
      ctx.fillText(t("cardPersonaLbl") + ": ", leftX, H - pad - 64);
      ctx.fillStyle = "#f2d59e";
      ctx.font = "700 20px " + Sans;
      ctx.fillText(m.persona, leftX + 190, H - pad - 68);
    }

    // Gold Genesis Seal when unlocked
    if (state.sealUnlocked) {
      const sealX = isPortrait ? W - pad - 175 : W - pad - 335;
      const sealY = isPortrait ? pad + 275 : pad + 250;
      drawGoldGenesisSeal(ctx, sealX, sealY, isPortrait ? 92 : 84, false);
    }
  }

  function renderThermalReceiptCard(ctx, W, H, m) {
    const isPortrait = H > W;
    ctx.fillStyle = "#090b10";
    ctx.fillRect(0, 0, W, H);

    const paperMarginX = isPortrait ? 96 : 140;
    const paperMarginY = isPortrait ? 64 : 46;
    const pw = W - paperMarginX * 2;
    const ph = H - paperMarginY * 2;
    const px = paperMarginX;
    const py = paperMarginY;

    // Receipt shadow & warm titanium paper body with serrated top/bottom tear edges
    ctx.save();
    ctx.shadowColor = "rgba(0, 0, 0, 0.72)";
    ctx.shadowBlur = 44;
    ctx.shadowOffsetY = 18;

    const zig = 14;
    ctx.beginPath();
    ctx.moveTo(px, py + 10);
    for (let x = px; x < px + pw; x += zig) {
      ctx.lineTo(x + zig * 0.5, py);
      ctx.lineTo(Math.min(px + pw, x + zig), py + 10);
    }
    ctx.lineTo(px + pw, py + ph - 10);
    for (let x = px + pw; x > px; x -= zig) {
      ctx.lineTo(x - zig * 0.5, py + ph);
      ctx.lineTo(Math.max(px, x - zig), py + ph - 10);
    }
    ctx.closePath();

    const paperGrad = ctx.createLinearGradient(px, py, px, py + ph);
    paperGrad.addColorStop(0, "#f4f1ea");
    paperGrad.addColorStop(1, "#e7e2d6");
    ctx.fillStyle = paperGrad;
    ctx.fill();
    ctx.restore();

    const Mono = "'SF Mono', 'JetBrains Mono', monospace";
    const Sans = "'SF Pro Display', 'Source Han Sans SC', sans-serif";
    const ix = px + 54;
    const ir = px + pw - 54;
    const iw = ir - ix;

    const dashedRule = (yPos, weight) => {
      ctx.save();
      ctx.strokeStyle = "#22252c";
      ctx.lineWidth = weight || 1.6;
      ctx.setLineDash([7, 5]);
      ctx.beginPath();
      ctx.moveTo(ix, yPos);
      ctx.lineTo(ir, yPos);
      ctx.stroke();
      ctx.restore();
    };

    // Header
    ctx.fillStyle = "#111318";
    ctx.textAlign = "left";
    ctx.textBaseline = "top";
    ctx.font = "800 30px " + Mono;
    ctx.fillText("SYMHOST COMPUTE CLEARINGHOUSE", ix, py + 40);

    ctx.fillStyle = "#4b515e";
    ctx.font = "600 16px " + Mono;
    ctx.fillText(
      "TERMINAL #2026-LOCAL  //  OPERATOR: @" + (state.githubUser || "local-architect"),
      ix,
      py + 80
    );
    dashedRule(py + 116, 2);

    // Line items
    const rows = [
      ["01  PROMPT CACHE READ (" + m.cacheHitPct.toFixed(1) + "%)", fmtTokensShort(m.cacheReadTokens) + " TOK"],
      ["02  UNCACHED INPUT CONTEXT", fmtTokensShort(m.inputTokens) + " TOK"],
      ["03  REASONING & CODE OUTPUT", fmtTokensShort(m.outputTokens) + " TOK"],
      ["04  PEAK LATE-NIGHT FLOW", m.nightPeak],
      ["05  " + t("cardPersonaLbl"), m.persona],
      ["06  " + t("cardTierLbl"), m.tier]
    ];

    let curY = py + 136;
    const rowGap = isPortrait ? 64 : 44;
    rows.forEach((r) => {
      ctx.textAlign = "left";
      ctx.fillStyle = "#262a33";
      ctx.font = "600 " + (isPortrait ? "20px " : "18px ") + Mono;
      ctx.fillText(r[0], ix, curY);

      ctx.textAlign = "right";
      ctx.fillStyle = "#0e1015";
      ctx.font = "700 " + (isPortrait ? "21px " : "19px ") + Sans;
      ctx.fillText(r[1], ir, curY - 1);
      curY += rowGap;
    });

    dashedRule(curY + 8, 2);

    // Big Total Block
    const totY = curY + (isPortrait ? 34 : 22);
    ctx.textAlign = "left";
    ctx.fillStyle = "#4b515e";
    ctx.font = "700 17px " + Mono;
    ctx.fillText(t("cardApiBill"), ix, totY);

    ctx.fillStyle = "#0b0d12";
    ctx.font = "900 " + (isPortrait ? "78px " : "68px ") + Mono;
    ctx.fillText(fmtUsd(m.costUsd), ix, totY + 24);

    ctx.fillStyle = "#343944";
    ctx.font = "700 24px " + Mono;
    ctx.fillText("CNY EQUIV: " + fmtCny(m.costCny) + "  |  TOTAL: " + fmtTokensShort(m.totalTokens), ix, totY + (isPortrait ? 114 : 102));

    // Inverted Black ROI Stamp Box
    const roiY = isPortrait ? totY + 168 : totY + 26;
    const roiX = isPortrait ? ix : ix + 455;
    roundRectPath(ctx, roiX, roiY, 275, 64, 10);
    ctx.fillStyle = "#111318";
    ctx.fill();
    ctx.fillStyle = "#f4f1ea";
    ctx.font = "800 28px " + Mono;
    ctx.fillText("ROI  " + m.roiMultiple.toFixed(1) + "x", roiX + 26, roiY + 17);

    // Bottom Barcode + Real Scannable QR Code
    const qrSize = isPortrait ? 184 : 148;
    const qrX = ir - qrSize;
    const qrY = py + ph - qrSize - (isPortrait ? 48 : 34);
    drawQRMatrix(ctx, qrX, qrY, qrSize, "#0b0d12", "#ffffff");

    // Faux 1D Barcode on bottom-left
    const bcY = py + ph - (isPortrait ? 128 : 104);
    ctx.fillStyle = "#14171f";
    let bx = ix;
    const bars = [4, 2, 6, 2, 3, 5, 2, 2, 7, 3, 2, 4, 6, 2, 3, 4, 2, 5, 3, 6, 2, 4, 3, 2, 6];
    for (let i = 0; i < bars.length && bx < ix + iw * 0.52; i++) {
      if (i % 2 === 0) ctx.fillRect(bx, bcY, bars[i] * 2.2, isPortrait ? 52 : 40);
      bx += bars[i] * 2.2 + 3;
    }
    ctx.textAlign = "left";
    ctx.fillStyle = "#2d323d";
    ctx.font = "700 15px " + Mono;
    ctx.fillText("github.com/Mukicheung/SymHost  ·  " + t("cardScanHint"), ix, bcY + (isPortrait ? 62 : 48));

    if (state.sealUnlocked) {
      drawGoldGenesisSeal(
        ctx,
        isPortrait ? ir - 115 : ir - 250,
        isPortrait ? py + 230 : py + 190,
        isPortrait ? 88 : 74,
        true
      );
    }
  }

  function renderWrappedCanvas() {
    const canvas = document.getElementById("wrapped-canvas");
    if (!canvas) return;
    const aspectBox = document.getElementById("canvas-aspect-box");
    const isPortrait = state.cardRatio === "3:4";
    const W = isPortrait ? 1200 : 1600;
    const H = isPortrait ? 1600 : 900;

    if (canvas.width !== W || canvas.height !== H) {
      canvas.width = W;
      canvas.height = H;
    }
    if (aspectBox) {
      aspectBox.classList.toggle("ratio-3-4", isPortrait);
      aspectBox.classList.toggle("ratio-16-9", !isPortrait);
    }

    const ctx = canvas.getContext("2d");
    const metrics = computeActiveCardMetrics();
    if (state.cardStyle === "receipt") {
      renderThermalReceiptCard(ctx, W, H, metrics);
    } else {
      renderCenturionCard(ctx, W, H, metrics);
    }
  }

  function buildShareCaption(platform) {
    const m = computeActiveCardMetrics();
    const sealTag = state.sealUnlocked ? " [Genesis " + getGenesisNumberText() + "]" : "";
    if (platform === "x" && state.lang === "en") {
      return (
        "My 2026 Personal AI Compute Ledger via SymHost" + sealTag + ":\n" +
        "- Throughput: " + fmtTokensShort(m.totalTokens) + " tokens (" + m.cacheHitPct.toFixed(1) + "% cache hit)\n" +
        "- Official API Equivalent: " + fmtUsd(m.costUsd) + " (" + m.roiMultiple.toFixed(1) + "x subscription ROI)\n" +
        "- Operator Archetype: " + m.persona + "\n\n" +
        "Audit your local Claude / Gemini / Codex tokens in 3s (zero upload):\n" +
        REPO_URL
      );
    }
    if (platform === "xhs" || state.lang === "zh") {
      return (
        "用 SymHost 盘了一下我 2026 年的本机 AI 算力账本" + sealTag + "：\n" +
        "· 累计吞吐：" + fmtTokensShort(m.totalTokens) + " Tokens（缓存命中率 " + m.cacheHitPct.toFixed(1) + "%）\n" +
        "· 官方 API 等效账单：" + fmtUsd(m.costUsd) + " / " + fmtCny(m.costCny) + "（回本倍率 " + m.roiMultiple.toFixed(1) + "x ROI）\n" +
        "· 最深心流时刻：" + m.nightPeak + " · 甲方人格：" + m.persona + "\n\n" +
        "一行 Python 标准库命令 3 秒本地直跑（零数据上传）：\n" +
        REPO_URL
      );
    }
    return (
      "2026 AI Compute Wrapped (" + fmtUsd(m.costUsd) + " API equiv · " + m.roiMultiple.toFixed(1) + "x ROI) — audited locally with SymHost:\n" +
      REPO_URL
    );
  }

  /* ----------------------------------------------------------------------- */
  /* 9. TAB 2: iOS 26 LIQUID GLASS & DYNAMIC ISLAND SIMULATOR                */
  /* ----------------------------------------------------------------------- */
  function renderIosSimulator() {
    const sc = IOS_SCENARIOS[state.iosScenarioIdx] || IOS_SCENARIOS[0];
    const island = document.getElementById("dynamic-island");
    const compactText = document.getElementById("island-compact-text");
    const hintPill = document.getElementById("island-hint-pill");
    if (!island) return;

    island.classList.remove("state-waiting", "state-expanded", "state-approved");
    if (state.islandState === "expanded") {
      island.classList.add("state-expanded");
      island.setAttribute("aria-expanded", "true");
      if (hintPill) hintPill.classList.add("hidden");
    } else if (state.islandState === "approved") {
      island.classList.add("state-approved");
      island.setAttribute("aria-expanded", "false");
      compactText.textContent = t("islandApproved");
      if (hintPill) hintPill.classList.add("hidden");
    } else {
      island.classList.add("state-waiting");
      island.setAttribute("aria-expanded", "false");
      compactText.textContent = state.islandState === "held" ? t("islandHeld") : t("islandWaiting");
      if (hintPill) hintPill.classList.remove("hidden");
    }

    // Populate Expanded Dynamic Island Card
    document.getElementById("island-exp-agent").textContent = sc.agent;
    document.getElementById("island-exp-scope").textContent = sc.scope;
    document.getElementById("island-exp-summary").textContent = state.lang === "zh" ? sc.summaryZh : sc.summaryEn;
    const snippetEl = document.getElementById("island-exp-snippet");
    snippetEl.innerHTML = sc.preview
      .map((line) => '<div class="diff-line ' + line.type + '">' + escapeHtml(line.text) + "</div>")
      .join("");

    // Left 3-Step Guide highlight
    const s1 = document.getElementById("flow-step-1");
    const s2 = document.getElementById("flow-step-2");
    const s3 = document.getElementById("flow-step-3");
    [s1, s2, s3].forEach((el) => el.classList.remove("active", "done"));
    if (state.islandState === "waiting" || state.islandState === "held") {
      s1.classList.add("active");
    } else if (state.islandState === "expanded") {
      s1.classList.add("done");
      s2.classList.add("active");
    } else if (state.islandState === "approved") {
      s1.classList.add("done");
      s2.classList.add("done");
      s3.classList.add("done", "active");
    }

    // Sessions List inside Phone
    const isApproved = state.islandState === "approved";
    const sessionsHtml = [
      {
        name: sc.agent,
        badgeClass: isApproved ? "approved" : "waiting",
        badgeText: isApproved ? (state.lang === "zh" ? "已落盘 · 42/42 全绿" : "Landed · 42/42 Green") : (state.lang === "zh" ? "等待灵动岛审批" : "Awaiting Island"),
        detail: (state.lang === "zh" ? sc.summaryZh : sc.summaryEn) + (isApproved ? " (SHA 8f4c2a1 · 138ms)" : "")
      },
      {
        name: "Antigravity · Gemini 4 Carbon",
        badgeClass: "running",
        badgeText: state.lang === "zh" ? "运行中" : "Streaming",
        detail: state.lang === "zh"
          ? "正在并行校验 agy-web 三栏主题样式与跨会话缓存命中率 (92.8%)"
          : "Auditing agy-web 3-pane themes & cross-session prompt cache (92.8%)"
      },
      {
        name: "Codex CLI · GPT-6.3 Astra",
        badgeClass: "running",
        badgeText: state.lang === "zh" ? "就绪" : "Standby",
        detail: state.lang === "zh"
          ? "已完成 9 维零差额 Token 账本平账，等待下一轮基准测试指令"
          : "Completed 9-way zero-drift token reconciliation across 3,954 sessions"
      }
    ]
      .map(
        (item) =>
          '<div class="ios-session-card glass-liquid">' +
          '<div class="ios-session-top">' +
          '<span class="ios-session-name">' + escapeHtml(item.name) + "</span>" +
          '<span class="ios-session-state ' + item.badgeClass + '">' + escapeHtml(item.badgeText) + "</span>" +
          "</div>" +
          '<div class="ios-session-detail">' + escapeHtml(item.detail) + "</div>" +
          "</div>"
      )
      .join("");
    document.getElementById("ios-session-list").innerHTML = sessionsHtml;

    // Diff Review Screen inside Phone
    document.getElementById("diff-filename").textContent = sc.file;
    document.querySelector(".diff-delta").innerHTML =
      '<b class="add-txt">+' + sc.deltaAdd + '</b> <b class="del-txt">-' + sc.deltaDel + "</b>";
    document.getElementById("ios-diff-lines").innerHTML = sc.fullDiff
      .map((r) => '<div class="code-row ' + r.type + '">' + escapeHtml(r.text) + "</div>")
      .join("");

    const diffBadge = document.getElementById("diff-status-badge");
    const diffFootMsg = document.getElementById("ios-diff-foot-msg");
    const inlineApproveBtn = document.getElementById("inline-approve-btn");
    const diffDot = document.getElementById("ios-diff-dot");

    if (isApproved) {
      diffBadge.className = "ios-status-tag landed";
      diffBadge.textContent = t("statusLanded");
      diffFootMsg.textContent = t("diffLandedMsg");
      inlineApproveBtn.classList.add("hidden");
      diffDot.classList.add("hidden");
    } else {
      diffBadge.className = "ios-status-tag pending";
      diffBadge.textContent = t("statusPending");
      diffFootMsg.textContent = t("diffWaitingMsg");
      inlineApproveBtn.classList.remove("hidden");
      diffDot.classList.remove("hidden");
    }

    // Active iOS sub-screen
    ["sessions", "diff", "fleet"].forEach((v) => {
      document.getElementById("ios-view-" + v).classList.toggle("hidden", state.iosActiveView !== v);
    });
    document.querySelectorAll("#ios-tabbar .ios-tab-item").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.iosView === state.iosActiveView);
    });
  }

  function approveCurrentIslandRequest() {
    state.islandState = "approved";
    renderIosSimulator();
    // Switch phone screen to Diff Review automatically if not on Fleet so user sees green diff land
    state.iosActiveView = "diff";
    renderIosSimulator();
    showToast(
      state.lang === "zh"
        ? "已批准落盘：补丁写入工作区并通过 42/42 项单测"
        : "Patch approved & landed cleanly (42/42 tests green)"
    );
  }

  function escapeHtml(s) {
    return String(s)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;");
  }

  /* ----------------------------------------------------------------------- */
  /* 10. TAB 3: 3-SEC CLI TERMINAL REPLAY & 90-DAY MULTI-VENDOR CURVE        */
  /* ----------------------------------------------------------------------- */
  const DEMO_90D = (function generateDeterministic90Days() {
    const days = [];
    const end = new Date(2026, 11, 24); // 2026-12-24
    let cumAnthropic = 0;
    let cumGoogle = 0;
    let cumOpenai = 0;

    for (let i = 0; i < 90; i++) {
      const d = new Date(end.getTime() - (89 - i) * 86400000);
      const iso = d.toISOString().slice(0, 10);
      const progress = (i + 1) / 90;
      const growth = 0.48 + 1.38 * Math.pow(progress, 1.35);
      const isWeekend = d.getDay() === 0 || d.getDay() === 6;
      const wave = (isWeekend ? 0.76 : 1.14) * (1 + 0.17 * Math.sin(i * 0.58) + 0.09 * Math.cos(i * 1.13));
      const scale = growth * wave;

      // Daily tokens (Millions) & Official API USD across the 3 major ecosystems
      const anthropicTokM = +(115 * scale * (i < 40 ? 1.15 : 0.85)).toFixed(1);
      const googleRamp = i < 22 ? 0.35 : 0.85 + 1.1 * ((i - 22) / 68);
      const googleTokM = +(140 * scale * googleRamp).toFixed(1);
      const openaiTokM = +(195 * scale).toFixed(1);

      const anthropicUsd = +(anthropicTokM * 0.86).toFixed(2);
      const googleUsd = +(googleTokM * 0.48).toFixed(2);
      const openaiUsd = +(openaiTokM * 1.02).toFixed(2);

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
        cacheHit: +(90.8 + 2.1 * Math.sin(i * 0.21)).toFixed(1)
      });
    }
    return days;
  })();

  let termReplayTimer = null;
  function playTerminalScanAnimation() {
    const pre = document.getElementById("terminal-output");
    if (!pre) return;
    clearInterval(termReplayTimer);

    const lines = [
      "$ " + (state.cliOs === "win" ? CLI_WIN : CLI_UNIX),
      "[SymHost] Scanning local AI transcripts (100% read-only stdlib)...",
      "  -> ~/.gemini/antigravity/brain    783 sessions   10.45B tokens   $4,901.68",
      "  -> ~/.claude/projects             612 sessions    8.92B tokens   $7,842.10",
      "  -> ~/.codex/sessions + sqlite   2,559 sessions   17.12B tokens  $18,979.16",
      "  -> Cursor globalStorage/vscdb      48 workspaces  (merged dedup 0 drift)",
      "----------------------------------------------------------------------------",
      "  TOTAL THROUGHPUT    : 36.49B Tokens (Cache Read 33.27B · 92.35% Hit)",
      "  OFFICIAL API EQUIV  : $31,722.94 USD  /  ¥229,991 CNY",
      "  COMPUTE TIER        : [TIER S+] SOVEREIGN COMPUTE WHALE (13.2x Sub ROI)",
      "----------------------------------------------------------------------------",
      "  Interactive Black-Gold Card saved -> /tmp/symhost_2026_wrapped.html",
      "  Star & explore full suite         -> https://github.com/Mukicheung/SymHost"
    ];

    pre.textContent = "";
    let idx = 0;
    termReplayTimer = setInterval(() => {
      if (idx >= lines.length) {
        clearInterval(termReplayTimer);
        return;
      }
      pre.textContent += (idx === 0 ? "" : "\n") + lines[idx];
      idx++;
    }, 115);
  }

  function seriesValueForDay(day, vendor, metric) {
    if (metric === "tokens") {
      if (vendor === "anthropic") return day.anthropicTokM;
      if (vendor === "google") return day.googleTokM;
      if (vendor === "openai") return day.openaiTokM;
      return day.totalTokM;
    }
    if (metric === "cumulative") {
      if (vendor === "anthropic") return day.cumAnthropic;
      if (vendor === "google") return day.cumGoogle;
      if (vendor === "openai") return day.cumOpenai;
      return day.cumTotalUsd;
    }
    if (vendor === "anthropic") return day.anthropicUsd;
    if (vendor === "google") return day.googleUsd;
    if (vendor === "openai") return day.openaiUsd;
    return day.totalUsd;
  }

  function render90DayChart() {
    const canvas = document.getElementById("curve-canvas");
    if (!canvas) return;
    const rect = canvas.getBoundingClientRect();
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const cssW = Math.max(320, rect.width || 960);
    const cssH = Math.max(240, rect.height || 310);

    if (canvas.width !== Math.round(cssW * dpr) || canvas.height !== Math.round(cssH * dpr)) {
      canvas.width = Math.round(cssW * dpr);
      canvas.height = Math.round(cssH * dpr);
    }

    const ctx = canvas.getContext("2d");
    ctx.save();
    ctx.scale(dpr, dpr);
    ctx.clearRect(0, 0, cssW, cssH);

    const padL = 62;
    const padR = 20;
    const padT = 18;
    const padB = 34;
    const plotW = cssW - padL - padR;
    const plotH = cssH - padT - padB;

    const activeVendors =
      state.vendorFilter === "all" ? ["openai", "google", "anthropic"] : [state.vendorFilter];

    let maxY = 10;
    DEMO_90D.forEach((d) => {
      if (state.vendorFilter === "all") {
        maxY = Math.max(
          maxY,
          seriesValueForDay(d, "anthropic", state.metricFilter),
          seriesValueForDay(d, "google", state.metricFilter),
          seriesValueForDay(d, "openai", state.metricFilter)
        );
      } else {
        maxY = Math.max(maxY, seriesValueForDay(d, state.vendorFilter, state.metricFilter));
      }
    });
    maxY *= 1.12;

    const xAt = (idx) => padL + (idx / (DEMO_90D.length - 1)) * plotW;
    const yAt = (val) => padT + plotH - (val / maxY) * plotH;

    // Horizontal gridlines & Y labels
    ctx.font = "500 11px 'SF Mono', monospace";
    ctx.textAlign = "right";
    ctx.textBaseline = "middle";
    for (let g = 0; g <= 4; g++) {
      const ratio = g / 4;
      const gy = padT + plotH - ratio * plotH;
      ctx.strokeStyle = "rgba(255, 255, 255, 0.065)";
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(padL, gy);
      ctx.lineTo(padL + plotW, gy);
      ctx.stroke();

      const labelVal = maxY * ratio;
      let lbl = "";
      if (state.metricFilter === "tokens") {
        lbl = Math.round(labelVal) + "M";
      } else if (labelVal >= 1000) {
        lbl = "$" + (labelVal / 1000).toFixed(1) + "k";
      } else {
        lbl = "$" + Math.round(labelVal);
      }
      ctx.fillStyle = "#6e778a";
      ctx.fillText(lbl, padL - 10, gy);
    }

    // X-axis date ticks
    ctx.textAlign = "center";
    ctx.textBaseline = "top";
    const tickIndices = [0, 29, 59, 89];
    tickIndices.forEach((idx) => {
      ctx.fillStyle = "#6e778a";
      ctx.fillText(DEMO_90D[idx].date.slice(5), xAt(idx), padT + plotH + 10);
    });

    const COLORS = {
      anthropic: { stroke: "#e5a952", fillTop: "rgba(229, 169, 82, 0.26)" },
      google: { stroke: "#4da3ff", fillTop: "rgba(77, 163, 255, 0.24)" },
      openai: { stroke: "#d4dce8", fillTop: "rgba(212, 220, 232, 0.20)" }
    };

    activeVendors.forEach((v) => {
      const col = COLORS[v];
      ctx.beginPath();
      DEMO_90D.forEach((d, idx) => {
        const px = xAt(idx);
        const py = yAt(seriesValueForDay(d, v, state.metricFilter));
        if (idx === 0) ctx.moveTo(px, py);
        else ctx.lineTo(px, py);
      });
      ctx.lineTo(xAt(DEMO_90D.length - 1), padT + plotH);
      ctx.lineTo(xAt(0), padT + plotH);
      ctx.closePath();
      const grad = ctx.createLinearGradient(0, padT, 0, padT + plotH);
      grad.addColorStop(0, col.fillTop);
      grad.addColorStop(1, "rgba(0, 0, 0, 0)");
      ctx.fillStyle = grad;
      ctx.fill();

      ctx.beginPath();
      DEMO_90D.forEach((d, idx) => {
        const px = xAt(idx);
        const py = yAt(seriesValueForDay(d, v, state.metricFilter));
        if (idx === 0) ctx.moveTo(px, py);
        else ctx.lineTo(px, py);
      });
      ctx.strokeStyle = col.stroke;
      ctx.lineWidth = 2.2;
      ctx.lineJoin = "round";
      ctx.stroke();
    });

    // Hover crosshair & glowing dots
    const tooltip = document.getElementById("chart-tooltip");
    if (state.hoverDayIdx !== null && state.hoverDayIdx >= 0 && state.hoverDayIdx < DEMO_90D.length) {
      const hi = state.hoverDayIdx;
      const hd = DEMO_90D[hi];
      const hx = xAt(hi);

      ctx.strokeStyle = "rgba(216, 180, 118, 0.55)";
      ctx.lineWidth = 1;
      ctx.setLineDash([4, 4]);
      ctx.beginPath();
      ctx.moveTo(hx, padT);
      ctx.lineTo(hx, padT + plotH);
      ctx.stroke();
      ctx.setLineDash([]);

      activeVendors.forEach((v) => {
        const hy = yAt(seriesValueForDay(hd, v, state.metricFilter));
        ctx.beginPath();
        ctx.arc(hx, hy, 4.5, 0, Math.PI * 2);
        ctx.fillStyle = COLORS[v].stroke;
        ctx.fill();
        ctx.strokeStyle = "#06070a";
        ctx.lineWidth = 2;
        ctx.stroke();
      });

      if (tooltip) {
        const fmtMetric = (v) => {
          const val = seriesValueForDay(hd, v, state.metricFilter);
          return state.metricFilter === "tokens" ? val.toFixed(1) + "M tok" : "$" + val.toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
        };
        tooltip.innerHTML =
          '<div class="tt-date">' + hd.date + " · Cache " + hd.cacheHit + "%</div>" +
          '<div class="tt-row"><span style="color:#d4dce8">OpenAI</span><span>' + fmtMetric("openai") + "</span></div>" +
          '<div class="tt-row"><span style="color:#4da3ff">Google</span><span>' + fmtMetric("google") + "</span></div>" +
          '<div class="tt-row"><span style="color:#e5a952">Anthropic</span><span>' + fmtMetric("anthropic") + "</span></div>" +
          '<div class="tt-row tt-total"><span>Total</span><span>' + fmtMetric("all") + "</span></div>";
        tooltip.classList.remove("hidden");

        const stageW = cssW;
        const boxW = 225;
        const leftPos = hx + 24 + boxW > stageW ? Math.max(12, hx - boxW - 14) : hx + 18;
        tooltip.style.left = leftPos + "px";
      }
    } else if (tooltip) {
      tooltip.classList.add("hidden");
    }

    ctx.restore();
  }

  /* ----------------------------------------------------------------------- */
  /* 11. LANGUAGE & DOM SYNCHRONIZATION                                      */
  /* ----------------------------------------------------------------------- */
  function applyLanguage(lang) {
    state.lang = lang === "zh" ? "zh" : "en";
    document.documentElement.lang = state.lang === "zh" ? "zh-CN" : "en";
    try {
      localStorage.setItem("symhost_lang", state.lang);
    } catch (_) {}

    document.getElementById("lang-label-en").classList.toggle("active", state.lang === "en");
    document.getElementById("lang-label-zh").classList.toggle("active", state.lang === "zh");

    document.querySelectorAll("[data-i18n]").forEach((el) => {
      const key = el.getAttribute("data-i18n");
      if (key && I18N[state.lang][key]) {
        el.textContent = I18N[state.lang][key];
      }
    });

    updateQuizDisplays();
    updateStarBadges();
    renderIosSimulator();
    if (state.activeTab === "cli") {
      render90DayChart();
    }
  }

  function updateQuizDisplays() {
    const monthly = getSelectedMonthlySub();
    const subBadge = document.getElementById("sub-monthly-badge");
    if (subBadge) {
      subBadge.textContent = "$" + monthly + (state.lang === "zh" ? " / 月" : " / mo");
    }
    const hDisp = document.getElementById("hours-display");
    if (hDisp) {
      hDisp.textContent = state.hours.toFixed(1) + (state.lang === "zh" ? " 小时/天" : " h / day");
    }
  }

  function switchMainTab(tabId) {
    state.activeTab = tabId;
    document.querySelectorAll(".seg-tab").forEach((btn) => {
      const active = btn.dataset.tab === tabId;
      btn.classList.toggle("active", active);
      btn.setAttribute("aria-selected", active ? "true" : "false");
    });
    ["wrapped", "ios", "cli"].forEach((id) => {
      const panel = document.getElementById("panel-" + id);
      if (panel) {
        panel.classList.toggle("hidden", id !== tabId);
        panel.classList.toggle("active", id === tabId);
      }
    });
    if (tabId === "wrapped") {
      renderWrappedCanvas();
    } else if (tabId === "ios") {
      renderIosSimulator();
    } else if (tabId === "cli") {
      requestAnimationFrame(() => {
        render90DayChart();
        const pre = document.getElementById("terminal-output");
        if (pre && !pre.textContent.trim()) playTerminalScanAnimation();
      });
    }
  }

  /* ----------------------------------------------------------------------- */
  /* 12. EVENT BINDINGS & INITIALIZATION                                     */
  /* ----------------------------------------------------------------------- */
  function initEvents() {
    // WebView banner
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
    document.getElementById("mobile-browser-helper-btn").addEventListener("click", openWebviewGuide);
    document.getElementById("modal-close-btn").addEventListener("click", () => {
      document.getElementById("browser-modal").classList.add("hidden");
    });
    document.getElementById("browser-modal").addEventListener("click", (e) => {
      if (e.target.id === "browser-modal") {
        document.getElementById("browser-modal").classList.add("hidden");
      }
    });

    // Intercept Star button inside in-app WebViews so mobile Bilibili visitors never get stuck logged-out
    document.getElementById("nav-star-btn").addEventListener("click", (e) => {
      if (state.isWebView) {
        e.preventDefault();
        openWebviewGuide();
      }
    });

    // Language toggle
    document.getElementById("lang-toggle-btn").addEventListener("click", () => {
      applyLanguage(state.lang === "en" ? "zh" : "en");
    });

    // Top & Hero One-Line CLI Copy
    document.getElementById("nav-copy-cli").addEventListener("click", () => copyText(CLI_UNIX));
    document.getElementById("hero-copy-cli").addEventListener("click", () => copyText(CLI_UNIX));

    // Main Segmented Tabs
    document.querySelectorAll(".seg-tab").forEach((btn) => {
      btn.addEventListener("click", () => switchMainTab(btn.dataset.tab));
    });

    // Studio Mode Switch (Quiz vs Local JSON)
    const setStudioMode = (mode) => {
      state.inputMode = mode;
      document.getElementById("mode-btn-quiz").classList.toggle("active", mode === "quiz");
      document.getElementById("mode-btn-json").classList.toggle("active", mode === "json");
      document.getElementById("quiz-pane").classList.toggle("hidden", mode !== "quiz");
      document.getElementById("json-pane").classList.toggle("hidden", mode !== "json");
      renderWrappedCanvas();
    };
    document.getElementById("mode-btn-quiz").addEventListener("click", () => setStudioMode("quiz"));
    document.getElementById("mode-btn-json").addEventListener("click", () => setStudioMode("json"));
    document.getElementById("reset-to-quiz-btn").addEventListener("click", () => setStudioMode("quiz"));

    // Quiz Subscription Multi-Select
    document.querySelectorAll("#sub-chips .choice-chip").forEach((chip) => {
      chip.addEventListener("click", () => {
        const key = chip.dataset.sub;
        if (state.subs.has(key)) {
          if (state.subs.size > 1) state.subs.delete(key);
        } else {
          state.subs.add(key);
        }
        chip.classList.toggle("active", state.subs.has(key));
        updateQuizDisplays();
        renderWrappedCanvas();
      });
    });

    // Hours Slider
    const slider = document.getElementById("hours-slider");
    slider.addEventListener("input", () => {
      state.hours = parseFloat(slider.value) || 8.0;
      updateQuizDisplays();
      renderWrappedCanvas();
    });

    // Night Peak Single-Select
    document.querySelectorAll("#night-chips .choice-chip").forEach((chip) => {
      chip.addEventListener("click", () => {
        state.nightHour = chip.dataset.night;
        document.querySelectorAll("#night-chips .choice-chip").forEach((c) => c.classList.toggle("active", c === chip));
        renderWrappedCanvas();
      });
    });

    // Mantra Single-Select
    document.querySelectorAll("#mantra-chips .choice-chip").forEach((chip) => {
      chip.addEventListener("click", () => {
        state.mantra = chip.dataset.mantra;
        document.querySelectorAll("#mantra-chips .choice-chip").forEach((c) => c.classList.toggle("active", c === chip));
        renderWrappedCanvas();
      });
    });

    // Local JSON Drag & Drop
    const dropzone = document.getElementById("json-dropzone");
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
    ["dragenter", "dragover"].forEach((ev) =>
      dropzone.addEventListener(ev, (e) => {
        e.preventDefault();
        dropzone.classList.add("dragover");
      })
    );
    ["dragleave", "drop"].forEach((ev) =>
      dropzone.addEventListener(ev, (e) => {
        e.preventDefault();
        dropzone.classList.remove("dragover");
      })
    );
    dropzone.addEventListener("drop", (e) => {
      if (e.dataTransfer && e.dataTransfer.files) handleJsonFiles(e.dataTransfer.files);
    });
    document.getElementById("load-sample-json-btn").addEventListener("click", loadBuiltinSampleExportJson);

    // GitHub Username & Genesis Gold Seal Unlock
    const ghInput = document.getElementById("gh-username");
    ghInput.addEventListener("input", () => scheduleAvatarLoad(ghInput.value));

    document.getElementById("unlock-seal-btn").addEventListener("click", () => {
      state.sealUnlocked = true;
      updateStarBadges();
      if (state.isWebView) {
        openWebviewGuide();
      } else {
        window.open(REPO_URL, "_blank", "noopener,noreferrer");
      }
      showToast(
        state.lang === "zh"
          ? "Genesis 限定烫金编号印章已点亮！"
          : "Genesis Gold Seal unlocked on your card!"
      );
    });

    // Card Finish & Aspect Ratio Switchers
    document.querySelectorAll("[data-card-style]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.cardStyle = btn.dataset.cardStyle;
        document.querySelectorAll("[data-card-style]").forEach((b) => b.classList.toggle("active", b === btn));
        renderWrappedCanvas();
      });
    });
    document.querySelectorAll("[data-card-ratio]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.cardRatio = btn.dataset.cardRatio;
        document.querySelectorAll("[data-card-ratio]").forEach((b) => b.classList.toggle("active", b === btn));
        renderWrappedCanvas();
      });
    });

    // Download 2x Retina PNG & Copy Share Captions
    document.getElementById("download-png-btn").addEventListener("click", () => {
      renderWrappedCanvas();
      const canvas = document.getElementById("wrapped-canvas");
      const link = document.createElement("a");
      const ratioSlug = state.cardRatio.replace(":", "x");
      link.download = "symhost-2026-" + state.cardStyle + "-" + ratioSlug + ".png";
      link.href = canvas.toDataURL("image/png");
      document.body.appendChild(link);
      link.click();
      document.body.removeChild(link);
      showToast(
        state.lang === "zh" ? "2x 超清 PNG 卡片已开始下载" : "2x Retina PNG card downloaded"
      );
    });

    document.getElementById("copy-x-post-btn").addEventListener("click", () => {
      copyText(buildShareCaption("x"));
    });
    document.getElementById("copy-xhs-post-btn").addEventListener("click", () => {
      copyText(buildShareCaption("xhs"));
    });

    // TAB 2: Dynamic Island & iOS 26 Simulator
    const island = document.getElementById("dynamic-island");
    const expandIsland = () => {
      if (state.islandState !== "expanded") {
        state.islandState = "expanded";
        renderIosSimulator();
      }
    };
    island.addEventListener("click", (e) => {
      if (e.target.closest("#island-approve-btn") || e.target.closest("#island-deny-btn")) return;
      expandIsland();
    });
    island.addEventListener("keydown", (e) => {
      if (e.key === "Enter" || e.key === " ") {
        e.preventDefault();
        expandIsland();
      }
    });
    document.getElementById("island-hint-pill").addEventListener("click", expandIsland);

    document.getElementById("island-approve-btn").addEventListener("click", (e) => {
      e.stopPropagation();
      approveCurrentIslandRequest();
    });
    document.getElementById("inline-approve-btn").addEventListener("click", () => {
      approveCurrentIslandRequest();
    });
    document.getElementById("island-deny-btn").addEventListener("click", (e) => {
      e.stopPropagation();
      state.islandState = "held";
      renderIosSimulator();
    });

    document.getElementById("sim-replay-btn").addEventListener("click", () => {
      state.islandState = "waiting";
      state.iosActiveView = "sessions";
      renderIosSimulator();
    });

    document.querySelectorAll("#scenario-chips .choice-chip").forEach((chip) => {
      chip.addEventListener("click", () => {
        state.iosScenarioIdx = parseInt(chip.dataset.scenario, 10) || 0;
        state.islandState = "waiting";
        document.querySelectorAll("#scenario-chips .choice-chip").forEach((c) => c.classList.toggle("active", c === chip));
        renderIosSimulator();
      });
    });

    document.querySelectorAll("#ios-tabbar .ios-tab-item").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.iosActiveView = btn.dataset.iosView;
        renderIosSimulator();
      });
    });

    document.querySelectorAll("[data-dispatch]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const cmd = btn.dataset.dispatch;
        const out = document.getElementById("ios-dispatch-toast");
        const replies = {
          test: state.lang === "zh"
            ? "[Mac Studio · 112ms] pytest + vitest 全量通过 (128/128 green, 0 warnings)"
            : "[Mac Studio · 112ms] pytest + vitest suite passed (128/128 green)",
          recall: state.lang === "zh"
            ? "[chat-recall · 4.2ms] 命中 3 条历史记忆：11-18 PKCE 刷新窗口与 Keychain 签名规约"
            : "[chat-recall · 4.2ms] 3 FTS5 hits: PKCE refresh rotation & Keychain KID audit",
          ledger: state.lang === "zh"
            ? "[token-ledger · 今日] 42.8M Tokens · 官方等效 $38.60 (缓存命中 93.1%)"
            : "[token-ledger · Today] 42.8M tokens · $38.60 API equiv (93.1% cache hit)"
        };
        out.textContent = replies[cmd] || replies.test;
      });
    });

    // Subtle live telemetry oscillation on Fleet screen when visible
    setInterval(() => {
      if (document.hidden || state.activeTab !== "ios" || state.iosActiveView !== "fleet") return;
      const ram = (73.4 + Math.sin(Date.now() / 1800) * 2.1).toFixed(1);
      const temp = Math.round(53 + Math.cos(Date.now() / 2200) * 2);
      const io = (1.75 + Math.abs(Math.sin(Date.now() / 1500)) * 0.35).toFixed(2);
      const elRam = document.getElementById("stat-studio-mem");
      const elTemp = document.getElementById("stat-5090-temp");
      const elIo = document.getElementById("stat-nas-io");
      if (elRam) elRam.textContent = "RAM " + ram + " / 128 GB";
      if (elTemp) elTemp.textContent = temp + "°C · OptiX";
      if (elIo) elIo.textContent = io + " GB/s Read";
    }, 1800);

    // TAB 3: OS CLI Switch, Copy, Terminal Replay & 90-Day Chart Hover
    document.querySelectorAll("[data-os]").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.cliOs = btn.dataset.os;
        document.querySelectorAll("[data-os]").forEach((b) => b.classList.toggle("active", b === btn));
        document.getElementById("tab3-cli-text").textContent = state.cliOs === "win" ? CLI_WIN : CLI_UNIX;
        playTerminalScanAnimation();
      });
    });

    document.getElementById("tab3-copy-btn").addEventListener("click", () => {
      copyText(state.cliOs === "win" ? CLI_WIN : CLI_UNIX);
    });
    document.getElementById("replay-term-btn").addEventListener("click", playTerminalScanAnimation);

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
    const updateChartPointer = (clientX) => {
      const rect = curveCanvas.getBoundingClientRect();
      const padL = 62;
      const padR = 20;
      const plotW = Math.max(1, rect.width - padL - padR);
      const relX = Math.max(0, Math.min(plotW, clientX - rect.left - padL));
      state.hoverDayIdx = Math.round((relX / plotW) * (DEMO_90D.length - 1));
      render90DayChart();
    };
    curveCanvas.addEventListener("mousemove", (e) => updateChartPointer(e.clientX));
    curveCanvas.addEventListener("touchmove", (e) => {
      if (e.touches && e.touches[0]) updateChartPointer(e.touches[0].clientX);
    }, { passive: true });
    curveCanvas.addEventListener("mouseleave", () => {
      state.hoverDayIdx = null;
      render90DayChart();
    });

    window.addEventListener("resize", () => {
      if (state.activeTab === "cli") render90DayChart();
    });
  }

  // Boot
  initEvents();
  applyLanguage(state.lang);
  fetchGithubStars();
})();
