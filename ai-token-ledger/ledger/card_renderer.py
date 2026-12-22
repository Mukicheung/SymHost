"""Apple Daylight HD shareable card renderer (standalone HTML + Chrome/Chromium --headless PNG)."""
from __future__ import annotations

import html
import math
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from typing import Any

from ledger.reconcile import apply_privacy_mask, format_zh_tokens

VENDOR_COLORS = {
    "Anthropic": "#d97757",
    "Google": "#0071e3",
    "OpenAI": "#1d1d1f",
    "Open-Source": "#c97a2b",
    "Other": "#8e8e93",
}

VENDOR_TITLES = {
    "Anthropic": "Anthropic (Claude)",
    "Google": "Google (Gemini)",
    "OpenAI": "OpenAI (GPT / Codex)",
    "Open-Source": "开源与本地模型",
    "Other": "其他模型",
}


def _fmt_cny(v: float) -> str:
    return f"¥{v:,.0f}" if abs(v) >= 100 else f"¥{v:,.2f}"


def _fmt_usd(v: float) -> str:
    return f"${v:,.2f}" if abs(v) >= 1 else f"${v:.4f}"


def _monotone_svg_path(pts: list[tuple[float, float]]) -> str:
    """Pure-Python Fritsch-Carlson monotone cubic spline SVG path builder."""
    if not pts:
        return ""
    if len(pts) == 1:
        return f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"
    n = len(pts)
    d: list[float] = []
    for i in range(n - 1):
        dx = (pts[i + 1][0] - pts[i][0]) or 1.0
        d.append((pts[i + 1][1] - pts[i][1]) / dx)

    m: list[float] = [d[0]]
    for i in range(1, n - 1):
        m.append(0.0 if d[i - 1] * d[i] <= 0 else (d[i - 1] + d[i]) / 2.0)
    m.append(d[-1])

    for i in range(n - 1):
        if d[i] == 0:
            m[i] = 0.0
            m[i + 1] = 0.0
            continue
        a = m[i] / d[i]
        b = m[i + 1] / d[i]
        s = a * a + b * b
        if s > 9.0:
            t = 3.0 / math.sqrt(s)
            m[i] = t * a * d[i]
            m[i + 1] = t * b * d[i]

    parts = [f"M{pts[0][0]:.1f},{pts[0][1]:.1f}"]
    for i in range(n - 1):
        h = (pts[i + 1][0] - pts[i][0]) / 3.0
        c1x = pts[i][0] + h
        c1y = pts[i][1] + m[i] * h
        c2x = pts[i + 1][0] - h
        c2y = pts[i + 1][1] - m[i + 1] * h
        parts.append(f"C{c1x:.1f},{c1y:.1f} {c2x:.1f},{c2y:.1f} {pts[i + 1][0]:.1f},{pts[i + 1][1]:.1f}")
    return " ".join(parts)


def _build_timeline_svg(report: dict[str, Any]) -> tuple[str, str]:
    """Build inline SVG timeline chart for the static HD card."""
    e = html.escape
    if int(report.get("totals", {}).get("total_tokens", 0)) <= 0:
        return "", ""

    monthly = report.get("monthly_timeline") or []
    daily = report.get("daily_timeline") or []
    use_monthly = report.get("period") in ("all", "ytd") and len(monthly) >= 2
    series = list(monthly if use_monthly else daily[-30:])

    if not series:
        return "", ""

    W, H = 800, 220
    X0, X1, YT, YB = 52.0, 772.0, 16.0, 188.0
    plot_w = X1 - X0
    plot_h = YB - YT

    has_origin_pad = len(series) == 1
    if has_origin_pad:
        series = [
            {
                "period": "起点",
                "cumulative_tokens": 0,
                "cumulative_vendors": {"Anthropic": 0, "Google": 0, "OpenAI": 0, "Open-Source": 0, "Other": 0},
            },
            series[0],
        ]

    max_tok = max(1, max(int(d.get("cumulative_tokens") or 0) for d in series))
    y_of = lambda val: YB - (float(val) / float(max_tok)) * plot_h

    n = len(series)
    xs = [X0 + (plot_w * i) / max(1, n - 1) for i in range(n)]
    pts_a: list[tuple[float, float]] = []
    pts_ao: list[tuple[float, float]] = []
    pts_all: list[tuple[float, float]] = []
    peak_a = peak_o = peak_g = 0

    for i, item in enumerate(series):
        cv = item.get("cumulative_vendors") or {}
        a = int(cv.get("Anthropic") or 0)
        o = int(cv.get("OpenAI") or 0) + int(cv.get("Open-Source") or 0) + int(cv.get("Other") or 0)
        g = int(cv.get("Google") or 0)
        peak_a = max(peak_a, a)
        peak_o = max(peak_o, o)
        peak_g = max(peak_g, g)
        pts_a.append((xs[i], y_of(a)))
        pts_ao.append((xs[i], y_of(a + o)))
        pts_all.append((xs[i], y_of(a + o + g)))

    line_a = _monotone_svg_path(pts_a)
    line_ao = _monotone_svg_path(pts_ao)
    line_all = _monotone_svg_path(pts_all)

    rev_a = _monotone_svg_path(list(reversed(pts_a))).replace("M", "L", 1)
    rev_ao = _monotone_svg_path(list(reversed(pts_ao))).replace("M", "L", 1)

    area_a = f"{line_a} L{X1:.1f},{YB:.1f} L{X0:.1f},{YB:.1f} Z"
    area_o = f"{line_ao} {rev_a} Z"
    area_g = f"{line_all} {rev_ao} Z"

    top_layer = "G" if peak_g > 0 else ("O" if peak_o > 0 else "A")
    dot_color = "#0071e3" if top_layer == "G" else ("#1d1d1f" if top_layer == "O" else "#d97757")

    layer_paths: list[str] = []
    if peak_a > 0:
        layer_paths.append(f'<path d="{area_a}" fill="url(#cgA)"/>')
    if peak_o > 0:
        layer_paths.append(f'<path d="{area_o}" fill="url(#cgO)"/>')
    if peak_g > 0:
        layer_paths.append(f'<path d="{area_g}" fill="url(#cgG)"/>')
    if peak_a > 0:
        sw = "2.5" if top_layer == "A" else "2"
        layer_paths.append(f'<path d="{line_a}" fill="none" stroke="#d97757" stroke-width="{sw}"/>')
    if peak_o > 0:
        sw = "2.5" if top_layer == "O" else "2"
        layer_paths.append(f'<path d="{line_ao}" fill="none" stroke="#1d1d1f" stroke-width="{sw}"/>')
    if peak_g > 0:
        layer_paths.append(f'<path d="{line_all}" fill="none" stroke="#0071e3" stroke-width="2.5"/>')

    grids: list[str] = []
    for idx in range(5):
        frac = idx / 4.0
        y = YB - frac * plot_h
        dash = "" if idx == 0 else ' stroke-dasharray="3,4"'
        grids.append(f'<line x1="{X0:.1f}" y1="{y:.1f}" x2="{X1:.1f}" y2="{y:.1f}" stroke="#e5e5ea" stroke-width="1"{dash}/>')
        if idx > 0:
            grids.append(
                f'<text x="{X0 - 8:.1f}" y="{y + 4:.1f}" text-anchor="end" fill="#86868b" font-size="11">'
                f'{e(format_zh_tokens(int(max_tok * frac), short=True))}</text>'
            )

    labels: list[str] = []
    every = max(1, math.ceil(n / 9))
    for i, item in enumerate(series):
        if has_origin_pad and i == 0:
            continue
        if i % every == 0 or i == n - 1:
            p = str(item.get("period") or "")
            short_p = p[5:] if len(p) == 10 else p
            labels.append(
                f'<text x="{xs[i]:.1f}" y="{YB + 21:.1f}" text-anchor="middle" fill="#6e6e73" font-size="11">{e(short_p)}</text>'
            )

    svg = f"""<svg viewBox="0 0 {W} {H}" width="100%" height="{H}">
      <defs>
        <linearGradient id="cgA" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#d97757" stop-opacity="0.34"/><stop offset="100%" stop-color="#d97757" stop-opacity="0.04"/></linearGradient>
        <linearGradient id="cgO" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#1d1d1f" stop-opacity="0.20"/><stop offset="100%" stop-color="#1d1d1f" stop-opacity="0.03"/></linearGradient>
        <linearGradient id="cgG" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#0071e3" stop-opacity="0.32"/><stop offset="100%" stop-color="#0071e3" stop-opacity="0.04"/></linearGradient>
      </defs>
      {''.join(grids)}
      {''.join(layer_paths)}
      <circle cx="{pts_all[-1][0]:.1f}" cy="{pts_all[-1][1]:.1f}" r="4.5" fill="{dot_color}" stroke="#ffffff" stroke-width="2"/>
      {''.join(labels)}
    </svg>"""
    caption = "月度累计生长曲线" if use_monthly else "日度累计生长曲线"
    return caption, svg


def build_card_html(report: dict[str, Any], *, privacy: bool = True, top_models: int = 8) -> tuple[str, int]:
    """Build standalone Apple Daylight HTML card and return (html_string, estimated_height_px)."""
    data = apply_privacy_mask(report) if privacy else report
    e = html.escape
    tot = data["totals"]
    rec = data.get("reconciliation") or {}
    raw_total_tok = int(tot["total_tokens"])

    stats = [
        (format_zh_tokens(raw_total_tok, short=True), "总 Tokens", ""),
        (_fmt_cny(tot["cost_cny"]), "等效人民币", "warm"),
        (_fmt_usd(tot["cost_usd"]), "等效美元", "blue"),
        (f"{tot['cache_hit_rate_pct']:.1f}%", "缓存命中率", ""),
        (f"{tot['requests']:,}", "有效请求", ""),
    ]
    stats_html = "".join(
        f'<div class="stat"><span class="stat-n {cls}">{e(val)}</span><span class="stat-l">{e(lbl)}</span></div>'
        for val, lbl, cls in stats
    )

    vendors = data.get("vendors") or []
    active_vendors = [v for v in vendors if v["total_tokens"] > 0]
    v_bar = (
        '<span style="flex:1;background:#e5e5ea"></span>'
        if (raw_total_tok == 0 or not active_vendors)
        else "".join(
            f'<span style="flex:{v["total_tokens"]};background:{VENDOR_COLORS.get(v["vendor"], "#8e8e93")}"></span>'
            for v in active_vendors
        )
    )
    v_rows = "".join(
        f'<li class="row"><div class="row-main">'
        f'<p class="row-title"><i class="dot" style="background:{VENDOR_COLORS.get(v["vendor"], "#8e8e93")}"></i>'
        f'{e(VENDOR_TITLES.get(v["vendor"], v["vendor"]))}</p>'
        f'<p class="row-sub">{e(format_zh_tokens(v["total_tokens"], short=True))} ({v["total_tokens"]:,}) · 占总量 {v["share_pct"]:.1f}%</p>'
        f'</div><div class="row-side">'
        f'<p class="row-val">{e(_fmt_cny(v["cost_cny"]))} / {e(_fmt_usd(v["cost_usd"]))}</p>'
        f'<p class="row-meta">占账单 {v["cost_share_pct"]:.1f}%</p></div></li>'
        for v in vendors
    )

    denom_tok = max(1, raw_total_tok)
    b_parts = [
        ("输入 (Input)", tot["input_tokens"], tot["bucket_cost_cny"]["input"], tot["bucket_cost_usd"]["input"], "#0071e3"),
        ("输出 (Output)", tot["output_tokens"], tot["bucket_cost_cny"]["output"], tot["bucket_cost_usd"]["output"], "#1d1d1f"),
        ("缓存写入 (Cache Write)", tot["cache_write_tokens"], tot["bucket_cost_cny"]["cache_write"], tot["bucket_cost_usd"]["cache_write"], "#d97757"),
        ("缓存读取 (Cache Read)", tot["cache_read_tokens"], tot["bucket_cost_cny"]["cache_read"], tot["bucket_cost_usd"]["cache_read"], "#8ec5ff"),
    ]
    non_zero_buckets = [b for b in b_parts if b[1] > 0]
    b_bar = (
        '<span style="flex:1;background:#e5e5ea"></span>'
        if (raw_total_tok == 0 or not non_zero_buckets)
        else "".join(f'<span style="flex:{tok};background:{col}"></span>' for _, tok, _, _, col in non_zero_buckets)
    )
    b_rows = "".join(
        f'<li class="row"><div class="row-main">'
        f'<p class="row-title"><i class="dot" style="background:{col}"></i>{e(lbl)}</p>'
        f'<p class="row-sub">{e(format_zh_tokens(tok, short=True))} ({tok:,}) · 占 {(tok / denom_tok * 100.0 if raw_total_tok > 0 else 0.0):.1f}%</p>'
        f'</div><div class="row-side">'
        f'<p class="row-val">{e(_fmt_cny(cny))} / {e(_fmt_usd(usd))}</p>'
        f'<p class="row-meta">官方标价折算</p></div></li>'
        for lbl, tok, cny, usd, col in b_parts
    )

    models = (data.get("models") or [])[:top_models]
    m_rows = (
        "".join(
            f'<li class="row"><div class="row-main">'
            f'<p class="row-title">{e(m["model"])} <span class="badge">{e(m["vendor"])}</span></p>'
            f'<p class="row-sub">{e(format_zh_tokens(m["total_tokens"], short=True))} · 占总量 {m["share_pct"]:.1f}%</p>'
            f'</div><div class="row-side">'
            f'<p class="row-val blue">{e(_fmt_cny(m["cost_cny"]))} / {e(_fmt_usd(m["cost_usd"]))}</p>'
            f'<p class="row-meta">占账单 {m["cost_share_pct"]:.1f}%</p></div></li>'
            for m in models
        )
        or '<li class="row"><div class="row-main"><p class="row-sub">当前周期内无模型消耗记录</p></div></li>'
    )

    active_sources = [
        s
        for s in (data.get("sources") or [])
        if (s["available"] or s["total_tokens"] > 0)
        and not (s["source"] == "sub2api_pg" and not s["available"] and s["total_tokens"] == 0)
    ]
    s_rows = (
        "".join(
            f'<li class="row"><div class="row-main">'
            f'<p class="row-title">{e(s["label"])}</p>'
            f'<p class="row-sub">{s["sessions_count"]:,} 个会话 · 去重拦截 {s["deduplicated_records"] + s["skipped_gateway_sessions"]:,} 条</p>'
            f'</div><div class="row-side">'
            f'<p class="row-val">{e(format_zh_tokens(s["total_tokens"], short=True))}</p>'
            f'<p class="row-meta">{e(_fmt_cny(s["cost_cny"]))}</p></div></li>'
            for s in active_sources
        )
        or '<li class="row"><div class="row-main"><p class="row-sub">未检出本地日志目录</p></div></li>'
    )

    chart_title, chart_svg = _build_timeline_svg(data)
    chart_section = (
        f'<section class="card"><h2>{e(chart_title)}</h2><div class="chart-wrap">{chart_svg}</div></section>'
        if chart_svg
        else ""
    )

    gen_ts = str(data.get("generated_at") or "")[:16].replace("T", " ")
    rate_pair = data["exchange_rate"]["currency_pair"]
    audit_str = "平账校验通过 (四桶/多源/跨网关差额均为 0)" if rec.get("passed") else "平账校验未通过"

    row_count = len(vendors) + len(b_parts) + max(1, len(models)) + max(1, len(active_sources))
    est_height = 410 + (310 if chart_svg else 0) + (4 * 96) + (row_count * 74) + 120

    html_doc = f"""<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<title>AI Token Ledger · {e(data.get('period_label', ''))}</title>
<style>
:root {{
  --bg: #f5f5f7;
  --card: #ffffff;
  --ink: #1d1d1f;
  --muted: #6e6e73;
  --line: #e5e5ea;
  --blue: #0071e3;
  --warm: #c85a32;
  --pass: #248a3d;
}}
* {{ box-sizing: border-box; margin: 0; padding: 0; }}
html, body {{
  width: 880px;
  background: var(--bg);
  color: var(--ink);
  font-family: "Source Han Sans SC", "思源黑体", "Noto Sans CJK SC", "PingFang SC", -apple-system, sans-serif;
  -webkit-font-smoothing: antialiased;
}}
.page {{ width: 880px; padding: 48px 40px 44px; }}
.hero {{ text-align: center; margin-bottom: 28px; }}
.eyebrow {{ font-size: 13px; font-weight: 700; letter-spacing: 0.12em; color: var(--muted); text-transform: uppercase; }}
h1 {{ font-size: 46px; line-height: 1.16; font-weight: 700; letter-spacing: -0.025em; margin-top: 8px; }}
.sub {{ font-size: 16px; color: var(--muted); margin-top: 10px; font-variant-numeric: tabular-nums; }}
.audit-pill {{
  display: inline-block;
  margin-top: 12px;
  padding: 4px 12px;
  border-radius: 980px;
  font-size: 12px;
  font-weight: 600;
  color: var(--pass);
  background: rgba(36, 138, 61, 0.10);
}}
.stats {{
  display: grid;
  grid-template-columns: repeat(5, minmax(0, 1fr));
  background: var(--card);
  border-radius: 18px;
  padding: 20px 10px;
  margin-top: 24px;
  box-shadow: 0 2px 12px rgba(0, 0, 0, 0.035);
}}
.stat {{ text-align: center; padding: 0 10px; border-left: 1px solid var(--line); }}
.stat:first-child {{ border-left: 0; }}
.stat-n {{
  display: block;
  font-size: 26px;
  line-height: 1.2;
  font-weight: 700;
  font-variant-numeric: tabular-nums;
  white-space: nowrap;
}}
.stat-n.warm {{ color: var(--warm); }}
.stat-n.blue {{ color: var(--blue); }}
.stat-l {{ display: block; font-size: 12.5px; color: var(--muted); margin-top: 5px; }}
.card {{
  background: var(--card);
  border-radius: 18px;
  padding: 22px 26px;
  margin-bottom: 16px;
  box-shadow: 0 2px 12px rgba(0, 0, 0, 0.035);
}}
h2 {{ font-size: 20px; font-weight: 700; margin-bottom: 14px; letter-spacing: -0.01em; }}
.bar {{ display: flex; height: 10px; border-radius: 980px; overflow: hidden; gap: 2px; background: var(--line); margin-bottom: 12px; }}
.list {{ list-style: none; border-top: 1px solid var(--line); }}
.row {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 16px;
  padding: 13px 2px;
  border-bottom: 1px solid var(--line);
  font-variant-numeric: tabular-nums;
}}
.row:last-child {{ border-bottom: 0; }}
.row-main {{ min-width: 0; }}
.row-title {{ font-size: 16px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }}
.row-sub {{ font-size: 13px; color: var(--muted); margin-top: 3px; }}
.row-side {{ text-align: right; flex: none; }}
.row-val {{ font-size: 16px; font-weight: 700; }}
.row-val.blue {{ color: var(--blue); }}
.row-meta {{ font-size: 12.5px; color: var(--muted); margin-top: 3px; }}
.dot {{ display: inline-block; width: 9px; height: 9px; border-radius: 50%; margin-right: 8px; vertical-align: 1px; }}
.badge {{
  display: inline-block;
  font-size: 11px;
  font-weight: 600;
  padding: 2px 7px;
  border-radius: 5px;
  background: var(--bg);
  color: var(--muted);
  margin-left: 6px;
  vertical-align: 1px;
}}
.chart-wrap {{ padding-top: 4px; }}
.foot {{ text-align: center; font-size: 12px; color: var(--muted); padding-top: 10px; font-variant-numeric: tabular-nums; }}
</style>
</head>
<body>
<div class="page">
  <div class="hero">
    <p class="eyebrow">AI TOKEN LEDGER</p>
    <h1>{e(data.get('period_label', 'AI Token 账单'))}</h1>
    <p class="sub">{e(f"{raw_total_tok:,} Tokens · 按官方 API 标价折合 {_fmt_cny(tot['cost_cny'])} ({_fmt_usd(tot['cost_usd'])})")}</p>
    <span class="audit-pill">{e(audit_str)}</span>
    <div class="stats">{stats_html}</div>
  </div>
  {chart_section}
  <section class="card"><h2>三大厂商分账</h2><div class="bar">{v_bar}</div><ul class="list">{v_rows}</ul></section>
  <section class="card"><h2>Token 四桶构成</h2><div class="bar">{b_bar}</div><ul class="list">{b_rows}</ul></section>
  <section class="card"><h2>主力模型明细</h2><ul class="list">{m_rows}</ul></section>
  <section class="card"><h2>采集来源审计</h2><ul class="list">{s_rows}</ul></section>
  <p class="foot">AI Token Ledger · {e(rate_pair)} · 生成于 {e(gen_ts)}</p>
</div>
</body>
</html>"""
    return html_doc, est_height


def find_chrome_binary(explicit_bin: str | None = None) -> str | None:
    """Locate a local Chrome/Chromium/Edge executable across macOS, Linux, and Windows."""
    win_roots = [
        os.environ.get("PROGRAMFILES"),
        os.environ.get("PROGRAMFILES(X86)"),
        os.environ.get("LOCALAPPDATA"),
        r"C:\Program Files",
        r"C:\Program Files (x86)",
    ]
    win_candidates: list[str] = []
    for root in win_roots:
        if not root:
            continue
        base = Path(root)
        win_candidates.extend(
            [
                str(base / "Google" / "Chrome" / "Application" / "chrome.exe"),
                str(base / "Chromium" / "Application" / "chrome.exe"),
                str(base / "Microsoft" / "Edge" / "Application" / "msedge.exe"),
            ]
        )

    candidates = [
        explicit_bin,
        os.environ.get("CHROME_BIN"),
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Chromium.app/Contents/MacOS/Chromium",
        "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
        shutil.which("google-chrome"),
        shutil.which("google-chrome-stable"),
        shutil.which("chromium"),
        shutil.which("chromium-browser"),
        shutil.which("chrome"),
        shutil.which("chrome.exe"),
        shutil.which("msedge"),
        shutil.which("msedge.exe"),
        *win_candidates,
    ]
    for c in candidates:
        if not c:
            continue
        p = Path(c)
        try:
            if p.is_file() and (os.name == "nt" or os.access(p, os.X_OK)):
                return str(p)
        except OSError:
            continue
    return None


def render_card(
    report: dict[str, Any],
    out_path: Path | str,
    *,
    scale: int = 2,
    privacy: bool = True,
    chrome_bin: str | None = None,
    html_only: bool = False,
) -> dict[str, Any]:
    """Render report to a 2x/4x Retina PNG via isolated headless Chrome, or standalone HTML fallback."""
    target = Path(out_path).expanduser().resolve()
    target.parent.mkdir(parents=True, exist_ok=True)

    html_str, est_height = build_card_html(report, privacy=privacy)
    html_path = target if target.suffix.lower() == ".html" else target.with_suffix(".html")
    html_path.write_text(html_str, encoding="utf-8")

    if html_only or target.suffix.lower() == ".html":
        return {"mode": "html", "html_path": str(html_path), "png_path": None}

    browser = find_chrome_binary(chrome_bin)
    if not browser:
        return {
            "mode": "html_fallback",
            "html_path": str(html_path),
            "png_path": None,
            "reason": "chrome_not_found",
        }

    eff_scale = max(1, min(4, int(scale)))
    with tempfile.TemporaryDirectory(prefix="token-ledger-chrome-") as tmp_profile:
        cmd = [
            browser,
            "--headless",
            "--disable-gpu",
            "--no-first-run",
            "--no-default-browser-check",
            "--hide-scrollbars",
            f"--user-data-dir={tmp_profile}",
            f"--window-size=880,{est_height}",
            f"--force-device-scale-factor={eff_scale}",
            f"--screenshot={target}",
            html_path.as_uri(),
        ]
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=45,
            check=False,
        )
        if proc.returncode != 0 or not target.exists():
            return {
                "mode": "html_fallback",
                "html_path": str(html_path),
                "png_path": None,
                "reason": (proc.stderr or "headless_screenshot_failed").strip()[:300],
            }

    return {
        "mode": "png",
        "png_path": str(target),
        "html_path": str(html_path),
        "scale": eff_scale,
        "width_px": 880 * eff_scale,
    }
