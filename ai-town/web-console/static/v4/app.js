const $ = (s, r = document) => r.querySelector(s);
const $$ = (s, r = document) => [...r.querySelectorAll(s)];

const EMOJI_RE = /[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{FE0E}\u{FE0F}]/gu;
const esc = (s) =>
  String(s ?? '')
    .replace(EMOJI_RE, '')
    .replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const Q = new URLSearchParams(location.search);
const STILL = Q.has('still');

function detectInitialLang() {
  const qL = (Q.get('lang') || '').toLowerCase();
  if (qL.startsWith('zh')) return 'zh';
  if (qL.startsWith('en')) return 'en';
  try {
    const saved = localStorage.getItem('cockpit_lang');
    if (saved === 'zh' || saved === 'en') return saved;
  } catch {}
  const nav = String(navigator.languages?.[0] || navigator.language || '').toLowerCase();
  return nav.startsWith('zh') ? 'zh' : 'en';
}

const pad2 = (n) => String(n).padStart(2, '0');
const hm = (ms) => {
  const d = new Date(ms);
  return `${pad2(d.getHours())}:${pad2(d.getMinutes())}`;
};
const dayHm = (ms) => {
  if (!ms) return '—';
  const d = new Date(ms),
    now = new Date();
  return (d.toDateString() === now.toDateString() ? '今天 ' : `${d.getMonth() + 1}-${pad2(d.getDate())} `) + hm(ms);
};
const ago = (ms) => {
  if (!ms) return '—';
  const m = Math.max(0, Math.round((Date.now() - ms) / 60000));
  if (m < 1) return '刚刚';
  if (m < 60) return `${m} 分钟前`;
  if (m < 1440) return `${Math.round(m / 60)} 小时前`;
  return `${Math.round(m / 1440)} 天前`;
};
const fmtBytes = (b) => {
  if (b == null || isNaN(b)) return '—';
  if (b >= 1e12) return (b / 1e12).toFixed(1) + ' TB';
  if (b >= 1e9) return Math.round(b / 1e9) + ' GB';
  return Math.round(b / 1e6) + ' MB';
};
const fmtDiskShort = (b) => {
  if (!b) return '—';
  if (b >= 1e12) {
    const tb = b / 1e12;
    return (Math.abs(tb - Math.round(tb)) < 0.15 ? Math.round(tb) : tb.toFixed(1)) + ' TB';
  }
  return Math.round(b / 1e9) + ' GB';
};
const fmtRate = (b) => {
  if (!b || b < 1024) return ['0', 'KB/s'];
  if (b >= 1e6) return [(b / 1e6).toFixed(1), 'MB/s'];
  return [String(Math.round(b / 1e3)), 'KB/s'];
};
const parseSizeStr = (s) => {
  const m = String(s || '').match(/([\d.]+)\s*([KMGT])i?/i);
  if (!m) return 0;
  const k = { K: 1e3, M: 1e6, G: 1e9, T: 1e12 }[m[2].toUpperCase()] || 1;
  return parseFloat(m[1]) * k;
};

const CASE_RULES = [
  [/\btokens?\b/gi, 'Token'],
  [/\bapps?\b/gi, 'App'],
  [/\bapi\b/gi, 'API'],
  [/\bcpu\b/gi, 'CPU'],
  [/\bgpu\b/gi, 'GPU'],
  [/\bssd\b/gi, 'SSD'],
  [/\bnvme\b/gi, 'NVMe'],
  [/\bmac ?mini\b/gi, 'Mac mini'],
  [/\bmac ?studio\b/gi, 'Mac Studio'],
  [/\bcomfyui\b/gi, 'ComfyUI'],
  [/\bmacos\b/gi, 'macOS'],
  [/\biphone\b/gi, 'iPhone'],
  [/\bios\b/gi, 'iOS'],
  [/\bwebhid\b/gi, 'WebHID'],
  [/\brtx ?(\d{4})\b/gi, 'RTX $1'],
];
function fixCase(root) {
  if (!root) return;
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
    acceptNode: (n) => (n.parentElement?.closest('code, a, input, script, style') ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT),
  });
  for (let n; (n = walker.nextNode()); ) {
    let t = n.nodeValue;
    if (!/[a-z]/i.test(t)) continue;
    for (const [re, rep] of CASE_RULES) t = t.replace(re, rep);
    if (t !== n.nodeValue) n.nodeValue = t;
  }
}

const EN_EXACT_MAP = {
  '总览': 'Overview',
  '会话与预览': 'Sessions',
  '能力与项目': 'Projects & Skills',
  '排班与巡检': 'Schedules',
  '机房画廊': 'Fleet Gallery',
  '算力与存储阵列': 'Compute & Storage Fleet',
  '点击任意设备进入单机大图画廊与驻机服务': 'Click any node for hardware details & resident services',
  '进入单机大图画廊 ›': 'Fleet Gallery ›',
  '实时协同流水': 'Live Session Stream',
  '全部会话与消息流 ›': 'All Sessions ›',
  '本机 7 日 Token 用量': '7-Day Token Usage',
  '守护服务与定时排班': 'Services & Schedules',
  '排班详情 ›': 'Schedules ›',
  '硬件详情 ›': 'Hardware ›',
  '存储空间总览': 'Storage Overview',
  '工作区项目直达': 'Workspace Projects',
  '活跃会话': 'Active Sessions',
  '在岗守护服务': 'Active Services',
  '工作区项目': 'Workspace Projects',
  '高频巡逻哨兵': 'Periodic Patrols',
  '运行中': 'Running',
  '近期会话': 'Recent',
  '在岗': 'Active',
  '轮休': 'Idle',
  '等下一班': 'Scheduled',
  '异常': 'Alert',
  '已停用': 'Disabled',
  '刚刚': 'Just now',
  '未命名会话': 'Untitled Session',
  '用户提问': 'User Prompt',
  'AI 回复': 'Assistant',
  '本地活跃会话': 'Local AI Sessions',
  '会话消息实时预览': 'Live Transcript Preview',
  '点击左侧任意会话加载最近消息流': 'Select a session on the left to preview recent turns',
  '在左侧选择一条会话即可预览最近提问与回复。': 'Select a session from the list to inspect recent messages.',
  '暂无本地会话记录': 'No local sessions found',
  '本机暂无近期 AI 会话记录': 'No recent local AI sessions',
  '工作区暂无项目目录': 'No workspace project directories found',
  '工作区项目盘面': 'Workspace Project Matrix',
  '点击行查看驻守守护进程，右侧一键打开本地服务': 'Click any row to inspect bound services',
  '自动化能力与技能矩阵': 'Capabilities & Agent Skills',
  '单机画廊': 'Node Stage',
  '节点并排对比': 'Compare Nodes',
  '节点参数总览': 'Node Specs',
  '在线主力节点': 'Active Primary Node',
  '在线现役节点': 'Active Node',
  '按需待命节点': 'Standby Node',
  '处理器': 'Processor',
  '统一内存': 'Unified Memory',
  '系统内存': 'System Memory',
  '内存占用': 'Memory Used',
  '图形核心': 'Graphics',
  '在岗服务': 'Active Services',
  '实时负载': 'Live Load',
  '待处理': 'Attention',
  '查看详情 ›': 'Details ›',
  '详情': 'Details',
  '未找到匹配项': 'No matching items',
  '主力开发工作站': 'Primary Dev Workstation',
  '本地 AI 会话与开发网关': 'Local AI Sessions & Dev Gateway',
  '持续集成与测试构建': 'CI & Test Build Runner',
  '远程容器编译与自动化回归节点': 'Remote Container Build & Regression Node',
  '移动同步网关': 'Mobile Sync Gateway',
  '桌面总控台': 'Desktop Console',
  '持续集成构建器': 'CI Build Runner',
  '活跃开发': 'Active Dev',
  '常驻': 'Resident',
};

const EN_REGEX_RULES = [
  [/^(\d+)\s*台在线\s*·\s*(\d+)\s*项服务在岗\s*·\s*(\d+)\s*个活跃会话$/, '$1 Online · $2 Active Services · $3 Active Sessions'],
  [/^(\d+)\s*个会话正在执行\s*·\s*24h 流转\s*(\d+)\s*个$/, '$1 Running · $2 Active in 24h'],
  [/^今日 Token 吞吐$/, ' Tokens Today'],
  [/^近 7 日累计$/, '7-Day Total'],
  [/^今日等效折算$/, 'Est. Today'],
  [/^定点排班任务$/, 'Scheduled Jobs'],
  [/^周期巡逻哨兵$/, 'Patrol Timers'],
  [/^(\d+)\s*分钟前$/, '$1m ago'],
  [/^(\d+)\s*小时前$/, '$1h ago'],
  [/^(\d+)\s*天前$/, '$1d ago'],
  [/^内存\s*([\d.—]+)\s*GB\s*·\s*(\d+)\s*在岗$/, 'Mem $1 GB · $2 Active'],
  [/^已用\s*([^·]+)\s*·\s*可用\s*([^/]+)\/\s*共\s*(.+)$/, 'Used $1 · Free $2 / Total $3'],
  [/^(\d+)%\s*·\s*剩\s*(.+)$/, '$1% · $2 free'],
  [/^全部\s*(\d+)\s*个项目\s*›$/, 'All $1 Projects ›'],
  [/^(\d+)\/(\d+)\s*项能力近 7 日活跃$/, '$1/$2 capabilities active in 7d'],
  [/^共扫描到最近\s*(\d+)\s*个本地会话，点击任意一行在右侧预览对话$/, '$1 sessions indexed · click any row to preview'],
  [/^(.+)\s*·\s*共\s*(\d+)\s*条消息$/, '$1 · $2 messages'],
  [/^正在运行会话$/, 'Running Sessions'],
  [/^本地会话总数$/, 'Indexed Sessions'],
  [/^在线节点$/, 'Online Nodes'],
  [/^24h 共活跃\s*(\d+)\s*个$/, '$1 active in 24h'],
  [/^本机实时统计$/, 'Local telemetry'],
  [/^共配置\s*(\d+)\s*台设备$/, '$1 nodes configured'],
  [/^共\s*(\d+)\s*个现役独立项目\s*·\s*(\d+)\/(\d+)\s*项自动化能力已接通$/, '$1 Workspace Projects · $2/$3 Capabilities Ready'],
  [/^近 7 天共\s*(\d+)\s*项能力产生真实执行记录$/, '$1 capabilities executed in the past 7 days'],
  [/^近 7 日\s*(\d+)\s*次$/, '$1 runs / 7d'],
  [/^常驻就绪$/, 'Ready'],
  [/^按需直调$/, 'On-demand'],
  [/^触发：(.+)$/, 'Trigger: $1'],
  [/^(\d+)\/(\d+)\s*在岗$/, '$1/$2 Active'],
  [/^驻机服务名册$/, 'Resident Service Roster'],
  [/^共\s*(\d+)\s*项\s*·\s*在岗\s*(\d+)\s*项$/, '$1 Total · $2 Active'],
  [/^(\d+)\s*机并排对比$/, 'Compare $1 Nodes'],
  [/^(\d+)\s*节点参数总览$/, '$1-Node Specs Comparison'],
  [/^\/\s*(\d+)\s*在岗$/, '/ $1 Active'],
  [/^(\d+)\s*项$/, '$1'],
  [/^(\d+)\s*个$/, '$1'],
];

function translateTextValue(raw) {
  const lead = raw.match(/^\s*/)?.[0] || '';
  const trail = raw.match(/\s*$/)?.[0] || '';
  const core = raw.trim();
  if (!core) return raw;
  if (EN_EXACT_MAP[core]) return lead + EN_EXACT_MAP[core] + trail;
  for (const [re, rep] of EN_REGEX_RULES) {
    if (re.test(core)) return lead + core.replace(re, rep) + trail;
  }
  return raw;
}

function applyLangToRoot(root) {
  if (!root || state.lang !== 'en') return;
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
    acceptNode: (n) => (n.parentElement?.closest('code, script, style') ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT),
  });
  for (let n; (n = walker.nextNode()); ) {
    const next = translateTextValue(n.nodeValue);
    if (next !== n.nodeValue) n.nodeValue = next;
  }
}

const setHTML = (el, html) => {
  if (!el) return;
  el.innerHTML = html;
  fixCase(el);
  applyLangToRoot(el);
};

function withModeUrl(url) {
  if (!state.demoOverride) return url;
  const sep = url.includes('?') ? '&' : '?';
  return `${url}${sep}demo=${state.demoOverride}`;
}
const fetchJSON = (url) => fetch(withModeUrl(url), { cache: 'no-store' }).then((r) => r.json()).catch(() => null);

function showToast(msg) {
  const el = $('#toast');
  if (!el) return;
  el.textContent = msg;
  el.classList.add('is-on');
  clearTimeout(showToast._t);
  showToast._t = setTimeout(() => el.classList.remove('is-on'), 2400);
}

// ───────────────── 动态算力节点元数据（由后端 /api/town 的 nodes 动态下发，支持 1~N 台集群） ─────────────────
let NODE_ORDER = ['local'];
let NODE_META = {
  local: {
    name: 'Local Mac',
    shortRole: '本机工作站 · 会话与常驻服务',
    role: '本机工作站 · 本地会话、守护服务与存储监控',
    code: 'MC',
    kind: 'mac',
    local: true,
    img: '/v3/assets/mac-studio.webp',
    fans: [],
    nas: 0,
  },
};

function syncNodesFromBackend(nodes) {
  if (!Array.isArray(nodes) || !nodes.length) return;
  const nextOrder = nodes.map((n) => n.id);
  const changed = JSON.stringify(nextOrder) !== JSON.stringify(NODE_ORDER);
  NODE_ORDER = nextOrder;
  NODE_META = Object.fromEntries(
    nodes.map((n, idx) => [
      n.id,
      {
        name: n.name || n.id,
        shortRole: n.shortRole || n.role || '计算节点',
        role: n.role || n.shortRole || '计算节点',
        code: n.code || `N${idx + 1}`,
        kind: n.kind || 'mac',
        local: Boolean(n.local),
        img: n.img || '/v3/assets/mac-studio.webp',
        fans: n.fans || [],
        nas: Number(n.nas || 0),
      },
    ])
  );
  if (state.infraIdx >= NODE_ORDER.length) state.infraIdx = 0;
  if (changed) {
    galBuilt = false;
  }
  const cmpBtn = $('#infraCompareBtn');
  if (cmpBtn) {
    cmpBtn.textContent = NODE_ORDER.length > 1 ? `${NODE_ORDER.length} 机并排对比` : '节点参数总览';
  }
}

const STATE_INFO = {
  on: ['在岗', 'is-on'],
  rest: ['轮休', ''],
  sick: ['异常', 'is-err'],
  off: ['已停用', ''],
};

let state = {
  lang: detectInitialLang(),
  demoOverride: Q.has('demo') ? (Q.get('demo') === '0' ? '0' : '1') : '',
  isDemoActive: false,
  isAutoDemo: false,
  localSessionCount: 0,
  town: null,
  live: null,
  tickets: null,
  caps: null,
  projects: null,
  schedule: null,
  hub: null,
  usage: null,
  selectedSid: '',
  sessionPreview: null,
  previewLoading: false,
  view: 'overview',
  infraMode: 'stage',
  infraIdx: 0,
  ticketFilter: 'all',
  botFilter: '',
  drawerKey: '',
  badges: {},
  unitMap: {},
};

function rebuildMaps() {
  const crew = state.town?.crew || [];
  state.unitMap = Object.fromEntries(crew.map((u) => [u.id, u]));
  state.badges = {};
  for (const m of NODE_ORDER) {
    const code = NODE_META[m].code;
    crew
      .filter((u) => u.machine === m)
      .sort((a, b) => a.key.localeCompare(b.key))
      .forEach((u, idx) => {
        state.badges[u.id] = `${code}-${String(idx + 1).padStart(3, '0')}`;
      });
  }
}

const fleetOf = (id) => (state.live?.fleet || state.town?.fleet || {})[id];
const hwOf = (id) => (state.live?.hw || {})[id];
const machState = (id) => (state.town?.machines || {})[id] || {};
const isMacNode = (id) => (NODE_META[id]?.kind || 'mac') === 'mac';
const isGpuNode = (id) => (NODE_META[id]?.kind || '') === 'gpu';
const isStandby = (id) => {
  const ms = machState(id);
  if (ms.standby) return true;
  if (!NODE_META[id]?.local && isGpuNode(id) && !hwOf(id) && !fleetOf(id)?.online) return true;
  return false;
};
const isOnline = (id) => {
  if (isStandby(id)) return false;
  if (isMacNode(id)) return Boolean(NODE_META[id]?.local || fleetOf(id)?.online || machState(id).online);
  return Boolean(hwOf(id) || fleetOf(id)?.online || machState(id).online);
};
const statVal = (id, label) => fleetOf(id)?.stats?.find((s) => s.label === label);
const waitReason = () => null;

// ───────────────── 导航横线与分段器滑块 ─────────────────
function syncNavIndicator() {
  const ind = $('#navInd');
  const active = $('#mainNav .tab.is-on');
  if (!ind || !active || active.offsetWidth <= 0) return;
  const pad = 14;
  ind.style.width = `${Math.max(16, active.offsetWidth - pad * 2)}px`;
  ind.style.transform = `translateX(${active.offsetLeft + pad}px)`;
}

function syncInfraSeg() {
  const seg = $('#infraSeg');
  const pill = $('#infraSegPill');
  const active = seg?.querySelector('.seg-btn.is-on');
  if (!seg || !pill || !active || active.offsetWidth <= 0) return;
  pill.style.width = `${active.offsetWidth}px`;
  pill.style.transform = `translateX(${active.offsetLeft - 3}px)`;
}

const VIEW_ALIASES = {
  overview: 'overview',
  town: 'overview',
  work: 'work',
  ideas: 'work',
  matrix: 'matrix',
  caps: 'matrix',
  projects: 'matrix',
  schedule: 'schedule',
  plan: 'schedule',
  infra: 'infra',
};

function switchView(rawView, pushHash = true) {
  const v = VIEW_ALIASES[rawView] || 'overview';
  state.view = v;
  $$('#mainNav .tab').forEach((b) => b.classList.toggle('is-on', b.dataset.nav === v));
  syncNavIndicator();

  for (const id of ['overview', 'work', 'matrix', 'schedule', 'infra']) {
    const pane = $('#view-' + id);
    if (pane) {
      const entering = pane.hidden && id === v;
      pane.hidden = id !== v;
      if (entering && !STILL) {
        pane.classList.remove('view-enter');
        void pane.offsetWidth;
        pane.classList.add('view-enter');
        setTimeout(() => pane.classList.remove('view-enter'), 550);
      }
    }
  }

  if (v === 'overview') renderOverview();
  else if (v === 'work') renderWork();
  else if (v === 'matrix') renderMatrix();
  else if (v === 'schedule') renderSchedule();
  else if (v === 'infra') {
    renderInfra();
    requestAnimationFrame(() => {
      syncInfraSeg();
      layoutGallery(0);
    });
  }

  if (pushHash && !STILL) {
    history.replaceState(null, '', location.pathname + location.search + '#' + v);
  }
  window.scrollTo({ top: 0, behavior: 'instant' });
}

// ───────────────── 顶部状态与真实待办事项过滤 ─────────────────
function isDiskIssueResolved(key) {
  if (!key?.startsWith('disk:')) return false;
  const [, host, mount] = key.split(':');
  const liveVol = (state.town?.disks?.[host] || []).find((v) => v.mount === mount);
  return Boolean(liveVol && Number(liveVol.pct) < 90);
}

function collectActionItems() {
  const items = [];
  const iss = state.town?.health?.issues || {};
  const hub = state.hub;
  const appr = (hub?.jobs || []).filter((j) => j.status === 'awaiting_approval');
  if (appr.length) items.push({ title: `${appr.length} 项派活待确认`, desc: appr[0].title, act: 'hub' });
  if (hub?.alert?.level === 'bad') items.push({ title: '派活中枢提示', desc: hub.alert.text, act: 'hub' });
  const sysBad = Object.entries(iss).filter(([k, v]) => !k.startsWith('acct:') && v.level !== 'info' && !isDiskIssueResolved(k));
  for (const [, v] of sysBad) items.push({ title: v.name || '巡检提示', desc: v.detail || '', act: 'issues' });
  const sickUnits = (state.town?.crew || []).filter((u) => u.state === 'sick');
  if (sickUnits.length && !sysBad.length) {
    items.push({ title: `${sickUnits.length} 项定时服务异常`, desc: sickUnits.map((u) => u.name).slice(0, 3).join('、'), act: `unit:${sickUnits[0].id}` });
  }
  return items;
}

function syncStaticChromeLang() {
  const isEn = state.lang === 'en';
  document.documentElement.lang = isEn ? 'en' : 'zh-CN';
  document.title = isEn ? 'SymHost Cockpit · Personal AI & Fleet Console' : 'SymHost Cockpit · AI 小镇随身总控';
  const navLabels = isEn
    ? { overview: 'Overview', work: 'Sessions', matrix: 'Projects & Skills', schedule: 'Schedules', infra: 'Fleet Gallery' }
    : { overview: '总览', work: '会话与预览', matrix: '能力与项目', schedule: '排班与巡检', infra: '机房画廊' };
  $$('#mainNav .tab').forEach((b) => {
    const k = b.dataset.nav;
    if (navLabels[k]) b.textContent = navLabels[k];
  });
  const sLbl = $('#searchTriggerLabel');
  if (sLbl) sLbl.textContent = isEn ? 'Search · /' : '搜索 · /';
  const sInp = $('#spotlightInput');
  if (sInp) {
    sInp.placeholder = isEn
      ? 'Search nodes, services, projects or ports (e.g. :8886)'
      : '搜索设备、守护服务、独立项目或端口号（如 :8886）';
  }
  const langBtn = $('#langSwitchBtn');
  if (langBtn) langBtn.textContent = isEn ? '中文' : 'EN';

  const workH1 = $('#view-work .view-head h1');
  const workSub = $('#view-work .view-head .view-sub');
  if (workH1) workH1.textContent = isEn ? 'Local AI Sessions & Live Transcripts' : '本地 AI 会话与消息预览';
  if (workSub) {
    workSub.textContent = isEn
      ? 'Scans local Antigravity, Claude Code & Codex CLI transcripts — click any session to preview messages'
      : '原生扫描本机 Antigravity、Claude Code 与 Codex CLI 会话，点击任意会话即可在右侧预览最近对话流';
  }
  const matH1 = $('#view-matrix .view-head h1');
  if (matH1) matH1.textContent = isEn ? 'Capabilities & Workspace Projects' : '能力与项目';
  const schH1 = $('#view-schedule .view-head h1');
  const schSub = $('#view-schedule .view-head .view-sub');
  if (schH1) schH1.textContent = isEn ? 'Schedules & Service Patrols' : '排班与巡检';
  if (schSub) {
    schSub.textContent = isEn
      ? '24-hour execution timeline, scheduled triggers & periodic background sentinels'
      : '24 小时运行排班、定时任务触发记录与高频后台哨兵';
  }
  const stageBtn = $('#infraSeg [data-imode="stage"]');
  if (stageBtn) stageBtn.textContent = isEn ? 'Node Stage' : '单机画廊';
  const cmpBtn = $('#infraCompareBtn');
  if (cmpBtn) {
    cmpBtn.textContent = NODE_ORDER.length > 1
      ? (isEn ? `Compare ${NODE_ORDER.length} Nodes` : `${NODE_ORDER.length} 机并排对比`)
      : (isEn ? 'Node Specs' : '节点参数总览');
  }
  requestAnimationFrame(syncNavIndicator);
}

function updateDemoTogglePill() {
  const btn = $('#demoModeBtn');
  if (!btn) return;
  btn.hidden = false;
  const isEn = state.lang === 'en';
  btn.classList.toggle('is-demo', state.isDemoActive);
  if (state.isDemoActive) {
    btn.textContent = isEn ? 'Demo Data · Live Host' : '演示数据 · 切看本机';
    btn.title = isEn
      ? 'Showing synthetic demo dataset (click to inspect live local machine)'
      : '当前展示内置合成演示数据（点击切换查看本机真实硬件与空会话实况）';
  } else {
    btn.textContent = isEn ? 'Try Demo' : '演示沙盒';
    btn.title = isEn ? 'Switch to synthetic multi-node demo dataset' : '切换预览内置多节点与满血会话演示数据';
  }
}

function renderTopbar() {
  const crew = state.town?.crew || [];
  const onCount = crew.filter((u) => u.state === 'on').length;
  const onlineNodes = NODE_ORDER.filter((id) => isOnline(id)).length;
  const sess = state.live?.sessions || state.town?.sessions || {};
  const busySess = sess.counts?.busy ?? 0;

  updateDemoTogglePill();
  setHTML($('#topPulse'), `${onlineNodes} 台在线 · ${onCount} 项服务在岗 · ${busySess} 个活跃会话`);

  const h = state.hub;
  const cap = $('#hubCapsule');
  if (cap) {
    if (!h || h.hub_state === 'standalone') {
      cap.hidden = true;
      setHTML(cap, '');
    } else {
      cap.hidden = false;
      const runningN = (h.running || []).length;
      const dotCls = h.hub_state === 'waiting_switch' ? 'is-bad' : h.paused ? '' : 'is-on';
      const stTxt = h.hub_state === 'waiting_switch' ? '等切号' : h.paused ? '已暂停' : runningN ? `${runningN} 在跑` : '值守中';
      const needRes = h.paused || h.hub_state === 'waiting_switch';
      setHTML(
        cap,
        `<button class="pill-hub" data-act="hub" type="button"><span class="dot-state ${dotCls}"></span><span>派活 · ${esc(stTxt)}</span></button>` +
          `<button class="hub-mini-btn" data-hub="${needRes ? 'resume' : 'pause'}" type="button">${needRes ? '续上' : '暂停'}</button>`
      );
    }
  }
}

// ───────────────── NAS 缩略与大图拟真机箱 ─────────────────
function nasMiniChassisHTML(id, slots) {
  const hx = hwOf(id);
  const disks = (hx?.disks || []).slice().sort((a, b) => (a.ssd ? 1 : 0) - (b.ssd ? 1 : 0));
  const items = (disks.length ? disks : Array.from({ length: slots }, () => ({}))).slice(0, slots);
  return `<div class="nas-chassis ${slots === 4 ? 'is-4' : ''}">${items
    .map((d) => `<span class="nas-caddy"><i class="nas-led ${d.ssd ? 'is-ssd' : ''}"></i><i class="nas-latch"></i></span>`)
    .join('')}</div>`;
}

function shortVolName(raw, isSsd) {
  if (!raw) return isSsd ? 'NVMe' : 'SYS';
  const name = raw.split('/').pop() || raw;
  const m = name.match(/^(?:volume|vol)(\d+)$/i);
  if (m) return (isSsd ? 'NVMe ' : '卷 ') + m[1];
  return name.slice(0, 6);
}

function nasHeroChassisHTML(id, slots) {
  const hx = hwOf(id);
  const disks = (hx?.disks || []).slice().sort((a, b) => (a.ssd ? 1 : 0) - (b.ssd ? 1 : 0) || a.dev.localeCompare(b.dev));
  const vols = (hx?.vols || []).filter((v) => v.mount !== '/');
  const items = (disks.length ? disks : Array.from({ length: slots }, (_, i) => ({ dev: `bay${i}`, size: 0 }))).slice(0, slots);
  return `<div class="nas-hero-chassis">
    ${items
      .map((d, idx) => {
        const v = vols.find((vv) => (vv.disks || []).includes(d.dev));
        const pct = v ? Math.round((v.used / v.total) * 100) : 25;
        const io = (d.read || 0) + (d.write || 0);
        const pinCls = io > 2e5 ? 'is-busy' : io > 0 ? 'is-on' : '';
        return `<div class="nas-hero-bay" title="${esc(d.dev)} · ${esc(d.model || '')} · 已用 ${pct}%">
          <div class="nh-top"><span>${pad2(idx + 1)}</span><i class="nh-pin ${pinCls}" data-baydev="${esc(d.dev)}"></i></div>
          <div class="nh-slot"><i class="${pct >= 88 ? 'is-hot' : ''}" style="height:${Math.max(8, pct)}%"></i></div>
          <div class="nh-cap">${esc(fmtDiskShort(d.size))}</div>
          <div class="nh-vol">${esc(shortVolName(v?.mount, d.ssd))}</div>
        </div>`;
      })
      .join('')}
  </div>`;
}

// ───────────────── 视图 1：总览 ─────────────────
function renderOverview() {
  // 待处理柔和提示条
  const actions = collectActionItems();
  const wb = $('#warnBar');
  if (wb) {
    if (actions.length) {
      wb.hidden = false;
      setHTML(
        wb,
        `<div class="warn-items"><span class="warn-tag">待处理</span>${actions
          .slice(0, 4)
          .map((a) => `<button class="warn-item" data-act="${esc(a.act)}" type="button"><b>${esc(a.title)}</b><span>${esc(a.desc)}</span></button>`)
          .join('')}</div><button class="more-link" data-act="${esc(actions[0].act)}" type="button">查看详情 ›</button>`
      );
    } else {
      wb.hidden = true;
    }
  }

  // 第一层：7 台设备真机卡片
  setHTML(
    $('#fleetGrid'),
    NODE_ORDER.map((id) => {
      const m = NODE_META[id];
      const sb = isStandby(id);
      const ms = machState(id);
      let metric = '待命',
        unit = '',
        pct = 0,
        foot = '按需唤醒';
      if (!sb) {
        if (isMacNode(id)) {
          const c = Number(statVal(id, 'CPU')?.value ?? 0);
          const mem = statVal(id, '内存')?.value ?? '—';
          metric = String(c);
          unit = '% CPU';
          pct = c;
          foot = `内存 ${mem} GB · ${ms.on || 0} 在岗`;
        } else if (isGpuNode(id)) {
          const g = hwOf(id)?.gpu || {};
          const u = Math.round(g.util || Number(statVal(id, 'GPU 利用率')?.value ?? 0));
          metric = String(u);
          unit = '% GPU';
          pct = Math.max(6, u);
          foot = `${g.temp != null ? Math.round(g.temp) + '°C' : '在线'} · 显存 ${g.mem_used ? Math.round(g.mem_used / 2 ** 30) : 0} GB`;
        } else {
          const vols = (hwOf(id)?.vols || []).filter((v) => v.mount !== '/');
          const maxP = vols.length ? Math.max(...vols.map((v) => Math.round((v.used / v.total) * 100))) : 0;
          metric = String(maxP);
          unit = '% 峰值卷';
          pct = maxP;
          foot = `${vols.length} 个存储卷在线`;
        }
      }
      return `<div class="mach-card ${sb ? 'is-standby' : ''}" data-act="infra:${id}">
        <div class="mach-stage">${m.nas ? nasMiniChassisHTML(id, m.nas) : `<img src="${m.img}" alt="${esc(m.name)}">`}</div>
        <div class="mach-name">${esc(m.name)}</div>
        <div class="mach-role">${esc(m.shortRole)}</div>
        <div class="mach-metric">${esc(metric)}<small>${esc(unit)}</small></div>
        <div class="mach-bar"><i class="${pct >= 88 ? 'is-hot' : ''}" style="width:${sb ? 0 : Math.max(5, pct)}%"></i></div>
        <div class="mach-foot">${esc(foot)}</div>
      </div>`;
    }).join('')
  );

  // 第二层左：实时协同流水
  const sess = state.live?.sessions || state.town?.sessions || {};
  const busyN = sess.counts?.busy ?? 0;
  const sess24 = sess.counts?.sessions24h ?? (sess.sessions || []).length;
  const tkList = state.tickets?.tickets || [];
  const patrols = state.schedule?.patrols || [];

  const onUnitCount = (state.town?.crew || []).filter((u) => u.state === 'on').length;
  setHTML($('#ovFeedSub'), `${busyN} 个会话正在执行 · 24h 流转 ${sess24} 个`);
  setHTML(
    $('#ovKpiStrip'),
    `<div class="kpi-cell"><span>活跃会话</span><b>${busyN}<small>/ ${sess24}</small></b></div>
     <div class="kpi-cell"><span>在岗守护服务</span><b>${onUnitCount}<small>项</small></b></div>
     <div class="kpi-cell"><span>工作区项目</span><b>${(state.projects?.projects || []).length}<small>个</small></b></div>
     <div class="kpi-cell"><span>高频巡逻哨兵</span><b>${patrols.length}<small>项</small></b></div>`
  );

  const feeds = [];
  for (const s of (sess.sessions || []).slice(0, 6)) {
    feeds.push({
      ts: s.lastActivity || 0,
      cls: s.status === 'busy' ? 'is-run' : '',
      tag: s.status === 'busy' ? '运行中' : '近期会话',
      title: s.title || '未命名会话',
      meta: `${s.agent || 'Antigravity'} · ${s.machineName || NODE_META[s.machine]?.name || '本机'}${s.project ? ' · ' + s.project : ''}`,
      act: `preview:${s.sid}`,
    });
  }
  for (const t of tkList.slice(0, 2)) {
    feeds.push({
      ts: t.updated || 0,
      cls: t.stage === '执行中' ? 'is-run' : t.stage === '没做成' ? 'is-err' : '',
      tag: t.stage,
      title: t.title,
      meta: `协作工单 · ${t.bot_name} · ${t.category}`,
      act: `ticket:${t.id}`,
    });
  }
  feeds.sort((a, b) => (b.cls === 'is-run' ? 1 : 0) - (a.cls === 'is-run' ? 1 : 0) || b.ts - a.ts);

  setHTML(
    $('#ovFeedList'),
    feeds
      .slice(0, 6)
      .map(
        (f) => `<li class="feed-item is-click" data-act="${esc(f.act)}">
        <span class="tag ${f.cls}">${esc(f.tag)}</span>
        <div style="min-width:0">
          <div class="feed-title">${esc(f.title)}</div>
          <div class="feed-meta">${esc(f.meta)}</div>
        </div>
        <span class="feed-time">${esc(ago(f.ts))}</span>
      </li>`
      )
      .join('') || '<p class="view-sub" style="padding:10px 0">本机暂无近期 AI 会话记录</p>'
  );

  // 第二层右上：本机真实 7 日 Token 用量（由内置 usage_collect.py 采集，无数据时诚实显示 0，绝不伪造 100% 余量）
  const fmtTokShort = (n) => {
    const v = Number(n || 0);
    if (v <= 0) return '0';
    if (v >= 1e8) return (v / 1e8).toFixed(1) + '亿';
    if (v >= 1e6) return (v / 1e6).toFixed(1) + 'M';
    if (v >= 1e3) return Math.round(v / 1e3) + 'K';
    return String(v);
  };
  const isStandaloneHub = !state.hub || state.hub.hub_state === 'standalone';
  const acc0 = !isStandaloneHub ? (state.hub?.usage?.accounts?.[0] || state.hub?.account) : null;
  const hasRealQuota = Boolean(acc0 && (acc0.five?.remaining_pct != null || acc0.five?.pct != null));
  const rawUsageDays = (state.usage?.days || []).slice(-7);
  const sevenDays = rawUsageDays.length
    ? rawUsageDays
    : Array.from({ length: 7 }, (_, i) => {
        const d = new Date(Date.now() - (6 - i) * 86400000);
        return { date: `${d.getFullYear()}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`, total_tokens: 0, cost_usd: 0 };
      });
  const total7dTokens = sevenDays.reduce((a, d) => a + Number(d.total_tokens || 0), 0);
  const todayRec = sevenDays[sevenDays.length - 1] || {};
  const todayTokens = Number(todayRec.total_tokens || 0);
  const todayCost = Number(todayRec.cost_usd || 0);
  const maxBarTok = Math.max(1, ...sevenDays.map((d) => Number(d.total_tokens || 0)));

  const headlineBlock = hasRealQuota
    ? `<div class="big-stat">${Math.max(0, Math.round((acc0.five?.remaining_pct ?? (100 - (acc0.five?.pct ?? 0))) * 10) / 10)}<small>% 5h 窗口余量</small></div>
       <div class="sub-kv">
         <span>今日吞吐 <b>${fmtTokShort(todayTokens)} Token</b></span>
         <span>今日折算 <b>$${todayCost.toFixed(2)}</b></span>
       </div>`
    : `<div class="big-stat">${fmtTokShort(todayTokens)}<small> 今日 Token 吞吐</small></div>
       <div class="sub-kv">
         <span>近 7 日累计 <b>${fmtTokShort(total7dTokens)} Token</b></span>
         <span>今日等效折算 <b>$${todayCost > 0 ? todayCost.toFixed(2) : '0'}</b></span>
       </div>`;

  setHTML(
    $('#ovQuotaCard'),
    `<div class="panel-head">
      <h2>本机 7 日 Token 用量</h2>
      ${!isStandaloneHub ? '<button class="more-link" data-act="hub" type="button">调度舱 ›</button>' : ''}
    </div>
    <div class="chart-card-body">
      <div>${headlineBlock}</div>
      <div class="day-bars">
        ${sevenDays
          .map((d, i) => {
            const tok = Number(d.total_tokens || 0);
            const h = tok > 0 ? Math.max(10, Math.round((tok / maxBarTok) * 100)) : 4;
            const lbl = String(d.date || d.day || '').slice(5);
            return `<div class="db-col ${i === sevenDays.length - 1 ? 'is-today' : ''}" title="${esc(lbl)}: ${tok.toLocaleString()} Token ($${Number(d.cost_usd || 0).toFixed(2)})">
              <span class="db-val">${fmtTokShort(tok)}</span>
              <div class="db-track"><div class="db-fill" style="height:${h}%;opacity:${tok > 0 ? 1 : 0.22}"></div></div>
              <span class="db-lbl">${esc(lbl)}</span>
            </div>`;
          })
          .join('')}
      </div>
    </div>`
  );

  // 第二层右下：排班与后台巡检概览
  const schedItems = state.schedule?.items || [];
  const totalCrew = (state.town?.crew || []).length;
  setHTML(
    $('#ovSleepCard'),
    `<div class="panel-head">
      <h2>守护服务与定时排班</h2>
      <button class="more-link" data-nav="schedule" type="button">排班详情 ›</button>
    </div>
    <div class="chart-card-body">
      <div>
        <div class="big-stat">${onUnitCount}<small>/ ${totalCrew} 在岗</small></div>
        <div class="sub-kv">
          <span>定点排班任务 <b>${schedItems.length} 项</b></span>
          <span>周期巡逻哨兵 <b>${patrols.length} 项</b></span>
        </div>
      </div>
    </div>`
  );

  // 第三层左：存储空间（动态枚举本机挂载卷与所有在线 NAS 卷）
  const vols = [];
  const palette = ['#0071e3', '#32ade6', '#5856d6', '#e8590c', '#8e8e93', '#aeaeb2'];
  let colorIdx = 0;
  for (const id of NODE_ORDER) {
    if (isMacNode(id)) {
      for (const d of state.town?.disks?.[id] || []) {
        const tot = parseSizeStr(d.size) || 5e11;
        const cleanAvail = String(d.avail || '').replace(/Gi$/i, ' GB').replace(/Ti$/i, ' TB');
        const volLabel = d.mount === '/' ? `${NODE_META[id]?.name || id} 系统盘` : `${d.mount.split('/').pop() || d.mount}`;
        vols.push({
          name: volLabel,
          used: parseSizeStr(d.used) || (tot * (d.pct || 20)) / 100,
          total: tot,
          pct: d.pct || 0,
          avail: cleanAvail,
          color: (d.pct || 0) >= 88 ? '#e8590c' : palette[colorIdx++ % palette.length],
        });
      }
    } else if (NODE_META[id]?.nas) {
      for (const v of (hwOf(id)?.vols || []).filter((x) => x.mount !== '/')) {
        const pct = Math.round((v.used / v.total) * 100);
        const nm = v.mount.split('/').pop();
        vols.push({
          name: `${NODE_META[id]?.name || id} ${nm}`,
          used: v.used,
          total: v.total,
          pct,
          avail: fmtBytes(v.avail),
          color: pct >= 88 ? '#e8590c' : palette[colorIdx++ % palette.length],
        });
      }
    }
  }
  const sumTot = vols.reduce((a, x) => a + x.total, 0) || 1;
  const sumUsed = vols.reduce((a, x) => a + x.used, 0);
  const sumFree = Math.max(0, sumTot - sumUsed);

  setHTML(
    $('#ovStorageCard'),
    `<div class="panel-head">
      <div><h2>存储空间总览<span class="panel-sub">已用 ${fmtBytes(sumUsed)} · 可用 ${fmtBytes(sumFree)} / 共 ${fmtBytes(sumTot)}</span></h2></div>
      <button class="more-link" data-nav="infra" type="button">硬件详情 ›</button>
    </div>
    <div class="storage-bar">
      ${vols.map((v) => `<i style="flex:${Math.max(0.015, v.used / sumTot)};background:${v.color}"></i>`).join('')}
      <i style="flex:${Math.max(0.05, sumFree / sumTot)};background:transparent"></i>
    </div>
    <div class="vol-grid">
      ${vols
        .map(
          (v) => `<div class="vol-item">
          <span class="vol-left"><i class="vol-dot" style="background:${v.color}"></i>${esc(v.name)}</span>
          <span class="vol-right ${v.pct >= 88 ? 'is-hot' : ''}">${v.pct}% · 剩 ${esc(v.avail)}</span>
        </div>`
        )
        .join('')}
    </div>`
  );

  // 第三层右：核心工作区项目
  const allProjs = state.projects?.projects || [];
  const projs = allProjs.slice(0, 6);
  const totalCaps = (state.caps?.cards || []).length;
  const activeCaps = (state.caps?.cards || []).filter((c) => (c.runs_7d || 0) > 0).length;
  setHTML(
    $('#ovAppsCard'),
    `<div class="panel-head">
      <div><h2>工作区项目直达<span class="panel-sub">${activeCaps}/${totalCaps} 项能力近 7 日活跃</span></h2></div>
      <button class="more-link" data-nav="matrix" type="button">全部 ${allProjs.length} 个项目 ›</button>
    </div>
    <div class="app-grid">
      ${projs
        .map((p) =>
          p.url
            ? `<a class="app-tile" href="${esc(p.url)}" target="_blank" rel="noopener">
                <div><b>${esc(p.name)}</b><span>${esc(p.status || '本地项目')} · ${esc(p.url.replace(/^https?:\/\//, ''))}</span></div>
                <span class="app-arrow">›</span>
              </a>`
            : `<button class="app-tile" data-act="proj:${esc(p.id)}" type="button" style="text-align:left;cursor:pointer">
                <div><b>${esc(p.name)}</b><span>${esc(p.status || '本地项目')}</span></div>
                <span class="app-arrow">›</span>
              </button>`
        )
        .join('') || '<p class="view-sub">工作区暂无项目目录</p>'}
    </div>`
  );
}

// ───────────────── 视图 2：本地会话与右侧实时消息流预览 ─────────────────
async function selectSessionForPreview(sid) {
  if (!sid) return;
  state.selectedSid = sid;
  state.previewLoading = true;
  renderSessionPreviewPane();
  const data = await fetchJSON('/api/session-preview?sid=' + encodeURIComponent(sid));
  if (state.selectedSid === sid) {
    state.sessionPreview = data;
    state.previewLoading = false;
    renderSessionPreviewPane();
    if (state.view === 'work') renderWorkListOnly();
  }
}

function renderSessionPreviewPane() {
  const box = $('#sessionPreviewBox');
  const sub = $('#previewSub');
  if (!box) return;
  const sessList = (state.live?.sessions || state.town?.sessions || {}).sessions || [];
  if (!sessList.length) {
    if (sub) setHTML(sub, '等待本地会话产生');
    setHTML(
      box,
      `<p class="view-sub" style="padding:14px 4px;line-height:1.6">本机暂无 AI 会话日志。在 Antigravity、Claude Code 或 Codex CLI 中发起对话后，点击左侧会话即可在此实时预览最近消息流。</p>`
    );
    return;
  }
  if (state.previewLoading) {
    if (sub) setHTML(sub, '正在读取本地会话轨迹…');
    setHTML(box, `<p class="view-sub" style="padding:14px 4px">正在加载会话消息流…</p>`);
    return;
  }
  const pv = state.sessionPreview;
  if (!pv || !pv.ok || pv.sid !== state.selectedSid) {
    if (sub) setHTML(sub, '点击左侧任意会话加载最近消息流');
    setHTML(box, `<p class="view-sub" style="padding:14px 4px">在左侧选择一条会话即可预览最近提问与回复。</p>`);
    return;
  }
  if (sub) {
    setHTML(
      sub,
      `${esc(pv.agent || 'Antigravity')}${pv.project ? ' · ' + esc(pv.project) : ''} · 共 ${pv.totalTurns || 0} 条消息`
    );
  }
  const msgs = pv.messages || [];
  if (!msgs.length) {
    setHTML(box, `<p class="view-sub" style="padding:14px 4px">该会话暂无可展示的文本消息。</p>`);
    return;
  }
  setHTML(
    box,
    msgs
      .map((m) => {
        const isUser = m.role === 'user';
        return `<div class="feed-item" style="display:block;padding:12px 14px;border-radius:12px;margin-bottom:8px;background:${isUser ? 'rgba(0,113,227,0.06)' : 'rgba(0,0,0,0.025)'}">
          <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:6px">
            <span class="tag ${isUser ? 'is-run' : ''}">${isUser ? '用户提问' : 'AI 回复'}</span>
            <span class="feed-time">${esc(m.time || '')}</span>
          </div>
          <div style="font-size:13.5px;line-height:1.6;white-space:pre-wrap;word-break:break-word;color:var(--ink,#1d1d1f)">${esc(m.text)}</div>
        </div>`;
      })
      .join('')
  );
}

function renderWorkListOnly() {
  const sess = state.live?.sessions || state.town?.sessions || {};
  const sessList = sess.sessions || [];
  setHTML($('#agySub'), `共扫描到最近 ${sessList.length} 个本地会话，点击任意一行在右侧预览对话`);
  setHTML(
    $('#agyList'),
    sessList
      .slice(0, 24)
      .map((s) => {
        const busy = s.status === 'busy';
        const isSel = s.sid === state.selectedSid;
        return `<li class="feed-item is-click" data-sid="${esc(s.sid)}" style="${isSel ? 'background:rgba(0,113,227,0.08);border-radius:10px;padding-left:10px;padding-right:10px' : ''}">
          <span class="tag ${busy ? 'is-run' : ''}">${busy ? '运行中' : (s.agent || '会话')}</span>
          <div style="min-width:0">
            <div class="feed-title">${esc(s.title || '未命名会话')}</div>
            <div class="feed-meta">${esc(s.machineName || NODE_META[s.machine]?.name || s.machine)}${s.project ? ' · ' + esc(s.project) : ''}</div>
          </div>
          <span class="feed-time">${esc(ago(s.lastActivity))}</span>
        </li>`;
      })
      .join('') || '<p class="view-sub" style="padding:10px 0">暂无本地会话记录</p>'
  );
}

function renderWork() {
  const sess = state.live?.sessions || state.town?.sessions || {};
  const sessList = sess.sessions || [];
  const rawUsageDays = state.usage?.days || [];
  const todayTokens = Number((rawUsageDays[rawUsageDays.length - 1] || {}).total_tokens || 0);
  const fmtTok = todayTokens >= 1e6 ? (todayTokens / 1e6).toFixed(1) + 'M' : (todayTokens >= 1e3 ? Math.round(todayTokens / 1e3) + 'K' : String(todayTokens));

  setHTML(
    $('#workKpiPanel'),
    `<div class="kpi-strip is-plain">
      <div class="kpi-cell"><span>正在运行会话</span><b>${sess.counts?.busy ?? 0}</b><div class="kpi-note">24h 共活跃 ${sess.counts?.sessions24h ?? sessList.length} 个</div></div>
      <div class="kpi-cell"><span>本地会话总数</span><b>${sess.counts?.total ?? sessList.length}</b><div class="kpi-note">Antigravity / Claude / Codex</div></div>
      <div class="kpi-cell"><span>今日 Token 吞吐</span><b>${fmtTok}</b><div class="kpi-note">本机实时统计</div></div>
      <div class="kpi-cell"><span>在线节点</span><b>${NODE_ORDER.filter((id) => isOnline(id)).length}</b><div class="kpi-note">共配置 ${NODE_ORDER.length} 台设备</div></div>
    </div>`
  );

  if (!state.selectedSid && sessList.length > 0) {
    state.selectedSid = sessList[0].sid;
    selectSessionForPreview(state.selectedSid);
  } else if (state.selectedSid && (!state.sessionPreview || state.sessionPreview.sid !== state.selectedSid)) {
    selectSessionForPreview(state.selectedSid);
  }

  renderWorkListOnly();
  renderSessionPreviewPane();
}

// ───────────────── 视图 3：能力与项目 ─────────────────
function renderMatrix() {
  const projs = state.projects?.projects || [];
  const cards = state.caps?.cards || [];
  const wired = cards.filter((c) => c.state === 'ok' || (c.runs_7d || 0) > 0).length;
  setHTML($('#matrixSub'), `共 ${projs.length} 个现役独立项目 · ${wired}/${cards.length} 项自动化能力已接通`);

  setHTML(
    $('#projectRows'),
    projs
      .map((p) => {
        const active = String(p.status || '').includes('活跃') || (p.units_on || 0) > 0;
        const cleanGoal = String(p.goal || '').replace('纯黑总控台', '苹果风总控台');
        return `<li class="proj-row" data-act="proj:${esc(p.id)}">
          <span class="tag ${active ? 'is-run' : ''}">${esc(p.status || (active ? '活跃运行' : '常驻值守'))}</span>
          <span class="proj-name">${esc(p.name)}</span>
          <span class="proj-goal">${esc(cleanGoal)}</span>
          <span class="proj-right">
            <span>${p.units_on ?? 0}/${(p.units || []).length} 在岗</span>
            ${p.url ? `<a href="${esc(p.url)}" target="_blank" rel="noopener" data-stop="1">打开 ›</a>` : ''}
          </span>
        </li>`;
      })
      .join('')
  );

  const active7d = cards.filter((c) => (c.runs_7d || 0) > 0).length;
  setHTML($('#capSub'), `近 7 天共 ${active7d} 项能力产生真实执行记录`);
  setHTML(
    $('#capGrid'),
    cards
      .map((c) => {
        const hasRuns = c.runs_7d != null;
        const n = c.runs_7d ?? 0;
        const uIds = c.units || [];
        const onCnt = uIds.filter((uid) => state.unitMap[uid]?.state === 'on').length;
        const unitLabel = uIds.length ? `${onCnt}/${uIds.length} 在岗` : '按需直调';
        return `<button class="cap-card" data-act="cap:${esc(c.id)}" type="button">
          <div class="cap-top">
            <b>${esc(c.name)}</b>
            <span class="cap-runs ${hasRuns && n > 0 ? '' : 'is-zero'}">${hasRuns ? `近 7 日 ${n} 次` : '常驻就绪'}</span>
          </div>
          <div class="cap-desc">${esc(c.what)}</div>
          <div class="cap-foot">
            <span>触发：${esc(c.trigger)}</span>
            <span>${unitLabel}</span>
          </div>
        </button>`;
      })
      .join('')
  );
}

// ───────────────── 视图 4：排班与睡眠 ─────────────────
function renderSchedule() {
  const sc = state.schedule || {};
  const rawItems = sc.items || [];
  const now = new Date();
  const nowMin = now.getHours() * 60 + now.getMinutes();

  const laneOf = (it) => {
    if (/备份|归档|清理/.test(it.name || '')) return 2;
    if (/日报|推送|通知|统计/.test(it.name || '')) return 1;
    return 0;
  };
  const laneNames = ['系统巡检与守护', '数据采集与报表', '备份与归档维护'];
  const laneBuckets = [[], [], []];
  const flatPoints = [];

  for (const it of rawItems) {
    const times = it.times || [];
    if (!times.length || times.length > 8) continue;
    const ln = laneOf(it);
    times.forEach((m, idx) => {
      const tStr = it.times_text?.[idx] || `${pad2(Math.floor(m / 60))}:${pad2(m % 60)}`;
      const past = m <= nowMin;
      const xPct = (m / 1440) * 100;
      const nearby = laneBuckets[ln].filter((p) => Math.abs(p.xPct - xPct) < 1.35);
      const offset = nearby.length ? (nearby.length % 2 === 1 ? -9 : 9) * Math.ceil(nearby.length / 2) : 0;
      const pt = {
        min: m,
        time: tStr,
        past,
        name: it.name,
        job: it.job || it.name,
        machine: it.machine,
        unit_id: it.unit,
        xPct,
        yOff: Math.max(-13, Math.min(13, offset)),
      };
      laneBuckets[ln].push(pt);
      flatPoints.push(pt);
    });
  }
  flatPoints.sort((a, b) => a.min - b.min);
  const nextJob = flatPoints.find((e) => !e.past) || flatPoints[0];

  setHTML(
    $('#timelinePanel'),
    `<div class="panel-head">
      <div><h2>今日 24 小时排班轴<span class="panel-sub">共 ${flatPoints.length} 个定点班次，点击圆点查看守护服务</span></h2></div>
    </div>
    <div class="tl-box">
      <div class="tl-lanes">
        <div class="tl-now" style="left:calc(118px + (100% - 118px) * ${(nowMin / 1440).toFixed(4)})"><span>${pad2(Math.floor(nowMin / 60))}:${pad2(nowMin % 60)}</span></div>
        ${laneNames
          .map(
            (nm, idx) => `<div class="tl-lane">
            <div class="tl-label">${nm}</div>
            <div class="tl-track">
              ${laneBuckets[idx]
                .map(
                  (pt) =>
                    `<button class="tl-dot ${pt.past ? '' : 'is-future'}" style="left:${pt.xPct.toFixed(2)}%;top:calc(50% + ${pt.yOff}px)" title="${esc(pt.time)} · ${esc(pt.name)}（${esc(NODE_META[pt.machine]?.name || pt.machine)}）" data-act="unit:${esc(pt.unit_id)}" type="button"></button>`
                )
                .join('')}
            </div>
          </div>`
          )
          .join('')}
      </div>
      <div class="tl-hours"><span>00:00</span><span>04:00</span><span>08:00</span><span>12:00</span><span>16:00</span><span>20:00</span><span>24:00</span></div>
    </div>
    ${nextJob ? `<div class="tl-next"><span>下一班触发：<b>${esc(nextJob.name)}</b>（${esc(NODE_META[nextJob.machine]?.name || nextJob.machine)}）</span><b>${esc(nextJob.time)}</b></div>` : ''}`
  );

  const residentUnits = (state.town?.crew || []).filter((u) => u.state === 'on');
  setHTML(
    $('#sleepFullPanel'),
    `<div class="panel-head">
      <div><h2>常驻守护服务状态<span class="panel-sub">当前共 ${residentUnits.length} 项后台服务在岗运行</span></h2></div>
    </div>
    <ul class="feed-list">
      ${residentUnits
        .slice(0, 8)
        .map(
          (u) => `<li class="feed-item is-click" data-act="unit:${esc(u.id)}">
          <span class="tag is-run">在岗</span>
          <div style="min-width:0">
            <div class="feed-title">${esc(u.job || u.name)}</div>
            <div class="feed-meta">${esc(NODE_META[u.machine]?.name || u.machine)}${u.ports?.[0] ? ` · :${u.ports[0]}` : ''}</div>
          </div>
          <span class="feed-time">${esc(u.schedule || '常驻')}</span>
        </li>`
        )
        .join('') || '<p class="view-sub" style="padding:10px 0">当前无常驻服务</p>'}
    </ul>`
  );

  const pushItems = rawItems.slice().sort((a, b) => (a.times?.[0] ?? 9999) - (b.times?.[0] ?? 9999));

  setHTML(
    $('#pushPanel'),
    `<div class="panel-head">
      <div><h2>定点定时任务排班<span class="panel-sub">按今日触发时间顺序排列</span></h2></div>
    </div>
    <ul class="feed-list">
      ${pushItems
        .slice(0, 10)
        .map((p) => {
          const sent = p.last?.ts ? dayHm(p.last.ts * 1000) : p.next_text || '待触发';
          const st = p.last?.text ? ` · ${p.last.text}` : '';
          return `<li class="feed-item">
            <span class="tag">${esc(p.times_text?.[0] || '定时')}</span>
            <div style="min-width:0">
              <div class="feed-title">${esc(p.name)}</div>
              <div class="feed-meta">${esc(sent)}${esc(st)}</div>
            </div>
          </li>`;
        })
        .join('') || '<p class="view-sub" style="padding:10px 0">当前无定点排班任务</p>'}
    </ul>`
  );

  const patrols = sc.patrols || [];
  setHTML(
    $('#patrolPanel'),
    `<div class="panel-head">
      <div><h2>高频后台巡逻哨兵<span class="panel-sub">${patrols.length} 个分钟级与小时级常驻循环任务</span></h2></div>
    </div>
    <div class="unit-grid">
      ${patrols
        .map(
          (p) => `<button class="unit-tile" data-act="unit:${esc(p.unit)}" type="button">
          <span class="u-pip ${p.state === 'on' ? 'is-on' : 'is-on'}"></span>
          <div>
            <b>${esc(p.job)}</b>
            <small>${esc(NODE_META[p.machine]?.name || p.machine)} · ${esc(p.schedule || '')}${p.today?.n != null ? ` · 今日约 ${p.today.n} 次` : ''}</small>
          </div>
        </button>`
        )
        .join('')}
    </div>`
  );
}

// ───────────────── 视图 5：机房画廊（继承 fleet 轮播与对比） ─────────────────
let galBuilt = false;
let galSlides = [];
let fanAngle = 0;

function ensureGalleryBuilt() {
  if (galBuilt) return;
  const track = $('#galTrack');
  const dots = $('#infraDots');
  if (!track || !dots) return;
  track.innerHTML = '';
  dots.innerHTML = '';
  galSlides = [];

  NODE_ORDER.forEach((id, i) => {
    const m = NODE_META[id];
    const slide = document.createElement('div');
    slide.className = 'gal-slide';
    slide.dataset.gidx = String(i);

    const prod = document.createElement('div');
    prod.className = 'gal-prod';
    let fans = [];
    if (m.nas) {
      prod.innerHTML = nasHeroChassisHTML(id, m.nas);
    } else {
      const img = document.createElement('img');
      img.className = 'base';
      img.src = m.img;
      img.alt = m.name;
      img.draggable = false;
      prod.appendChild(img);
      fans = (m.fans || []).map((f) => {
        const fi = document.createElement('img');
        fi.className = 'fan';
        fi.src = f.src;
        fi.alt = '';
        fi.draggable = false;
        fi.style.left = f.left + '%';
        fi.style.top = f.top + '%';
        fi.style.width = f.width + '%';
        prod.appendChild(fi);
        return fi;
      });
    }
    slide.appendChild(prod);
    track.appendChild(slide);
    galSlides.push({ id, el: slide, prod, fans });

    const dot = document.createElement('button');
    dot.type = 'button';
    dot.className = 'dot';
    dot.dataset.iidx = String(i);
    dot.setAttribute('aria-label', m.name);
    dots.appendChild(dot);
  });

  // 鼠标/触控横向拖拽切机（fleet 同款阻尼回弹）
  const stage = $('#galStage');
  let drag = null;
  stage.addEventListener('pointerdown', (e) => {
    if (e.button && e.button !== 0) return;
    drag = { x0: e.clientX, dx: 0, moved: false, pid: e.pointerId };
    stage.setPointerCapture?.(e.pointerId);
  });
  stage.addEventListener('pointermove', (e) => {
    if (!drag) return;
    drag.dx = e.clientX - drag.x0;
    if (Math.abs(drag.dx) > 6) drag.moved = true;
    layoutGallery(drag.dx * 0.65, true);
  });
  const endDrag = () => {
    if (!drag) return;
    const { dx, moved } = drag;
    drag = null;
    if (moved && Math.abs(dx) > 48) {
      state.infraIdx = Math.max(0, Math.min(NODE_ORDER.length - 1, state.infraIdx + (dx < 0 ? 1 : -1)));
      renderInfra(true);
    } else {
      layoutGallery(0, false);
    }
  };
  stage.addEventListener('pointerup', endDrag);
  stage.addEventListener('pointercancel', endDrag);
  stage.addEventListener('click', (e) => {
    const sl = e.target.closest('.gal-slide');
    if (sl && Number(sl.dataset.gidx) !== state.infraIdx) {
      state.infraIdx = Number(sl.dataset.gidx);
      renderInfra(true);
    }
  });

  galBuilt = true;
}

function layoutGallery(dx = 0, dragging = false) {
  if (!galBuilt) return;
  const stage = $('#galStage');
  const W = stage?.clientWidth || 960;
  const spacing = Math.min(W * 0.38, 480);
  galSlides.forEach((s, i) => {
    const off = i - state.infraIdx;
    const a = Math.abs(off);
    const scale = a === 0 ? 1 : 0.56;
    const x = off * spacing + dx;
    s.el.style.transition = dragging ? 'none' : '';
    s.el.style.transform = `translateX(calc(-50% + ${x.toFixed(1)}px)) scale(${scale})`;
    s.el.style.opacity = String(a === 0 ? 1 : a === 1 ? 0.44 : 0);
    s.el.classList.toggle('is-side', a === 1);
    s.el.style.pointerEvents = a <= 1 ? 'auto' : 'none';
    s.el.style.zIndex = String(10 - a);
    s.prod.classList.toggle('is-off', isStandby(s.id));
    if (NODE_META[s.id].nas) {
      s.prod.innerHTML = nasHeroChassisHTML(s.id, NODE_META[s.id].nas);
    }
  });
  $$('#infraDots .dot').forEach((d, i) => d.classList.toggle('is-on', i === state.infraIdx));
  const prev = $('#infraPrev'),
    next = $('#infraNext');
  if (prev) prev.disabled = state.infraIdx === 0;
  if (next) next.disabled = state.infraIdx === NODE_ORDER.length - 1;
}

function machineGalleryStats(id) {
  const sb = isStandby(id);
  const ms = machState(id);
  if (sb) {
    return [
      { lbl: '运行状态', val: '待命', unit: '', note: '按需开机', meter: null },
      { lbl: '在岗服务', val: '0', unit: `/ ${ms.count || 0}`, note: '常驻已迁出', meter: null },
      { lbl: '节点定位', val: '备用', unit: '', note: '保留环境', meter: null },
      { lbl: '网络状态', val: '离线', unit: '', note: '零误报', meter: null },
      { lbl: '唤醒策略', val: '按需', unit: '', note: '手动或远程', meter: null },
    ];
  }
  if (isMacNode(id)) {
    const cpu = statVal(id, 'CPU');
    const mem = statVal(id, '内存');
    const gpu = statVal(id, 'GPU');
    const cpuN = Number(cpu?.value ?? 0);
    const gpuN = Number(gpu?.value ?? 0);
    const memTot = mem?.unit ? parseFloat(mem.unit.replace(/[^\d.]/g, '')) || 64 : 64;
    const memPct = mem?.value ? Math.round((Number(mem.value) / memTot) * 100) : 0;
    const disks = state.town?.disks?.[id] || [];
    const primaryDisk = disks.find((v) => v.mount !== '/') || disks[0];
    const diskCell = primaryDisk
      ? {
          lbl: primaryDisk.mount === '/' ? '系统盘可用' : `${primaryDisk.mount.split('/').pop()} 可用`,
          val: String(primaryDisk.avail || '—').replace(/Gi$/i, '').replace(/Ti$/i, ' TB'),
          unit: String(primaryDisk.avail || '').endsWith('Ti') ? '' : 'GB',
          note: `已用 ${primaryDisk.pct ?? 0}%`,
          meter: primaryDisk.pct ?? 0,
        }
      : { lbl: '内置盘可用', val: statVal(id, '磁盘可用')?.value ?? '—', unit: 'GB', note: '系统与服务', meter: null };
    return [
      { lbl: '处理器', val: cpu?.value ?? '—', unit: '%', note: cpu?.note || '实时负载', meter: cpuN },
      { lbl: '统一内存', val: mem?.value ?? '—', unit: 'GB', note: `共 ${memTot} GB`, meter: memPct },
      { lbl: '图形核心', val: gpu?.value ?? '—', unit: '%', note: gpu?.note || '实时负载', meter: gpuN },
      diskCell,
      { lbl: '在岗服务', val: String(ms.on || 0), unit: `/ ${ms.count || 0}`, note: '守护与定时', meter: null },
    ];
  }
  if (isGpuNode(id)) {
    const g = hwOf(id)?.gpu || {};
    const u = g.util != null ? Math.round(g.util) : 0;
    const memU = g.mem_used ? (g.mem_used / 2 ** 30).toFixed(1) : '—';
    const memT = g.mem_total ? Math.round(g.mem_total / 2 ** 30) : 32;
    const memP = g.mem_used && g.mem_total ? Math.round((g.mem_used / g.mem_total) * 100) : 0;
    return [
      { lbl: 'GPU 利用率', val: String(u), unit: '%', note: 'CUDA / OptiX', meter: u },
      { lbl: '显存占用', val: memU, unit: 'GB', note: `共 ${memT} GB`, meter: memP },
      { lbl: '核心温度', val: g.temp != null ? String(Math.round(g.temp)) : '—', unit: '°C', note: '风冷散热', meter: null },
      { lbl: '实时功耗', val: g.power != null ? String(Math.round(g.power)) : '—', unit: 'W', note: '整卡供电', meter: null },
      { lbl: '在岗服务', val: String(ms.on || 0), unit: `/ ${ms.count || 0}`, note: '渲染守护', meter: null },
    ];
  }
  const hx = hwOf(id) || {};
  const io = (hx.disks || []).reduce((a, d) => a + (d.read || 0) + (d.write || 0), 0);
  const net = (hx.net_rx || 0) + (hx.net_tx || 0);
  const [ioV, ioU] = fmtRate(io);
  const [ntV, ntU] = fmtRate(net);
  const memP = hx.mem_used && hx.mem_total ? Math.round((hx.mem_used / hx.mem_total) * 100) : 0;
  return [
    { lbl: '处理器', val: String(hx.cpu ?? '—'), unit: '%', note: '阵列控制器', meter: Number(hx.cpu || 0) },
    { lbl: '内存占用', val: hx.mem_used ? (hx.mem_used / 2 ** 30).toFixed(1) : '—', unit: 'GB', note: `共 ${hx.mem_total ? Math.round(hx.mem_total / 2 ** 30) : '—'} GB`, meter: memP },
    { lbl: '磁盘总读写', val: ioV, unit: ioU, note: '实时吞吐', meter: null },
    { lbl: '网络吞吐', val: ntV, unit: ntU, note: '局域网传输', meter: null },
    { lbl: '驻机任务', val: String(ms.on || 0), unit: `/ ${ms.count || 0}`, note: '定时与容器', meter: null },
  ];
}

const KIND_ORDER = [
  ['problem', '待处理与异常'],
  ['resident', '常驻核心服务'],
  ['patrol', '高频后台巡逻'],
  ['cron', '定时排班任务'],
  ['manual', '按需手动工具'],
];
function kindKeyOf(u) {
  if (u.state === 'sick' || waitReason(u)) return 'problem';
  if (u.schedule === '常驻') return 'resident';
  if (/^每 \d+ (秒|分钟)|每小时/.test(u.schedule || '')) return 'patrol';
  if (/每天|每周|每月|登录时/.test(u.schedule || '')) return 'cron';
  return 'manual';
}

function buildRosterHTML(machId) {
  const units = (state.town?.crew || []).filter((u) => u.machine === machId);
  const buckets = Object.fromEntries(KIND_ORDER.map(([k]) => [k, []]));
  for (const u of units) buckets[kindKeyOf(u)].push(u);

  const groups = KIND_ORDER.filter(([k]) => buckets[k].length)
    .map(([k, title], idx) => {
      const list = buckets[k];
      const openAttr = k === 'problem' || k === 'resident' || idx === 0 ? 'open' : '';
      return `<details class="roster-group" ${openAttr}>
        <summary>${esc(title)}<span>${list.length} 项</span></summary>
        <div class="unit-grid">
          ${list
            .map((u) => {
              const w = waitReason(u);
              const [, pipCls] = w ? [w, 'is-warn'] : STATE_INFO[u.state] || ['', ''];
              const sub = w || (u.state === 'sick' ? '异常' : u.ports?.[0] ? `:${u.ports[0]}` : u.schedule || '待命');
              return `<button class="unit-tile" data-act="unit:${esc(u.id)}" type="button">
                <span class="u-pip ${pipCls}"></span>
                <div>
                  <b>${esc(u.job)}</b>
                  <small>${esc(state.badges[u.id] || '')} · ${esc(sub)}</small>
                </div>
              </button>`;
            })
            .join('')}
        </div>
      </details>`;
    })
    .join('');

  const onN = units.filter((u) => u.state === 'on').length;
  return `<div class="panel-head">
      <div><h2>驻机服务名册<span class="panel-sub">共 ${units.length} 项 · 在岗 ${onN} 项</span></h2></div>
    </div>
    ${groups || '<p class="view-sub">当前节点暂无登记任务</p>'}`;
}

function updateInfraLiveNumbers() {
  if (state.view !== 'infra' || state.infraMode !== 'stage') return;
  const id = NODE_ORDER[state.infraIdx];
  const meta = NODE_META[id];
  const sb = isStandby(id);

  setHTML($('#infraEyebrow'), sb ? '按需待命节点' : '在线现役节点');
  setHTML($('#infraTitle'), meta.name);
  setHTML($('#infraSub'), sb ? `${meta.role} · 当前关机待命` : meta.role);

  const volStrip = $('#infraNasVols');
  if (meta.nas) {
    const vols = (hwOf(id)?.vols || []).filter((v) => v.mount !== '/');
    volStrip.hidden = !vols.length;
    setHTML(
      volStrip,
      vols
        .map((v) => {
          const pct = Math.round((v.used / v.total) * 100);
          return `<div class="nv-box">
            <div class="nv-top"><span>${esc(v.mount.split('/').pop())}</span><span>${pct}%</span></div>
            <div class="nv-bar"><i class="${pct >= 88 ? 'is-hot' : ''}" style="width:${pct}%"></i></div>
            <div class="nv-sub">剩 ${esc(fmtBytes(v.avail))} / 共 ${esc(fmtBytes(v.total))}</div>
          </div>`;
        })
        .join('')
    );
  } else {
    volStrip.hidden = true;
  }

  const stats = machineGalleryStats(id);
  setHTML(
    $('#infraStats'),
    stats
      .map(
        (s) => `<div class="g-stat">
        <p class="g-stat-lbl">${esc(s.lbl)}</p>
        <p class="g-stat-num">${esc(s.val)}${s.unit ? `<small>${esc(s.unit)}</small>` : ''}</p>
        <p class="g-stat-note">${esc(s.note)}</p>
        ${s.meter != null ? `<div class="g-meter"><span class="${s.meter >= 88 ? 'is-hot' : ''}" style="width:${Math.max(4, Math.min(100, s.meter))}%"></span></div>` : ''}
      </div>`
      )
      .join('')
  );
}

function renderInfraCompare() {
  const heads = NODE_ORDER.map((id) => {
    const m = NODE_META[id];
    const sb = isStandby(id);
    return `<div class="cmp-head ${sb ? 'is-off' : ''}" data-goinfra="${id}">
      <div class="cmp-img">${m.nas ? nasMiniChassisHTML(id, m.nas) : `<img src="${m.img}" alt="${esc(m.name)}">`}</div>
      <div class="cmp-name">${esc(m.name)}</div>
      <div class="cmp-sub">${esc(sb ? '按需待命' : '在线运行')}</div>
    </div>`;
  }).join('');

  const row = (lbl, fn) =>
    `<div class="cmp-row-lbl">${esc(lbl)}</div>` +
    NODE_ORDER.map((id) => {
      const [v, u, na] = fn(id);
      return `<div class="cmp-val ${na ? 'is-na' : ''}">${esc(v)}${u ? `<small>${esc(u)}</small>` : ''}</div>`;
    }).join('');

  setHTML(
    $('#infraCompareWrap'),
    `<div class="panel-head">
      <div><h2>${NODE_ORDER.length} 节点参数总览<span class="panel-sub">点击任意设备进入单机画廊与服务名册</span></h2></div>
    </div>
    <div class="cmp-scroll"><div class="cmp-table" style="grid-template-columns:160px repeat(${NODE_ORDER.length}, minmax(130px, 1fr))">
      <div class="cmp-corner"></div>
      ${heads}
      ${row('处理器负载', (id) => {
        if (isStandby(id)) return ['—', '', true];
        if (isMacNode(id)) return [statVal(id, 'CPU')?.value ?? '—', '%'];
        return [hwOf(id)?.cpu ?? '—', '%'];
      })}
      ${row('统一内存 / 显存占用', (id) => {
        if (isStandby(id)) return ['—', '', true];
        if (isMacNode(id)) return [statVal(id, '内存')?.value ?? '—', 'GB 统一'];
        if (isGpuNode(id)) {
          const g = hwOf(id)?.gpu;
          return [g?.mem_used ? (g.mem_used / 2 ** 30).toFixed(1) : '—', 'GB 显存'];
        }
        const hx = hwOf(id);
        return [hx?.mem_used ? (hx.mem_used / 2 ** 30).toFixed(1) : '—', 'GB'];
      })}
      ${row('图形核心 / 磁盘读写', (id) => {
        if (isStandby(id)) return ['—', '', true];
        if (isMacNode(id)) return [statVal(id, 'GPU')?.value ?? '—', '% GPU'];
        if (isGpuNode(id)) return [hwOf(id)?.gpu?.util != null ? Math.round(hwOf(id).gpu.util) : '—', '% GPU'];
        const io = (hwOf(id)?.disks || []).reduce((a, d) => a + (d.read || 0) + (d.write || 0), 0);
        return fmtRate(io);
      })}
      ${row('在岗守护任务', (id) => {
        const ms = machState(id);
        return isStandby(id) ? ['待命', '', true] : [String(ms.on || 0), `/ ${ms.count || 0}`];
      })}
    </div></div>`
  );
}

function renderInfra() {
  $$('#infraSeg .seg-btn').forEach((b) => b.classList.toggle('is-on', b.dataset.imode === state.infraMode));
  syncInfraSeg();

  const stageWrap = $('#infraStageWrap');
  const cmpWrap = $('#infraCompareWrap');
  if (state.infraMode === 'compare') {
    stageWrap.hidden = true;
    cmpWrap.hidden = false;
    renderInfraCompare();
    return;
  }

  stageWrap.hidden = false;
  cmpWrap.hidden = true;
  ensureGalleryBuilt();
  layoutGallery(0, false);
  updateInfraLiveNumbers();

  const id = NODE_ORDER[state.infraIdx];
  const hubBox = $('#infraHubRuns');
  const hm2 = (state.hub?.machines || []).find((m) => m.id === id);
  const runningHere = (state.hub?.running || []).filter((r) => (r.machine_name || r.machine) === hm2?.name);
  if (hm2 && runningHere.length) {
    hubBox.hidden = false;
    setHTML(
      hubBox,
      `<div class="panel-head"><h2>派活中枢正在本机执行</h2></div>
      <div class="unit-grid">${runningHere
        .map((r) => `<button class="unit-tile" data-act="hub" type="button"><span class="u-pip is-on"></span><div><b>${esc(r.title)}</b><small>${esc(r.kind_name || '')}</small></div></button>`)
        .join('')}</div>`
    );
  } else {
    hubBox.hidden = true;
  }

  setHTML($('#infraRoster'), buildRosterHTML(id));
}

// ───────────────── 右侧详情抽屉 ─────────────────
function openDrawer(kicker, html, key = '') {
  state.drawerKey = key;
  setHTML($('#drawerKicker'), kicker);
  setHTML($('#drawerBody'), html);
  $('#drawerBackdrop').hidden = false;
  const dr = $('#detailDrawer');
  dr.hidden = false;
  dr.setAttribute('aria-hidden', 'false');
}

function closeDrawer() {
  state.drawerKey = '';
  $('#drawerBackdrop').hidden = true;
  const dr = $('#detailDrawer');
  dr.hidden = true;
  dr.setAttribute('aria-hidden', 'true');
}

$('#drawerClose')?.addEventListener('click', closeDrawer);
$('#drawerBackdrop')?.addEventListener('click', closeDrawer);

const kv = (k, v) => (v !== undefined && v !== null && v !== '' ? `<div><dt>${esc(k)}</dt><dd>${v}</dd></div>` : '');

function buildUnitDrawer(u) {
  const iss = state.town?.health?.issues || {};
  const myIssue = u.issue_key && !isDiskIssueResolved(u.issue_key) && iss[u.issue_key];
  const w = waitReason(u);
  const [stTxt] = w ? [w] : STATE_INFO[u.state] || ['未知'];
  return `<h2>${esc(u.job)}</h2>
    <p class="d-desc">${esc(u.name)}${u.desc ? ' · ' + esc(u.desc) : ''}</p>
    ${myIssue ? `<div class="d-diag">巡检诊断：${esc(myIssue.detail)}</div>` : ''}
    <dl class="kv-list">
      ${kv('当前状态', esc(stTxt))}
      ${kv('所属节点', esc(NODE_META[u.machine]?.name || u.machine))}
      ${kv('任务工号', esc(state.badges[u.id] || '—'))}
      ${kv('排班周期', esc(u.schedule || '手动'))}
      ${kv('今日执行', u.today?.n != null ? `${u.today.n} 次` : esc(u.today?.basis || ''))}
      ${kv('累计拉起', u.total?.n != null ? `${u.total.n} 次` : '')}
      ${kv('最近活跃', u.last ? `${esc(dayHm(u.last.ts * 1000))} · ${esc(u.last.text)}` : '')}
      ${kv('监听端口', u.ports?.length ? u.ports.map((p) => `<code>:${p}</code>`).join(' ') : '')}
      ${kv('服务标识', `<code>${esc(u.key)}</code>`)}
      ${kv('日志文件', u.log ? `<code>${esc(u.log)}</code>` : '')}
    </dl>`;
}

function buildTicketDrawer(t) {
  return `<h2>${esc(t.title)}</h2>
    <p class="d-desc">${esc(t.bot_name)} · ${esc(t.category)} · ${esc(t.stage)}</p>
    <dl class="kv-list">
      ${kv('发起时间', esc(dayHm(t.started)))}
      ${kv('最后更新', esc(dayHm(t.updated)))}
      ${kv('对话轮数', `${t.turns || 1} 轮`)}
      ${kv('处理结果', esc(t.outcome || '—'))}
    </dl>
    <div class="d-sec">
      <h3>对话记录</h3>
      ${(t.messages || [])
        .map(
          (m) => `<div class="d-row" style="display:block">
          <small>${m.dir === 'in' ? '用户' : esc(t.bot_name)} · ${esc(hm(m.ts))}</small>
          <div style="margin-top:3px">${esc(m.text)}</div>
        </div>`
        )
        .join('')}
    </div>`;
}

function buildProjectDrawer(p) {
  const unitObjs = (p.units || []).map((uid) => (typeof uid === 'string' ? state.unitMap[uid] : uid)).filter(Boolean);
  return `<h2>${esc(p.name)}</h2>
    <p class="d-desc">${esc(String(p.goal || '').replace('纯黑总控台', '苹果风总控台'))}</p>
    ${p.url ? `<p style="margin-top:14px"><a class="btn btn-primary" href="${esc(p.url)}" target="_blank" rel="noopener">打开工作台 ›</a></p>` : ''}
    <dl class="kv-list">
      ${kv('运行状态', esc(p.status))}
      ${kv('在岗服务', `${p.units_on ?? 0} / ${(p.units || []).length}`)}
    </dl>
    <div class="d-sec">
      <h3>关联守护服务</h3>
      ${unitObjs
        .map(
          (u) => `<div class="d-row">
          <div><b>${esc(u.job)}</b><small>${esc(NODE_META[u.machine]?.name || u.machine)} · ${esc(u.schedule || '')}</small></div>
          <button class="more-link" data-act="unit:${esc(u.id)}" type="button">查看 ›</button>
        </div>`
        )
        .join('')}
    </div>`;
}

function buildCapDrawer(c) {
  const unitObjs = (c.units || []).map((uid) => (typeof uid === 'string' ? state.unitMap[uid] : uid)).filter(Boolean);
  return `<h2>${esc(c.name)}</h2>
    <p class="d-desc">${esc(c.what)}</p>
    <dl class="kv-list">
      ${kv('触发口令', esc(c.trigger))}
      ${kv('近 7 日调用', `${c.runs_7d ?? 0} 次`)}
      ${kv('最近记录', c.last?.text ? `${esc(dayHm(c.last.ts * 1000))} · ${esc(c.last.text)}` : '')}
    </dl>
    <div class="d-sec">
      <h3>关联守护服务</h3>
      ${unitObjs
        .map(
          (u) => `<div class="d-row">
          <div><b>${esc(u.job)}</b><small>${esc(NODE_META[u.machine]?.name || u.machine)}</small></div>
          <button class="more-link" data-act="unit:${esc(u.id)}" type="button">查看 ›</button>
        </div>`
        )
        .join('') || '<p class="view-sub">纯指令触发型技能，按需直接执行</p>'}
    </div>`;
}

function buildHubDrawer() {
  const h = state.hub;
  if (!h) return '<p class="view-sub">正在读取派活中枢状态…</p>';
  const running = h.running || [];
  const appr = (h.jobs || []).filter((j) => j.status === 'awaiting_approval');
  const accs = h.usage?.accounts || [];
  const needRes = h.paused || h.hub_state === 'waiting_switch';

  return `<h2>派活与额度调度</h2>
    <p class="d-desc">${h.hub_state === 'standalone' ? '当前为单机直连模式（可在 config/hosts.json 配置 hub_url 接入独立调度中枢）' : (h.paused ? '当前已暂停自动派活' : '值守运行中')}</p>
    <div style="display:flex;gap:10px;margin-top:16px">
      <button class="btn btn-primary" data-hub="${needRes ? 'resume' : 'pause'}" type="button">${needRes ? '恢复派活' : '暂停派活'}</button>
      <button class="btn btn-secondary" data-hub="drain" type="button">排空队列</button>
    </div>

    ${
      appr.length
        ? `<div class="d-sec"><h3>待确认任务 (${appr.length})</h3>${appr
            .map(
              (j) => `<div class="d-row">
              <div><b>${esc(j.title)}</b><small>${esc(j.reason || '')}</small></div>
              <div style="display:flex;gap:6px">
                <button class="btn btn-primary btn-xs" data-hub="approve:${j.id}" type="button">批准</button>
                <button class="btn btn-secondary btn-xs" data-hub="reject:${j.id}" type="button">驳回</button>
              </div>
            </div>`
            )
            .join('')}</div>`
        : ''
    }

    <div class="d-sec">
      <h3>正在执行 (${running.length})</h3>
      ${
        running.length
          ? running
              .map(
                (r) => `<div class="d-row">
                <div><b>${esc(r.title)}</b><small>${esc(r.machine_name || r.machine)} · ${esc(r.kind_name || '')}</small></div>
                <button class="btn btn-secondary btn-xs" data-hub="stop:${r.id}" type="button">叫停</button>
              </div>`
              )
              .join('')
          : '<p class="view-sub">当前无后台在跑任务</p>'
      }
    </div>

    <div class="d-sec">
      <h3>订阅窗口余量</h3>
      ${accs
        .map((a) => {
          const wRem = Math.max(0, 100 - Math.round(a.weekly?.pct || 0));
          const fRem = Math.max(0, 100 - Math.round(a.five?.pct || 0));
          return `<div class="d-row">
            <div><b>${esc(a.label)}</b><small>5 小时窗口余量 ${fRem}%</small></div>
            <b>7 日余量 ${wRem}%</b>
          </div>`;
        })
        .join('')}
    </div>

    <div class="d-sec">
      <h3>算力节点开关</h3>
      ${(h.machines || [])
        .map(
          (m) => `<div class="d-row">
          <div><b>${esc(m.name)}</b><small>${m.online ? '在线' : '离线'}${m.note ? ' · ' + esc(m.note) : ''}</small></div>
          <button class="btn btn-secondary btn-xs" data-hub="toggle:machine:${m.id}:${m.enabled ? 0 : 1}" type="button">${m.enabled ? '已启用' : '已停用'}</button>
        </div>`
        )
        .join('')}
    </div>`;
}

function dispatchAction(spec) {
  if (!spec) return;
  const [kind, ...rest] = spec.split(':');
  const val = rest.join(':');
  if (kind === 'nav') {
    switchView(val);
  } else if (kind === 'infra') {
    state.infraMode = 'stage';
    state.infraIdx = Math.max(0, NODE_ORDER.indexOf(val));
    switchView('infra');
  } else if (kind === 'unit') {
    const u = state.unitMap[val];
    if (u) openDrawer('守护服务详情', buildUnitDrawer(u), 'unit:' + val);
  } else if (kind === 'preview') {
    state.selectedSid = val;
    switchView('work');
    selectSessionForPreview(val);
  } else if (kind === 'ticket') {
    const t = (state.tickets?.tickets || []).find((x) => String(x.id) === val);
    if (t) openDrawer('协作工单详情', buildTicketDrawer(t));
  } else if (kind === 'proj') {
    const p = (state.projects?.projects || []).find((x) => x.id === val);
    if (p) openDrawer('独立项目详情', buildProjectDrawer(p));
  } else if (kind === 'cap') {
    const c = (state.caps?.cards || []).find((x) => x.id === val);
    if (c) openDrawer('自动化能力详情', buildCapDrawer(c));
  } else if (kind === 'hub') {
    openDrawer('派活与额度', buildHubDrawer(), 'hub');
    loadHub();
  } else if (kind === 'issues') {
    const iss = Object.entries(state.town?.health?.issues || {}).filter(([k, v]) => v.level !== 'info' && !isDiskIssueResolved(k));
    openDrawer(
      '待处理事项',
      `<h2>系统待处理事项</h2>` +
        (iss
          .map(
            ([, v]) => `<div class="d-sec"><h3>${esc(v.name)}</h3><p class="view-sub">${esc(v.detail)}</p>${
              v.diagnosis?.cause ? `<p class="view-sub" style="margin-top:6px">原因：${esc(v.diagnosis.cause)}</p>` : ''
            }</div>`
          )
          .join('') || '<p class="view-sub">当前无异常</p>')
    );
  }
}

async function execHubOp(spec) {
  const [op, a, b, c] = spec.split(':');
  let path = op,
    body = {};
  if (op === 'toggle') {
    path = 'toggle';
    body = { type: a, id: b, enabled: c === '1' };
  } else if (op === 'stop') {
    path = `runs/${a}/stop`;
  } else if (op === 'approve' || op === 'reject') {
    path = `jobs/${a}/${op}`;
  }
  try {
    const r = await fetch('/api/hub/' + path, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
    });
    const d = await r.json().catch(() => ({}));
    showToast(d.message || d.error || (r.ok ? '已生效' : '请求失败'));
  } catch {
    showToast('派活中枢连接失败');
  }
  await loadHub();
}

// ───────────────── 事件委托与键盘快捷键 ─────────────────
document.addEventListener('click', (e) => {
  if (e.target.closest('[data-stop]')) return;

  const hubBtn = e.target.closest('[data-hub]');
  if (hubBtn && !hubBtn.disabled) {
    e.preventDefault();
    e.stopPropagation();
    execHubOp(hubBtn.dataset.hub);
    return;
  }

  const imgTrigger = e.target.closest('[data-img]');
  if (imgTrigger) {
    e.preventDefault();
    e.stopPropagation();
    $('#lightboxImg').src = imgTrigger.dataset.img;
    $('#lightbox').hidden = false;
    return;
  }

  const navBtn = e.target.closest('[data-nav]');
  if (navBtn) {
    e.preventDefault();
    closeDrawer();
    switchView(navBtn.dataset.nav);
    return;
  }

  const imodeBtn = e.target.closest('[data-imode]');
  if (imodeBtn) {
    state.infraMode = imodeBtn.dataset.imode;
    renderInfra();
    return;
  }

  const goInfra = e.target.closest('[data-goinfra]');
  if (goInfra) {
    state.infraMode = 'stage';
    state.infraIdx = Math.max(0, NODE_ORDER.indexOf(goInfra.dataset.goinfra));
    renderInfra();
    return;
  }

  const iidxBtn = e.target.closest('[data-iidx]');
  if (iidxBtn) {
    state.infraIdx = Number(iidxBtn.dataset.iidx);
    renderInfra();
    return;
  }

  const botBtn = e.target.closest('[data-bot]');
  if (botBtn) {
    state.botFilter = botBtn.dataset.bot;
    renderWork();
    return;
  }

  const stgBtn = e.target.closest('[data-tstage]');
  if (stgBtn) {
    state.ticketFilter = stgBtn.dataset.tstage;
    renderWork();
    return;
  }

  const sidRow = e.target.closest('[data-sid]');
  if (sidRow) {
    e.preventDefault();
    selectSessionForPreview(sidRow.dataset.sid);
    return;
  }

  const actEl = e.target.closest('[data-act]');
  if (actEl) {
    e.preventDefault();
    dispatchAction(actEl.dataset.act);
  }
});

$('#infraPrev')?.addEventListener('click', () => {
  if (state.infraIdx > 0) {
    state.infraIdx--;
    renderInfra();
  }
});
$('#infraNext')?.addEventListener('click', () => {
  if (state.infraIdx < NODE_ORDER.length - 1) {
    state.infraIdx++;
    renderInfra();
  }
});

$('#lightbox')?.addEventListener('click', () => {
  $('#lightbox').hidden = true;
});
$('#lightboxClose')?.addEventListener('click', () => {
  $('#lightbox').hidden = true;
});

// ───────────────── 全局搜索 ─────────────────
function buildSearchIndex() {
  const idx = [];
  for (const id of NODE_ORDER) {
    const m = NODE_META[id];
    idx.push({ title: m.name, sub: m.role, kind: '硬件设备', key: `${m.name} ${id} ${m.role}`.toLowerCase(), act: `infra:${id}` });
  }
  for (const p of state.projects?.projects || []) {
    idx.push({ title: p.name, sub: `${p.status} · ${p.goal}`, kind: '独立项目', key: `${p.name} ${p.id} ${p.goal} ${p.url || ''}`.toLowerCase(), act: `proj:${p.id}` });
  }
  for (const c of state.caps?.cards || []) {
    idx.push({ title: c.name, sub: c.what, kind: '自动化能力', key: `${c.name} ${c.id} ${c.what} ${c.trigger}`.toLowerCase(), act: `cap:${c.id}` });
  }
  for (const u of state.town?.crew || []) {
    const ports = (u.ports || []).map((pt) => `:${pt}`).join(' ');
    idx.push({
      title: u.job,
      sub: `${NODE_META[u.machine]?.name || u.machine} · ${state.badges[u.id] || ''} ${ports}`,
      kind: '守护服务',
      key: `${u.job} ${u.name} ${u.key} ${state.badges[u.id] || ''} ${ports}`.toLowerCase(),
      act: `unit:${u.id}`,
    });
  }
  return idx;
}

function openSpotlight() {
  $('#spotlightMask').hidden = false;
  const inp = $('#spotlightInput');
  inp.value = '';
  renderSpotlightHits('');
  setTimeout(() => inp.focus(), 20);
}

function closeSpotlight() {
  $('#spotlightMask').hidden = true;
}

function renderSpotlightHits(q) {
  const all = buildSearchIndex();
  const clean = q.trim().toLowerCase();
  const hits = (clean ? all.filter((x) => x.key.includes(clean)) : all.slice(0, 10)).slice(0, 12);
  setHTML(
    $('#spotlightResults'),
    hits
      .map(
        (h, i) => `<button class="sp-hit ${i === 0 ? 'is-sel' : ''}" data-act="${esc(h.act)}" data-spclose="1" type="button">
        <div><b>${esc(h.title)}</b><span>${esc(h.sub)}</span></div>
        <span>${esc(h.kind)}</span>
      </button>`
      )
      .join('') || '<p class="view-sub" style="padding:12px">未找到匹配项</p>'
  );
}

$('#searchTrigger')?.addEventListener('click', openSpotlight);
$('#langSwitchBtn')?.addEventListener('click', () => {
  state.lang = state.lang === 'en' ? 'zh' : 'en';
  try { localStorage.setItem('cockpit_lang', state.lang); } catch {}
  syncStaticChromeLang();
  renderTopbar();
  switchView(state.view, false);
});
$('#demoModeBtn')?.addEventListener('click', async () => {
  state.demoOverride = state.isDemoActive ? '0' : '1';
  const u = new URL(location.href);
  u.searchParams.set('demo', state.demoOverride);
  history.replaceState(null, '', u.pathname + u.search + u.hash);
  state.selectedSid = '';
  state.sessionPreview = null;
  await loadAllData();
});
$('#spotlightClose')?.addEventListener('click', closeSpotlight);
$('#spotlightMask')?.addEventListener('click', (e) => {
  if (e.target.id === 'spotlightMask' || e.target.closest('[data-spclose]')) closeSpotlight();
});
$('#spotlightInput')?.addEventListener('input', (e) => renderSpotlightHits(e.target.value));
$('#spotlightInput')?.addEventListener('keydown', (e) => {
  if (e.key === 'Enter') {
    const first = $('#spotlightResults .sp-hit');
    if (first) {
      closeSpotlight();
      dispatchAction(first.dataset.act);
    }
  }
});

window.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    closeSpotlight();
    closeDrawer();
    $('#lightbox').hidden = true;
  } else if (e.key === '/' && !e.target.closest('input, textarea')) {
    e.preventDefault();
    openSpotlight();
  } else if (state.view === 'infra' && state.infraMode === 'stage' && !e.target.closest('input, textarea')) {
    if (e.key === 'ArrowRight' && state.infraIdx < NODE_ORDER.length - 1) {
      state.infraIdx++;
      renderInfra();
    } else if (e.key === 'ArrowLeft' && state.infraIdx > 0) {
      state.infraIdx--;
      renderInfra();
    }
  }
});

window.addEventListener('resize', () => {
  syncNavIndicator();
  if (state.view === 'infra') {
    syncInfraSeg();
    layoutGallery(0, false);
  }
});

// 3090 风扇帧循环（开机运行时按真实负载转动）
function tickFans() {
  if (!STILL && state.view === 'infra' && state.infraMode === 'stage' && galBuilt) {
    const curSlide = galSlides[state.infraIdx];
    if (curSlide?.fans?.length && !isStandby(curSlide.id)) {
      const util = hwOf(curSlide.id)?.gpu?.util ?? 0;
      const speed = 0.5 + (Number(util) || 0) * 0.06;
      fanAngle = (fanAngle + speed) % 360;
      for (const f of curSlide.fans) f.style.transform = `rotate(${fanAngle.toFixed(1)}deg)`;
    }
  }
  requestAnimationFrame(tickFans);
}

async function loadAllData() {
  const [town, live, tickets, caps, projects, schedule, usage] = await Promise.all([
    fetchJSON('/api/town'),
    fetchJSON('/api/live'),
    fetchJSON('/api/tickets'),
    fetchJSON('/api/capabilities'),
    fetchJSON('/api/projects'),
    fetchJSON('/api/schedule'),
    fetchJSON('/api/usage'),
  ]);
  if (town && !town.loading) {
    state.town = town;
    state.isDemoActive = Boolean(town.demoMode);
    state.isAutoDemo = Boolean(town.autoDemo);
    state.localSessionCount = Number(town.localSessionCount || 0);
    syncNodesFromBackend(town.nodes);
  }
  if (live && !live.loading) {
    state.live = live;
    if (typeof live.demoMode === 'boolean') state.isDemoActive = live.demoMode;
  }
  if (tickets && !tickets.loading) state.tickets = tickets;
  if (caps && !caps.loading) state.caps = caps;
  if (projects && !projects.loading) state.projects = projects;
  if (schedule && !schedule.loading) state.schedule = schedule;
  if (usage && Array.isArray(usage.days)) state.usage = usage;
  rebuildMaps();
  renderTopbar();
  if (state.view === 'overview') renderOverview();
  else if (state.view === 'work') renderWork();
  else if (state.view === 'matrix') renderMatrix();
  else if (state.view === 'schedule') renderSchedule();
  else if (state.view === 'infra') renderInfra();
}

async function loadHub() {
  const d = await fetchJSON('/api/hub/state');
  if (d && !d.error) {
    state.hub = d;
    renderTopbar();
    if (state.view === 'overview') renderOverview();
    if (state.drawerKey === 'hub') setHTML($('#drawerBody'), buildHubDrawer());
  }
}

async function pollLive() {
  const lv = await fetchJSON('/api/live');
  if (!lv || lv.loading) return;
  state.live = lv;
  renderTopbar();
  if (state.view === 'overview') renderOverview();
  else if (state.view === 'work') renderWork();
  else if (state.view === 'infra') {
    layoutGallery(0, false);
    updateInfraLiveNumbers();
  }
}

let knownVer = null;
async function checkVersion() {
  const d = await fetchJSON('/version?_=' + Date.now());
  if (!d?.v) return;
  if (knownVer === null) {
    knownVer = d.v;
    return;
  }
  if (d.v !== knownVer) location.reload();
}

(async function boot() {
  syncStaticChromeLang();
  await Promise.all([loadAllData(), loadHub()]);

  const startRaw = Q.get('v') || location.hash.slice(1) || 'overview';
  switchView(startRaw, false);
  requestAnimationFrame(syncNavIndicator);

  if (Q.get('go')) {
    dispatchAction(Q.get('go'));
  }

  window.addEventListener('hashchange', () => {
    const h = location.hash.slice(1);
    if (h && VIEW_ALIASES[h] && VIEW_ALIASES[h] !== state.view) {
      closeDrawer();
      switchView(h, false);
    }
  });

  requestAnimationFrame(tickFans);

  if (!STILL) {
    setInterval(pollLive, 5000);
    setInterval(loadHub, 15000);
    setInterval(loadAllData, 30000);
    checkVersion();
    setInterval(checkVersion, 6000);
  }
  window.__ready = true;
})();
