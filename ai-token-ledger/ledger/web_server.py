"""Zero-dependency Bilingual Apple Daylight interactive web dashboard & 2026 Wrapped Card Studio."""
from __future__ import annotations

import json
import threading
import time
import urllib.parse
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Callable

from collectors import CollectorResult, UsageEvent
from collectors.web_exports import parse_web_export_payload
from ledger.qrcode_gen import JS_QR_ENCODER_SNIPPET, REPO_QR_URL, REPO_SHORT_LABEL
from ledger.reconcile import OPTIONAL_SOURCES, apply_privacy_mask

DASHBOARD_HTML = r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>AI Token Ledger · Official API Equivalent & 2026 Wrapped ROI</title>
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
  --gold-dark: #14161d;
  --gold-accent: #d6b47c;
  --claude: #d97757;
  --gemini: #0071e3;
  --openai: #1d1d1f;
  --oss: #c97a2b;
  --bill-warm: #c85a32;
  --radius: 18px;
  --shadow: 0 2px 14px rgba(0, 0, 0, 0.035), 0 0 1px rgba(0, 0, 0, 0.06);
  --font: "Source Han Sans SC", "思源黑体", "Noto Sans CJK SC", "PingFang SC", -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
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
  background: rgba(245, 245, 247, 0.88);
  backdrop-filter: saturate(180%) blur(20px);
  -webkit-backdrop-filter: saturate(180%) blur(20px);
  border-bottom: 1px solid rgba(0, 0, 0, 0.06);
}
.topbar-inner {
  max-width: 1280px;
  margin: 0 auto;
  padding: 13px 26px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 14px;
  flex-wrap: wrap;
}
.brand {
  display: flex;
  align-items: center;
  gap: 11px;
}
.brand-mark {
  width: 10px;
  height: 22px;
  border-radius: 3px;
  background: linear-gradient(180deg, var(--claude) 0%, var(--gemini) 52%, var(--openai) 100%);
}
.brand-title {
  font-size: 17.5px;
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
  gap: 8px;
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
  font-size: 12.5px;
  font-weight: 600;
  padding: 6px 11px;
  border-radius: 8px;
  cursor: pointer;
  transition: all 0.16s ease;
}
.seg-btn:hover { color: var(--ink); }
.seg-btn.active {
  background: var(--card);
  color: var(--ink);
  box-shadow: 0 1px 4px rgba(0, 0, 0, 0.08);
}
.action-btn {
  border: 1px solid rgba(0, 0, 0, 0.11);
  background: var(--card);
  color: var(--ink);
  font-family: var(--font);
  font-size: 12.5px;
  font-weight: 600;
  padding: 7px 12px;
  border-radius: 10px;
  cursor: pointer;
  transition: all 0.16s ease;
  white-space: nowrap;
}
.action-btn:hover { border-color: rgba(0, 0, 0, 0.26); }
.action-btn.privacy-on {
  background: var(--ink);
  color: #ffffff;
  border-color: var(--ink);
}
.wrapped-cta-btn {
  border: 1px solid rgba(214, 180, 124, 0.55);
  background: linear-gradient(135deg, #151821 0%, #0b0d12 100%);
  color: #f4dfb6;
  font-family: var(--font);
  font-size: 13px;
  font-weight: 700;
  padding: 8px 16px;
  border-radius: 980px;
  cursor: pointer;
  box-shadow: 0 4px 14px rgba(11, 13, 18, 0.18);
  transition: transform 0.15s ease, box-shadow 0.15s ease;
  white-space: nowrap;
}
.wrapped-cta-btn:hover {
  transform: translateY(-1px);
  box-shadow: 0 6px 18px rgba(11, 13, 18, 0.26);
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
  max-width: 1280px;
  margin: 0 auto;
  padding: 26px 26px 64px;
}
.guide-banner {
  display: none;
  align-items: center;
  justify-content: space-between;
  gap: 14px;
  margin-bottom: 16px;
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
.banner-actions { display: flex; gap: 8px; flex-wrap: wrap; }
.privacy-banner {
  display: none;
  margin-bottom: 16px;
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
  font-size: 12.5px;
  font-weight: 700;
  letter-spacing: 0.09em;
  text-transform: uppercase;
  color: var(--muted);
}
.page-title {
  font-size: 34px;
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
  font-size: 12.5px;
  font-weight: 600;
  color: var(--muted);
}
.kpi-value {
  font-size: 30px;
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
.row-side { text-align: right; flex: none; }
.row-primary { font-size: 15px; font-weight: 700; color: var(--ink); }
.row-primary.blue { color: var(--blue); }
.row-secondary { font-size: 12px; color: var(--muted); margin-top: 3px; }
.tag {
  display: inline-block;
  font-size: 11px;
  font-weight: 600;
  padding: 2px 7px;
  border-radius: 5px;
  background: var(--bg);
  color: var(--secondary);
}
.tag.est {
  background: rgba(201, 122, 43, 0.12);
  color: #a65e18;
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

/* Drag-and-Drop Overlay */
.drop-overlay {
  position: fixed;
  inset: 0;
  z-index: 90;
  background: rgba(29, 29, 31, 0.62);
  backdrop-filter: blur(10px);
  display: none;
  align-items: center;
  justify-content: center;
  padding: 32px;
}
.drop-overlay.active { display: flex; }
.drop-box {
  background: #ffffff;
  border: 2px dashed var(--blue);
  border-radius: 24px;
  padding: 48px 56px;
  text-align: center;
  max-width: 560px;
  box-shadow: 0 24px 60px rgba(0, 0, 0, 0.25);
}
.drop-box h3 { font-size: 22px; font-weight: 700; margin-bottom: 8px; }
.drop-box p { font-size: 14px; color: var(--muted); line-height: 1.55; }

/* 2026 Wrapped Card Modal Studio */
.modal-backdrop {
  position: fixed;
  inset: 0;
  z-index: 80;
  background: rgba(11, 13, 18, 0.72);
  backdrop-filter: blur(14px);
  -webkit-backdrop-filter: blur(14px);
  display: none;
  align-items: center;
  justify-content: center;
  padding: 20px;
}
.modal-backdrop.open { display: flex; }
.studio-modal {
  background: #ffffff;
  width: min(1220px, 96vw);
  max-height: 93vh;
  border-radius: 24px;
  box-shadow: 0 32px 90px rgba(0, 0, 0, 0.42);
  display: grid;
  grid-template-columns: 1.32fr 0.88fr;
  overflow: hidden;
}
@media (max-width: 980px) {
  .studio-modal {
    grid-template-columns: 1fr;
    overflow-y: auto;
  }
}
.studio-preview-pane {
  background: #13151c;
  padding: 24px;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  min-height: 520px;
  position: relative;
}
.canvas-stage {
  max-width: 100%;
  max-height: 76vh;
  display: flex;
  align-items: center;
  justify-content: center;
}
#wrapped-canvas {
  max-width: 100%;
  max-height: 74vh;
  width: auto;
  height: auto;
  border-radius: 14px;
  box-shadow: 0 20px 56px rgba(0, 0, 0, 0.55);
}
.studio-controls-pane {
  padding: 26px 28px;
  overflow-y: auto;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  gap: 18px;
}
.studio-top {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 12px;
}
.studio-title { font-size: 21px; font-weight: 700; letter-spacing: -0.015em; }
.studio-sub { font-size: 12.5px; color: var(--muted); margin-top: 3px; }
.close-btn {
  border: 0;
  background: var(--bg);
  color: var(--secondary);
  width: 32px;
  height: 32px;
  border-radius: 50%;
  font-size: 18px;
  cursor: pointer;
  line-height: 32px;
}
.ctrl-block { margin-top: 14px; }
.ctrl-label {
  display: block;
  font-size: 12px;
  font-weight: 700;
  color: var(--muted);
  text-transform: uppercase;
  letter-spacing: 0.06em;
  margin-bottom: 7px;
}
.pill-row {
  display: flex;
  gap: 7px;
  flex-wrap: wrap;
}
.opt-pill {
  border: 1px solid var(--line);
  background: #ffffff;
  color: var(--secondary);
  font-family: var(--font);
  font-size: 12.5px;
  font-weight: 600;
  padding: 7px 12px;
  border-radius: 10px;
  cursor: pointer;
  transition: all 0.15s ease;
}
.opt-pill.active {
  background: #14161d;
  color: #f5dfb5;
  border-color: #14161d;
}
.sub-inputs {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 10px;
  margin-top: 8px;
}
.inp-group {
  display: flex;
  flex-direction: column;
  gap: 4px;
}
.inp-group span { font-size: 11.5px; color: var(--muted); }
.inp-group input {
  border: 1px solid var(--line);
  border-radius: 9px;
  padding: 7px 10px;
  font-size: 13.5px;
  font-weight: 600;
  font-family: var(--font);
  color: var(--ink);
}
.share-box {
  width: 100%;
  height: 92px;
  border: 1px solid var(--line);
  border-radius: 11px;
  padding: 10px 12px;
  font-family: var(--font);
  font-size: 12.5px;
  color: var(--secondary);
  background: var(--bg);
  resize: none;
  line-height: 1.45;
}
.studio-cta-row {
  display: grid;
  grid-template-columns: 1.15fr 0.85fr;
  gap: 10px;
  margin-top: 6px;
}
.dl-gold-btn {
  border: 1px solid rgba(214, 180, 124, 0.55);
  background: linear-gradient(135deg, #171a24 0%, #0b0d12 100%);
  color: #f6e0b6;
  font-family: var(--font);
  font-size: 13.5px;
  font-weight: 700;
  padding: 11px 16px;
  border-radius: 12px;
  cursor: pointer;
}
.copy-post-btn {
  border: 1px solid var(--line);
  background: var(--card);
  color: var(--ink);
  font-family: var(--font);
  font-size: 13px;
  font-weight: 700;
  padding: 11px 14px;
  border-radius: 12px;
  cursor: pointer;
}
.copy-post-btn:hover { border-color: var(--ink); }
</style>
</head>
<body>
<input type="file" id="json-file-input" accept=".json,application/json" style="display:none" multiple>

<div class="drop-overlay" id="drop-overlay">
  <div class="drop-box">
    <h3 id="drop-title">Drop conversations.json to Import</h3>
    <p id="drop-desc">Supports official ChatGPT, Claude Web, and DeepSeek exported conversations.json files. Parsed 100% locally in memory.</p>
  </div>
</div>

<header class="topbar">
  <div class="topbar-inner">
    <div class="brand">
      <span class="brand-mark"></span>
      <span class="brand-title">AI Token Ledger</span>
      <span class="audit-pill" id="audit-badge"><i class="audit-dot"></i><span id="audit-badge-text">Zero-Diff Verified</span></span>
    </div>
    <div class="controls">
      <button class="wrapped-cta-btn" id="btn-open-wrapped">Generate 2026 Wrapped Card</button>
      <div class="seg-group" id="period-tabs">
        <button class="seg-btn" data-period="today" data-i18n="p_today">Today</button>
        <button class="seg-btn" data-period="7d" data-i18n="p_7d">7D</button>
        <button class="seg-btn" data-period="30d" data-i18n="p_30d">30D</button>
        <button class="seg-btn active" data-period="all" data-i18n="p_all">All Time</button>
      </div>
      <button class="action-btn" id="btn-import-json">Import JSON</button>
      <button class="action-btn" id="btn-privacy">Privacy Mask</button>
      <button class="action-btn" id="btn-refresh">Refresh</button>
      <div class="seg-group" id="lang-tabs">
        <button class="seg-btn" data-lang="en">EN</button>
        <button class="seg-btn" data-lang="zh">中文</button>
      </div>
    </div>
  </div>
</header>

<main class="container">
  <div class="guide-banner" id="empty-guide-banner">
    <div class="guide-text" id="empty-guide-text">No local logs detected in <code>~/.gemini</code> / <code>~/.claude</code> / <code>~/.codex</code> / Cursor yet. Drop a web <code>conversations.json</code> or preview the 1.48B flagship demo.</div>
    <div class="banner-actions">
      <button class="action-btn" id="btn-empty-import">Import conversations.json</button>
      <button class="primary-btn" id="btn-try-demo">Preview 1.48B Flagship Demo</button>
    </div>
  </div>

  <div class="guide-banner" id="demo-active-banner">
    <div class="guide-text" id="demo-banner-text">Previewing 90-day 1.48B-token flagship synthetic dataset (Claude Opus 4.6 / Gemini 3.1 Pro / GPT-5.4 / o3-pro).</div>
    <div class="banner-actions">
      <button class="action-btn" id="btn-demo-wrapped">Open 2026 Wrapped Studio</button>
      <button class="action-btn" id="btn-exit-demo">Switch to Local Data</button>
    </div>
  </div>

  <div class="guide-banner" id="import-active-banner">
    <div class="guide-text" id="import-banner-text">Imported web conversations.json active.</div>
    <div class="banner-actions">
      <button class="action-btn" id="btn-clear-import">Clear Imported JSON</button>
    </div>
  </div>

  <div class="privacy-banner" id="privacy-banner-text">Privacy Mask Enabled: All local workspace directories and hostnames are anonymized at the API layer.</div>

  <div class="hero-header">
    <div>
      <p class="eyebrow" id="hero-eyebrow">OFFICIAL API EQUIVALENT LEDGER</p>
      <h1 class="page-title" id="period-heading">All-Time Compute & API Ledger</h1>
    </div>
    <div class="meta-note tnum" id="exchange-note">Official API List Pricing · 1 USD = 7.25 CNY</div>
  </div>

  <section class="kpi-grid">
    <div class="kpi-card">
      <span class="kpi-label" id="lbl-kpi-tokens">Total Tokens</span>
      <div class="kpi-value tnum" id="kpi-tokens">—</div>
      <span class="kpi-sub tnum" id="kpi-tokens-exact">0</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label" id="lbl-kpi-primary-cost">API Equivalent (USD)</span>
      <div class="kpi-value accent-blue tnum" id="kpi-primary-cost">—</div>
      <span class="kpi-sub tnum" id="kpi-primary-sub">—</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label" id="lbl-kpi-secondary-cost">API Equivalent (CNY)</span>
      <div class="kpi-value accent-cny tnum" id="kpi-secondary-cost">—</div>
      <span class="kpi-sub tnum" id="kpi-secondary-sub">—</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label" id="lbl-kpi-cache">Prompt Cache Hit Rate</span>
      <div class="kpi-value tnum" id="kpi-cache">—</div>
      <span class="kpi-sub tnum" id="kpi-cache-sub">—</span>
    </div>
    <div class="kpi-card">
      <span class="kpi-label" id="lbl-kpi-reqs">Requests & Dedup</span>
      <div class="kpi-value tnum" id="kpi-reqs">—</div>
      <span class="kpi-sub tnum" id="kpi-reqs-sub">—</span>
    </div>
  </section>

  <section class="card">
    <div class="card-head">
      <div>
        <h2 class="card-title" id="lbl-chart-title">Cumulative Token & API Value Growth</h2>
        <p class="card-sub" id="lbl-chart-sub">Stacked across Anthropic / Google / OpenAI; hover timeline to inspect period breakdown</p>
      </div>
      <div class="controls">
        <div class="seg-group" id="gran-tabs">
          <button class="seg-btn active" data-gran="monthly" id="btn-gran-month">Monthly</button>
          <button class="seg-btn" data-gran="daily" id="btn-gran-day">Daily</button>
        </div>
        <div class="seg-group" id="mode-tabs">
          <button class="seg-btn active" data-mode="cumulative" id="btn-mode-cum">Cumulative</button>
          <button class="seg-btn" data-mode="periodic" id="btn-mode-bar">Periodic Bars</button>
        </div>
        <button class="action-btn" id="btn-replay">Replay</button>
      </div>
    </div>

    <div class="chart-readout tnum">
      <div class="ro-left">
        <span class="ro-period" id="ro-period">—</span>
        <span class="ro-tok" id="ro-tok">0 Tokens</span>
        <span class="ro-cost" id="ro-cost">$0.00</span>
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
          <h2 class="card-title" id="lbl-vendor-title">Vendor Breakdown</h2>
          <p class="card-sub" id="lbl-vendor-sub">Token share and official API list-price equivalent by model ecosystem</p>
        </div>
      </div>
      <div class="stack-bar" id="vendor-bar"></div>
      <ul class="row-list tnum" id="vendor-list"></ul>
    </div>

    <div class="card">
      <div class="card-head">
        <div>
          <h2 class="card-title" id="lbl-bucket-title">Four-Bucket Token Conservation</h2>
          <p class="card-sub" id="lbl-bucket-sub">Uncached Input + Output + Cache Write + Cache Read strictly equals Total Tokens</p>
        </div>
      </div>
      <div class="stack-bar" id="bucket-bar"></div>
      <ul class="row-list tnum" id="bucket-list"></ul>
    </div>
  </section>

  <section class="card">
    <div class="card-head">
      <div>
        <h2 class="card-title" id="lbl-source-title">Data Sources & Zero-Discrepancy Audit</h2>
        <p class="card-sub" id="lbl-source-sub">Exact CLI transcripts + Cursor/Windsurf SQLite + drag-and-drop Web conversations.json</p>
      </div>
    </div>
    <ul class="row-list tnum" id="source-list"></ul>
    <div class="audit-grid tnum" id="audit-grid"></div>
  </section>

  <section class="grid-2">
    <div class="card">
      <div class="card-head">
        <div>
          <h2 class="card-title" id="lbl-model-title">Flagship Model Leaderboard</h2>
          <p class="card-sub" id="lbl-model-sub">Ranked by official API equivalent billing</p>
        </div>
      </div>
      <ul class="row-list tnum" id="model-list"></ul>
    </div>

    <div class="card">
      <div class="card-head">
        <div>
          <h2 class="card-title" id="lbl-ws-title">Workspaces & Hosts</h2>
          <p class="card-sub" id="lbl-ws-sub">Automatically anonymized when Privacy Mask is enabled</p>
        </div>
      </div>
      <ul class="row-list tnum" id="workspace-list"></ul>
    </div>
  </section>

  <footer class="footer tnum" id="page-footer">AI Token Ledger · 100% Local Read-Only · Zero Dependencies</footer>
</main>

<!-- 2026 Wrapped Card Modal Studio -->
<div class="modal-backdrop" id="wrapped-modal">
  <div class="studio-modal">
    <div class="studio-preview-pane">
      <div class="canvas-stage">
        <canvas id="wrapped-canvas" width="3200" height="1800"></canvas>
      </div>
    </div>
    <div class="studio-controls-pane">
      <div>
        <div class="studio-top">
          <div>
            <h2 class="studio-title" id="st-title">2026 AI Compute Wrapped Studio</h2>
            <p class="studio-sub" id="st-sub">2x Retina HD Canvas PNG · Scannable GitHub QR · Zero Server Upload</p>
          </div>
          <button class="close-btn" id="btn-close-wrapped" title="Close">×</button>
        </div>

        <div class="ctrl-block">
          <span class="ctrl-label" id="st-lbl-skin">Card Skin</span>
          <div class="pill-row" id="skin-pills">
            <button class="opt-pill active" data-skin="blackgold" id="pill-skin-bg">Obsidian Centurion</button>
            <button class="opt-pill" data-skin="receipt" id="pill-skin-rc">Cyber Thermal Receipt</button>
          </div>
        </div>

        <div class="ctrl-block">
          <span class="ctrl-label" id="st-lbl-ratio">Social Aspect Ratio</span>
          <div class="pill-row" id="ratio-pills">
            <button class="opt-pill active" data-ratio="16:9" id="pill-ratio-169">16:9 (1600×900 · X / Bilibili)</button>
            <button class="opt-pill" data-ratio="3:4" id="pill-ratio-34">3:4 (1080×1440 · RedNote / Moments)</button>
          </div>
        </div>

        <div class="ctrl-block">
          <span class="ctrl-label" id="st-lbl-lang">Card Language</span>
          <div class="pill-row" id="card-lang-pills">
            <button class="opt-pill" data-clang="en">English ($USD · B/M/K)</button>
            <button class="opt-pill" data-clang="zh">简体中文 (¥CNY · 亿/万)</button>
          </div>
        </div>

        <div class="ctrl-block">
          <span class="ctrl-label" id="st-lbl-sub">Monthly AI Subscription Spend (ROI Calculator)</span>
          <div class="pill-row" id="sub-pills">
            <button class="opt-pill" data-sub="20">$20/mo</button>
            <button class="opt-pill active" data-sub="200">$200/mo</button>
            <button class="opt-pill" data-sub="400">$400/mo</button>
            <button class="opt-pill" data-sub="600">$600/mo</button>
          </div>
          <div class="sub-inputs">
            <label class="inp-group">
              <span id="st-lbl-custom-usd">Monthly USD ($/mo)</span>
              <input type="number" id="inp-sub-usd" min="1" max="50000" step="10" value="200">
            </label>
            <label class="inp-group">
              <span id="st-lbl-months">Active Months</span>
              <input type="number" id="inp-sub-months" min="0.5" max="36" step="0.5" value="3">
            </label>
          </div>
        </div>

        <div class="ctrl-block">
          <span class="ctrl-label" id="st-lbl-copy">Ready-to-Post Viral Caption (X / Xiaohongshu)</span>
          <textarea class="share-box" id="share-caption-box" readonly></textarea>
        </div>
      </div>

      <div class="studio-cta-row">
        <button class="dl-gold-btn" id="btn-download-png">Download 2x HD PNG</button>
        <button class="copy-post-btn" id="btn-copy-caption">Copy Share Text</button>
      </div>
    </div>
  </div>
</div>

<script>
__JS_QR_ENCODER__

const REPO_QR_URL = "__REPO_QR_URL__";
const REPO_SHORT_LABEL = "__REPO_SHORT_LABEL__";
const OPTIONAL_SOURCES = new Set(["sub2api_pg", "cursor_ide", "web_chat_import"]);

const VENDOR_COLORS = {
  "Anthropic": "#d97757",
  "Google": "#0071e3",
  "OpenAI": "#1d1d1f",
  "Open-Source": "#c97a2b",
  "Other": "#8e8e93"
};

const VENDOR_COLORS_DARK = {
  "Anthropic": "#d97757",
  "Google": "#3b82f6",
  "OpenAI": "#e2e6f0",
  "Open-Source": "#d69e4e",
  "Other": "#8e95a5"
};

const I18N = {
  en: {
    btn_wrapped: "Generate 2026 Wrapped Card",
    p_today: "Today", p_7d: "7D", p_30d: "30D", p_all: "All Time",
    btn_import: "Import JSON",
    btn_privacy_off: "Privacy Mask", btn_privacy_on: "Privacy On",
    btn_refresh: "Refresh",
    audit_ok: "Zero-Diff Verified", audit_err: "Audit Warning",
    empty_guide: "No local logs found in <code>~/.gemini</code> / <code>~/.claude</code> / <code>~/.codex</code> / Cursor yet. Drag & drop a ChatGPT / Claude / DeepSeek <code>conversations.json</code> anywhere, or preview the 1.48B flagship demo.",
    btn_empty_import: "Import conversations.json",
    btn_try_demo: "Preview 1.48B Flagship Demo",
    demo_banner: "Previewing 90-day 1.48B-token flagship synthetic demo (claude-opus-4-6 · gemini-3.1-pro · gpt-5.4 · o3-pro).",
    btn_demo_wrapped: "Generate Wrapped Card",
    btn_exit_demo: "Switch to Local Data",
    btn_clear_import: "Clear Imported JSON",
    privacy_banner: "Privacy Mask Enabled: Local workspace directories and hostnames are anonymized at the API layer.",
    eyebrow: "OFFICIAL API EQUIVALENT LEDGER",
    heading_suffix: "Compute & API Equivalent Ledger",
    period_names: { all: "All-Time", today: "Today", yesterday: "Yesterday", "7d": "Last 7 Days", "30d": "Last 30 Days", "90d": "Last 90 Days", ytd: "2026 YTD" },
    fx_prefix: "Official API List Price",
    updated_at: "Updated",
    kpi_tokens: "Total Tokens",
    kpi_p_cost: "Official API Equivalent (USD)",
    kpi_s_cost: "CNY Equivalent",
    kpi_cache: "Prompt Cache Hit Rate",
    kpi_reqs: "Requests & Deduplication",
    chart_title: "Cumulative Token & API Value Growth",
    chart_sub: "Stacked across Anthropic / Google / OpenAI; hover timeline to inspect period breakdown",
    gran_month: "Monthly", gran_day: "Daily",
    mode_cum: "Cumulative Curve", mode_bar: "Periodic Bars",
    replay: "Replay",
    chart_empty: "No timeline events in selected period",
    ro_upto: "Through ",
    vendor_title: "Ecosystem Breakdown",
    vendor_sub: "Token share and official API list-price equivalent across vendors",
    bucket_title: "Four-Bucket Conservation",
    bucket_sub: "Uncached Input + Output + Cache Write + Cache Read = Total Tokens",
    source_title: "Sources & Zero-Diff Reconciliation",
    source_sub: "Exact CLI logs + Cursor/Windsurf SQLite + Web conversations.json import",
    model_title: "Flagship Model Leaderboard",
    model_sub: "Ranked by official API equivalent billing",
    ws_title: "Workspaces & Nodes",
    ws_sub: "Automatically masked in Privacy Mode",
    drop_title: "Drop conversations.json Anywhere",
    drop_desc: "Supports ChatGPT, Claude Web, and DeepSeek official JSON exports (100% local in-memory parsing).",
    st_title: "2026 AI Compute Wrapped Studio",
    st_sub: "2x Retina HD Canvas PNG · Scannable GitHub QR · Zero Cloud Upload",
    st_skin: "Card Skin",
    skin_bg: "Obsidian Centurion", skin_rc: "Cyber Thermal Receipt",
    st_ratio: "Social Aspect Ratio",
    ratio_169: "16:9 (1600×900 · X / Bilibili)", ratio_34: "3:4 (1080×1440 · RedNote / IG)",
    st_lang: "Card Language",
    st_sub_calc: "Monthly Subscription Input (ROI Calculator)",
    st_custom_usd: "Monthly Spend ($/mo)", st_months: "Active Months",
    st_copy: "Viral Share Copy (X / Social)",
    btn_dl: "Download 2x HD PNG", btn_copy: "Copy Share Text", btn_copied: "Copied!"
  },
  zh: {
    btn_wrapped: "生成 2026 算力炫耀卡",
    p_today: "今日", p_7d: "近 7 天", p_30d: "近 30 天", p_all: "全周期",
    btn_import: "导入网页版 JSON",
    btn_privacy_off: "隐私脱敏模式", btn_privacy_on: "已开启隐私脱敏",
    btn_refresh: "刷新",
    audit_ok: "平账校验通过 · 差额 0", audit_err: "平账校验异常",
    empty_guide: "尚未在本机 <code>~/.gemini</code> / <code>~/.claude</code> / <code>~/.codex</code> / Cursor 检出会话记录。可直接将 ChatGPT / Claude / DeepSeek 导出的 <code>conversations.json</code> 拖入页面，或一键预览 14.8 亿旗舰样本。",
    btn_empty_import: "导入 conversations.json",
    btn_try_demo: "一键预览 14.8 亿旗舰示例账单",
    demo_banner: "当前正在预览 90 天 14.8 亿 Token 跨三厂旗舰示例账单（claude-opus-4-6 · gemini-3.1-pro · gpt-5.4 · o3-pro）。",
    btn_demo_wrapped: "生成 2026 算力炫耀卡",
    btn_exit_demo: "切回本机真实数据",
    btn_clear_import: "清除导入的 JSON",
    privacy_banner: "已开启隐私脱敏截图模式：接口与页面中的本机项目目录、主机标识均已匿名化替换，可直接截图分享。",
    eyebrow: "OFFICIAL API EQUIVALENT LEDGER",
    heading_suffix: "算力与等效 API 账单",
    period_names: { all: "全周期累计", today: "今日", yesterday: "昨日", "7d": "近 7 天", "30d": "近 30 天", "90d": "近 90 天", ytd: "2026 年度累计" },
    fx_prefix: "官方 API 标价折算",
    updated_at: "更新于",
    kpi_tokens: "总消耗 Token",
    kpi_p_cost: "等效官方 API 账单 (人民币)",
    kpi_s_cost: "等效官方 API 账单 (美元)",
    kpi_cache: "提示词缓存命中率",
    kpi_reqs: "有效请求与去重",
    chart_title: "Token 与等效 API 账单时间生长曲线",
    chart_sub: "按 Anthropic / Google / OpenAI 三大厂商堆叠生长，鼠标悬停时间轴可逐期检视分账明细",
    gran_month: "按月", gran_day: "按日",
    mode_cum: "累计生长曲线", mode_bar: "单期消耗柱状",
    replay: "重播生长",
    chart_empty: "当前周期暂无时间序列数据",
    ro_upto: "截至 ",
    vendor_title: "三大厂商分账",
    vendor_sub: "按模型归属厂商统计 Token 份额与官方 API 折算账单",
    bucket_title: "Token 四桶构成",
    bucket_sub: "输入 + 输出 + 缓存写入 + 缓存读取严格等于总 Token",
    source_title: "采集源与硬核平账审计",
    source_sub: "支持 CLI 精确日志 + Cursor/Windsurf 本地库 + 拖入 ChatGPT/Claude/DeepSeek 导出 JSON",
    model_title: "旗舰模型排行榜",
    model_sub: "按等效官方 API 账单金额降序排列",
    ws_title: "工作区与节点排行",
    ws_sub: "隐私脱敏模式下自动从接口层隐藏真实本地目录与机器名称",
    drop_title: "松开鼠标导入 conversations.json",
    drop_desc: "支持 ChatGPT、Claude 网页版与 DeepSeek 官方导出的 JSON 对话记录（100% 本地内存解析，不上传云端）。",
    st_title: "2026 AI 算力回本炫耀卡工坊",
    st_sub: "纯前端 Canvas 2x 视网膜超清直出 · 内置真实可扫仓库二维码",
    st_skin: "爆款卡片皮肤",
    skin_bg: "黑金百夫长算力卡", skin_rc: "赛博热敏超市长小票",
    st_ratio: "黄金社交画幅",
    ratio_169: "16:9 横版 (1600×900 · X / B站 / 即刻)", ratio_34: "3:4 竖版 (1080×1440 · 小红书 / 朋友圈)",
    st_lang: "卡片排版语言",
    st_sub_calc: "月度订阅投入基准（回本倍率计算器）",
    st_custom_usd: "月度订阅 ($/月)", st_months: "折算订阅月数",
    st_copy: "一键晒单文案（X / 小红书 / 朋友圈）",
    btn_dl: "下载 2x 超清 PNG", btn_copy: "一键复制晒单文案", btn_copied: "已复制！"
  }
};

function detectDefaultLang() {
  const qs = new URLSearchParams(window.location.search).get("lang");
  if (qs === "en" || qs === "zh") return qs;
  try {
    const saved = localStorage.getItem("symhost_ledger_lang");
    if (saved === "en" || saved === "zh") return saved;
  } catch (_) {}
  const nav = (navigator.language || navigator.userLanguage || "en").toLowerCase();
  return nav.startsWith("zh") ? "zh" : "en";
}

const initLang = detectDefaultLang();

let state = {
  lang: initLang,
  period: "__INITIAL_PERIOD__",
  granularity: "monthly",
  preferredAllGranularity: "monthly",
  manualGranularityForPeriod: {},
  chartMode: "cumulative",
  privacy: __INITIAL_PRIVACY__,
  demo: __INITIAL_DEMO__,
  localEmptyDetected: false,
  importedStatus: null,
  report: null,
  animFrame: null,
  studio: {
    open: false,
    skin: "blackgold",
    ratio: "16:9",
    lang: initLang,
    subUsd: 200,
    subMonths: 3,
    monthsAutoSet: false
  }
};

function enTokens(n) {
  const abs = Math.abs(n || 0);
  if (abs >= 1e9) return (n / 1e9).toFixed(abs >= 1e11 ? 1 : 2) + "B";
  if (abs >= 1e6) return (n / 1e6).toFixed(abs >= 1e8 ? 0 : 1) + "M";
  if (abs >= 1e3) return (n / 1e3).toFixed(abs >= 1e5 ? 0 : 1) + "K";
  return Math.round(n || 0).toLocaleString("en-US");
}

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

function fmtTokens(n, lang = state.lang) {
  return lang === "en" ? enTokens(n) : zhTokens(n);
}

function fmtInt(n) {
  return Math.round(n || 0).toLocaleString("en-US");
}

function fmtCny(n) {
  const v = Number(n || 0);
  return "¥" + (Math.abs(v) >= 100 ? Math.round(v).toLocaleString("en-US") : v.toFixed(2));
}

function fmtUsd(n, compact = false) {
  const v = Number(n || 0);
  if (compact && Math.abs(v) >= 100) return "$" + Math.round(v).toLocaleString("en-US");
  return "$" + (Math.abs(v) >= 1 ? v.toLocaleString("en-US", {minimumFractionDigits: 2, maximumFractionDigits: 2}) : v.toFixed(4));
}

function esc(s) {
  return String(s ?? "").replace(/[&<>"']/g, ch => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[ch]));
}

function estimateReportMonths(r) {
  const daily = (r && r.daily_timeline) || [];
  if (daily.length >= 2) {
    const d0 = new Date(daily[0].period + "T00:00:00");
    const d1 = new Date(daily[daily.length - 1].period + "T00:00:00");
    const span = Math.max(1, Math.round((d1 - d0) / 86400000) + 1);
    return Math.max(1, Math.round((span / 30) * 10) / 10);
  }
  return 1;
}

function getTierInfo(tokens, lang) {
  const n = Number(tokens || 0);
  if (n >= 1e9) return { code: "TIER IV · 1B+", title: lang === "en" ? "TOKEN INCINERATOR" : "显卡焚化炉 · 1B+" };
  if (n >= 1e8) return { code: "TIER III · 100M+", title: lang === "en" ? "CYBER FOREMAN" : "赛博包工头 · 100M+" };
  if (n >= 1e7) return { code: "TIER II · 10M+", title: lang === "en" ? "SILICON BUILDER" : "硅基工匠 · 10M+" };
  return { code: "TIER I · <10M", title: lang === "en" ? "COMPUTE STARTER" : "算力萌新 · Starter" };
}

function calcRoiInfo(r, lang, subMonthlyUsd, subMonths) {
  const tot = (r && r.totals) || {};
  const costUsd = Number(tot.cost_usd || 0);
  const costCny = Number(tot.cost_cny || 0);
  const fx = Number((r && r.exchange_rate && r.exchange_rate.usd_to_cny) || 7.25);
  const mUsd = Math.max(1, Number(subMonthlyUsd || 200));
  const months = Math.max(0.5, Number(subMonths || 1));
  const subTotalUsd = mUsd * months;
  const subTotalCny = subTotalUsd * fx;
  const roiX = subTotalUsd > 0 ? (costUsd / subTotalUsd) : 0;
  const netUsd = costUsd - subTotalUsd;
  const netCny = costCny - subTotalCny;
  const isProfit = costUsd >= subTotalUsd && costUsd > 0;

  if (isProfit) {
    if (lang === "en") {
      return {
        isProfit, roiX, netUsd, netCny, subTotalUsd,
        headline: `API Equivalent ${fmtUsd(costUsd, true)} · ${roiX.toFixed(1)}x Subscription ROI`,
        subline: `Net Saved ${fmtUsd(netUsd, true)} (vs $${Math.round(mUsd)}/mo × ${months} mo = ${fmtUsd(subTotalUsd, true)})`,
        stamp: `${roiX.toFixed(1)}x ROI`
      };
    }
    return {
      isProfit, roiX, netUsd, netCny, subTotalUsd,
      headline: `官方 API 等效 ${fmtCny(costCny)} · 订阅回本 ${roiX.toFixed(1)} 倍`,
      subline: `净赚回本 ${fmtCny(netCny)} / ${fmtUsd(netUsd, true)}（对比 $${Math.round(mUsd)}/月 × ${months} 个月）`,
      stamp: `回本 ${roiX.toFixed(1)}x`
    };
  }
  const diffUsd = Math.max(0, subTotalUsd - costUsd);
  const diffCny = Math.max(0, subTotalCny - costCny);
  if (lang === "en") {
    return {
      isProfit, roiX, netUsd, netCny, subTotalUsd,
      headline: "Silicon Valley GPU Philanthropist",
      subline: `API Equivalent ${fmtUsd(costUsd)} vs ${fmtUsd(subTotalUsd, true)} Sub · Sponsored GPUs ${fmtUsd(diffUsd, true)}`,
      stamp: "GPU PHILANTHROPIST"
    };
  }
  return {
    isProfit, roiX, netUsd, netCny, subTotalUsd,
    headline: "硅谷显卡慈善股东",
    subline: `官方 API 等效 ${fmtCny(costCny)}（订阅投入 ${fmtCny(subTotalCny)} · 反哺硅谷算力 ${fmtCny(diffCny)}）`,
    stamp: "硅谷显卡慈善股东"
  };
}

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
  if (state.manualGranularityForPeriod[period]) return state.manualGranularityForPeriod[period];
  if (period === "all" || period === "ytd") return state.preferredAllGranularity || "monthly";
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
  state.importedStatus = data.web_import_summary || null;
  state.granularity = resolveEffectiveGranularity(state.period);
  if (!state.studio.monthsAutoSet || refresh) {
    state.studio.subMonths = estimateReportMonths(data);
    document.getElementById("inp-sub-months").value = state.studio.subMonths;
    state.studio.monthsAutoSet = true;
  }
  syncControls();
  renderAll(animateChart);
  if (state.studio.open) renderWrappedStudio();
}

function applyStaticI18n() {
  const t = I18N[state.lang];
  document.documentElement.lang = state.lang === "zh" ? "zh-CN" : "en";
  document.getElementById("btn-open-wrapped").textContent = t.btn_wrapped;
  document.querySelectorAll("#period-tabs .seg-btn").forEach(b => {
    const key = b.dataset.i18n;
    if (key && t[key]) b.textContent = t[key];
  });
  document.getElementById("btn-import-json").textContent = t.btn_import;
  document.getElementById("btn-refresh").textContent = t.btn_refresh;
  document.getElementById("empty-guide-text").innerHTML = t.empty_guide;
  document.getElementById("btn-empty-import").textContent = t.btn_empty_import;
  document.getElementById("btn-try-demo").textContent = t.btn_try_demo;
  document.getElementById("demo-banner-text").textContent = t.demo_banner;
  document.getElementById("btn-demo-wrapped").textContent = t.btn_demo_wrapped;
  document.getElementById("btn-exit-demo").textContent = t.btn_exit_demo;
  document.getElementById("btn-clear-import").textContent = t.btn_clear_import;
  document.getElementById("privacy-banner-text").textContent = t.privacy_banner;

  document.getElementById("hero-eyebrow").textContent = t.eyebrow;
  document.getElementById("lbl-kpi-tokens").textContent = t.kpi_tokens;
  document.getElementById("lbl-kpi-primary-cost").textContent = t.kpi_p_cost;
  document.getElementById("lbl-kpi-secondary-cost").textContent = t.kpi_s_cost;
  document.getElementById("lbl-kpi-cache").textContent = t.kpi_cache;
  document.getElementById("lbl-kpi-reqs").textContent = t.kpi_reqs;

  document.getElementById("lbl-chart-title").textContent = t.chart_title;
  document.getElementById("lbl-chart-sub").textContent = t.chart_sub;
  document.getElementById("btn-gran-month").textContent = t.gran_month;
  document.getElementById("btn-gran-day").textContent = t.gran_day;
  document.getElementById("btn-mode-cum").textContent = t.mode_cum;
  document.getElementById("btn-mode-bar").textContent = t.mode_bar;
  document.getElementById("btn-replay").textContent = t.replay;

  document.getElementById("lbl-vendor-title").textContent = t.vendor_title;
  document.getElementById("lbl-vendor-sub").textContent = t.vendor_sub;
  document.getElementById("lbl-bucket-title").textContent = t.bucket_title;
  document.getElementById("lbl-bucket-sub").textContent = t.bucket_sub;
  document.getElementById("lbl-source-title").textContent = t.source_title;
  document.getElementById("lbl-source-sub").textContent = t.source_sub;
  document.getElementById("lbl-model-title").textContent = t.model_title;
  document.getElementById("lbl-model-sub").textContent = t.model_sub;
  document.getElementById("lbl-ws-title").textContent = t.ws_title;
  document.getElementById("lbl-ws-sub").textContent = t.ws_sub;

  document.getElementById("drop-title").textContent = t.drop_title;
  document.getElementById("drop-desc").textContent = t.drop_desc;

  // Studio modal labels follow studio.lang or UI lang
  const st = I18N[state.studio.lang];
  document.getElementById("st-title").textContent = st.st_title;
  document.getElementById("st-sub").textContent = st.st_sub;
  document.getElementById("st-lbl-skin").textContent = st.st_skin;
  document.getElementById("pill-skin-bg").textContent = st.skin_bg;
  document.getElementById("pill-skin-rc").textContent = st.skin_rc;
  document.getElementById("st-lbl-ratio").textContent = st.st_ratio;
  document.getElementById("pill-ratio-169").textContent = st.ratio_169;
  document.getElementById("pill-ratio-34").textContent = st.ratio_34;
  document.getElementById("st-lbl-lang").textContent = st.st_lang;
  document.getElementById("st-lbl-sub").textContent = st.st_sub_calc;
  document.getElementById("st-lbl-custom-usd").textContent = st.st_custom_usd;
  document.getElementById("st-lbl-months").textContent = st.st_months;
  document.getElementById("st-lbl-copy").textContent = st.st_copy;
  document.getElementById("btn-download-png").textContent = st.btn_dl;
  document.getElementById("btn-copy-caption").textContent = st.btn_copy;
}

function syncControls() {
  applyStaticI18n();
  const t = I18N[state.lang];
  document.body.classList.toggle("privacy-mode", state.privacy);
  const pBtn = document.getElementById("btn-privacy");
  pBtn.classList.toggle("privacy-on", state.privacy);
  pBtn.textContent = state.privacy ? t.btn_privacy_on : t.btn_privacy_off;

  const totTok = state.report && state.report.totals ? state.report.totals.total_tokens : 0;
  const hasImports = state.importedStatus && state.importedStatus.events_count > 0;
  const showEmptyGuide = !state.demo && !hasImports && (state.localEmptyDetected || (state.period === "all" && totTok === 0));
  document.getElementById("empty-guide-banner").classList.toggle("visible", showEmptyGuide);
  document.getElementById("demo-active-banner").classList.toggle("visible", Boolean(state.demo));
  document.getElementById("import-active-banner").classList.toggle("visible", Boolean(!state.demo && hasImports));

  if (hasImports) {
    const imp = state.importedStatus;
    document.getElementById("import-banner-text").textContent = state.lang === "en"
      ? `Imported Web Export active: ${fmtInt(imp.sessions_count)} conversations · ${enTokens(imp.total_tokens)} estimated tokens merged into ledger.`
      : `已导入网页版对话记录：共 ${fmtInt(imp.sessions_count)} 个会话 · ${zhTokens(imp.total_tokens)} 估算 Token 已并入总账单。`;
  }

  document.querySelectorAll("#period-tabs .seg-btn").forEach(b => {
    b.classList.toggle("active", b.dataset.period === state.period);
  });
  document.querySelectorAll("#gran-tabs .seg-btn").forEach(b => {
    b.classList.toggle("active", b.dataset.gran === state.granularity);
  });
  document.querySelectorAll("#mode-tabs .seg-btn").forEach(b => {
    b.classList.toggle("active", b.dataset.mode === state.chartMode);
  });
  document.querySelectorAll("#lang-tabs .seg-btn").forEach(b => {
    b.classList.toggle("active", b.dataset.lang === state.lang);
  });
}

function resetChartReadout() {
  document.getElementById("ro-period").textContent = "—";
  document.getElementById("ro-tok").textContent = "0 Tokens";
  document.getElementById("ro-cost").textContent = state.lang === "en" ? "$0.00" : "¥0.00 / $0.0000";
  document.getElementById("ro-v-claude").textContent = "0";
  document.getElementById("ro-v-google").textContent = "0";
  document.getElementById("ro-v-openai").textContent = "0";
}

function renderAll(animateChart = false) {
  const r = state.report;
  if (!r) return;
  const tot = r.totals;
  const t = I18N[state.lang];
  const isEn = state.lang === "en";

  const pLabel = isEn
    ? ((t.period_names[r.period] || r.period) + (r.is_demo ? " (Demo)" : ""))
    : r.period_label;
  document.getElementById("period-heading").textContent = `${pLabel} · ${t.heading_suffix}`;
  document.getElementById("exchange-note").textContent =
    `${t.fx_prefix} · ${r.exchange_rate.currency_pair} · ${t.updated_at} ${(r.generated_at || "").slice(0, 19).replace("T", " ")}`;

  const rec = r.reconciliation || {};
  document.getElementById("audit-badge-text").textContent = rec.passed ? t.audit_ok : t.audit_err;

  document.getElementById("kpi-tokens").textContent = fmtTokens(tot.total_tokens);
  const estTok = Number(tot.estimated_tokens || 0);
  const estHint = estTok > 0
    ? (isEn ? ` (${enTokens(estTok)} est.)` : ` (含估算 ${zhTokens(estTok)})`)
    : "";
  document.getElementById("kpi-tokens-exact").textContent = `${fmtInt(tot.total_tokens)} Tokens${estHint}`;

  const pCostEl = document.getElementById("kpi-primary-cost");
  const sCostEl = document.getElementById("kpi-secondary-cost");
  if (isEn) {
    pCostEl.className = "kpi-value accent-blue tnum";
    sCostEl.className = "kpi-value accent-cny tnum";
    pCostEl.textContent = fmtUsd(tot.cost_usd);
    document.getElementById("kpi-primary-sub").textContent =
      `Input ${fmtUsd(tot.bucket_cost_usd.input)} · Output ${fmtUsd(tot.bucket_cost_usd.output)}`;
    sCostEl.textContent = fmtCny(tot.cost_cny);
    document.getElementById("kpi-secondary-sub").textContent =
      `Cache Read ${fmtCny(tot.bucket_cost_cny.cache_read)} · Write ${fmtCny(tot.bucket_cost_cny.cache_write)}`;
  } else {
    pCostEl.className = "kpi-value accent-cny tnum";
    sCostEl.className = "kpi-value accent-blue tnum";
    pCostEl.textContent = fmtCny(tot.cost_cny);
    document.getElementById("kpi-primary-sub").textContent =
      `输入 ${fmtCny(tot.bucket_cost_cny.input)} · 缓存读 ${fmtCny(tot.bucket_cost_cny.cache_read)}`;
    sCostEl.textContent = fmtUsd(tot.cost_usd);
    document.getElementById("kpi-secondary-sub").textContent =
      `输出 ${fmtUsd(tot.bucket_cost_usd.output)} · 缓存写 ${fmtUsd(tot.bucket_cost_usd.cache_write)}`;
  }

  document.getElementById("kpi-cache").textContent = `${tot.cache_hit_rate_pct.toFixed(1)}%`;
  const savedUsd = Number(tot.cache_saved_usd || 0);
  const savedCny = Number(tot.cache_saved_cny || 0);
  document.getElementById("kpi-cache-sub").textContent = isEn
    ? `Saved ${fmtUsd(savedUsd, true)} · Read ${enTokens(tot.cache_read_tokens)}`
    : `省下 ${fmtCny(savedCny)} · 缓存读 ${zhTokens(tot.cache_read_tokens)}`;

  document.getElementById("kpi-reqs").textContent = fmtInt(tot.requests);
  document.getElementById("kpi-reqs-sub").textContent = isEn
    ? `${fmtInt(tot.sessions_count)} sessions · ${fmtInt(tot.deduplicated_records + tot.skipped_gateway_sessions)} deduped`
    : `${fmtInt(tot.sessions_count)} 个会话 · 去重拦截 ${fmtInt(tot.deduplicated_records + tot.skipped_gateway_sessions)}`;

  renderVendors(r);
  renderBuckets(r);
  renderSourcesAndAudit(r);
  renderModels(r);
  renderWorkspaces(r);
  renderChart(r, animateChart);

  document.getElementById("page-footer").textContent = isEn
    ? `AI Token Ledger · 4-Bucket Diff ${rec.bucket_diff ?? 0} · Gateway Overlap ${rec.gateway_session_overlap ?? 0} · ${REPO_SHORT_LABEL}`
    : `AI Token Ledger · 四桶平账差额 ${rec.bucket_diff ?? 0} · 跨网关重叠会话 ${rec.gateway_session_overlap ?? 0} · ${REPO_SHORT_LABEL}`;
}

function renderVendors(r) {
  const isEn = state.lang === "en";
  const bar = document.getElementById("vendor-bar");
  const list = document.getElementById("vendor-list");
  const totTokens = (r.totals && r.totals.total_tokens) || 0;
  const active = (r.vendors || []).filter(v => v.total_tokens > 0);
  bar.innerHTML = (totTokens === 0 || !active.length)
    ? `<span class="stack-seg" style="flex:1;background:#e5e5ea"></span>`
    : active.map(v => `<span class="stack-seg" style="flex:${v.total_tokens};background:${VENDOR_COLORS[v.vendor] || '#8e8e93'}"></span>`).join("");

  const labels = isEn ? {
    "Anthropic": "Anthropic (Claude)",
    "Google": "Google (Gemini)",
    "OpenAI": "OpenAI (GPT / o-series / Codex)",
    "Open-Source": "Open-Source & Local (DeepSeek / Qwen / Llama)",
    "Other": "Other Models"
  } : {
    "Anthropic": "Anthropic (Claude)",
    "Google": "Google (Gemini)",
    "OpenAI": "OpenAI (GPT / Codex)",
    "Open-Source": "开源与本地模型 (DeepSeek / Qwen / Llama)",
    "Other": "其他模型"
  };

  list.innerHTML = (r.vendors || []).map(v => {
    const pPrice = isEn ? `${fmtUsd(v.cost_usd)} / ${fmtCny(v.cost_cny)}` : `${fmtCny(v.cost_cny)} / ${fmtUsd(v.cost_usd)}`;
    const shareTxt = isEn ? `${v.share_pct.toFixed(1)}% tokens` : `占总量 ${v.share_pct.toFixed(1)}%`;
    const billShare = isEn ? `${v.cost_share_pct.toFixed(1)}% of bill` : `占账单 ${v.cost_share_pct.toFixed(1)}%`;
    return `
      <li class="row-item">
        <div class="row-main">
          <p class="row-title"><i class="v-dot" style="background:${VENDOR_COLORS[v.vendor] || '#8e8e93'}"></i>${esc(labels[v.vendor] || v.vendor)}</p>
          <p class="row-sub">${fmtTokens(v.total_tokens)} (${fmtInt(v.total_tokens)}) · ${shareTxt}</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${pPrice}</p>
          <p class="row-secondary">${billShare}</p>
        </div>
      </li>
    `;
  }).join("");
}

function renderBuckets(r) {
  const isEn = state.lang === "en";
  const tot = r.totals;
  const parts = [
    {label: isEn ? "Uncached Input" : "输入 (Uncached Input)", tok: tot.input_tokens, usd: tot.bucket_cost_usd.input, cny: tot.bucket_cost_cny.input, color: "#0071e3"},
    {label: isEn ? "Output & Thinking" : "输出 (Output & Thinking)", tok: tot.output_tokens, usd: tot.bucket_cost_usd.output, cny: tot.bucket_cost_cny.output, color: "#1d1d1f"},
    {label: isEn ? "Cache Write" : "缓存写入 (Cache Creation)", tok: tot.cache_write_tokens, usd: tot.bucket_cost_usd.cache_write, cny: tot.bucket_cost_cny.cache_write, color: "#d97757"},
    {label: isEn ? "Cache Read" : "缓存读取 (Cache Read)", tok: tot.cache_read_tokens, usd: tot.bucket_cost_usd.cache_read, cny: tot.bucket_cost_cny.cache_read, color: "#8ec5ff"}
  ];
  const nonZero = parts.filter(p => p.tok > 0);
  document.getElementById("bucket-bar").innerHTML = (tot.total_tokens === 0 || !nonZero.length)
    ? `<span class="stack-seg" style="flex:1;background:#e5e5ea"></span>`
    : nonZero.map(p => `<span class="stack-seg" style="flex:${p.tok};background:${p.color}"></span>`).join("");

  const sum = tot.total_tokens;
  document.getElementById("bucket-list").innerHTML = parts.map(p => {
    const pctStr = sum > 0 ? (p.tok / sum * 100).toFixed(1) : "0.0";
    const priceStr = isEn ? `${fmtUsd(p.usd)} / ${fmtCny(p.cny)}` : `${fmtCny(p.cny)} / ${fmtUsd(p.usd)}`;
    return `
      <li class="row-item">
        <div class="row-main">
          <p class="row-title"><i class="v-dot" style="background:${p.color}"></i>${esc(p.label)}</p>
          <p class="row-sub">${fmtTokens(p.tok)} (${fmtInt(p.tok)}) · ${pctStr}%</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${priceStr}</p>
          <p class="row-secondary">${isEn ? "List rate" : "等效官方单价"}</p>
        </div>
      </li>
    `;
  }).join("");
}

function renderSourcesAndAudit(r) {
  const isEn = state.lang === "en";
  const visibleSources = (r.sources || []).filter(s => {
    if (OPTIONAL_SOURCES.has(s.source) && !s.available && s.total_tokens === 0) return false;
    return true;
  });
  document.getElementById("source-list").innerHTML = visibleSources.map(s => {
    const estBadge = (s.is_estimated && s.total_tokens > 0)
      ? `<span class="tag est">${isEn ? "Estimated (chars/4)" : "估算 (字符/4)"}</span>`
      : "";
    const statusText = s.available
      ? (isEn
          ? `Scanned ${fmtInt(s.files_scanned)} files · ${fmtInt(s.sessions_count)} sessions · ${fmtInt(s.deduplicated_records)} deduped`
          : `扫描 ${fmtInt(s.files_scanned)} 份日志 · ${fmtInt(s.sessions_count)} 会话 · 去重 ${fmtInt(s.deduplicated_records)} 条`)
      : (isEn ? "Not detected locally (0 Tokens)" : "本地目录尚未创建 (0 Token)");
    const priceStr = isEn ? `${fmtUsd(s.cost_usd)} / ${fmtCny(s.cost_cny)}` : `${fmtCny(s.cost_cny)} / ${fmtUsd(s.cost_usd)}`;
    return `
      <li class="row-item">
        <div class="row-main">
          <p class="row-title">${esc(s.label)} <span class="tag">${esc(s.source)}</span>${estBadge}</p>
          <p class="row-sub">${esc(statusText)}</p>
        </div>
        <div class="row-side">
          <p class="row-primary blue">${fmtTokens(s.total_tokens)}</p>
          <p class="row-secondary">${priceStr}</p>
        </div>
      </li>
    `;
  }).join("");

  const rec = r.reconciliation || {};
  const checks = isEn ? [
    ["4-Bucket Diff", `${rec.bucket_diff ?? 0} Tok`],
    ["Multi-Source Diff", `${rec.source_diff ?? 0} Tok`],
    ["Vendor Sum Diff", `${rec.vendor_diff ?? 0} Tok`],
    ["Model Sum Diff", `${rec.model_diff ?? 0} Tok`],
    ["Timeline Diff", `${rec.daily_timeline_diff ?? 0} Tok`],
    ["Gateway Overlap", `${rec.gateway_session_overlap ?? 0} Sess`]
  ] : [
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
  const isEn = state.lang === "en";
  const models = (r.models || []).slice(0, 12);
  if (!models.length) {
    document.getElementById("model-list").innerHTML = `<li class="row-item"><div class="row-main"><p class="row-sub">${isEn ? "No model usage in this period" : "当前周期内无模型消耗记录"}</p></div></li>`;
    return;
  }
  document.getElementById("model-list").innerHTML = models.map((m, i) => {
    const estBadge = m.is_estimated ? `<span class="tag est">${isEn ? "Est." : "估算"}</span>` : "";
    const pMain = isEn ? fmtUsd(m.cost_usd) : fmtCny(m.cost_cny);
    const pSub = isEn ? `${fmtCny(m.cost_cny)} · ${m.cost_share_pct.toFixed(1)}%` : `${fmtUsd(m.cost_usd)} · ${m.cost_share_pct.toFixed(1)}%`;
    const subDetail = isEn
      ? `${fmtTokens(m.total_tokens)} · In ${fmtTokens(m.input_tokens)} / Cache ${fmtTokens(m.cache_read_tokens)} / Out ${fmtTokens(m.output_tokens)}`
      : `${fmtTokens(m.total_tokens)} · 输入 ${fmtTokens(m.input_tokens)} / 缓存读 ${fmtTokens(m.cache_read_tokens)} / 输出 ${fmtTokens(m.output_tokens)}`;
    return `
      <li class="row-item">
        <div class="row-main">
          <p class="row-title">
            <span class="tag">#${i + 1}</span>
            <span>${esc(m.model)}</span>
            <span class="tag">${esc(m.vendor)}</span>
            ${estBadge}
          </p>
          <p class="row-sub">${subDetail}</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${pMain}</p>
          <p class="row-secondary">${pSub}</p>
        </div>
      </li>
    `;
  }).join("");
}

function renderWorkspaces(r) {
  const isEn = state.lang === "en";
  const ws = (r.workspaces || []).slice(0, 10);
  const hosts = (r.hosts || []);
  const items = [];

  hosts.forEach(h => {
    const label = state.privacy ? (h.masked_alias || h.host) : h.host;
    items.push(`
      <li class="row-item">
        <div class="row-main">
          <p class="row-title"><span class="tag">${isEn ? "Host" : "节点"}</span>${esc(label)}</p>
          <p class="row-sub">${fmtInt(h.requests)} ${isEn ? "reqs" : "次请求"} · ${h.share_pct.toFixed(1)}%</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${fmtTokens(h.total_tokens)}</p>
          <p class="row-secondary">${isEn ? fmtUsd(h.cost_usd) : fmtCny(h.cost_cny)}</p>
        </div>
      </li>
    `);
  });

  ws.forEach(w => {
    const label = state.privacy ? (w.masked_alias || w.workspace) : w.workspace;
    items.push(`
      <li class="row-item">
        <div class="row-main">
          <p class="row-title"><span class="tag">${isEn ? "Workspace" : "目录"}</span>${esc(label)}</p>
          <p class="row-sub">${fmtInt(w.requests)} ${isEn ? "reqs" : "次请求"} · ${w.share_pct.toFixed(1)}%</p>
        </div>
        <div class="row-side">
          <p class="row-primary">${fmtTokens(w.total_tokens)}</p>
          <p class="row-secondary">${isEn ? fmtUsd(w.cost_usd) : fmtCny(w.cost_cny)}</p>
        </div>
      </li>
    `);
  });

  document.getElementById("workspace-list").innerHTML = items.length
    ? items.slice(0, 12).join("")
    : `<li class="row-item"><div class="row-main"><p class="row-sub">${isEn ? "No workspace records in this period" : "当前周期内无工作区目录记录"}</p></div></li>`;
}

function updateReadout(pt, isCum) {
  if (!pt) { resetChartReadout(); return; }
  const isEn = state.lang === "en";
  const tok = isCum ? pt.cumulative_tokens : pt.total_tokens;
  const cny = isCum ? pt.cumulative_cost_cny : pt.cost_cny;
  const usd = isCum ? pt.cumulative_cost_usd : pt.cost_usd;
  const vMap = isCum ? (pt.cumulative_vendors || {}) : (pt.vendors || {});
  document.getElementById("ro-period").textContent = (isCum ? I18N[state.lang].ro_upto : "") + pt.period;
  document.getElementById("ro-tok").textContent = `${fmtTokens(tok)} (${fmtInt(tok)})`;
  document.getElementById("ro-cost").textContent = isEn ? `${fmtUsd(usd)} / ${fmtCny(cny)}` : `${fmtCny(cny)} / ${fmtUsd(usd)}`;
  document.getElementById("ro-v-claude").textContent = fmtTokens(vMap["Anthropic"] || 0);
  document.getElementById("ro-v-google").textContent = fmtTokens(vMap["Google"] || 0);
  document.getElementById("ro-v-openai").textContent = fmtTokens((vMap["OpenAI"] || 0) + (vMap["Open-Source"] || 0) + (vMap["Other"] || 0));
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
    svg.innerHTML = `<text x="580" y="160" text-anchor="middle" fill="#86868b" font-size="14">${esc(I18N[state.lang].chart_empty)}</text>`;
    return;
  }

  const hasOriginPad = Boolean(isCum && series.length === 1);
  let drawSeries = series;
  if (hasOriginPad) {
    drawSeries = [
      {
        period: state.lang === "en" ? "Start" : "起点",
        total_tokens: 0, cumulative_tokens: 0,
        cost_cny: 0, cost_usd: 0, cumulative_cost_cny: 0, cumulative_cost_usd: 0,
        vendors: {"Anthropic": 0, "Google": 0, "OpenAI": 0, "Open-Source": 0, "Other": 0},
        cumulative_vendors: {"Anthropic": 0, "Google": 0, "OpenAI": 0, "Open-Source": 0, "Other": 0}
      },
      series[0]
    ];
  }

  updateReadout(series[series.length - 1], isCum);

  const W = 1160, H = 310;
  const X0 = 64, X1 = 1126, YT = 24, YB = 266;
  const plotW = X1 - X0, plotH = YB - YT;
  const maxTok = Math.max(1, ...drawSeries.map(d => isCum ? d.cumulative_tokens : d.total_tokens));
  const yOf = val => YB - (val / maxTok) * plotH;

  let gridHtml = "";
  for (let i = 0; i <= 4; i++) {
    const frac = i / 4;
    const y = (YB - frac * plotH).toFixed(1);
    const val = maxTok * frac;
    gridHtml += `<line x1="${X0}" y1="${y}" x2="${X1}" y2="${y}" stroke="#e5e5ea" stroke-width="1" stroke-dasharray="${i === 0 ? 'none' : '3,4'}"/>`;
    if (i > 0) {
      gridHtml += `<text x="${X0 - 10}" y="${Number(y) + 4}" text-anchor="end" fill="#86868b" font-size="11.5">${esc(fmtTokens(val))}</text>`;
    }
  }

  if (!isCum) {
    const n = series.length;
    const step = plotW / n;
    const barW = Math.max(3, Math.min(38, step * 0.64));
    let barsHtml = "", labelsHtml = "";
    const labelEvery = Math.max(1, Math.ceil(n / 12));
    series.forEach((d, i) => {
      const cx = X0 + step * (i + 0.5);
      const x = cx - barW / 2;
      const vA = (d.vendors && d.vendors["Anthropic"]) || 0;
      const vG = (d.vendors && d.vendors["Google"]) || 0;
      const vO = ((d.vendors && d.vendors["OpenAI"]) || 0) + ((d.vendors && d.vendors["Open-Source"]) || 0) + ((d.vendors && d.vendors["Other"]) || 0);
      const hA = (vA / maxTok) * plotH, hO = (vO / maxTok) * plotH, hG = (vG / maxTok) * plotH;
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

  const n = drawSeries.length;
  const xs = drawSeries.map((_, i) => X0 + (plotW * i) / Math.max(1, n - 1));
  const rawA = [], rawO = [], rawG = [], cA = [], cAO = [], cAll = [];
  drawSeries.forEach(d => {
    const cv = d.cumulative_vendors || {};
    const a = cv["Anthropic"] || 0;
    const o = (cv["OpenAI"] || 0) + (cv["Open-Source"] || 0) + (cv["Other"] || 0);
    const g = cv["Google"] || 0;
    rawA.push(a); rawO.push(o); rawG.push(g);
    cA.push(a); cAO.push(a + o); cAll.push(a + o + g);
  });

  const peakA = Math.max(0, ...rawA), peakO = Math.max(0, ...rawO), peakG = Math.max(0, ...rawG);
  const topLayer = peakG > 0 ? "G" : (peakO > 0 ? "O" : (peakA > 0 ? "A" : ""));
  const defaultDotColor = topLayer === "G" ? "#0071e3" : (topLayer === "O" ? "#1d1d1f" : "#d97757");
  const defaultLineColor = topLayer === "G" ? "rgba(0,113,227,0.36)" : (topLayer === "O" ? "rgba(29,29,31,0.30)" : "rgba(217,119,87,0.42)");

  const ptsA = cA.map((v, i) => [xs[i], yOf(v)]);
  const ptsAO = cAO.map((v, i) => [xs[i], yOf(v)]);
  const ptsAll = cAll.map((v, i) => [xs[i], yOf(v)]);

  const lineA = monotoneSplinePath(ptsA), lineAO = monotoneSplinePath(ptsAO), lineAll = monotoneSplinePath(ptsAll);
  const revPath = pts => monotoneSplinePath([...pts].reverse()).replace(/^M/, "L");
  const areaA = `${lineA} L${X1.toFixed(1)},${YB} L${X0.toFixed(1)},${YB} Z`;
  const areaO = `${lineAO} ${revPath(ptsA)} Z`;
  const areaG = `${lineAll} ${revPath(ptsAO)} Z`;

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
      <linearGradient id="gradA" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#d97757" stop-opacity="0.34"/><stop offset="100%" stop-color="#d97757" stop-opacity="0.04"/></linearGradient>
      <linearGradient id="gradO" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#1d1d1f" stop-opacity="0.20"/><stop offset="100%" stop-color="#1d1d1f" stop-opacity="0.03"/></linearGradient>
      <linearGradient id="gradG" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#0071e3" stop-opacity="0.32"/><stop offset="100%" stop-color="#0071e3" stop-opacity="0.04"/></linearGradient>
      <clipPath id="reveal-clip"><rect id="reveal-rect" x="0" y="0" width="${animate ? X0 : W}" height="${H}"/></clipPath>
    </defs>
    ${gridHtml}
    <g clip-path="url(#reveal-clip)">${pathsHtml}</g>
    <line id="scrub-line" x1="${X1}" y1="${YT}" x2="${X1}" y2="${YB}" stroke="${defaultLineColor}" stroke-width="1.2" opacity="0"/>
    <circle id="scrub-dot" cx="${X1}" cy="${ptsAll[n - 1][1].toFixed(1)}" r="5" fill="${defaultDotColor}" stroke="#ffffff" stroke-width="2" opacity="0"/>
    ${labelsHtml}
    <rect id="hover-capture" x="${X0}" y="${YT}" width="${plotW}" height="${plotH}" fill="transparent" style="cursor:crosshair"/>
  `;

  if (state.animFrame) cancelAnimationFrame(state.animFrame);
  if (animate) {
    const rectEl = svg.querySelector("#reveal-rect");
    const t0 = performance.now(), dur = 900;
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
    const idx = hasOriginPad ? 1 : Math.max(0, Math.min(n - 1, Math.round(((svgX - X0) / plotW) * (n - 1))));
    const px = xs[idx], py = ptsAll[idx][1];
    const style = pickTopLayerStyle(drawSeries[idx].cumulative_vendors, defaultDotColor, defaultLineColor);
    sLine.setAttribute("x1", px.toFixed(1)); sLine.setAttribute("x2", px.toFixed(1));
    sLine.setAttribute("stroke", style.line); sLine.setAttribute("opacity", "1");
    sDot.setAttribute("cx", px.toFixed(1)); sDot.setAttribute("cy", py.toFixed(1));
    sDot.setAttribute("fill", style.dot); sDot.setAttribute("opacity", "1");
    updateReadout(drawSeries[idx], true);
  });
  cap.addEventListener("mouseleave", () => {
    sLine.setAttribute("opacity", "0"); sDot.setAttribute("opacity", "0");
    updateReadout(series[series.length - 1], true);
  });
}

/* ---------------- 2026 Wrapped Card Studio (Pure HTML5 Canvas 2x Renderer) ---------------- */

function roundRectPath(ctx, x, y, w, h, r) {
  ctx.beginPath();
  if (ctx.roundRect) ctx.roundRect(x, y, w, h, r);
  else {
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
  }
}

function truncText(ctx, str, maxW) {
  if (!str) return "";
  if (ctx.measureText(str).width <= maxW) return str;
  let s = str;
  while (s.length > 2 && ctx.measureText(s + "…").width > maxW) s = s.slice(0, -1);
  return s + "…";
}

function drawMiniSplineOnCanvas(ctx, r, x, y, w, h, lang) {
  const daily = (r && r.daily_timeline) || [];
  const monthly = (r && r.monthly_timeline) || [];
  let series = daily.length >= 4 ? daily.slice(-45) : (monthly.length >= 2 ? monthly : daily);
  if (!series.length || !r.totals || r.totals.total_tokens <= 0) {
    ctx.fillStyle = "#6e7688";
    ctx.font = "600 13px -apple-system, 'Source Han Sans SC', sans-serif";
    ctx.fillText(lang === "en" ? "No timeline data yet" : "暂无时间序列数据", x + 16, y + h / 2);
    return;
  }
  if (series.length === 1) {
    series = [{ period: "0", cumulative_tokens: 0 }, series[0]];
  }
  const padL = 48, padR = 10, padT = 10, padB = 22;
  const pw = w - padL - padR, ph = h - padT - padB;
  const x0 = x + padL, yb = y + padT + ph;
  const maxV = Math.max(1, ...series.map(d => d.cumulative_tokens || d.total_tokens || 0));

  ctx.save();
  ctx.strokeStyle = "rgba(255,255,255,0.08)";
  ctx.lineWidth = 1;
  [0, 0.5, 1].forEach((f, idx) => {
    const gy = yb - f * ph;
    ctx.beginPath();
    if (idx > 0) ctx.setLineDash([3, 4]); else ctx.setLineDash([]);
    ctx.moveTo(x0, gy); ctx.lineTo(x0 + pw, gy); ctx.stroke();
    if (idx > 0) {
      ctx.fillStyle = "#8891a5";
      ctx.font = "600 11px -apple-system, 'Source Han Sans SC', sans-serif";
      ctx.textAlign = "right";
      ctx.fillText(fmtTokens(maxV * f, lang), x0 - 8, gy + 4);
    }
  });
  ctx.setLineDash([]);

  const pts = series.map((d, i) => [
    x0 + (pw * i) / Math.max(1, series.length - 1),
    yb - ((d.cumulative_tokens || d.total_tokens || 0) / maxV) * ph
  ]);

  const grad = ctx.createLinearGradient(0, y + padT, 0, yb);
  grad.addColorStop(0, "rgba(214, 180, 124, 0.36)");
  grad.addColorStop(1, "rgba(214, 180, 124, 0.02)");

  ctx.beginPath();
  ctx.moveTo(pts[0][0], pts[0][1]);
  for (let i = 0; i < pts.length - 1; i++) {
    const mx = (pts[i][0] + pts[i + 1][0]) / 2;
    ctx.bezierCurveTo(mx, pts[i][1], mx, pts[i + 1][1], pts[i + 1][0], pts[i + 1][1]);
  }
  ctx.lineTo(pts[pts.length - 1][0], yb);
  ctx.lineTo(pts[0][0], yb);
  ctx.closePath();
  ctx.fillStyle = grad;
  ctx.fill();

  ctx.beginPath();
  ctx.moveTo(pts[0][0], pts[0][1]);
  for (let i = 0; i < pts.length - 1; i++) {
    const mx = (pts[i][0] + pts[i + 1][0]) / 2;
    ctx.bezierCurveTo(mx, pts[i][1], mx, pts[i + 1][1], pts[i + 1][0], pts[i + 1][1]);
  }
  ctx.strokeStyle = "#e7c68d";
  ctx.lineWidth = 2.6;
  ctx.stroke();

  const last = pts[pts.length - 1];
  ctx.beginPath();
  ctx.arc(last[0], last[1], 4.5, 0, Math.PI * 2);
  ctx.fillStyle = "#f7e4be";
  ctx.fill();

  ctx.fillStyle = "#8891a5";
  ctx.font = "600 11px -apple-system, 'Source Han Sans SC', sans-serif";
  ctx.textAlign = "left";
  const pFirst = String(series[0].period || "");
  if (pFirst !== "0") ctx.fillText(pFirst.length === 10 ? pFirst.slice(5) : pFirst, x0, yb + 17);
  ctx.textAlign = "right";
  const pLast = String(series[series.length - 1].period || "");
  ctx.fillText(pLast.length === 10 ? pLast.slice(5) : pLast, x0 + pw, yb + 17);
  ctx.restore();
}

function drawObsidianCenturionCanvas(ctx, W, H, r, st) {
  const lang = st.lang;
  const isEn = lang === "en";
  const isVert = st.ratio === "3:4";
  const tot = r.totals || { total_tokens: 0, cost_usd: 0, cost_cny: 0, cache_hit_rate_pct: 0, cache_saved_usd: 0, cache_saved_cny: 0, requests: 0, sessions_count: 0 };
  const tier = getTierInfo(tot.total_tokens, lang);
  const roi = calcRoiInfo(r, lang, st.subUsd, st.subMonths);
  const fontSans = "'Source Han Sans SC', 'PingFang SC', -apple-system, BlinkMacSystemFont, 'Helvetica Neue', sans-serif";

  // Obsidian base + warm titanium radial glow
  ctx.fillStyle = "#0B0D12";
  ctx.fillRect(0, 0, W, H);

  const g1 = ctx.createRadialGradient(W * 0.86, H * 0.04, 10, W * 0.86, H * 0.04, W * 0.62);
  g1.addColorStop(0, "rgba(214, 180, 124, 0.18)");
  g1.addColorStop(1, "rgba(214, 180, 124, 0)");
  ctx.fillStyle = g1;
  ctx.fillRect(0, 0, W, H);

  const g2 = ctx.createRadialGradient(W * 0.12, H * 0.95, 10, W * 0.12, H * 0.95, W * 0.55);
  g2.addColorStop(0, "rgba(59, 130, 246, 0.11)");
  g2.addColorStop(1, "rgba(59, 130, 246, 0)");
  ctx.fillStyle = g2;
  ctx.fillRect(0, 0, W, H);

  // Outer metallic hairline frame
  roundRectPath(ctx, 18, 18, W - 36, H - 36, 24);
  ctx.strokeStyle = "rgba(214, 180, 124, 0.28)";
  ctx.lineWidth = 1.2;
  ctx.stroke();

  const padX = isVert ? 54 : 52;
  let curY = isVert ? 52 : 44;

  // Metallic EMV Centurion chip
  const chipGrad = ctx.createLinearGradient(padX, curY, padX + 48, curY + 36);
  chipGrad.addColorStop(0, "#ebd3a7");
  chipGrad.addColorStop(0.5, "#b38e53");
  chipGrad.addColorStop(1, "#f2dfb9");
  roundRectPath(ctx, padX, curY + 3, 48, 36, 7);
  ctx.fillStyle = chipGrad;
  ctx.fill();
  roundRectPath(ctx, padX + 11, curY + 11, 26, 20, 3);
  ctx.strokeStyle = "rgba(11, 13, 18, 0.38)";
  ctx.lineWidth = 1;
  ctx.stroke();

  ctx.textAlign = "left";
  ctx.fillStyle = "#d6b47c";
  ctx.font = `700 12px ${fontSans}`;
  ctx.fillText("AI TOKEN LEDGER · OBSIDIAN CENTURION", padX + 64, curY + 15);
  ctx.fillStyle = "#f7f8fc";
  ctx.font = `700 ${isVert ? 25 : 24}px ${fontSans}`;
  ctx.fillText(isEn ? "2026 AI Compute & ROI Ledger" : "2026 AI 算力百夫长年度总账", padX + 64, curY + 41);

  // Tier pill top-right
  const tierW = isVert ? 236 : 248, tierH = 50;
  const tierX = W - padX - tierW;
  roundRectPath(ctx, tierX, curY - 2, tierW, tierH, 25);
  ctx.fillStyle = "rgba(214, 180, 124, 0.12)";
  ctx.fill();
  ctx.strokeStyle = "rgba(214, 180, 124, 0.48)";
  ctx.stroke();
  ctx.textAlign = "right";
  ctx.fillStyle = "#c9a870";
  ctx.font = `700 10.5px ${fontSans}`;
  ctx.fillText(tier.code, W - padX - 18, curY + 16);
  ctx.fillStyle = "#f7e3ba";
  ctx.font = `800 15px ${fontSans}`;
  ctx.fillText(tier.title, W - padX - 18, curY + 36);

  curY += isVert ? 74 : 64;

  // Hero Metric Band
  const heroH = isVert ? 156 : 138;
  roundRectPath(ctx, padX, curY, W - padX * 2, heroH, 18);
  ctx.fillStyle = "rgba(255,255,255,0.028)";
  ctx.fill();
  ctx.strokeStyle = "rgba(255,255,255,0.075)";
  ctx.stroke();

  const col2X = padX + (W - padX * 2) * 0.52;
  ctx.textAlign = "left";
  ctx.fillStyle = "#929ab0";
  ctx.font = `700 11.5px ${fontSans}`;
  ctx.fillText(isEn ? "CUMULATIVE TOKENS PROCESSED" : "累计吞吐总算力 (TOKENS)", padX + 24, curY + 30);

  ctx.fillStyle = "#ffffff";
  ctx.font = `800 ${isVert ? 62 : 56}px ${fontSans}`;
  ctx.fillText(fmtTokens(tot.total_tokens, lang), padX + 24, curY + (isVert ? 98 : 90));

  ctx.fillStyle = "#9ca4b8";
  ctx.font = `500 13px ${fontSans}`;
  const tokSub = isEn
    ? `${fmtInt(tot.total_tokens)} tokens · ${fmtInt(tot.requests)} reqs · ${fmtInt(tot.sessions_count)} sessions`
    : `${fmtInt(tot.total_tokens)} Tokens · ${fmtInt(tot.requests)} 次请求 · ${fmtInt(tot.sessions_count)} 个会话`;
  ctx.fillText(truncText(ctx, tokSub, (W - padX * 2) * 0.48), padX + 24, curY + heroH - 20);

  // Right side of Hero Band: API Equivalent Cost
  ctx.fillStyle = "#929ab0";
  ctx.font = `700 11.5px ${fontSans}`;
  ctx.fillText(isEn ? "OFFICIAL API LIST EQUIVALENT" : "官方 API 标价等效账单", col2X, curY + 30);

  const goldTextGrad = ctx.createLinearGradient(0, curY + 40, 0, curY + 104);
  goldTextGrad.addColorStop(0, "#faebc9");
  goldTextGrad.addColorStop(1, "#d3ad6e");
  ctx.fillStyle = goldTextGrad;
  ctx.font = `800 ${isVert ? 58 : 54}px ${fontSans}`;
  const mainCost = isEn ? fmtUsd(tot.cost_usd, tot.cost_usd >= 10000) : fmtCny(tot.cost_cny);
  ctx.fillText(mainCost, col2X, curY + (isVert ? 98 : 90));

  ctx.fillStyle = "#9ca4b8";
  ctx.font = `500 13px ${fontSans}`;
  const secCost = isEn
    ? `${fmtCny(tot.cost_cny)} · Cache ${tot.cache_hit_rate_pct.toFixed(1)}% (Saved ${fmtUsd(tot.cache_saved_usd || 0, true)})`
    : `折合 ${fmtUsd(tot.cost_usd)} · 缓存命中 ${tot.cache_hit_rate_pct.toFixed(1)}% (省 ${fmtCny(tot.cache_saved_cny || 0)})`;
  ctx.fillText(truncText(ctx, secCost, W - padX - col2X - 18), col2X, curY + heroH - 20);

  curY += heroH + (isVert ? 18 : 14);

  // ROI Highlight Banner
  const roiH = isVert ? 86 : 74;
  const roiGrad = ctx.createLinearGradient(padX, curY, W - padX, curY);
  roiGrad.addColorStop(0, "rgba(214, 180, 124, 0.18)");
  roiGrad.addColorStop(1, "rgba(214, 180, 124, 0.05)");
  roundRectPath(ctx, padX, curY, W - padX * 2, roiH, 16);
  ctx.fillStyle = roiGrad;
  ctx.fill();
  ctx.strokeStyle = "rgba(214, 180, 124, 0.46)";
  ctx.stroke();

  ctx.textAlign = "left";
  ctx.fillStyle = "#f7e0b5";
  ctx.font = `800 ${isVert ? 22 : 21}px ${fontSans}`;
  ctx.fillText(truncText(ctx, roi.headline, W - padX * 2 - 230), padX + 22, curY + (isVert ? 36 : 32));
  ctx.fillStyle = "#cbd2e1";
  ctx.font = `500 13px ${fontSans}`;
  ctx.fillText(truncText(ctx, roi.subline, W - padX * 2 - 230), padX + 22, curY + (isVert ? 62 : 55));

  // Stamp pill on right of ROI banner
  ctx.font = `800 13.5px ${fontSans}`;
  const stW = Math.min(200, Math.max(124, ctx.measureText(roi.stamp).width + 32));
  const stX = W - padX - stW - 20, stY = curY + (roiH - 38) / 2;
  roundRectPath(ctx, stX, stY, stW, 38, 10);
  ctx.fillStyle = "rgba(11, 13, 18, 0.65)";
  ctx.fill();
  ctx.strokeStyle = "#e4c288";
  ctx.lineWidth = 1.4;
  ctx.stroke();
  ctx.textAlign = "center";
  ctx.fillStyle = "#fae7c3";
  ctx.fillText(roi.stamp, stX + stW / 2, stY + 24);
  ctx.lineWidth = 1;

  curY += roiH + (isVert ? 20 : 16);

  // Middle Section: Growth Curve + Vendors vs Flagship Models
  const footerReserve = isVert ? 132 : 104;
  const midH = H - curY - footerReserve;

  if (!isVert) {
    const leftW = Math.floor((W - padX * 2 - 22) * 0.53);
    const rightW = (W - padX * 2 - 22) - leftW;
    const rightX = padX + leftW + 22;

    // Left Panel
    roundRectPath(ctx, padX, curY, leftW, midH, 18);
    ctx.fillStyle = "rgba(255,255,255,0.025)";
    ctx.fill();
    ctx.strokeStyle = "rgba(255,255,255,0.07)";
    ctx.stroke();

    ctx.textAlign = "left";
    ctx.fillStyle = "#caa972";
    ctx.font = `700 12px ${fontSans}`;
    ctx.fillText(isEn ? "CUMULATIVE VELOCITY & ECOSYSTEM SHARE" : "算力生长曲线与三大厂占比", padX + 20, curY + 26);

    drawMiniSplineOnCanvas(ctx, r, padX + 14, curY + 34, leftW - 28, midH - 118, lang);

    // Vendor stacked bar + chips
    drawVendorBarAndChips(ctx, r, padX + 20, curY + midH - 72, leftW - 40, lang, fontSans);

    // Right Panel: Models
    roundRectPath(ctx, rightX, curY, rightW, midH, 18);
    ctx.fillStyle = "rgba(255,255,255,0.025)";
    ctx.fill();
    ctx.strokeStyle = "rgba(255,255,255,0.07)";
    ctx.stroke();

    ctx.textAlign = "left";
    ctx.fillStyle = "#caa972";
    ctx.font = `700 12px ${fontSans}`;
    ctx.fillText(isEn ? "FLAGSHIP MODEL LEADERBOARD" : "主力旗舰模型账单排行", rightX + 20, curY + 26);

    drawModelsListDark(ctx, r, rightX + 20, curY + 44, rightW - 40, midH - 56, 5, lang, fontSans);
  } else {
    const topPanelH = Math.floor((midH - 20) * 0.48);
    const botPanelH = (midH - 20) - topPanelH;
    const fullW = W - padX * 2;

    roundRectPath(ctx, padX, curY, fullW, topPanelH, 18);
    ctx.fillStyle = "rgba(255,255,255,0.025)";
    ctx.fill();
    ctx.strokeStyle = "rgba(255,255,255,0.07)";
    ctx.stroke();

    ctx.textAlign = "left";
    ctx.fillStyle = "#caa972";
    ctx.font = `700 12.5px ${fontSans}`;
    ctx.fillText(isEn ? "CUMULATIVE VELOCITY & ECOSYSTEM SHARE" : "跨三大厂算力生长曲线与份额", padX + 22, curY + 28);

    drawMiniSplineOnCanvas(ctx, r, padX + 16, curY + 38, fullW - 32, topPanelH - 126, lang);
    drawVendorBarAndChips(ctx, r, padX + 22, curY + topPanelH - 76, fullW - 44, lang, fontSans);

    const botY = curY + topPanelH + 20;
    roundRectPath(ctx, padX, botY, fullW, botPanelH, 18);
    ctx.fillStyle = "rgba(255,255,255,0.025)";
    ctx.fill();
    ctx.strokeStyle = "rgba(255,255,255,0.07)";
    ctx.stroke();

    ctx.textAlign = "left";
    ctx.fillStyle = "#caa972";
    ctx.font = `700 12.5px ${fontSans}`;
    ctx.fillText(isEn ? "FLAGSHIP MODEL LEADERBOARD" : "主力旗舰模型账单排行", padX + 22, botY + 28);

    drawModelsListDark(ctx, r, padX + 22, botY + 46, fullW - 44, botPanelH - 58, 6, lang, fontSans);
  }

  // Viral Footer + Scannable QR Code
  const footY = H - footerReserve + (isVert ? 18 : 12);
  const qrSize = isVert ? 92 : 78;
  SymHostQR.drawOnCanvas(ctx, REPO_QR_URL, W - padX - qrSize, footY - 4, qrSize, "#0B0D12", "#F5EFE4", 3, 9);

  const books = tot.total_tokens > 0 ? Math.max(1, Math.round(tot.total_tokens / 150000)) : 0;
  ctx.textAlign = "left";
  ctx.fillStyle = "#e5c58d";
  ctx.font = `800 12.5px ${fontSans}`;
  ctx.fillText(
    isEn ? "AUDIT YOUR LOCAL AI ROI IN 10 SECONDS · SCAN QR" : "扫码 10 秒测算你的 2026 AI 订阅回本倍率",
    padX,
    footY + 16
  );
  ctx.fillStyle = "#ffffff";
  ctx.font = `800 ${isVert ? 22 : 20}px ${fontSans}`;
  ctx.fillText(REPO_SHORT_LABEL, padX, footY + (isVert ? 44 : 41));

  ctx.fillStyle = "#8d95a8";
  ctx.font = `500 12px ${fontSans}`;
  const footSub = isEn
    ? `≈ ${fmtInt(books)} classic novels processed · 100% Local Zero-Dependency CLI & Web`
    : `相当于读完 ${fmtInt(books)} 部百万字长篇巨著 · 100% 纯本地零依赖只读审计`;
  ctx.fillText(truncText(ctx, footSub, W - padX * 2 - qrSize - 24), padX, footY + (isVert ? 68 : 63));
}

function drawVendorBarAndChips(ctx, r, x, y, w, lang, fontSans) {
  const vendors = (r.vendors || []).filter(v => v.total_tokens > 0);
  const totTok = (r.totals && r.totals.total_tokens) || 0;
  roundRectPath(ctx, x, y, w, 8, 4);
  ctx.fillStyle = "rgba(255,255,255,0.08)";
  ctx.fill();

  if (totTok > 0 && vendors.length) {
    let cx = x;
    vendors.forEach((v, idx) => {
      const segW = idx === vendors.length - 1 ? (x + w - cx) : Math.max(3, (v.total_tokens / totTok) * w);
      ctx.fillStyle = VENDOR_COLORS_DARK[v.vendor] || "#8e95a5";
      ctx.fillRect(cx, y, Math.max(1, segW - 1.5), 8);
      cx += segW;
    });
  }

  const topV = vendors.slice(0, 4);
  const colW = w / 2;
  topV.forEach((v, idx) => {
    const vx = x + (idx % 2) * colW;
    const vy = y + 26 + Math.floor(idx / 2) * 21;
    ctx.beginPath();
    ctx.arc(vx + 4, vy - 4, 4, 0, Math.PI * 2);
    ctx.fillStyle = VENDOR_COLORS_DARK[v.vendor] || "#8e95a5";
    ctx.fill();
    ctx.textAlign = "left";
    ctx.fillStyle = "#e3e7f2";
    ctx.font = `700 12px ${fontSans}`;
    ctx.fillText(v.vendor, vx + 13, vy);
    ctx.fillStyle = "#969fb3";
    ctx.font = `500 11.5px ${fontSans}`;
    const vCost = lang === "en" ? fmtUsd(v.cost_usd, true) : fmtCny(v.cost_cny);
    ctx.fillText(`${fmtTokens(v.total_tokens, lang)} (${v.share_pct.toFixed(0)}%) · ${vCost}`, vx + 84, vy);
  });
}

function drawModelsListDark(ctx, r, x, y, w, h, maxCount, lang, fontSans) {
  const isEn = lang === "en";
  const models = (r.models || []).slice(0, maxCount);
  if (!models.length) {
    ctx.fillStyle = "#8d95a8";
    ctx.font = `500 13px ${fontSans}`;
    ctx.fillText(isEn ? "No model calls recorded." : "当前周期暂无模型消耗记录。", x, y + 28);
    return;
  }
  const rowH = Math.min(56, Math.floor(h / maxCount));
  models.forEach((m, i) => {
    const ry = y + i * rowH;
    roundRectPath(ctx, x, ry + 4, 28, 22, 6);
    ctx.fillStyle = "rgba(214, 180, 124, 0.14)";
    ctx.fill();
    ctx.textAlign = "center";
    ctx.fillStyle = "#e3c288";
    ctx.font = `700 11px ${fontSans}`;
    ctx.fillText(`0${i + 1}`, x + 14, ry + 19);

    ctx.textAlign = "left";
    ctx.fillStyle = "#f4f6fb";
    ctx.font = `700 14.5px ${fontSans}`;
    const nameStr = m.model + (m.is_estimated ? (isEn ? " [EST]" : " [估]") : "");
    ctx.fillText(truncText(ctx, nameStr, w - 155), x + 38, ry + 18);

    ctx.fillStyle = "#8f98ab";
    ctx.font = `500 11.5px ${fontSans}`;
    ctx.fillText(`${m.vendor} · ${fmtTokens(m.total_tokens, lang)} (${m.share_pct.toFixed(1)}%)`, x + 38, ry + 35);

    ctx.textAlign = "right";
    ctx.fillStyle = "#f6dfb4";
    ctx.font = `700 14.5px ${fontSans}`;
    ctx.fillText(isEn ? fmtUsd(m.cost_usd) : fmtCny(m.cost_cny), x + w, ry + 18);
    ctx.fillStyle = "#8f98ab";
    ctx.font = `500 11.5px ${fontSans}`;
    ctx.fillText(isEn ? fmtCny(m.cost_cny) : fmtUsd(m.cost_usd), x + w, ry + 35);

    if (i < models.length - 1) {
      ctx.strokeStyle = "rgba(255,255,255,0.06)";
      ctx.beginPath();
      ctx.moveTo(x, ry + rowH - 3);
      ctx.lineTo(x + w, ry + rowH - 3);
      ctx.stroke();
    }
  });
}

function drawCyberReceiptCanvas(ctx, W, H, r, st) {
  const lang = st.lang;
  const isEn = lang === "en";
  const isWide = st.ratio !== "3:4";
  const tot = r.totals || { total_tokens: 0, cost_usd: 0, cost_cny: 0, cache_hit_rate_pct: 0, cache_saved_usd: 0, cache_saved_cny: 0, requests: 0 };
  const tier = getTierInfo(tot.total_tokens, lang);
  const roi = calcRoiInfo(r, lang, st.subUsd, st.subMonths);
  const fontMono = "'SF Mono', 'JetBrains Mono', 'Menlo', 'Source Han Sans SC', 'PingFang SC', monospace";

  // Dark matte backdrop
  const bgGrad = ctx.createRadialGradient(W * 0.5, H * 0.25, 40, W * 0.5, H * 0.5, Math.max(W, H) * 0.75);
  bgGrad.addColorStop(0, "#232730");
  bgGrad.addColorStop(1, "#121419");
  ctx.fillStyle = bgGrad;
  ctx.fillRect(0, 0, W, H);

  const paperW = isWide ? 1456 : 936;
  const paperH = isWide ? 792 : 1316;
  const px = (W - paperW) / 2;
  const py = (H - paperH) / 2;
  const teeth = isWide ? 60 : 42;
  const toothW = paperW / teeth;
  const toothH = 12;

  // Paper with serrated top and bottom teeth
  ctx.save();
  ctx.shadowColor = "rgba(0,0,0,0.52)";
  ctx.shadowBlur = 42;
  ctx.shadowOffsetY = 18;
  ctx.beginPath();
  ctx.moveTo(px, py + toothH);
  for (let i = 0; i < teeth; i++) {
    ctx.lineTo(px + (i + 0.5) * toothW, py);
    ctx.lineTo(px + (i + 1) * toothW, py + toothH);
  }
  ctx.lineTo(px + paperW, py + paperH - toothH);
  for (let i = teeth - 1; i >= 0; i--) {
    ctx.lineTo(px + (i + 0.5) * toothW, py + paperH);
    ctx.lineTo(px + i * toothW, py + paperH - toothH);
  }
  ctx.closePath();
  ctx.fillStyle = "#F6F3EA";
  ctx.fill();
  ctx.restore();

  const inX = px + (isWide ? 44 : 48);
  const inW = paperW - (isWide ? 88 : 96);
  let cy = py + (isWide ? 42 : 52);

  // Store Header
  ctx.textAlign = "center";
  ctx.fillStyle = "#18191C";
  ctx.font = `900 ${isWide ? 27 : 31}px ${fontMono}`;
  ctx.fillText(isEn ? "SYMHOST SILICON SUPERMARKET" : "SYMHOST 硅基算力自助大卖场", px + paperW / 2, cy);
  cy += 22;
  ctx.fillStyle = "#52555E";
  ctx.font = `700 12.5px ${fontMono}`;
  ctx.fillText(
    isEn ? "AI TOKEN LEDGER · TERMINAL #2026 · ZERO-DIFF VERIFIED" : "AI TOKEN LEDGER · #2026 号收银台 · 四桶平账差额 0",
    px + paperW / 2,
    cy
  );
  cy += 18;

  const drawDashed = (x1, y1, x2, dash = [6, 5], lw = 1.6) => {
    ctx.save();
    ctx.strokeStyle = "#2B2D33";
    ctx.lineWidth = lw;
    ctx.setLineDash(dash);
    ctx.beginPath();
    ctx.moveTo(x1, y1); ctx.lineTo(x2, y1); ctx.stroke();
    ctx.restore();
  };

  drawDashed(inX, cy, inX + inW);
  cy += 22;

  const models = (r.models || []).slice(0, isWide ? 5 : 6);
  const grossUsd = tot.cost_usd + (tot.cache_saved_usd || 0);
  const grossCny = tot.cost_cny + (tot.cache_saved_cny || 0);
  const books = tot.total_tokens > 0 ? Math.max(1, Math.round(tot.total_tokens / 150000)) : 0;
  const asstMonths = tot.total_tokens > 0 ? Math.max(0.1, Math.round((tot.total_tokens / 1e8) * 10) / 10) : 0;
  const coffees = tot.cost_usd > 0 ? Math.max(1, Math.round(tot.cost_usd / 5.5)) : 0;

  const renderItemsBlock = (bx, by, bw) => {
    ctx.textAlign = "left";
    ctx.fillStyle = "#52555E";
    ctx.font = `800 12px ${fontMono}`;
    ctx.fillText(isEn ? "QTY / FLAGSHIP MODEL" : "序号 / 主力调用模型", bx, by);
    ctx.textAlign = "right";
    ctx.fillText(isEn ? "OFFICIAL API" : "官方 API 折算", bx + bw, by);
    drawDashed(bx, by + 9, bx + bw, [3, 4], 1);

    let iy = by + 32;
    if (!models.length) {
      ctx.textAlign = "left";
      ctx.fillStyle = "#52555E";
      ctx.font = `700 14px ${fontMono}`;
      ctx.fillText(isEn ? "00 NO ITEMS RECORDED" : "00 暂无模型消耗明细", bx, iy);
      return iy + 30;
    }
    models.forEach((m, idx) => {
      ctx.textAlign = "left";
      ctx.fillStyle = "#18191C";
      ctx.font = `800 15.5px ${fontMono}`;
      const mLabel = `${String(idx + 1).padStart(2, "0")} ${m.model}${m.is_estimated ? (isEn ? " [EST]" : " [估]") : ""}`;
      ctx.fillText(truncText(ctx, mLabel, bw - 135), bx, iy);
      ctx.textAlign = "right";
      ctx.fillText(isEn ? fmtUsd(m.cost_usd) : fmtCny(m.cost_cny), bx + bw, iy);

      iy += 19;
      ctx.textAlign = "left";
      ctx.fillStyle = "#5C5F68";
      ctx.font = `600 12px ${fontMono}`;
      ctx.fillText(`${m.vendor} · ${fmtInt(m.requests)} reqs`, bx, iy);
      ctx.textAlign = "right";
      ctx.fillText(`${fmtTokens(m.total_tokens, lang)} (${m.share_pct.toFixed(1)}%)`, bx + bw, iy);
      drawDashed(bx, iy + 9, bx + bw, [2, 4], 0.8);
      iy += 29;
    });
    return iy;
  };

  const renderSummaryBlock = (bx, by, bw) => {
    let sy = by;
    ctx.font = `700 14px ${fontMono}`;
    ctx.fillStyle = "#3A3D45";
    ctx.textAlign = "left";
    ctx.fillText(isEn ? "UNCACHED LIST SUBTOTAL" : "无缓存原价合计 (GROSS)", bx, sy);
    ctx.textAlign = "right";
    ctx.fillText(isEn ? fmtUsd(grossUsd) : fmtCny(grossCny), bx + bw, sy);

    sy += 24;
    ctx.fillStyle = "#B84A27";
    ctx.font = `800 14px ${fontMono}`;
    ctx.textAlign = "left";
    ctx.fillText(
      isEn ? `PROMPT CACHE SAVED (${tot.cache_hit_rate_pct.toFixed(1)}% HIT)` : `Prompt Cache 省钱暴击 (${tot.cache_hit_rate_pct.toFixed(1)}%)`,
      bx,
      sy
    );
    ctx.textAlign = "right";
    ctx.fillText(isEn ? `-${fmtUsd(tot.cache_saved_usd || 0)}` : `-${fmtCny(tot.cache_saved_cny || 0)}`, bx + bw, sy);

    sy += 14;
    ctx.strokeStyle = "#18191C";
    ctx.lineWidth = 2.2;
    ctx.beginPath(); ctx.moveTo(bx, sy); ctx.lineTo(bx + bw, sy); ctx.stroke();

    sy += 34;
    ctx.fillStyle = "#18191C";
    ctx.font = `900 ${isWide ? 25 : 29}px ${fontMono}`;
    ctx.textAlign = "left";
    ctx.fillText(isEn ? "TOTAL API EQUIV" : "官方 API 实算总额", bx, sy);
    ctx.textAlign = "right";
    ctx.fillText(isEn ? fmtUsd(tot.cost_usd) : fmtCny(tot.cost_cny), bx + bw, sy);

    sy += 20;
    ctx.fillStyle = "#52555E";
    ctx.font = `600 12px ${fontMono}`;
    ctx.fillText(
      isEn
        ? `${fmtCny(tot.cost_cny)} · TOTAL ${enTokens(tot.total_tokens)} (${fmtInt(tot.total_tokens)} TOK)`
        : `折合 ${fmtUsd(tot.cost_usd)} · 总吞吐 ${zhTokens(tot.total_tokens)} (${fmtInt(tot.total_tokens)} Tok)`,
      bx + bw,
      sy
    );

    // Red Thermal ROI Stamp Box
    sy += 20;
    const stampH = 104;
    roundRectPath(ctx, bx, sy, bw, stampH, 6);
    ctx.fillStyle = "rgba(184, 74, 39, 0.055)";
    ctx.fill();
    ctx.strokeStyle = "#B84A27";
    ctx.lineWidth = 2.4;
    ctx.stroke();

    ctx.fillStyle = "#B84A27";
    ctx.fillRect(bx + 14, sy + 13, Math.min(bw - 130, ctx.measureText(tier.title).width + 24), 22);
    ctx.textAlign = "left";
    ctx.fillStyle = "#FFFFFF";
    ctx.font = `900 12px ${fontMono}`;
    ctx.fillText(tier.title, bx + 22, sy + 28);

    ctx.textAlign = "right";
    ctx.fillStyle = "#B84A27";
    ctx.font = `800 11.5px ${fontMono}`;
    ctx.fillText(tier.code, bx + bw - 14, sy + 28);

    ctx.textAlign = "left";
    ctx.fillStyle = "#B84A27";
    ctx.font = `900 18.5px ${fontMono}`;
    ctx.fillText(truncText(ctx, roi.headline, bw - 28), bx + 14, sy + 62);
    ctx.fillStyle = "#45332E";
    ctx.font = `600 12px ${fontMono}`;
    ctx.fillText(truncText(ctx, roi.subline, bw - 28), bx + 14, sy + 86);

    // Equivalency Box
    sy += stampH + 16;
    const eqH = 108;
    roundRectPath(ctx, bx, sy, bw, eqH, 6);
    ctx.fillStyle = "rgba(24, 25, 28, 0.048)";
    ctx.fill();
    ctx.textAlign = "left";
    ctx.fillStyle = "#4A4D57";
    ctx.font = `800 11.5px ${fontMono}`;
    ctx.fillText(isEn ? "PURCHASING POWER & WORKLOAD EQUIVALENCY" : "等效生产力与购买力换算", bx + 14, sy + 22);

    const eqRows = isEn ? [
      ["CLASSIC NOVELS READ", `≈ ${fmtInt(books)} volumes`],
      ["24/7 SENIOR ENGINEER", `≈ ${asstMonths} months full-time`],
      ["SPECIALTY GEISHA COFFEE", `≈ ${fmtInt(coffees)} cups`]
    ] : [
      ["相当于一口气读完长篇名著", `约 ${fmtInt(books)} 部`],
      ["相当于雇佣全职高级助理", `连续工作 ${asstMonths} 个月`],
      ["相当于精品手冲咖啡", `约 ${fmtInt(coffees)} 杯`]
    ];
    eqRows.forEach(([k, v], idx) => {
      const ey = sy + 46 + idx * 23;
      ctx.textAlign = "left"; ctx.fillStyle = "#2A2D34"; ctx.font = `600 13px ${fontMono}`;
      ctx.fillText(k, bx + 14, ey);
      ctx.textAlign = "right"; ctx.font = `800 13px ${fontMono}`;
      ctx.fillText(v, bx + bw - 14, ey);
    });
    return sy + eqH;
  };

  if (isWide) {
    const colW = (inW - 42) / 2;
    renderItemsBlock(inX, cy, colW);
    renderSummaryBlock(inX + colW + 42, cy, colW);
  } else {
    const afterItemsY = renderItemsBlock(inX, cy, inW);
    drawDashed(inX, afterItemsY + 4, inX + inW);
    renderSummaryBlock(inX, afterItemsY + 28, inW);
  }

  // Receipt Footer + Barcode + Real QR Code
  const footTop = py + paperH - (isWide ? 128 : 152);
  drawDashed(inX, footTop, inX + inW);
  const qrSz = isWide ? 88 : 106;
  SymHostQR.drawOnCanvas(ctx, REPO_QR_URL, inX + inW - qrSz, footTop + 14, qrSz, "#18191C", "#F6F3EA", 2, 0);

  ctx.textAlign = "left";
  ctx.fillStyle = "#B84A27";
  ctx.font = `900 12.5px ${fontMono}`;
  ctx.fillText(isEn ? "SCAN TO PRINT YOUR 2026 AI RECEIPT" : "扫码一键打印你的 2026 赛博算力小票", inX, footTop + 32);

  ctx.fillStyle = "#18191C";
  ctx.font = `900 ${isWide ? 19 : 21}px ${fontMono}`;
  ctx.fillText(REPO_SHORT_LABEL, inX, footTop + 58);

  // Decorative barcode stripes
  let bx = inX;
  const bStr = "SYMHOST-2026-LEDGER-ROI-OK";
  for (let i = 0; i < bStr.length * 2; i++) {
    const bwBar = ((bStr.charCodeAt(i % bStr.length) + i) % 3 === 0) ? 3.5 : 1.6;
    ctx.fillRect(bx, footTop + 72, bwBar, isWide ? 24 : 30);
    bx += bwBar + (i % 2 === 0 ? 2.2 : 3.4);
    if (bx > inX + 270) break;
  }
}

function buildShareCaption(r, st) {
  const tot = (r && r.totals) || { total_tokens: 0, cost_usd: 0, cost_cny: 0, cache_hit_rate_pct: 0 };
  const tier = getTierInfo(tot.total_tokens, st.lang);
  const roi = calcRoiInfo(r, st.lang, st.subUsd, st.subMonths);
  if (st.lang === "en") {
    const roiLine = roi.isProfit
      ? `${roi.roiX.toFixed(1)}x Subscription ROI (Net saved ${fmtUsd(roi.netUsd, true)}!)`
      : `Certified Silicon Valley GPU Philanthropist`;
    return `My 2026 AI Compute Wrapped: Burned ${enTokens(tot.total_tokens)} Tokens (${fmtUsd(tot.cost_usd, true)} official API equivalent) across Claude / Gemini / GPT -> ${roiLine} [${tier.title}].\n\nZero-dependency local audit in 10s: ${REPO_QR_URL}`;
  }
  const roiLineZh = roi.isProfit
    ? `订阅回本 ${roi.roiX.toFixed(1)} 倍（净赚回本 ${fmtCny(roi.netCny)}！）`
    : `喜提「硅谷显卡慈善股东」荣誉勋章`;
  return `刚用本地零依赖脚本跑出了我的 2026 AI 算力账单：累计烧掉 ${zhTokens(tot.total_tokens)} Tokens，按官方 API 标价折合 ${fmtCny(tot.cost_cny)}（${fmtUsd(tot.cost_usd, true)}），${roiLineZh}，解锁段位【${tier.title}】。\n\n10 秒纯本地测算你的 AI 订阅回本倍率：${REPO_QR_URL}`;
}

function renderWrappedStudio() {
  if (!state.report) return;
  applyStaticI18n();
  const st = state.studio;
  document.querySelectorAll("#skin-pills .opt-pill").forEach(b => b.classList.toggle("active", b.dataset.skin === st.skin));
  document.querySelectorAll("#ratio-pills .opt-pill").forEach(b => b.classList.toggle("active", b.dataset.ratio === st.ratio));
  document.querySelectorAll("#card-lang-pills .opt-pill").forEach(b => b.classList.toggle("active", b.dataset.clang === st.lang));
  document.querySelectorAll("#sub-pills .opt-pill").forEach(b => b.classList.toggle("active", Number(b.dataset.sub) === Number(st.subUsd)));

  const logicalW = st.ratio === "3:4" ? 1080 : 1600;
  const logicalH = st.ratio === "3:4" ? 1440 : 900;
  const scale = 2;
  const canvas = document.getElementById("wrapped-canvas");
  canvas.width = logicalW * scale;
  canvas.height = logicalH * scale;
  const ctx = canvas.getContext("2d");
  ctx.save();
  ctx.scale(scale, scale);

  if (st.skin === "receipt") {
    drawCyberReceiptCanvas(ctx, logicalW, logicalH, state.report, st);
  } else {
    drawObsidianCenturionCanvas(ctx, logicalW, logicalH, state.report, st);
  }
  ctx.restore();

  document.getElementById("share-caption-box").value = buildShareCaption(state.report, st);
}

/* ---------------- Web Export JSON Drag & Drop / File Upload ---------------- */

async function uploadConversationsFiles(fileList) {
  if (!fileList || !fileList.length) return;
  for (const file of fileList) {
    const text = await file.text();
    const res = await fetch("/api/import-json", {
      method: "POST",
      headers: { "Content-Type": "application/json; charset=utf-8" },
      body: text
    });
    const out = await res.json();
    if (!out.ok) {
      alert((state.lang === "en" ? "Import failed: " : "导入失败：") + (out.error || "Invalid JSON"));
      return;
    }
  }
  state.demo = false;
  state.period = "all";
  state.studio.monthsAutoSet = false;
  await fetchReport(true, true);
}

/* ---------------- Event Listeners ---------------- */

document.querySelectorAll("#period-tabs .seg-btn").forEach(btn => {
  btn.addEventListener("click", () => {
    state.period = btn.dataset.period;
    state.studio.monthsAutoSet = false;
    fetchReport(false, true);
  });
});

document.querySelectorAll("#lang-tabs .seg-btn").forEach(btn => {
  btn.addEventListener("click", () => {
    state.lang = btn.dataset.lang;
    state.studio.lang = state.lang;
    try { localStorage.setItem("symhost_ledger_lang", state.lang); } catch (_) {}
    syncControls();
    renderAll(false);
    if (state.studio.open) renderWrappedStudio();
  });
});

document.querySelectorAll("#gran-tabs .seg-btn").forEach(btn => {
  btn.addEventListener("click", () => {
    const g = btn.dataset.gran;
    state.granularity = g;
    state.manualGranularityForPeriod[state.period] = g;
    if (state.period === "all" || state.period === "ytd") state.preferredAllGranularity = g;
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
  state.studio.monthsAutoSet = false;
  delete state.manualGranularityForPeriod["all"];
  fetchReport(false, true);
});

document.getElementById("btn-exit-demo").addEventListener("click", () => {
  state.demo = false;
  state.studio.monthsAutoSet = false;
  fetchReport(false, true);
});

document.getElementById("btn-refresh").addEventListener("click", () => fetchReport(true, true));
document.getElementById("btn-replay").addEventListener("click", () => renderChart(state.report, true));

// Import JSON buttons + Drag-and-Drop
const fileInput = document.getElementById("json-file-input");
document.getElementById("btn-import-json").addEventListener("click", () => fileInput.click());
document.getElementById("btn-empty-import").addEventListener("click", () => fileInput.click());
fileInput.addEventListener("change", e => {
  uploadConversationsFiles(e.target.files);
  fileInput.value = "";
});

document.getElementById("btn-clear-import").addEventListener("click", async () => {
  await fetch("/api/clear-imports", { method: "POST" });
  state.studio.monthsAutoSet = false;
  fetchReport(true, true);
});

let dragDepth = 0;
const dropOverlay = document.getElementById("drop-overlay");
window.addEventListener("dragenter", e => {
  if (e.dataTransfer && Array.from(e.dataTransfer.types || []).includes("Files")) {
    e.preventDefault();
    dragDepth++;
    dropOverlay.classList.add("active");
  }
});
window.addEventListener("dragover", e => {
  if (dragDepth > 0) e.preventDefault();
});
window.addEventListener("dragleave", () => {
  dragDepth = Math.max(0, dragDepth - 1);
  if (dragDepth === 0) dropOverlay.classList.remove("active");
});
window.addEventListener("drop", e => {
  e.preventDefault();
  dragDepth = 0;
  dropOverlay.classList.remove("active");
  if (e.dataTransfer && e.dataTransfer.files && e.dataTransfer.files.length) {
    uploadConversationsFiles(e.dataTransfer.files);
  }
});

// Wrapped Studio Modal Controls
function openWrappedModal() {
  state.studio.open = true;
  document.getElementById("wrapped-modal").classList.add("open");
  renderWrappedStudio();
}
function closeWrappedModal() {
  state.studio.open = false;
  document.getElementById("wrapped-modal").classList.remove("open");
}

document.getElementById("btn-open-wrapped").addEventListener("click", openWrappedModal);
document.getElementById("btn-demo-wrapped").addEventListener("click", openWrappedModal);
document.getElementById("btn-close-wrapped").addEventListener("click", closeWrappedModal);
document.getElementById("wrapped-modal").addEventListener("click", e => {
  if (e.target.id === "wrapped-modal") closeWrappedModal();
});

document.querySelectorAll("#skin-pills .opt-pill").forEach(btn => {
  btn.addEventListener("click", () => {
    state.studio.skin = btn.dataset.skin;
    state.studio.ratio = btn.dataset.skin === "receipt" ? "3:4" : "16:9";
    renderWrappedStudio();
  });
});

document.querySelectorAll("#ratio-pills .opt-pill").forEach(btn => {
  btn.addEventListener("click", () => {
    state.studio.ratio = btn.dataset.ratio;
    renderWrappedStudio();
  });
});

document.querySelectorAll("#card-lang-pills .opt-pill").forEach(btn => {
  btn.addEventListener("click", () => {
    state.studio.lang = btn.dataset.clang;
    renderWrappedStudio();
  });
});

document.querySelectorAll("#sub-pills .opt-pill").forEach(btn => {
  btn.addEventListener("click", () => {
    state.studio.subUsd = Number(btn.dataset.sub);
    document.getElementById("inp-sub-usd").value = state.studio.subUsd;
    renderWrappedStudio();
  });
});

document.getElementById("inp-sub-usd").addEventListener("input", e => {
  const v = Number(e.target.value);
  if (v > 0) {
    state.studio.subUsd = v;
    renderWrappedStudio();
  }
});

document.getElementById("inp-sub-months").addEventListener("input", e => {
  const v = Number(e.target.value);
  if (v > 0) {
    state.studio.subMonths = v;
    renderWrappedStudio();
  }
});

document.getElementById("btn-download-png").addEventListener("click", () => {
  const canvas = document.getElementById("wrapped-canvas");
  const a = document.createElement("a");
  const tag = `${state.studio.skin}-${state.studio.ratio.replace(":", "x")}-${state.studio.lang}`;
  a.download = `2026-ai-compute-wrapped-${tag}.png`;
  a.href = canvas.toDataURL("image/png");
  a.click();
});

document.getElementById("btn-copy-caption").addEventListener("click", async () => {
  const box = document.getElementById("share-caption-box");
  const btn = document.getElementById("btn-copy-caption");
  try {
    await navigator.clipboard.writeText(box.value);
  } catch (_) {
    box.select();
    document.execCommand("copy");
  }
  const st = I18N[state.studio.lang];
  btn.textContent = st.btn_copied;
  setTimeout(() => { btn.textContent = I18N[state.studio.lang].btn_copy; }, 1600);
});

syncControls();
fetchReport(false, true);
</script>
</body>
</html>
"""


class LedgerWebApp:
    """Thread-safe cache, Web JSON import store, and HTTP handler factory for the web dashboard."""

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
        self._imported_events: list[UsageEvent] = []
        self._imported_sessions: set[str] = set()
        self._imported_dedup: int = 0
        self._imported_files: int = 0
        self._seen_import_keys: set[str] = set()
        self._lock = threading.Lock()

    def _build_extra_results_unlocked(self) -> list[CollectorResult] | None:
        if not self._imported_events:
            return None
        return [
            CollectorResult(
                source="web_chat_import",
                available=True,
                events=list(self._imported_events),
                counted_sessions=set(self._imported_sessions),
                deduplicated_records=self._imported_dedup,
                files_scanned=self._imported_files,
                diagnostics={"web_upload": True},
            )
        ]

    def _call_builder(
        self,
        period: str,
        demo: bool,
        extra_results: list[CollectorResult] | None = None,
    ) -> dict[str, Any]:
        if extra_results is not None:
            try:
                return self.report_builder(period, demo=demo, extra_results=extra_results)
            except TypeError:
                pass
        try:
            return self.report_builder(period, demo=demo)
        except TypeError:
            return self.report_builder(period)

    def import_json_payload(self, raw_payload: bytes | str) -> dict[str, Any]:
        """Parse ChatGPT / Claude / DeepSeek conversations.json and merge into active web session."""
        with self._lock:
            evs, sess, dup = parse_web_export_payload(
                raw_payload,
                seen_keys=self._seen_import_keys,
            )
            self._imported_events.extend(evs)
            self._imported_sessions.update(sess)
            self._imported_dedup += dup
            self._imported_files += 1
            self._cache.clear()
            tot_tok = sum(e.total_tokens for e in self._imported_events)
            return {
                "ok": True,
                "added_events": len(evs),
                "added_sessions": len(sess),
                "total_imported_events": len(self._imported_events),
                "total_imported_sessions": len(self._imported_sessions),
                "total_imported_tokens": tot_tok,
            }

    def clear_imports(self) -> dict[str, Any]:
        with self._lock:
            self._imported_events.clear()
            self._imported_sessions.clear()
            self._imported_dedup = 0
            self._imported_files = 0
            self._seen_import_keys.clear()
            self._cache.clear()
        return {"ok": True}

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
            extra = self._build_extra_results_unlocked()
            cached = self._cache.get(cache_key)
            if cached and not refresh and (now - cached[0]) < self.cache_ttl_sec:
                report = cached[1]
            else:
                report = self._call_builder(period, bool(demo), extra_results=extra)
                self._cache[cache_key] = (now, report)

            local_all_empty = False
            if not demo:
                if period == "all":
                    local_all_empty = int(report.get("totals", {}).get("total_tokens", 0)) == 0
                else:
                    all_cached = self._cache.get((False, "all"))
                    if all_cached and (now - all_cached[0]) < self.cache_ttl_sec:
                        all_rep = all_cached[1]
                    else:
                        all_rep = self._call_builder("all", False, extra_results=extra)
                        self._cache[(False, "all")] = (now, all_rep)
                    local_all_empty = int(all_rep.get("totals", {}).get("total_tokens", 0)) == 0

            import_summary = (
                {
                    "files_count": self._imported_files,
                    "events_count": len(self._imported_events),
                    "sessions_count": len(self._imported_sessions),
                    "total_tokens": sum(e.total_tokens for e in self._imported_events),
                }
                if self._imported_events
                else None
            )

        out = apply_privacy_mask(report) if privacy else dict(report)
        out["local_all_empty"] = local_all_empty
        out["web_import_summary"] = import_summary
        return out

    def render_index_html(self) -> str:
        return (
            DASHBOARD_HTML
            .replace("__JS_QR_ENCODER__", JS_QR_ENCODER_SNIPPET)
            .replace("__REPO_QR_URL__", REPO_QR_URL)
            .replace("__REPO_SHORT_LABEL__", REPO_SHORT_LABEL)
            .replace("__INITIAL_PERIOD__", self.default_period)
            .replace("__INITIAL_PRIVACY__", "true" if self.default_privacy else "false")
            .replace("__INITIAL_DEMO__", "true" if self.default_demo else "false")
        )


MAX_IMPORT_BYTES = 250 * 1024 * 1024  # 250 MB local JSON export cap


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

        def do_POST(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            path = parsed.path

            if path == "/api/clear-imports":
                res = app.clear_imports()
                self._send_bytes(HTTPStatus.OK, "application/json; charset=utf-8", json.dumps(res).encode("utf-8"))
                return

            if path == "/api/import-json":
                try:
                    length = int(self.headers.get("Content-Length") or "0")
                except ValueError:
                    length = 0
                if length <= 0 or length > MAX_IMPORT_BYTES:
                    err = json.dumps({"ok": False, "error": "Invalid or oversized JSON payload"}).encode("utf-8")
                    self._send_bytes(HTTPStatus.BAD_REQUEST, "application/json; charset=utf-8", err)
                    return
                try:
                    raw = self.rfile.read(length)
                    res = app.import_json_payload(raw)
                    self._send_bytes(
                        HTTPStatus.OK,
                        "application/json; charset=utf-8",
                        json.dumps(res, ensure_ascii=False).encode("utf-8"),
                    )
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
