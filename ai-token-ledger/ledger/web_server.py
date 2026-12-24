"""Zero-dependency Apple Daylight interactive web dashboard server."""
from __future__ import annotations

import json
import threading
import time
import urllib.parse
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Callable

from ledger.reconcile import apply_privacy_mask

DASHBOARD_HTML = r"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>AI Token Ledger · 全平台算力与等效 API 账单</title>
<style>
:root {
  --bg: #f5f5f7;
  --card: #ffffff;
  --ink: #1d1d1f;
  --secondary: #424245;
  --muted: #6e6e73;
  --subtle: #86868b;
  --line: #e5e5ea;
  --blue: #0071e3;
  --blue-soft: rgba(0, 113, 227, 0.10);
  --pass: #248a3d;
  --pass-bg: rgba(36, 138, 61, 0.09);
  --claude: #d97757;
  --gemini: #0071e3;
  --openai: #1d1d1f;
  --oss: #c97a2b;
  --bill-warm: #c85a32;
  --radius: 18px;
  --shadow: 0 2px 14px rgba(0, 0, 0, 0.035), 0 0 1px rgba(0, 0, 0, 0.06);
  --font: "Source Han Sans SC", "思源黑体", "Noto Sans CJK SC", "PingFang SC", -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif;
}
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  background: var(--bg);
  color: var(--ink);
  font-family: var(--font);
  -webkit-font-smoothing: antialiased;
  text-rendering: optimizeLegibility;
}
.tnum {
  font-variant-numeric: tabular-nums;
  font-feature-settings: "tnum" 1;
}
.topbar {
  position: sticky;
  top: 0;
  z-index: 30;
  background: rgba(245, 245, 247, 0.86);
  backdrop-filter: saturate(180%) blur(20px);
  -webkit-backdrop-filter: saturate(180%) blur(20px);
  border-bottom: 1px solid rgba(0, 0, 0, 0.06);
}
.topbar-inner {
  max-width: 1240px;
  margin: 0 auto;
  padding: 14px 28px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  flex-wrap: wrap;
}
.brand {
  display: flex;
  align-items: center;
  gap: 12px;
}
.brand-mark {
  width: 10px;
  height: 22px;
  border-radius: 3px;
  background: linear-gradient(180deg, var(--claude) 0%, var(--gemini) 52%, var(--openai) 100%);
}
.brand-title {
  font-size: 18px;
  font-weight: 700;
  letter-spacing: -0.01em;
}
.audit-pill {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  font-size: 12px;
  font-weight: 600;
  color: var(--pass);
  background: var(--pass-bg);
  padding: 4px 10px;
  border-radius: 980px;
}
.audit-dot {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: var(--pass);
}
.controls {
  display: flex;
  align-items: center;
  gap: 10px;
  flex-wrap: wrap;
}
.seg-group {
  display: inline-flex;
  background: rgba(0, 0, 0, 0.055);
  padding: 3px;
  border-radius: 10px;
  gap: 2px;
}
.seg-btn {
  border: 0;
  background: transparent;
  color: var(--muted);
  font-family: var(--font);
  font-size: 13px;
  font-weight: 600;
  padding: 6px 13px;
  border-radius: 8px;
  cursor: pointer;
  transition: all 0.18s ease;
}
.seg-btn:hover { color: var(--ink); }
.seg-btn.active {
  background: var(--card);
  color: var(--ink);
  box-shadow: 0 1px 4px rgba(0, 0, 0, 0.08);
}
.action-btn {
  border: 1px solid rgba(0, 0, 0, 0.10);
  background: var(--card);
  color: var(--ink);
  font-family: var(--font);
  font-size: 13px;
  font-weight: 600;
  padding: 7px 13px;
  border-radius: 10px;
  cursor: pointer;
  transition: all 0.18s ease;
}
.action-btn:hover { border-color: rgba(0, 0, 0, 0.24); }
.action-btn.privacy-on {
  background: var(--ink);
  color: #ffffff;
  border-color: var(--ink);
}
.primary-btn {
  border: 0;
  background: var(--blue);
  color: #ffffff;
  font-family: var(--font);
  font-size: 13px;
  font-weight: 600;
  padding: 8px 16px;
  border-radius: 980px;
  cursor: pointer;
  transition: opacity 0.18s ease;
  white-space: nowrap;
}
.primary-btn:hover { opacity: 0.9; }

.container {
  max-width: 1240px;
  margin: 0 auto;
  padding: 28px 28px 64px;
}
.guide-banner {
  display: none;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  margin-bottom: 18px;
  padding: 14px 20px;
  border-radius: 14px;
  background: #ffffff;
  box-shadow: var(--shadow);
  border: 1px solid rgba(0, 113, 227, 0.18);
  flex-wrap: wrap;
}
.guide-banner.visible { display: flex; }
.guide-text {
  font-size: 13.5px;
  color: var(--secondary);
  line-height: 1.5;
}
.guide-text code {
  font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
  font-size: 12.5px;
  background: var(--bg);
  padding: 2px 6px;
  border-radius: 5px;
  color: var(--ink);
}
.privacy-banner {
  display: none;
  margin-bottom: 18px;
  padding: 10px 16px;
  border-radius: 12px;
  background: #ffffff;
  border: 1px solid rgba(0, 113, 227, 0.22);
  color: var(--secondary);
  font-size: 13px;
  font-weight: 500;
}
body.privacy-mode .privacy-banner { display: block; }

.hero-header {
  display: flex;
  align-items: flex-end;
  justify-content: space-between;
  gap: 20px;
  margin-bottom: 22px;
  flex-wrap: wrap;
}
.eyebrow {
  font-size: 13px;
  font-weight: 600;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  color: var(--muted);
}
.page-title {
  font-size: 36px;
  font-weight: 700;
  letter-spacing: -0.025em;
  margin-top: 4px;
}
.meta-note {
  font-size: 13px;
  color: var(--muted);
  text-align: right;
}

.kpi-grid {
  display: grid;
  grid-template-columns: repeat(5, minmax(0, 1fr));
  gap: 14px;
  margin-bottom: 20px;
}
@media (max-width: 1060px) {
  .kpi-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
}
.kpi-card {
  background: var(--card);
  border-radius: var(--radius);
  padding: 20px 20px 18px;
  box-shadow: var(--shadow);
  display: flex;
  flex-direction: column;
  justify-content: space-between;
}
.kpi-label {
  font-size: 13px;
  font-weight: 600;
  color: var(--muted);
}
.kpi-value {
  font-size: 31px;
  line-height: 1.15;
  font-weight: 700;
  letter-spacing: -0.025em;
  margin: 10px 0 6px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.kpi-value.accent-cny { color: var(--bill-warm); }
.kpi-value.accent-blue { color: var(--blue); }
.kpi-sub {
  font-size: 12px;
  color: var(--subtle);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.card {
  background: var(--card);
  border-radius: var(--radius);
  padding: 24px 26px;
  box-shadow: var(--shadow);
  margin-bottom: 20px;
}
.card-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  margin-bottom: 18px;
  flex-wrap: wrap;
}
.card-title {
  font-size: 20px;
  font-weight: 700;
  letter-spacing: -0.015em;
}
.card-sub {
  font-size: 13px;
  color: var(--muted);
  margin-top: 2px;
}

.chart-readout {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 20px;
  padding: 14px 18px;
  background: var(--bg);
  border-radius: 13px;
  margin-bottom: 16px;
  flex-wrap: wrap;
}
.ro-left {
  display: flex;
  align-items: baseline;
  gap: 16px;
  flex-wrap: wrap;
}
.ro-period {
  font-size: 14px;
  font-weight: 700;
  color: var(--ink);
  background: #ffffff;
  padding: 4px 10px;
  border-radius: 7px;
  box-shadow: 0 1px 2px rgba(0, 0, 0, 0.05);
}
.ro-tok {
  font-size: 24px;
  font-weight: 700;
  letter-spacing: -0.02em;
}
.ro-cost {
  font-size: 18px;
  font-weight: 700;
  color: var(--bill-warm);
}
.ro-vendors {
  display: flex;
  align-items: center;
  gap: 18px;
  flex-wrap: wrap;
  font-size: 13px;
  color: var(--secondary);
}
.v-dot {
  display: inline-block;
  width: 9px;
  height: 9px;
  border-radius: 50%;
  margin-right: 6px;
  vertical-align: 0px;
}
.chart-box {
  width: 100%;
  height: 310px;
  position: relative;
  user-select: none;
}
.chart-box svg {
  width: 100%;
  height: 100%;
  overflow: visible;
}

.grid-2 {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 20px;
  margin-bottom: 20px;
}
@media (max-width: 920px) {
  .grid-2 { grid-template-columns: 1fr; }
}
.grid-2 > .card { margin-bottom: 0; }

.stack-bar {
  display: flex;
  height: 10px;
  border-radius: 980px;
  overflow: hidden;
  gap: 2px;
  background: var(--line);
  margin-bottom: 16px;
}
.stack-seg {
  height: 100%;
  min-width: 2px;
  transition: flex 0.4s cubic-bezier(0.22, 1, 0.36, 1);
}

.row-list {
  list-style: none;
  border-top: 1px solid var(--line);
}
.row-item {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  padding: 13px 2px;
  border-bottom: 1px solid var(--line);
}
.row-item:last-child { border-bottom: 0; }
.row-main { min-width: 0; flex: 1; }
.row-title {
  font-size: 15px;
  font-weight: 700;
  color: var(--ink);
  display: flex;
  align-items: center;
  gap: 8px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.row-sub {
  font-size: 12.5px;
  color: var(--muted);
  margin-top: 3px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}
.row-side {
  text-align: right;
  flex: none;
}
.row-primary {
  font-size: 15px;
  font-weight: 700;
  color: var(--ink);
}
.row-primary.blue { color: var(--blue); }
.row-secondary {
  font-size: 12px;
  color: var(--muted);
  margin-top: 3px;
}
.tag {
  display: inline-block;
  font-size: 11px;
  font-weight: 600;
  padding: 2px 7px;
  border-radius: 5px;
  background: var(--bg);
  color: var(--secondary);
}

.audit-grid {
  display: grid;
  grid-template-columns: repeat(6, minmax(0, 1fr));
  gap: 10px;
  margin-top: 16px;
  padding-top: 16px;
  border-top: 1px solid var(--line);
}
@media (max-width: 980px) {
  .audit-grid { grid-template-columns: repeat(3, minmax(0, 1fr)); }
}
.audit-item {
  background: var(--bg);
  border-radius: 10px;
  padding: 10px 12px;
}
.audit-k { font-size: 11.5px; color: var(--muted); }
.audit-v { font-size: 14px; font-weight: 700; color: var(--pass); margin-top: 3px; }

.footer {
  text-align: center;
  font-size: 12.5px;
  color: var(--subtle);
  padding-top: 12px;
}
</style>
</head>
<body>
<header class="topbar">
  <div class="topbar-inner">
    <div class="brand">
      <span class="brand-mark"></span>
      <span class="brand-title">AI Token Ledger</span>
      <span class="audit-pill" id="audit-badge"><i class="audit-dot"></i><span>平账校验通过 · 差额 0</span></span>
    </div>
    <div class="controls">
      <div class="seg-group" id="period-tabs">
        <button class="seg-btn" data-period="today">今日</button>
        <button class="seg-btn" data-period="7d">近 7 天</button>
        <button class="seg-btn" data-period="30d">近 30 天</button>
        <button class="seg-btn active" data-period="all">全周期</button>
      </div>
      <button class="action-btn" id="btn-privacy" title="隐藏本机工作区路径与主机名，便于直接公开截图">隐私脱敏模式</button>
      <button class="action-btn" id="btn-refresh">刷新</button>
    </div>
  </div>
</header>

<main class="container">
  <div class="guide-banner" id="empty-guide-banner">
    <div class="guide-text">当前尚未在本机 <code>~/.gemini</code> / <code>~/.claude</code> / <code>~/.codex</code> 检出本地会话记录</div>
    <button class="primary-btn" id="btn-try-demo">一键预览多厂商示例账单</button>
  </div>

  <div class="guide-banner" id="demo-active-banner">
    <div class="guide-text">当前正在预览 90 天跨三大厂商合成示例账单（纯合成样本，非本机真实数据）</div>
    <button class="action-btn" id="btn-exit-demo">切回本机真实数据</button>
  </div>

  <div class="privacy-banner">已开启隐私脱敏截图模式：接口与页面中的本机项目目录、主机标识均已匿名化替换，可直接截图分享。</div>

  <div class="hero-header">
    <div>
      <p class="eyebrow">OFFICIAL API EQUIVALENT LEDGER</p>
      <h1 class="page-title" id="period-heading">全周期累计算力账单</h1>
    </div>
    <div class="meta-note tnum" id="exchange-note">官方 API 标价折算 · 1 USD = 7.25 CNY</div>
  </div>

  <section class="kpi-grid">
    <div class="kpi-card">
      <span class="kpi-label">总消耗 Token</span>
      <div class="kpi-value tnum" id="kpi-tokens">—</div>
      <span class="kpi-sub tnum" id="kpi-tokens-exact">0</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label">等效官方 API 账单 (人民币)</span>
      <div class="kpi-value accent-cny tnum" id="kpi-cny">—</div>
      <span class="kpi-sub tnum" id="kpi-cny-sub">按各模型四桶实时单价折算</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label">等效官方 API 账单 (美元)</span>
      <div class="kpi-value accent-blue tnum" id="kpi-usd">—</div>
      <span class="kpi-sub tnum" id="kpi-usd-sub">USD List Price Equivalent</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label">提示词缓存命中率</span>
      <div class="kpi-value tnum" id="kpi-cache">—</div>
      <span class="kpi-sub tnum" id="kpi-cache-sub">缓存读取 0</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label">有效请求与去重</span>
      <div class="kpi-value tnum" id="kpi-reqs">—</div>
      <span class="kpi-sub tnum" id="kpi-reqs-sub">0 个会话</span>
    </div>
  </section>

  <section class="card">
    <div class="card-head">
      <div>
        <h2 class="card-title">Token 与等效 API 账单时间生长曲线</h2>
        <p class="card-sub">按 Anthropic / Google / OpenAI 三大厂商堆叠生长，鼠标悬停时间轴可逐期检视分账明细</p>
      </div>
      <div class="controls">
        <div class="seg-group" id="gran-tabs">
          <button class="seg-btn active" data-gran="monthly">按月</button>
          <button class="seg-btn" data-gran="daily">按日</button>
        </div>
        <div class="seg-group" id="mode-tabs">
          <button class="seg-btn active" data-mode="cumulative">累计生长曲线</button>
          <button class="seg-btn" data-mode="periodic">单期消耗柱状</button>
        </div>
        <button class="action-btn" id="btn-replay">重播生长</button>
      </div>
    </div>

    <div class="chart-readout tnum">
      <div class="ro-left">
        <span class="ro-period" id="ro-period">—</span>
        <span class="ro-tok" id="ro-tok">0 Tokens</span>
        <span class="ro-cost" id="ro-cost">¥0.00 / $0.0000</span>
      </div>
      <div class="ro-vendors">
        <span><i class="v-dot" style="background:var(--claude)"></i>Anthropic <strong id="ro-v-claude">0</strong></span>
        <span><i class="v-dot" style="background:var(--gemini)"></i>Google <strong id="ro-v-google">0</strong></span>
        <span><i class="v-dot" style="background:var(--openai)"></i>OpenAI <strong id="ro-v-openai">0</strong></span>
      </div>
    </div>

    <div class="chart-box" id="chart-container">
      <svg id="growth-svg" viewBox="0 0 1160 310" preserveAspectRatio="none"></svg>
    </div>
  </section>

  <section class="grid-2">
    <div class="card">
      <div class="card-head">
        <div>
          <h2 class="card-title">三大厂商分账</h2>
          <p class="card-sub">按模型归属厂商统计 Token 份额与官方 API 折算账单</p>
        </div>
      </div>
      <div class="stack-bar" id="vendor-bar"></div>
      <ul class="row-list tnum" id="vendor-list"></ul>
    </div>

    <div class="card">
      <div class="card-head">
        <div>
          <h2 class="card-title">Token 四桶构成</h2>
          <p class="card-sub">输入 + 输出 + 缓存写入 + 缓存读取严格等于总 Token</p>
        </div>
      </div>
      <div class="stack-bar" id="bucket-bar"></div>
      <ul class="row-list tnum" id="bucket-list"></ul>
    </div>
  </section>

  <section class="card">
    <div class="card-head">
      <div>
        <h2 class="card-title">采集源与硬核平账审计</h2>
        <p class="card-sub">本地 Antigravity / Claude Code / Codex CLI 与可选网关自动按 session_id 零交集去重</p>
      </div>
    </div>
    <ul class="row-list tnum" id="source-list"></ul>
    <div class="audit-grid tnum" id="audit-grid"></div>
  </section>

  <section class="grid-2">
    <div class="card">
      <div class="card-head">
        <div>
          <h2 class="card-title">模型排行榜</h2>
          <p class="card-sub">按等效官方 API 账单金额降序排列</p>
        </div>
      </div>
      <ul class="row-list tnum" id="model-list"></ul>
    </div>

    <div class="card">
      <div class="card-head">
        <div>
          <h2 class="card-title">工作区与节点排行</h2>
          <p class="card-sub">隐私脱敏模式下自动从接口层隐藏真实本地目录与机器名称</p>
        </div>
      </div>
      <ul class="row-list tnum" id="workspace-list"></ul>
    </div>
  </section>

  <footer class="footer tnum" id="page-footer">AI Token Ledger · 纯本地只读解析 · 零外部依赖</footer>
</main>

<script>
const VENDOR_COLORS = {
  "Anthropic": "#d97757",
  "Google": "#0071e3",
  "OpenAI": "#1d1d1f",
  "Open-Source": "#c97a2b",
  "Other": "#8e8e93"
};

let state = {
  period: "__INITIAL_PERIOD__",
  granularity: "monthly",
  preferredAllGranularity: "monthly",
  manualGranularityForPeriod: {},
  chartMode: "cumulative",
  privacy: __INITIAL_PRIVACY__,
  demo: __INITIAL_DEMO__,
  localEmptyDetected: false,
  report: null,
  animFrame: null
};

function zhTokens(n) {
  const abs = Math.abs(n || 0);
  if (abs >= 1e8) {
    const v = n / 1e8;
    return (abs >= 1e10 ? v.toFixed(1) : v.toFixed(2)) + " 亿";
  }
  if (abs >= 1e4) {
    const v = n / 1e4;
    return (abs >= 1e6 ? v.toFixed(0) : v.toFixed(1)) + " 万";
  }
  return Math.round(n || 0).toLocaleString("en-US");
}

function fmtInt(n) {
  return Math.round(n || 0).toLocaleString("en-US");
}

function fmtCny(n) {
  const v = Number(n || 0);
  return "¥" + (Math.abs(v) >= 100 ? Math.round(v).toLocaleString("en-US") : v.toFixed(2));
}

function fmtUsd(n) {
  const v = Number(n || 0);
  return "$" + (Math.abs(v) >= 1 ? v.toLocaleString("en-US", {minimumFractionDigits: 2, maximumFractionDigits: 2}) : v.toFixed(4));
}

function esc(s) {
  return String(s ?? "").replace(/[&<>"']/g, ch => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[ch]));
}

// Fritsch-Carlson monotone cubic spline (zero overshoot, zero negative dip)
function monotoneSplinePath(pts) {
  if (!pts.length) return "";
  if (pts.length === 1) return `M${pts[0][0].toFixed(1)},${pts[0][1].toFixed(1)}`;
  const n = pts.length, d = [], m = [];
  for (let i = 0; i < n - 1; i++) {
    const dx = (pts[i + 1][0] - pts[i][0]) || 1;
    d.push((pts[i + 1][1] - pts[i][1]) / dx);
  }
  m.push(d[0]);
  for (let i = 1; i < n - 1; i++) {
    m.push(d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2);
  }
  m.push(d[n - 2]);
  for (let i = 0; i < n - 1; i++) {
    if (d[i] === 0) { m[i] = 0; m[i + 1] = 0; continue; }
    const a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b;
    if (s > 9) {
      const t = 3 / Math.sqrt(s);
      m[i] = t * a * d[i];
      m[i + 1] = t * b * d[i];
    }
  }
  let p = `M${pts[0][0].toFixed(1)},${pts[0][1].toFixed(1)}`;
  for (let i = 0; i < n - 1; i++) {
    const h = (pts[i + 1][0] - pts[i][0]) / 3;
    const c1x = (pts[i][0] + h).toFixed(1), c1y = (pts[i][1] + m[i] * h).toFixed(1);
    const c2x = (pts[i + 1][0] - h).toFixed(1), c2y = (pts[i + 1][1] - m[i + 1] * h).toFixed(1);
    p += ` C${c1x},${c1y} ${c2x},${c2y} ${pts[i + 1][0].toFixed(1)},${pts[i + 1][1].toFixed(1)}`;
  }
  return p;
}

function resolveEffectiveGranularity(period) {
  if (state.manualGranularityForPeriod[period]) {
    return state.manualGranularityForPeriod[period];
  }
  if (period === "all" || period === "ytd") {
    return state.preferredAllGranularity || "monthly";
  }
  return "daily";
}

async function fetchReport(refresh = false, animateChart = true) {
  const params = new URLSearchParams({
    period: state.period,
    privacy: state.privacy ? "1" : "0",
    demo: state.demo ? "1" : "0",
    refresh: refresh ? "1" : "0"
  });
  const res = await fetch(`/api/ledger?${params.toString()}`);
  const data = await res.json();
  state.report = data;
  if (!state.demo && data.local_all_empty !== undefined) {
    state.localEmptyDetected = Boolean(data.local_all_empty);
  } else if (!state.demo && state.period === "all" && data.totals && data.totals.total_tokens === 0) {
    state.localEmptyDetected = true;
  }
  state.granularity = resolveEffectiveGranularity(state.period);
  syncControls();
  renderAll(animateChart);
}

function syncControls() {
  document.body.classList.toggle("privacy-mode", state.privacy);
  const pBtn = document.getElementById("btn-privacy");
  pBtn.classList.toggle("privacy-on", state.privacy);
  pBtn.textContent = state.privacy ? "已开启隐私脱敏" : "隐私脱敏模式";

  const totTok = state.report && state.report.totals ? state.report.totals.total_tokens : 0;
  const showEmptyGuide = !state.demo && (state.localEmptyDetected || (state.period === "all" && totTok === 0));
  document.getElementById("empty-guide-banner").classList.toggle("visible", showEmptyGuide);
  document.getElementById("demo-active-banner").classList.toggle("visible", Boolean(state.demo));

  document.querySelectorAll("#period-tabs .seg-btn").forEach(b => {
    b.classList.toggle("active", b.dataset.period === state.period);
  });
  document.querySelectorAll("#gran-tabs .seg-btn").forEach(b => {
    b.classList.toggle("active", b.dataset.gran === state.granularity);
  });
  document.querySelectorAll("#mode-tabs .seg-btn").forEach(b => {
    b.classList.toggle("active", b.dataset.mode === state.chartMode);
  });
}

function resetChartReadout() {
  document.getElementById("ro-period").textContent = "—";
  document.getElementById("ro-tok").textContent = "0 Tokens";
  document.getElementById("ro-cost").textContent = "¥0.00 / $0.0000";
  document.getElementById("ro-v-claude").textContent = "0";
  document.getElementById("ro-v-google").textContent = "0";
  document.getElementById("ro-v-openai").textContent = "0";
}

function renderAll(animateChart = false) {
  const r = state.report;
  if (!r) return;
  const tot = r.totals;

  document.getElementById("period-heading").textContent = `${r.period_label} · 算力与等效 API 账单`;
  document.getElementById("exchange-note").textContent =
    `官方 API 标价折算 · ${r.exchange_rate.currency_pair} · 更新于 ${(r.generated_at || "").slice(0, 19).replace("T", " ")}`;

  const rec = r.reconciliation || {};
  const badge = document.getElementById("audit-badge");
  badge.querySelector("span").textContent = rec.passed
    ? "平账校验通过 · 差额 0"
    : "平账校验异常";

  document.getElementById("kpi-tokens").textContent = zhTokens(tot.total_tokens);
  document.getElementById("kpi-tokens-exact").textContent = `${fmtInt(tot.total_tokens)} Tokens`;
  document.getElementById("kpi-cny").textContent = fmtCny(tot.cost_cny);
  document.getElementById("kpi-cny-sub").textContent =
    `输入 ${fmtCny(tot.bucket_cost_cny.input)} · 缓存读 ${fmtCny(tot.bucket_cost_cny.cache_read)}`;
  document.getElementById("kpi-usd").textContent = fmtUsd(tot.cost_usd);
  document.getElementById("kpi-usd-sub").textContent =
    `输出 ${fmtUsd(tot.bucket_cost_usd.output)} · 缓存写 ${fmtUsd(tot.bucket_cost_usd.cache_write)}`;
  document.getElementById("kpi-cache").textContent = `${tot.cache_hit_rate_pct.toFixed(1)}%`;
  document.getElementById("kpi-cache-sub").textContent = `缓存读取 ${zhTokens(tot.cache_read_tokens)}`;
  document.getElementById("kpi-reqs").textContent = fmtInt(tot.requests);
  document.getElementById("kpi-reqs-sub").textContent =
    `${fmtInt(tot.sessions_count)} 个会话 · 去重拦截 ${fmtInt(tot.deduplicated_records + tot.skipped_gateway_sessions)}`;

  renderVendors(r);
  renderBuckets(r);
  renderSourcesAndAudit(r);
  renderModels(r);
  renderWorkspaces(r);
  renderChart(r, animateChart);

  document.getElementById("page-footer").textContent =
    `AI Token Ledger · 四桶平账差额 ${rec.bucket_diff ?? 0} · 跨网关重叠会话 ${rec.gateway_session_overlap ?? 0} · ${r.exchange_rate.currency_pair}`;
}

function renderVendors(r) {
  const bar = document.getElementById("vendor-bar");
  const list = document.getElementById("vendor-list");
  const totTokens = (r.totals && r.totals.total_tokens) || 0;
  const active = (r.vendors || []).filter(v => v.total_tokens > 0);
  bar.innerHTML = (totTokens === 0 || !active.length)
    ? `<span class="stack-seg" style="flex:1;background:#e5e5ea"></span>`
    : active.map(v => `<span class="stack-seg" style="flex:${v.total_tokens};background:${VENDOR_COLORS[v.vendor] || '#8e8e93'}"></span>`).join("");

  const labels = {
    "Anthropic": "Anthropic (Claude)",
    "Google": "Google (Gemini)",
    "OpenAI": "OpenAI (GPT / Codex)",
    "Open-Source": "开源与本地模型 (Qwen / DeepSeek / Llama)",
    "Other": "其他模型"
  };
  list.innerHTML = (r.vendors || []).map(v => `
    <li class="row-item">
      <div class="row-main">
        <p class="row-title"><i class="v-dot" style="background:${VENDOR_COLORS[v.vendor] || '#8e8e93'}"></i>${esc(labels[v.vendor] || v.vendor)}</p>
        <p class="row-sub">${zhTokens(v.total_tokens)} (${fmtInt(v.total_tokens)}) · 占总量 ${v.share_pct.toFixed(1)}%</p>
      </div>
      <div class="row-side">
        <p class="row-primary">${fmtCny(v.cost_cny)} / ${fmtUsd(v.cost_usd)}</p>
        <p class="row-secondary">占账单 ${v.cost_share_pct.toFixed(1)}%</p>
      </div>
    </li>
  `).join("");
}

function renderBuckets(r) {
  const tot = r.totals;
  const parts = [
    {label: "输入 (Uncached Input)", tok: tot.input_tokens, usd: tot.bucket_cost_usd.input, cny: tot.bucket_cost_cny.input, color: "#0071e3"},
    {label: "输出 (Output & Thinking)", tok: tot.output_tokens, usd: tot.bucket_cost_usd.output, cny: tot.bucket_cost_cny.output, color: "#1d1d1f"},
    {label: "缓存写入 (Cache Creation)", tok: tot.cache_write_tokens, usd: tot.bucket_cost_usd.cache_write, cny: tot.bucket_cost_cny.cache_write, color: "#d97757"},
    {label: "缓存读取 (Cache Read)", tok: tot.cache_read_tokens, usd: tot.bucket_cost_usd.cache_read, cny: tot.bucket_cost_cny.cache_read, color: "#8ec5ff"}
  ];
  const nonZero = parts.filter(p => p.tok > 0);
  document.getElementById("bucket-bar").innerHTML = (tot.total_tokens === 0 || !nonZero.length)
    ? `<span class="stack-seg" style="flex:1;background:#e5e5ea"></span>`
    : nonZero.map(p => `<span class="stack-seg" style="flex:${p.tok};background:${p.color}"></span>`).join("");

  const sum = tot.total_tokens;
  document.getElementById("bucket-list").innerHTML = parts.map(p => {
    const pctStr = sum > 0 ? (p.tok / sum * 100).toFixed(1) : "0.0";
    return `
      <li class="row-item">
        <div class="row-main">
          <p class="row-title"><i class="v-dot" style="background:${p.color}"></i>${esc(p.label)}</p>
          <p class="row-sub">${zhTokens(p.tok)} (${fmtInt(p.tok)}) · 占 ${pctStr}%</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${fmtCny(p.cny)} / ${fmtUsd(p.usd)}</p>
          <p class="row-secondary">等效官方单价计费</p>
        </div>
      </li>
    `;
  }).join("");
}

function renderSourcesAndAudit(r) {
  const visibleSources = (r.sources || []).filter(s => {
    if (s.source === "sub2api_pg" && !s.available && s.total_tokens === 0) return false;
    return true;
  });
  document.getElementById("source-list").innerHTML = visibleSources.map(s => {
    const statusText = s.available
      ? `扫描 ${fmtInt(s.files_scanned)} 份日志 · ${fmtInt(s.sessions_count)} 会话 · 去重 ${fmtInt(s.deduplicated_records)} 条`
        + (s.skipped_gateway_sessions > 0 ? ` · 跳过网关已记会话 ${fmtInt(s.skipped_gateway_sessions)} 个` : "")
      : "本地目录尚未创建 (0 Token)";
    return `
      <li class="row-item">
        <div class="row-main">
          <p class="row-title">${esc(s.label)} <span class="tag">${esc(s.source)}</span></p>
          <p class="row-sub">${esc(statusText)}</p>
        </div>
        <div class="row-side">
          <p class="row-primary blue">${zhTokens(s.total_tokens)}</p>
          <p class="row-secondary">${fmtCny(s.cost_cny)} / ${fmtUsd(s.cost_usd)}</p>
        </div>
      </li>
    `;
  }).join("");

  const rec = r.reconciliation || {};
  const checks = [
    ["四桶求和差额", `${rec.bucket_diff ?? 0} Token`],
    ["多源汇总差额", `${rec.source_diff ?? 0} Token`],
    ["厂商汇总差额", `${rec.vendor_diff ?? 0} Token`],
    ["模型汇总差额", `${rec.model_diff ?? 0} Token`],
    ["时间轴累计差额", `${rec.daily_timeline_diff ?? 0} Token`],
    ["跨网关重叠会话", `${rec.gateway_session_overlap ?? 0} 个`]
  ];
  document.getElementById("audit-grid").innerHTML = checks.map(([k, v]) => `
    <div class="audit-item">
      <div class="audit-k">${esc(k)}</div>
      <div class="audit-v">${esc(v)}</div>
    </div>
  `).join("");
}

function renderModels(r) {
  const models = (r.models || []).slice(0, 12);
  if (!models.length) {
    document.getElementById("model-list").innerHTML = `<li class="row-item"><div class="row-main"><p class="row-sub">当前周期内无模型消耗记录</p></div></li>`;
    return;
  }
  document.getElementById("model-list").innerHTML = models.map((m, i) => `
    <li class="row-item">
      <div class="row-main">
        <p class="row-title">
          <span class="tag">#${i + 1}</span>
          <span>${esc(m.model)}</span>
          <span class="tag">${esc(m.vendor)}</span>
        </p>
        <p class="row-sub">${zhTokens(m.total_tokens)} · 输入 ${zhTokens(m.input_tokens)} / 缓存读 ${zhTokens(m.cache_read_tokens)} / 输出 ${zhTokens(m.output_tokens)}</p>
      </div>
      <div class="row-side">
        <p class="row-primary">${fmtCny(m.cost_cny)}</p>
        <p class="row-secondary">${fmtUsd(m.cost_usd)} · ${m.cost_share_pct.toFixed(1)}%</p>
      </div>
    </li>
  `).join("");
}

function renderWorkspaces(r) {
  const ws = (r.workspaces || []).slice(0, 10);
  const hosts = (r.hosts || []);
  const items = [];

  hosts.forEach(h => {
    const label = state.privacy ? (h.masked_alias || h.host) : h.host;
    items.push(`
      <li class="row-item">
        <div class="row-main">
          <p class="row-title"><span class="tag">节点</span>${esc(label)}</p>
          <p class="row-sub">${fmtInt(h.requests)} 次请求 · 占总量 ${h.share_pct.toFixed(1)}%</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${zhTokens(h.total_tokens)}</p>
          <p class="row-secondary">${fmtCny(h.cost_cny)}</p>
        </div>
      </li>
    `);
  });

  ws.forEach(w => {
    const label = state.privacy ? (w.masked_alias || w.workspace) : w.workspace;
    items.push(`
      <li class="row-item">
        <div class="row-main">
          <p class="row-title"><span class="tag">目录</span>${esc(label)}</p>
          <p class="row-sub">${fmtInt(w.requests)} 次请求 · 占总量 ${w.share_pct.toFixed(1)}%</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${zhTokens(w.total_tokens)}</p>
          <p class="row-secondary">${fmtCny(w.cost_cny)}</p>
        </div>
      </li>
    `);
  });

  document.getElementById("workspace-list").innerHTML = items.length
    ? items.slice(0, 12).join("")
    : `<li class="row-item"><div class="row-main"><p class="row-sub">当前周期内无工作区目录记录</p></div></li>`;
}

function updateReadout(pt, isCum) {
  if (!pt) {
    resetChartReadout();
    return;
  }
  const tok = isCum ? pt.cumulative_tokens : pt.total_tokens;
  const cny = isCum ? pt.cumulative_cost_cny : pt.cost_cny;
  const usd = isCum ? pt.cumulative_cost_usd : pt.cost_usd;
  const vMap = isCum ? (pt.cumulative_vendors || {}) : (pt.vendors || {});
  document.getElementById("ro-period").textContent = (isCum ? "截至 " : "") + pt.period;
  document.getElementById("ro-tok").textContent = `${zhTokens(tok)} (${fmtInt(tok)})`;
  document.getElementById("ro-cost").textContent = `${fmtCny(cny)} / ${fmtUsd(usd)}`;
  document.getElementById("ro-v-claude").textContent = zhTokens(vMap["Anthropic"] || 0);
  document.getElementById("ro-v-google").textContent = zhTokens(vMap["Google"] || 0);
  document.getElementById("ro-v-openai").textContent = zhTokens((vMap["OpenAI"] || 0) + (vMap["Open-Source"] || 0) + (vMap["Other"] || 0));
}

function pickTopLayerStyle(cv, fallbackColor, fallbackLine) {
  const g = (cv && cv["Google"]) || 0;
  const o = ((cv && cv["OpenAI"]) || 0) + ((cv && cv["Open-Source"]) || 0) + ((cv && cv["Other"]) || 0);
  const a = (cv && cv["Anthropic"]) || 0;
  if (g > 0) return {dot: "#0071e3", line: "rgba(0,113,227,0.36)"};
  if (o > 0) return {dot: "#1d1d1f", line: "rgba(29,29,31,0.30)"};
  if (a > 0) return {dot: "#d97757", line: "rgba(217,119,87,0.42)"};
  return {dot: fallbackColor, line: fallbackLine};
}

function renderChart(r, animate = false) {
  const svg = document.getElementById("growth-svg");
  let series = state.granularity === "monthly" ? (r.monthly_timeline || []) : (r.daily_timeline || []);
  const isCum = state.chartMode === "cumulative";

  if (!series.length || (r.totals && r.totals.total_tokens === 0)) {
    if (state.animFrame) cancelAnimationFrame(state.animFrame);
    resetChartReadout();
    svg.innerHTML = `<text x="580" y="160" text-anchor="middle" fill="#86868b" font-size="14">当前周期暂无时间序列数据</text>`;
    return;
  }

  // Pad single-point series with an origin point so cumulative growth curve draws a smooth climb,
  // while locking hover scrubber strictly to index 1 (the real data point, never "起点").
  const hasOriginPad = Boolean(isCum && series.length === 1);
  let drawSeries = series;
  if (hasOriginPad) {
    drawSeries = [
      {
        period: "起点",
        total_tokens: 0,
        cumulative_tokens: 0,
        cost_cny: 0,
        cost_usd: 0,
        cumulative_cost_cny: 0,
        cumulative_cost_usd: 0,
        vendors: {"Anthropic": 0, "Google": 0, "OpenAI": 0, "Open-Source": 0, "Other": 0},
        cumulative_vendors: {"Anthropic": 0, "Google": 0, "OpenAI": 0, "Open-Source": 0, "Other": 0}
      },
      series[0]
    ];
  }

  updateReadout(series[series.length - 1], isCum);

  const W = 1160, H = 310;
  const X0 = 58, X1 = 1126, YT = 24, YB = 266;
  const plotW = X1 - X0, plotH = YB - YT;

  const maxTok = Math.max(
    1,
    ...drawSeries.map(d => isCum ? d.cumulative_tokens : d.total_tokens)
  );
  const yOf = val => YB - (val / maxTok) * plotH;

  let gridHtml = "";
  for (let i = 0; i <= 4; i++) {
    const frac = i / 4;
    const y = (YB - frac * plotH).toFixed(1);
    const val = maxTok * frac;
    gridHtml += `<line x1="${X0}" y1="${y}" x2="${X1}" y2="${y}" stroke="#e5e5ea" stroke-width="1" stroke-dasharray="${i === 0 ? 'none' : '3,4'}"/>`;
    if (i > 0) {
      gridHtml += `<text x="${X0 - 10}" y="${Number(y) + 4}" text-anchor="end" fill="#86868b" font-size="11.5">${esc(zhTokens(val))}</text>`;
    }
  }

  if (!isCum) {
    const n = series.length;
    const step = plotW / n;
    const barW = Math.max(3, Math.min(38, step * 0.64));
    let barsHtml = "";
    let labelsHtml = "";
    const labelEvery = Math.max(1, Math.ceil(n / 12));

    series.forEach((d, i) => {
      const cx = X0 + step * (i + 0.5);
      const x = cx - barW / 2;
      const vA = (d.vendors && d.vendors["Anthropic"]) || 0;
      const vG = (d.vendors && d.vendors["Google"]) || 0;
      const vO = ((d.vendors && d.vendors["OpenAI"]) || 0) + ((d.vendors && d.vendors["Open-Source"]) || 0) + ((d.vendors && d.vendors["Other"]) || 0);
      const hA = (vA / maxTok) * plotH;
      const hO = (vO / maxTok) * plotH;
      const hG = (vG / maxTok) * plotH;
      let curY = YB;
      if (hA > 0.4) { curY -= hA; barsHtml += `<rect x="${x.toFixed(1)}" y="${curY.toFixed(1)}" width="${barW.toFixed(1)}" height="${hA.toFixed(1)}" fill="#d97757" rx="1.5"/>`; }
      if (hO > 0.4) { curY -= hO; barsHtml += `<rect x="${x.toFixed(1)}" y="${curY.toFixed(1)}" width="${barW.toFixed(1)}" height="${hO.toFixed(1)}" fill="#1d1d1f" rx="1.5"/>`; }
      if (hG > 0.4) { curY -= hG; barsHtml += `<rect x="${x.toFixed(1)}" y="${curY.toFixed(1)}" width="${barW.toFixed(1)}" height="${hG.toFixed(1)}" fill="#0071e3" rx="1.5"/>`; }

      if (i % labelEvery === 0 || i === n - 1) {
        const lbl = d.period.length === 10 ? d.period.slice(5) : d.period;
        labelsHtml += `<text x="${cx.toFixed(1)}" y="${YB + 24}" text-anchor="middle" fill="#6e6e73" font-size="11.5">${esc(lbl)}</text>`;
      }
    });

    svg.innerHTML = `${gridHtml}${barsHtml}${labelsHtml}<rect id="hover-capture" x="${X0}" y="${YT}" width="${plotW}" height="${plotH}" fill="transparent" style="cursor:crosshair"/>`;
    const cap = svg.querySelector("#hover-capture");
    cap.addEventListener("mousemove", e => {
      const rect = svg.getBoundingClientRect();
      const relX = ((e.clientX - rect.left) / rect.width) * W - X0;
      const idx = Math.max(0, Math.min(n - 1, Math.floor((relX / plotW) * n)));
      updateReadout(series[idx], false);
    });
    cap.addEventListener("mouseleave", () => updateReadout(series[series.length - 1], false));
    return;
  }

  // Cumulative stacked monotone cubic spline (Anthropic -> +OpenAI -> +Google)
  const n = drawSeries.length;
  const xs = drawSeries.map((_, i) => X0 + (plotW * i) / Math.max(1, n - 1));
  const rawA = [], rawO = [], rawG = [];
  const cA = [], cAO = [], cAll = [];
  drawSeries.forEach(d => {
    const cv = d.cumulative_vendors || {};
    const a = cv["Anthropic"] || 0;
    const o = (cv["OpenAI"] || 0) + (cv["Open-Source"] || 0) + (cv["Other"] || 0);
    const g = cv["Google"] || 0;
    rawA.push(a);
    rawO.push(o);
    rawG.push(g);
    cA.push(a);
    cAO.push(a + o);
    cAll.push(a + o + g);
  });

  const peakA = Math.max(0, ...rawA);
  const peakO = Math.max(0, ...rawO);
  const peakG = Math.max(0, ...rawG);
  const topLayer = peakG > 0 ? "G" : (peakO > 0 ? "O" : (peakA > 0 ? "A" : ""));
  const defaultDotColor = topLayer === "G" ? "#0071e3" : (topLayer === "O" ? "#1d1d1f" : "#d97757");
  const defaultLineColor = topLayer === "G" ? "rgba(0,113,227,0.36)" : (topLayer === "O" ? "rgba(29,29,31,0.30)" : "rgba(217,119,87,0.42)");

  const ptsA = cA.map((v, i) => [xs[i], yOf(v)]);
  const ptsAO = cAO.map((v, i) => [xs[i], yOf(v)]);
  const ptsAll = cAll.map((v, i) => [xs[i], yOf(v)]);

  const lineA = monotoneSplinePath(ptsA);
  const lineAO = monotoneSplinePath(ptsAO);
  const lineAll = monotoneSplinePath(ptsAll);

  const revPath = pts => monotoneSplinePath([...pts].reverse()).replace(/^M/, "L");
  const areaA = `${lineA} L${X1.toFixed(1)},${YB} L${X0.toFixed(1)},${YB} Z`;
  const areaO = `${lineAO} ${revPath(ptsA)} Z`;
  const areaG = `${lineAll} ${revPath(ptsAO)} Z`;

  // Only draw area & top-edge stroke for vendors whose cumulative peak > 0
  let pathsHtml = "";
  if (peakA > 0) pathsHtml += `<path class="area-anthropic" d="${areaA}" fill="url(#gradA)"/>`;
  if (peakO > 0) pathsHtml += `<path class="area-openai" d="${areaO}" fill="url(#gradO)"/>`;
  if (peakG > 0) pathsHtml += `<path class="area-google" d="${areaG}" fill="url(#gradG)"/>`;
  if (peakA > 0) pathsHtml += `<path class="stroke-anthropic" d="${lineA}" fill="none" stroke="#d97757" stroke-width="${topLayer === 'A' ? '2.6' : '2.2'}"/>`;
  if (peakO > 0) pathsHtml += `<path class="stroke-openai" d="${lineAO}" fill="none" stroke="#1d1d1f" stroke-width="${topLayer === 'O' ? '2.6' : '2.2'}"/>`;
  if (peakG > 0) pathsHtml += `<path class="stroke-google" d="${lineAll}" fill="none" stroke="#0071e3" stroke-width="2.6"/>`;

  let labelsHtml = "";
  const labelEvery = Math.max(1, Math.ceil(n / 11));
  drawSeries.forEach((d, i) => {
    if (hasOriginPad && i === 0) return;
    if (i % labelEvery === 0 || i === n - 1) {
      const lbl = d.period.length === 10 ? d.period.slice(5) : d.period;
      labelsHtml += `<text x="${xs[i].toFixed(1)}" y="${YB + 24}" text-anchor="middle" fill="#6e6e73" font-size="11.5">${esc(lbl)}</text>`;
    }
  });

  svg.innerHTML = `
    <defs>
      <linearGradient id="gradA" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="#d97757" stop-opacity="0.34"/>
        <stop offset="100%" stop-color="#d97757" stop-opacity="0.04"/>
      </linearGradient>
      <linearGradient id="gradO" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="#1d1d1f" stop-opacity="0.20"/>
        <stop offset="100%" stop-color="#1d1d1f" stop-opacity="0.03"/>
      </linearGradient>
      <linearGradient id="gradG" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0%" stop-color="#0071e3" stop-opacity="0.32"/>
        <stop offset="100%" stop-color="#0071e3" stop-opacity="0.04"/>
      </linearGradient>
      <clipPath id="reveal-clip">
        <rect id="reveal-rect" x="0" y="0" width="${animate ? X0 : W}" height="${H}"/>
      </clipPath>
    </defs>
    ${gridHtml}
    <g clip-path="url(#reveal-clip)">
      ${pathsHtml}
    </g>
    <line id="scrub-line" x1="${X1}" y1="${YT}" x2="${X1}" y2="${YB}" stroke="${defaultLineColor}" stroke-width="1.2" opacity="0"/>
    <circle id="scrub-dot" cx="${X1}" cy="${ptsAll[n - 1][1].toFixed(1)}" r="5" fill="${defaultDotColor}" stroke="#ffffff" stroke-width="2" opacity="0"/>
    ${labelsHtml}
    <rect id="hover-capture" x="${X0}" y="${YT}" width="${plotW}" height="${plotH}" fill="transparent" style="cursor:crosshair"/>
  `;

  if (state.animFrame) cancelAnimationFrame(state.animFrame);
  if (animate) {
    const rectEl = svg.querySelector("#reveal-rect");
    const t0 = performance.now();
    const dur = 950;
    const stepAnim = now => {
      const p = Math.min(1, (now - t0) / dur);
      const ease = 1 - Math.pow(1 - p, 3);
      rectEl.setAttribute("width", (X0 + (W - X0) * ease).toFixed(1));
      if (p < 1) state.animFrame = requestAnimationFrame(stepAnim);
    };
    state.animFrame = requestAnimationFrame(stepAnim);
  }

  const cap = svg.querySelector("#hover-capture");
  const sLine = svg.querySelector("#scrub-line");
  const sDot = svg.querySelector("#scrub-dot");
  cap.addEventListener("mousemove", e => {
    const rect = svg.getBoundingClientRect();
    const svgX = ((e.clientX - rect.left) / rect.width) * W;
    const idx = hasOriginPad
      ? 1
      : Math.max(0, Math.min(n - 1, Math.round(((svgX - X0) / plotW) * (n - 1))));
    const px = xs[idx];
    const py = ptsAll[idx][1];
    const style = pickTopLayerStyle(drawSeries[idx].cumulative_vendors, defaultDotColor, defaultLineColor);
    sLine.setAttribute("x1", px.toFixed(1));
    sLine.setAttribute("x2", px.toFixed(1));
    sLine.setAttribute("stroke", style.line);
    sLine.setAttribute("opacity", "1");
    sDot.setAttribute("cx", px.toFixed(1));
    sDot.setAttribute("cy", py.toFixed(1));
    sDot.setAttribute("fill", style.dot);
    sDot.setAttribute("opacity", "1");
    updateReadout(drawSeries[idx], true);
  });
  cap.addEventListener("mouseleave", () => {
    sLine.setAttribute("opacity", "0");
    sDot.setAttribute("opacity", "0");
    updateReadout(series[series.length - 1], true);
  });
}

document.querySelectorAll("#period-tabs .seg-btn").forEach(btn => {
  btn.addEventListener("click", () => {
    state.period = btn.dataset.period;
    fetchReport(false, true);
  });
});
document.querySelectorAll("#gran-tabs .seg-btn").forEach(btn => {
  btn.addEventListener("click", () => {
    const g = btn.dataset.gran;
    state.granularity = g;
    state.manualGranularityForPeriod[state.period] = g;
    if (state.period === "all" || state.period === "ytd") {
      state.preferredAllGranularity = g;
    }
    syncControls();
    renderChart(state.report, true);
  });
});
document.querySelectorAll("#mode-tabs .seg-btn").forEach(btn => {
  btn.addEventListener("click", () => {
    state.chartMode = btn.dataset.mode;
    syncControls();
    renderChart(state.report, true);
  });
});
document.getElementById("btn-privacy").addEventListener("click", () => {
  state.privacy = !state.privacy;
  syncControls();
  fetchReport(false, false);
});
document.getElementById("btn-try-demo").addEventListener("click", () => {
  state.demo = true;
  state.period = "all";
  delete state.manualGranularityForPeriod["all"];
  fetchReport(false, true);
});
document.getElementById("btn-exit-demo").addEventListener("click", () => {
  state.demo = false;
  fetchReport(false, true);
});
document.getElementById("btn-refresh").addEventListener("click", () => fetchReport(true, true));
document.getElementById("btn-replay").addEventListener("click", () => renderChart(state.report, true));

syncControls();
fetchReport(false, true);
</script>
</body>
</html>
"""


class LedgerWebApp:
    """Thread-safe cache and HTTP handler factory for the local web dashboard."""

    def __init__(
        self,
        report_builder: Callable[..., dict[str, Any]],
        *,
        default_period: str = "all",
        default_privacy: bool = False,
        default_demo: bool = False,
        cache_ttl_sec: float = 30.0,
    ) -> None:
        self.report_builder = report_builder
        self.default_period = default_period
        self.default_privacy = default_privacy
        self.default_demo = default_demo
        self.cache_ttl_sec = cache_ttl_sec
        self._cache: dict[tuple[bool, str], tuple[float, dict[str, Any]]] = {}
        self._lock = threading.Lock()

    def _call_builder(self, period: str, demo: bool) -> dict[str, Any]:
        try:
            return self.report_builder(period, demo=demo)
        except TypeError:
            return self.report_builder(period)

    def get_report(
        self,
        period: str,
        *,
        refresh: bool = False,
        privacy: bool = False,
        demo: bool = False,
    ) -> dict[str, Any]:
        now = time.monotonic()
        cache_key = (bool(demo), period)
        with self._lock:
            cached = self._cache.get(cache_key)
            if cached and not refresh and (now - cached[0]) < self.cache_ttl_sec:
                report = cached[1]
            else:
                report = self._call_builder(period, bool(demo))
                self._cache[cache_key] = (now, report)

            # Check whether real local all-time total is 0 so the UI knows when on an empty machine
            local_all_empty = False
            if not demo:
                if period == "all":
                    local_all_empty = int(report.get("totals", {}).get("total_tokens", 0)) == 0
                else:
                    all_cached = self._cache.get((False, "all"))
                    if all_cached and (now - all_cached[0]) < self.cache_ttl_sec:
                        all_rep = all_cached[1]
                    else:
                        all_rep = self._call_builder("all", False)
                        self._cache[(False, "all")] = (now, all_rep)
                    local_all_empty = int(all_rep.get("totals", {}).get("total_tokens", 0)) == 0

        out = apply_privacy_mask(report) if privacy else dict(report)
        out["local_all_empty"] = local_all_empty
        return out

    def render_index_html(self) -> str:
        return (
            DASHBOARD_HTML
            .replace("__INITIAL_PERIOD__", self.default_period)
            .replace("__INITIAL_PRIVACY__", "true" if self.default_privacy else "false")
            .replace("__INITIAL_DEMO__", "true" if self.default_demo else "false")
        )


def make_handler(app: LedgerWebApp) -> type[BaseHTTPRequestHandler]:
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, fmt: str, *args: Any) -> None:
            return

        def _send_bytes(self, status: int, content_type: str, body: bytes) -> None:
            self.send_response(status)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path
            qs = urllib.parse.parse_qs(parsed.query)

            if path in ("/", "/index.html"):
                body = app.render_index_html().encode("utf-8")
                self._send_bytes(HTTPStatus.OK, "text/html; charset=utf-8", body)
                return

            if path == "/api/health":
                payload = json.dumps({"ok": True, "service": "ai-token-ledger"}).encode("utf-8")
                self._send_bytes(HTTPStatus.OK, "application/json; charset=utf-8", payload)
                return

            if path == "/api/ledger":
                period = (qs.get("period") or [app.default_period])[0]
                refresh = (qs.get("refresh") or ["0"])[0] in ("1", "true", "yes")
                if "privacy" in qs:
                    privacy = qs["privacy"][0] in ("1", "true", "yes")
                else:
                    privacy = app.default_privacy
                if "demo" in qs:
                    demo = qs["demo"][0] in ("1", "true", "yes")
                else:
                    demo = app.default_demo

                try:
                    report = app.get_report(period, refresh=refresh, privacy=privacy, demo=demo)
                    body = json.dumps(report, ensure_ascii=False).encode("utf-8")
                    self._send_bytes(HTTPStatus.OK, "application/json; charset=utf-8", body)
                except Exception as exc:
                    err = json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False).encode("utf-8")
                    self._send_bytes(HTTPStatus.BAD_REQUEST, "application/json; charset=utf-8", err)
                return

            self._send_bytes(HTTPStatus.NOT_FOUND, "text/plain; charset=utf-8", b"Not Found")

    return Handler


def create_http_server(
    host: str,
    port: int,
    app: LedgerWebApp,
) -> ThreadingHTTPServer:
    return ThreadingHTTPServer((host, port), make_handler(app))
