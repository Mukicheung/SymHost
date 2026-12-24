"""2026 AI Compute Wrapped & ROI Shareable Card Renderer (Pure Stdlib + Headless Chrome PNG).

Supports two flagship viral card skins (`blackgold` Obsidian Centurion & `receipt` Cyber Thermal
Supermarket Receipt, plus legacy `daylight`), two social aspect ratios (`16:9` and `3:4`),
bilingual `en` / `zh` typography, Subscription ROI multiplier + Tier Stamp, and a pure-Python
ISO/IEC 18004 scannable QR code pointing to https://github.com/Mukicheung/SymHost.
"""
from __future__ import annotations

import datetime as dt
import html
import math
import os
import shutil
import subprocess
import tempfile
from pathlib import Path
from typing import Any

from ledger.qrcode_gen import REPO_QR_URL, REPO_SHORT_LABEL, build_qr_svg
from ledger.reconcile import apply_privacy_mask, format_en_tokens, format_zh_tokens

VENDOR_COLORS_DARK = {
    "Anthropic": "#d97757",
    "Google": "#0071e3",
    "OpenAI": "#dce0e8",
    "Open-Source": "#d49b4b",
    "Other": "#8e95a5",
}

VENDOR_COLORS_LIGHT = {
    "Anthropic": "#d97757",
    "Google": "#0071e3",
    "OpenAI": "#1d1d1f",
    "Open-Source": "#c97a2b",
    "Other": "#8e8e93",
}


def _fmt_cny(v: float) -> str:
    return f"¥{v:,.0f}" if abs(v) >= 100 else f"¥{v:,.2f}"


def _fmt_usd(v: float, *, compact: bool = False) -> str:
    if compact and abs(v) >= 100:
        return f"${v:,.0f}"
    return f"${v:,.2f}" if abs(v) >= 1 else f"${v:.4f}"


def _fmt_tok(n: int, lang: str) -> str:
    return format_en_tokens(n) if lang == "en" else format_zh_tokens(n, short=True)


def compute_tier_badge(total_tokens: int, lang: str) -> tuple[str, str]:
    """Return (tier_code, localized_tier_title) based on cumulative token volume."""
    n = int(total_tokens)
    if n >= 1_000_000_000:
        return ("TIER IV · 1B+", "TOKEN INCINERATOR" if lang == "en" else "显卡焚化炉 · 1B+")
    if n >= 100_000_000:
        return ("TIER III · 100M+", "CYBER FOREMAN" if lang == "en" else "赛博包工头 · 100M+")
    if n >= 10_000_000:
        return ("TIER II · 10M+", "SILICON BUILDER" if lang == "en" else "硅基工匠 · 10M+")
    return ("TIER I · <10M", "COMPUTE STARTER" if lang == "en" else "算力萌新 · Starter")


def estimate_active_months(report: dict[str, Any]) -> float:
    """Estimate active billing months from daily_timeline span (minimum 1.0 month)."""
    daily = report.get("daily_timeline") or []
    if len(daily) >= 2:
        try:
            d0 = dt.date.fromisoformat(str(daily[0]["period"]))
            d1 = dt.date.fromisoformat(str(daily[-1]["period"]))
            span_days = max(1, (d1 - d0).days + 1)
            return max(1.0, round(span_days / 30.0, 1))
        except ValueError:
            pass
    p = str(report.get("period") or "all").lower()
    if p.endswith("d") and p[:-1].isdigit():
        return max(1.0, round(int(p[:-1]) / 30.0, 1))
    return 1.0


def compute_roi_summary(
    report: dict[str, Any],
    *,
    lang: str = "en",
    sub_monthly_usd: float = 200.0,
    sub_months: float | None = None,
) -> dict[str, Any]:
    """Calculate Subscription ROI multiplier, net savings, or GPU Philanthropist stamp."""
    tot = report.get("totals") or {}
    cost_usd = float(tot.get("cost_usd") or 0.0)
    cost_cny = float(tot.get("cost_cny") or 0.0)
    fx = float((report.get("exchange_rate") or {}).get("usd_to_cny") or 7.25)

    months = sub_months if (sub_months is not None and sub_months > 0) else estimate_active_months(report)
    eff_monthly = max(1.0, float(sub_monthly_usd))
    sub_total_usd = eff_monthly * months
    sub_total_cny = sub_total_usd * fx

    roi_x = (cost_usd / sub_total_usd) if sub_total_usd > 0 else 0.0
    net_saved_usd = cost_usd - sub_total_usd
    net_saved_cny = cost_cny - sub_total_cny
    is_profit = cost_usd >= sub_total_usd and cost_usd > 0

    if is_profit:
        if lang == "en":
            headline = f"API Equivalent {_fmt_usd(cost_usd, compact=True)} · {roi_x:.1f}x Subscription ROI"
            subline = (
                f"Net Saved {_fmt_usd(net_saved_usd, compact=True)} "
                f"(vs ${eff_monthly:,.0f}/mo × {months:g} mo = {_fmt_usd(sub_total_usd, compact=True)})"
            )
            stamp = f"{roi_x:.1f}x ROI"
        else:
            headline = f"官方 API 等效 {_fmt_cny(cost_cny)} · 订阅回本 {roi_x:.1f} 倍"
            subline = (
                f"净赚回本 {_fmt_cny(net_saved_cny)} / {_fmt_usd(net_saved_usd, compact=True)} "
                f"（对比 ${eff_monthly:,.0f}/月 × {months:g} 个月）"
            )
            stamp = f"回本 {roi_x:.1f}x"
    else:
        donated_usd = max(0.0, sub_total_usd - cost_usd)
        donated_cny = max(0.0, sub_total_cny - cost_cny)
        if lang == "en":
            headline = "Silicon Valley GPU Philanthropist"
            subline = (
                f"API Equivalent {_fmt_usd(cost_usd)} vs {_fmt_usd(sub_total_usd, compact=True)} Sub · "
                f"Sponsored GPU Clusters {_fmt_usd(donated_usd, compact=True)}"
            )
            stamp = "GPU PHILANTHROPIST"
        else:
            headline = "硅谷显卡慈善股东"
            subline = (
                f"官方 API 等效 {_fmt_cny(cost_cny)}（订阅投入 {_fmt_cny(sub_total_cny)} · "
                f"为硅谷算力基建做慈善 {_fmt_cny(donated_cny)}）"
            )
            stamp = "硅谷显卡慈善股东"

    return {
        "is_profit": is_profit,
        "roi_x": roi_x,
        "months": months,
        "sub_monthly_usd": eff_monthly,
        "sub_total_usd": sub_total_usd,
        "sub_total_cny": sub_total_cny,
        "net_saved_usd": net_saved_usd,
        "net_saved_cny": net_saved_cny,
        "headline": headline,
        "subline": subline,
        "stamp": stamp,
    }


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


def _build_mini_growth_svg(
    report: dict[str, Any],
    *,
    width: int = 700,
    height: int = 185,
    dark: bool = True,
    lang: str = "en",
) -> str:
    """Build compact monotone spline cumulative growth SVG (strictly emitting only active vendor strokes)."""
    e = html.escape
    if int(report.get("totals", {}).get("total_tokens", 0)) <= 0:
        empty_msg = "No timeline events in selected period" if lang == "en" else "当前周期暂无时间序列记录"
        fill_col = "#7e8696" if dark else "#86868b"
        return (
            f'<svg viewBox="0 0 {width} {height}" width="100%" height="{height}">'
            f'<text x="{width / 2:.0f}" y="{height / 2:.0f}" text-anchor="middle" fill="{fill_col}" font-size="13">'
            f"{e(empty_msg)}</text></svg>"
        )

    daily = report.get("daily_timeline") or []
    monthly = report.get("monthly_timeline") or []
    series = list(daily[-45:] if len(daily) >= 4 else (monthly if len(monthly) >= 2 else daily))
    if not series:
        return ""

    has_origin_pad = len(series) == 1
    if has_origin_pad:
        series = [
            {
                "period": "Start" if lang == "en" else "起点",
                "cumulative_tokens": 0,
                "cumulative_vendors": {"Anthropic": 0, "Google": 0, "OpenAI": 0, "Open-Source": 0, "Other": 0},
            },
            series[0],
        ]

    x0, x1 = 54.0, float(width - 18)
    yt, yb = 14.0, float(height - 28)
    plot_w = x1 - x0
    plot_h = yb - yt

    max_tok = max(1, max(int(d.get("cumulative_tokens") or 0) for d in series))
    y_of = lambda val: yb - (float(val) / float(max_tok)) * plot_h

    n = len(series)
    xs = [x0 + (plot_w * i) / max(1, n - 1) for i in range(n)]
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

    area_a = f"{line_a} L{x1:.1f},{yb:.1f} L{x0:.1f},{yb:.1f} Z"
    area_o = f"{line_ao} {rev_a} Z"
    area_g = f"{line_all} {rev_ao} Z"

    openai_col = "#dce0e8" if dark else "#1d1d1f"
    grid_col = "rgba(255,255,255,0.08)" if dark else "#e5e5ea"
    axis_col = "#8b93a6" if dark else "#86868b"

    top_layer = "G" if peak_g > 0 else ("O" if peak_o > 0 else "A")
    dot_color = "#0071e3" if top_layer == "G" else (openai_col if top_layer == "O" else "#d97757")

    layer_paths: list[str] = []
    if peak_a > 0:
        layer_paths.append(f'<path d="{area_a}" fill="url(#cgA)"/>')
    if peak_o > 0:
        layer_paths.append(f'<path d="{area_o}" fill="url(#cgO)"/>')
    if peak_g > 0:
        layer_paths.append(f'<path d="{area_g}" fill="url(#cgG)"/>')
    if peak_a > 0:
        sw = "2.5" if top_layer == "A" else "2.0"
        layer_paths.append(f'<path d="{line_a}" fill="none" stroke="#d97757" stroke-width="{sw}"/>')
    if peak_o > 0:
        sw = "2.5" if top_layer == "O" else "2.0"
        layer_paths.append(f'<path d="{line_ao}" fill="none" stroke="{openai_col}" stroke-width="{sw}"/>')
    if peak_g > 0:
        layer_paths.append(f'<path d="{line_all}" fill="none" stroke="#0071e3" stroke-width="2.6"/>')

    grids: list[str] = []
    for idx in (0, 2, 4):
        frac = idx / 4.0
        y = yb - frac * plot_h
        dash = "" if idx == 0 else ' stroke-dasharray="3,4"'
        grids.append(
            f'<line x1="{x0:.1f}" y1="{y:.1f}" x2="{x1:.1f}" y2="{y:.1f}" stroke="{grid_col}" stroke-width="1"{dash}/>'
        )
        if idx > 0:
            grids.append(
                f'<text x="{x0 - 8:.1f}" y="{y + 4:.1f}" text-anchor="end" fill="{axis_col}" font-size="11">'
                f"{e(_fmt_tok(int(max_tok * frac), lang))}</text>"
            )

    labels: list[str] = []
    label_indices = sorted({1 if has_origin_pad else 0, n // 2, n - 1})
    for i in label_indices:
        if i < 0 or i >= n or (has_origin_pad and i == 0):
            continue
        p = str(series[i].get("period") or "")
        short_p = p[5:] if len(p) == 10 else p
        anchor = "start" if i == (1 if has_origin_pad else 0) else ("end" if i == n - 1 else "middle")
        labels.append(
            f'<text x="{xs[i]:.1f}" y="{yb + 19:.1f}" text-anchor="{anchor}" fill="{axis_col}" font-size="11">'
            f"{e(short_p)}</text>"
        )

    dot_stroke = "#0B0D12" if dark else "#ffffff"
    return f"""<svg viewBox="0 0 {width} {height}" width="100%" height="{height}">
      <defs>
        <linearGradient id="cgA" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#d97757" stop-opacity="0.38"/><stop offset="100%" stop-color="#d97757" stop-opacity="0.03"/></linearGradient>
        <linearGradient id="cgO" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="{openai_col}" stop-opacity="0.24"/><stop offset="100%" stop-color="{openai_col}" stop-opacity="0.02"/></linearGradient>
        <linearGradient id="cgG" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stop-color="#0071e3" stop-opacity="0.38"/><stop offset="100%" stop-color="#0071e3" stop-opacity="0.03"/></linearGradient>
      </defs>
      {''.join(grids)}
      {''.join(layer_paths)}
      <circle cx="{pts_all[-1][0]:.1f}" cy="{pts_all[-1][1]:.1f}" r="4.5" fill="{dot_color}" stroke="{dot_stroke}" stroke-width="2"/>
      {''.join(labels)}
    </svg>"""


def _resolve_dimensions(style: str, ratio: str | None) -> tuple[int, int, str]:
    eff_ratio = (ratio or ("3:4" if style == "receipt" else "16:9")).strip()
    if eff_ratio == "3:4":
        return 1080, 1440, "3:4"
    if eff_ratio == "16:10":
        return 1600, 1000, "16:10"
    return 1600, 900, "16:9"


def _build_blackgold_html(
    data: dict[str, Any],
    *,
    lang: str,
    width: int,
    height: int,
    ratio: str,
    sub_monthly_usd: float,
    sub_months: float | None,
) -> tuple[str, int, int]:
    e = html.escape
    tot = data["totals"]
    raw_total_tok = int(tot["total_tokens"])
    cost_usd = float(tot["cost_usd"])
    cost_cny = float(tot["cost_cny"])
    cache_hit = float(tot.get("cache_hit_rate_pct") or 0.0)
    cache_saved_usd = float(tot.get("cache_saved_usd") or 0.0)
    cache_saved_cny = float(tot.get("cache_saved_cny") or 0.0)
    est_tok = int(tot.get("estimated_tokens") or 0)

    tier_code, tier_title = compute_tier_badge(raw_total_tok, lang)
    roi = compute_roi_summary(data, lang=lang, sub_monthly_usd=sub_monthly_usd, sub_months=sub_months)

    is_vertical = ratio == "3:4"
    qr_svg = build_qr_svg(
        REPO_QR_URL,
        pixel_size=92 if not is_vertical else 104,
        dark_color="#0B0D12",
        light_color="#F5EFE4",
        quiet_zone=3,
    )

    vendors = data.get("vendors") or []
    active_vendors = [v for v in vendors if v["total_tokens"] > 0]
    v_bar = (
        '<span style="flex:1;background:#e5e5ea"></span>'
        if (raw_total_tok == 0 or not active_vendors)
        else "".join(
            f'<span style="flex:{v["total_tokens"]};background:{VENDOR_COLORS_DARK.get(v["vendor"], "#8e95a5")}"></span>'
            for v in active_vendors
        )
    )

    v_chips_list: list[str] = []
    for v in active_vendors[:4]:
        v_col = VENDOR_COLORS_DARK.get(v["vendor"], "#8e95a5")
        v_amt = _fmt_usd(v["cost_usd"], compact=True) if lang == "en" else _fmt_cny(v["cost_cny"])
        v_chips_list.append(
            f'<div class="v-chip">'
            f'<span class="v-name"><i class="dot" style="background:{v_col}"></i>{e(v["vendor"])}</span>'
            f'<span class="v-num">{e(_fmt_tok(v["total_tokens"], lang))} · {v["share_pct"]:.1f}% · {e(v_amt)}</span>'
            f"</div>"
        )
    if not v_chips_list:
        v_chips_list.append(
            f'<div class="v-chip"><span class="v-name">{"No active vendor usage" if lang == "en" else "暂无厂商消耗"}</span></div>'
        )
    v_chips_html = "".join(v_chips_list)

    max_models = 6 if is_vertical else 5
    models = (data.get("models") or [])[:max_models]
    m_rows: list[str] = []
    for idx, m in enumerate(models, start=1):
        est_pill = (
            f'<span class="est-tag">{"EST" if lang == "en" else "估算"}</span>'
            if m.get("is_estimated")
            else ""
        )
        p_main = _fmt_usd(m["cost_usd"]) if lang == "en" else _fmt_cny(m["cost_cny"])
        p_sub = _fmt_cny(m["cost_cny"]) if lang == "en" else _fmt_usd(m["cost_usd"])
        m_rows.append(
            f'<div class="m-row">'
            f'<div class="m-left">'
            f'<span class="m-rank">0{idx}</span>'
            f'<div><div class="m-name">{e(m["model"])}{est_pill}</div>'
            f'<div class="m-sub">{e(m["vendor"])} · {e(_fmt_tok(m["total_tokens"], lang))} ({m["share_pct"]:.1f}%)</div></div>'
            f'</div>'
            f'<div class="m-right"><div class="m-price">{e(p_main)}</div><div class="m-sub">{e(p_sub)}</div></div>'
            f"</div>"
        )
    if not m_rows:
        m_rows.append(
            f'<div class="m-empty">{"No model calls recorded in this window." if lang == "en" else "当前统计周期内暂无模型调用记录。"}</div>'
        )

    chart_svg = _build_mini_growth_svg(
        data,
        width=920 if is_vertical else 760,
        height=210 if is_vertical else 172,
        dark=True,
        lang=lang,
    )

    books_equiv = max(1, round(raw_total_tok / 150_000)) if raw_total_tok > 0 else 0
    active_sources = [
        s["label"] + (" [Est.]" if s.get("is_estimated") and lang == "en" else (" [估算]" if s.get("is_estimated") else ""))
        for s in (data.get("sources") or [])
        if s.get("total_tokens", 0) > 0
    ]
    sources_str = " · ".join(active_sources) if active_sources else ("Local Zero-Data Preview" if lang == "en" else "本地零日志待采集")

    if lang == "en":
        card_title = "2026 AI Compute Centurion Ledger"
        tok_label = "CUMULATIVE TOKENS PROCESSED"
        tok_sub = f"{raw_total_tok:,} exact+est tokens · {int(tot['requests']):,} requests · {int(tot['sessions_count']):,} sessions"
        bill_label = "OFFICIAL API LIST EQUIVALENT"
        bill_main = _fmt_usd(cost_usd, compact=False)
        bill_sub = f"{_fmt_cny(cost_cny)} · Prompt Cache {cache_hit:.1f}% (Saved {_fmt_usd(cache_saved_usd, compact=True)})"
        curve_title = "CUMULATIVE MULTI-VENDOR VELOCITY"
        models_title = "FLAGSHIP MODEL LEADERBOARD"
        foot_title = "AUDIT YOUR LOCAL AI ROI IN 10 SECONDS"
        foot_sub = (
            f"≈ {books_equiv:,} classic novels processed · Zero-diff verified · Sources: {sources_str}"
            if books_equiv > 0
            else f"100% local read-only audit · Zero cloud upload · Sources: {sources_str}"
        )
    else:
        card_title = "2026 AI 算力百夫长年度总账单"
        tok_label = "累计吞吐总算力 (TOKENS)"
        est_note = f"（含估算 {format_zh_tokens(est_tok, short=True)}）" if est_tok > 0 else ""
        tok_sub = f"{raw_total_tok:,} Tokens{est_note} · {int(tot['requests']):,} 次请求 · {int(tot['sessions_count']):,} 个会话"
        bill_label = "官方 API 标价等效账单"
        bill_main = _fmt_cny(cost_cny)
        bill_sub = f"折合 {_fmt_usd(cost_usd)} · 缓存命中 {cache_hit:.1f}%（省下 {_fmt_cny(cache_saved_cny)}）"
        curve_title = "跨三大厂算力累计生长曲线"
        models_title = "主力旗舰模型账单排行"
        foot_title = "扫码 10 秒测算你的 2026 AI 订阅回本倍率"
        foot_sub = (
            f"相当于读完 {books_equiv:,} 部百万字长篇巨著 · 四桶硬核平账 0 差额 · 来源: {sources_str}"
            if books_equiv > 0
            else f"100% 纯本地只读解析 · 零第三方依赖 · 来源: {sources_str}"
        )

    hero_tok = _fmt_tok(raw_total_tok, lang)
    grid_css = (
        "grid-template-columns: 1fr; gap: 20px;"
        if is_vertical
        else "grid-template-columns: 1.08fr 0.92fr; gap: 24px;"
    )
    pad_css = "44px 48px 38px" if is_vertical else "36px 46px 32px"
    hero_size = "68px" if is_vertical else "60px"

    doc = f"""<!doctype html>
<html lang="{ 'en' if lang == 'en' else 'zh-CN' }">
<head>
<meta charset="utf-8">
<title>AI Token Ledger · {e(card_title)}</title>
<style>
* {{ box-sizing: border-box; margin: 0; padding: 0; }}
html, body {{
  width: {width}px;
  height: {height}px;
  overflow: hidden;
  background: #0B0D12;
  color: #F3F4F8;
  font-family: "Source Han Sans SC", "思源黑体", "PingFang SC", -apple-system, BlinkMacSystemFont, "SF Pro Display", "Helvetica Neue", sans-serif;
  -webkit-font-smoothing: antialiased;
  font-variant-numeric: tabular-nums;
}}
.canvas-card {{
  position: relative;
  width: {width}px;
  height: {height}px;
  padding: {pad_css};
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  background:
    radial-gradient(980px 460px at 88% -8%, rgba(214, 180, 124, 0.17), transparent 64%),
    radial-gradient(760px 440px at 8% 108%, rgba(59, 130, 246, 0.10), transparent 62%),
    linear-gradient(165deg, #0E1118 0%, #090B10 100%);
}}
.frame-border {{
  position: absolute;
  inset: 16px;
  border-radius: 24px;
  border: 1px solid rgba(214, 180, 124, 0.26);
  pointer-events: none;
}}
.top-row {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20px;
}}
.brand-left {{
  display: flex;
  align-items: center;
  gap: 16px;
}}
.chip-svg {{
  width: 46px;
  height: 34px;
  border-radius: 7px;
  background: linear-gradient(135deg, #E8CFA0 0%, #B08D55 52%, #F1DCBA 100%);
  border: 1px solid rgba(255,255,255,0.35);
  position: relative;
  box-shadow: 0 4px 14px rgba(214, 180, 124, 0.22);
}}
.chip-svg::before {{
  content: "";
  position: absolute;
  inset: 7px 11px;
  border: 1px solid rgba(11, 13, 18, 0.36);
  border-radius: 3px;
}}
.eyebrow {{
  font-size: 12px;
  font-weight: 700;
  letter-spacing: 0.18em;
  color: #D6B47C;
  text-transform: uppercase;
}}
.title {{
  font-size: 24px;
  font-weight: 700;
  color: #F6F7FB;
  letter-spacing: -0.015em;
  margin-top: 3px;
}}
.tier-badge {{
  text-align: right;
  padding: 8px 18px;
  border-radius: 999px;
  background: linear-gradient(135deg, rgba(214, 180, 124, 0.18), rgba(214, 180, 124, 0.06));
  border: 1px solid rgba(214, 180, 124, 0.48);
}}
.tier-k {{
  display: block;
  font-size: 10.5px;
  font-weight: 700;
  letter-spacing: 0.14em;
  color: #C8A66E;
}}
.tier-v {{
  display: block;
  font-size: 15px;
  font-weight: 800;
  letter-spacing: 0.04em;
  color: #F5E0B7;
  margin-top: 1px;
}}
.hero-band {{
  display: grid;
  grid-template-columns: 1.08fr 0.92fr;
  gap: 24px;
  padding: 18px 24px;
  border-radius: 18px;
  background: rgba(255, 255, 255, 0.028);
  border: 1px solid rgba(255, 255, 255, 0.07);
}}
.metric-k {{
  font-size: 11.5px;
  font-weight: 700;
  letter-spacing: 0.12em;
  color: #939BB0;
  text-transform: uppercase;
}}
.metric-v {{
  font-size: {hero_size};
  line-height: 1.06;
  font-weight: 800;
  letter-spacing: -0.03em;
  color: #FFFFFF;
  margin-top: 6px;
}}
.metric-v.gold {{
  background: linear-gradient(180deg, #F8E7C5 0%, #D4AF72 100%);
  -webkit-background-clip: text;
  -webkit-text-fill-color: transparent;
}}
.metric-sub {{
  font-size: 13px;
  color: #9DA5B8;
  margin-top: 7px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}}
.roi-strip {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 18px;
  padding: 14px 22px;
  border-radius: 16px;
  background: linear-gradient(90deg, rgba(214, 180, 124, 0.16) 0%, rgba(214, 180, 124, 0.05) 100%);
  border: 1px solid rgba(214, 180, 124, 0.42);
}}
.roi-headline {{
  font-size: 22px;
  font-weight: 800;
  color: #F6DFB4;
  letter-spacing: -0.015em;
}}
.roi-subline {{
  font-size: 13px;
  color: #C7CEDD;
  margin-top: 3px;
}}
.roi-stamp {{
  flex: none;
  padding: 8px 16px;
  border-radius: 10px;
  border: 1.5px solid #E2C187;
  color: #F8E5C0;
  font-size: 14px;
  font-weight: 800;
  letter-spacing: 0.08em;
  text-transform: uppercase;
  background: rgba(11, 13, 18, 0.55);
}}
.mid-grid {{
  display: grid;
  {grid_css}
  flex: 1;
  min-height: 0;
  align-items: stretch;
}}
.panel {{
  background: rgba(255, 255, 255, 0.025);
  border: 1px solid rgba(255, 255, 255, 0.07);
  border-radius: 18px;
  padding: 16px 20px;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
}}
.panel-h {{
  font-size: 12px;
  font-weight: 700;
  letter-spacing: 0.12em;
  color: #C8A974;
  text-transform: uppercase;
  margin-bottom: 8px;
}}
.v-bar {{
  display: flex;
  height: 8px;
  border-radius: 99px;
  overflow: hidden;
  gap: 2px;
  background: rgba(255,255,255,0.08);
  margin: 8px 0 10px;
}}
.v-chips {{
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 7px 14px;
}}
.v-chip {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  font-size: 12.5px;
  color: #D5DBE7;
}}
.v-name {{ font-weight: 700; display: inline-flex; align-items: center; gap: 6px; }}
.v-num {{ color: #9BA3B5; font-size: 12px; }}
.dot {{ display: inline-block; width: 8px; height: 8px; border-radius: 50%; }}
.m-list {{
  display: flex;
  flex-direction: column;
  gap: 8px;
  flex: 1;
  justify-content: center;
}}
.m-row {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding-bottom: 7px;
  border-bottom: 1px solid rgba(255,255,255,0.06);
}}
.m-row:last-child {{ border-bottom: 0; padding-bottom: 0; }}
.m-left {{ display: flex; align-items: center; gap: 11px; min-width: 0; }}
.m-rank {{
  font-size: 11.5px;
  font-weight: 700;
  color: #D6B47C;
  background: rgba(214, 180, 124, 0.12);
  padding: 3px 7px;
  border-radius: 6px;
}}
.m-name {{
  font-size: 14.5px;
  font-weight: 700;
  color: #F3F5FA;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}}
.est-tag {{
  display: inline-block;
  margin-left: 6px;
  padding: 1px 6px;
  font-size: 10px;
  border-radius: 4px;
  color: #E2C187;
  border: 1px solid rgba(226, 193, 135, 0.4);
  vertical-align: 1px;
}}
.m-sub {{ font-size: 11.5px; color: #8F97AA; margin-top: 1px; }}
.m-right {{ text-align: right; flex: none; }}
.m-price {{ font-size: 14.5px; font-weight: 700; color: #F5DFB5; }}
.m-empty {{ color: #8F97AA; font-size: 13px; padding: 16px 0; }}
.footer-bar {{
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20px;
  padding-top: 6px;
}}
.foot-left {{ min-width: 0; }}
.foot-cta {{
  font-size: 13px;
  font-weight: 800;
  letter-spacing: 0.08em;
  color: #E6C78F;
  text-transform: uppercase;
}}
.foot-repo {{
  font-size: 20px;
  font-weight: 800;
  color: #FFFFFF;
  letter-spacing: -0.01em;
  margin-top: 2px;
}}
.foot-meta {{
  font-size: 12px;
  color: #8D95A7;
  margin-top: 3px;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}}
.qr-box {{
  flex: none;
  display: flex;
  align-items: center;
  gap: 12px;
}}
</style>
</head>
<body>
<div class="canvas-card">
  <div class="frame-border"></div>

  <div class="top-row">
    <div class="brand-left">
      <div class="chip-svg"></div>
      <div>
        <div class="eyebrow">AI TOKEN LEDGER · OBSIDIAN CENTURION</div>
        <div class="title">{e(card_title)}</div>
      </div>
    </div>
    <div class="tier-badge">
      <span class="tier-k">{e(tier_code)}</span>
      <span class="tier-v">{e(tier_title)}</span>
    </div>
  </div>

  <div class="hero-band">
    <div>
      <div class="metric-k">{e(tok_label)}</div>
      <div class="metric-v">{e(hero_tok)}</div>
      <div class="metric-sub">{e(tok_sub)}</div>
    </div>
    <div>
      <div class="metric-k">{e(bill_label)}</div>
      <div class="metric-v gold">{e(bill_main)}</div>
      <div class="metric-sub">{e(bill_sub)}</div>
    </div>
  </div>

  <div class="roi-strip">
    <div>
      <div class="roi-headline">{e(roi["headline"])}</div>
      <div class="roi-subline">{e(roi["subline"])}</div>
    </div>
    <div class="roi-stamp">{e(roi["stamp"])}</div>
  </div>

  <div class="mid-grid">
    <div class="panel">
      <div>
        <div class="panel-h">{e(curve_title)}</div>
        {chart_svg}
      </div>
      <div>
        <div class="v-bar">{v_bar}</div>
        <div class="v-chips">{v_chips_html}</div>
      </div>
    </div>
    <div class="panel">
      <div class="panel-h">{e(models_title)}</div>
      <div class="m-list">{''.join(m_rows)}</div>
    </div>
  </div>

  <div class="footer-bar">
    <div class="foot-left">
      <div class="foot-cta">{e(foot_title)}</div>
      <div class="foot-repo">{e(REPO_SHORT_LABEL)}</div>
      <div class="foot-meta">{e(foot_sub)}</div>
    </div>
    <div class="qr-box">
      {qr_svg}
    </div>
  </div>
</div>
</body>
</html>"""
    return doc, width, height


def _build_receipt_html(
    data: dict[str, Any],
    *,
    lang: str,
    width: int,
    height: int,
    ratio: str,
    sub_monthly_usd: float,
    sub_months: float | None,
) -> tuple[str, int, int]:
    e = html.escape
    tot = data["totals"]
    raw_total_tok = int(tot["total_tokens"])
    cost_usd = float(tot["cost_usd"])
    cost_cny = float(tot["cost_cny"])
    cache_hit = float(tot.get("cache_hit_rate_pct") or 0.0)
    cache_saved_usd = float(tot.get("cache_saved_usd") or 0.0)
    cache_saved_cny = float(tot.get("cache_saved_cny") or 0.0)
    gross_usd = cost_usd + cache_saved_usd
    gross_cny = cost_cny + cache_saved_cny

    tier_code, tier_title = compute_tier_badge(raw_total_tok, lang)
    roi = compute_roi_summary(data, lang=lang, sub_monthly_usd=sub_monthly_usd, sub_months=sub_months)

    is_wide = ratio != "3:4"
    qr_svg = build_qr_svg(
        REPO_QR_URL,
        pixel_size=112 if not is_wide else 94,
        dark_color="#18191C",
        light_color="#F6F3EA",
        quiet_zone=2,
        border_radius_pct=0,
    )

    # Zigzag serrated edges SVG
    teeth_count = 44 if not is_wide else 62
    tooth_w = 100.0 / teeth_count
    top_pts = ["0,10"]
    bot_pts = ["0,0"]
    for i in range(teeth_count):
        x_mid = (i + 0.5) * tooth_w
        x_end = (i + 1.0) * tooth_w
        top_pts.append(f"{x_mid:.2f},0")
        top_pts.append(f"{x_end:.2f},10")
        bot_pts.append(f"{x_mid:.2f},10")
        bot_pts.append(f"{x_end:.2f},0")
    top_teeth_svg = (
        f'<svg viewBox="0 0 100 10" preserveAspectRatio="none" width="100%" height="14" style="display:block">'
        f'<polygon points="{" ".join(top_pts)}" fill="#F6F3EA"/></svg>'
    )
    bot_teeth_svg = (
        f'<svg viewBox="0 0 100 10" preserveAspectRatio="none" width="100%" height="14" style="display:block">'
        f'<polygon points="{" ".join(bot_pts)}" fill="#F6F3EA"/></svg>'
    )

    models = (data.get("models") or [])[: (5 if is_wide else 6)]
    item_rows: list[str] = []
    for idx, m in enumerate(models, start=1):
        amt = _fmt_usd(m["cost_usd"]) if lang == "en" else _fmt_cny(m["cost_cny"])
        est_mark = " [EST]" if (m.get("is_estimated") and lang == "en") else (" [估]" if m.get("is_estimated") else "")
        item_rows.append(
            f'<div class="r-item">'
            f'<div class="r-item-top"><span>{idx:02d} {e(m["model"])}{e(est_mark)}</span><span>{e(amt)}</span></div>'
            f'<div class="r-item-sub"><span>{e(m["vendor"])} · {m["requests"]:,} reqs</span>'
            f'<span>{e(_fmt_tok(m["total_tokens"], lang))} ({m["share_pct"]:.1f}%)</span></div>'
            f"</div>"
        )
    if not item_rows:
        item_rows.append(
            f'<div class="r-item"><div class="r-item-top"><span>{"00 NO ITEMS RECORDED" if lang == "en" else "00 暂无模型消耗明细"}</span><span>$0.00</span></div></div>'
        )

    books_cnt = max(1, round(raw_total_tok / 150_000)) if raw_total_tok > 0 else 0
    asst_months = round(max(0.1, raw_total_tok / 100_000_000.0), 1) if raw_total_tok > 0 else 0.0
    coffee_cups = max(1, round(cost_usd / 5.5)) if cost_usd > 0 else 0
    gen_ts = str(data.get("generated_at") or "")[:19].replace("T", " ")

    # Synthetic decorative barcode bars
    bars_svg_parts = []
    bx = 0
    for ch_i, ch in enumerate("SYMHOST-2026-AI-LEDGER-00"):
        w_bar = 2 if (ord(ch) + ch_i) % 3 == 0 else (4 if (ord(ch) + ch_i) % 2 == 0 else 1.5)
        bars_svg_parts.append(f'<rect x="{bx}" y="0" width="{w_bar}" height="30" fill="#18191C"/>')
        bx += w_bar + (2 if ch_i % 2 == 0 else 3.5)
    barcode_svg = f'<svg viewBox="0 0 {bx} 30" width="240" height="28">{"".join(bars_svg_parts)}</svg>'

    if lang == "en":
        store_name = "SYMHOST SILICON SUPERMARKET"
        store_sub = "AI TOKEN LEDGER · TERMINAL #2026 · ZERO-DIFF VERIFIED"
        col_hdr = ("QTY / FLAGSHIP MODEL", "OFFICIAL API")
        gross_lbl = "UNCACHED LIST SUBTOTAL"
        gross_val = _fmt_usd(gross_usd)
        disc_lbl = f"PROMPT CACHE SAVED ({cache_hit:.1f}% HIT)"
        disc_val = f"-{_fmt_usd(cache_saved_usd)}"
        net_lbl = "TOTAL API EQUIVALENT"
        net_val = _fmt_usd(cost_usd)
        net_sub = f"CNY EQUIV {_fmt_cny(cost_cny)} · TOTAL {format_en_tokens(raw_total_tok)} ({raw_total_tok:,} TOKENS)"
        eq_hdr = "PURCHASING POWER & WORKLOAD EQUIVALENCY"
        eq_lines = [
            ("CLASSIC NOVELS READ", f"≈ {books_cnt:,} volumes"),
            ("24/7 SENIOR ENGINEER", f"≈ {asst_months:g} months full-time"),
            ("POUR-OVER GEISHA COFFEE", f"≈ {coffee_cups:,} cups"),
        ]
        scan_cta = "SCAN TO PRINT YOUR 2026 AI RECEIPT"
    else:
        store_name = "SYMHOST 硅基算力自助大卖场"
        store_sub = "AI TOKEN LEDGER · #2026 号收银台 · 四桶平账差额 0"
        col_hdr = ("序号 / 主力调用模型", "官方 API 折算")
        gross_lbl = "无缓存原价合计 (GROSS)"
        gross_val = _fmt_cny(gross_cny)
        disc_lbl = f"Prompt Cache 省钱暴击 ({cache_hit:.1f}%)"
        disc_val = f"-{_fmt_cny(cache_saved_cny)}"
        net_lbl = "官方 API 等效实算总额"
        net_val = _fmt_cny(cost_cny)
        net_sub = f"折合 {_fmt_usd(cost_usd)} · 总吞吐 {format_zh_tokens(raw_total_tok, short=True)} ({raw_total_tok:,} Tokens)"
        eq_hdr = "等效生产力与购买力换算"
        eq_lines = [
            ("相当于一口气读完长篇名著", f"约 {books_cnt:,} 部"),
            ("相当于雇佣全职高级助理", f"连续工作 {asst_months:g} 个月"),
            ("相当于精品手冲咖啡", f"约 {coffee_cups:,} 杯"),
        ]
        scan_cta = "扫码一键打印你的 2026 赛博算力小票"

    eq_html = "".join(
        f'<div class="eq-row"><span>{e(k)}</span><strong>{e(v)}</strong></div>' for k, v in eq_lines
    )

    paper_w = "1460px" if is_wide else "936px"
    body_grid = (
        "display:grid; grid-template-columns: 1.05fr 0.95fr; gap: 34px; align-items: start;"
        if is_wide
        else "display:flex; flex-direction:column; gap: 16px;"
    )

    doc = f"""<!doctype html>
<html lang="{ 'en' if lang == 'en' else 'zh-CN' }">
<head>
<meta charset="utf-8">
<title>AI Token Ledger · Cyber Thermal Receipt</title>
<style>
* {{ box-sizing: border-box; margin: 0; padding: 0; }}
html, body {{
  width: {width}px;
  height: {height}px;
  overflow: hidden;
  background: radial-gradient(circle at 50% 20%, #22252E 0%, #121419 100%);
  display: flex;
  align-items: center;
  justify-content: center;
  font-family: "JetBrains Mono", "SF Mono", "Menlo", "Source Han Sans SC", "思源黑体", "PingFang SC", monospace;
  -webkit-font-smoothing: antialiased;
  font-variant-numeric: tabular-nums;
}}
.ticket-wrap {{
  width: {paper_w};
  filter: drop-shadow(0 24px 48px rgba(0, 0, 0, 0.55));
}}
.paper {{
  background: #F6F3EA;
  color: #18191C;
  padding: { '22px 38px 20px' if is_wide else '28px 46px 26px' };
  position: relative;
}}
.hdr {{
  text-align: center;
  padding-bottom: 14px;
  border-bottom: 2px dashed #2B2D33;
}}
.store-title {{
  font-size: { '26px' if is_wide else '30px' };
  font-weight: 900;
  letter-spacing: 0.04em;
}}
.store-sub {{
  font-size: 12.5px;
  color: #52555E;
  margin-top: 4px;
  letter-spacing: 0.05em;
}}
.meta-line {{
  display: flex;
  justify-content: space-between;
  font-size: 12px;
  color: #4A4D57;
  margin-top: 8px;
}}
.receipt-body {{
  margin-top: 16px;
  {body_grid}
}}
.col-hdr {{
  display: flex;
  justify-content: space-between;
  font-size: 12px;
  font-weight: 800;
  color: #52555E;
  padding-bottom: 8px;
  border-bottom: 1px dashed #9A9890;
}}
.r-item {{
  padding: 9px 0;
  border-bottom: 1px dotted #C4C1B6;
}}
.r-item-top {{
  display: flex;
  justify-content: space-between;
  font-size: 15.5px;
  font-weight: 800;
}}
.r-item-sub {{
  display: flex;
  justify-content: space-between;
  font-size: 12px;
  color: #5C5F68;
  margin-top: 2px;
}}
.totals-block {{
  padding-top: 10px;
  border-top: 2px dashed #2B2D33;
}}
.t-line {{
  display: flex;
  justify-content: space-between;
  font-size: 14px;
  margin-bottom: 6px;
  color: #3A3D45;
}}
.t-line.discount {{
  color: #B84A27;
  font-weight: 800;
}}
.t-grand {{
  display: flex;
  justify-content: space-between;
  align-items: baseline;
  font-size: { '26px' if is_wide else '30px' };
  font-weight: 900;
  padding-top: 8px;
  margin-top: 6px;
  border-top: 2px solid #18191C;
}}
.t-sub {{
  font-size: 12px;
  color: #52555E;
  margin-top: 4px;
  text-align: right;
}}
.stamp-box {{
  margin-top: 14px;
  padding: 13px 16px;
  border: 2.5px solid #B84A27;
  border-radius: 6px;
  background: rgba(184, 74, 39, 0.05);
  position: relative;
}}
.stamp-top {{
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 10px;
}}
.stamp-tier {{
  font-size: 12px;
  font-weight: 900;
  color: #FFFFFF;
  background: #B84A27;
  padding: 2px 8px;
  letter-spacing: 0.06em;
}}
.stamp-code {{
  font-size: 11.5px;
  font-weight: 800;
  color: #B84A27;
}}
.stamp-roi {{
  font-size: 19px;
  font-weight: 900;
  color: #B84A27;
  margin-top: 7px;
  letter-spacing: -0.01em;
}}
.stamp-sub {{
  font-size: 12px;
  color: #45332E;
  margin-top: 3px;
}}
.eq-box {{
  margin-top: 14px;
  padding: 12px 14px;
  background: rgba(24, 25, 28, 0.045);
  border-radius: 6px;
}}
.eq-title {{
  font-size: 11.5px;
  font-weight: 800;
  color: #4A4D57;
  letter-spacing: 0.06em;
  margin-bottom: 7px;
}}
.eq-row {{
  display: flex;
  justify-content: space-between;
  font-size: 13px;
  padding: 3px 0;
}}
.foot {{
  margin-top: 16px;
  padding-top: 14px;
  border-top: 2px dashed #2B2D33;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 18px;
}}
.foot-info {{ flex: 1; }}
.foot-cta {{
  font-size: 12.5px;
  font-weight: 900;
  color: #B84A27;
  letter-spacing: 0.05em;
}}
.foot-url {{
  font-size: 19px;
  font-weight: 900;
  color: #18191C;
  margin: 3px 0 8px;
}}
</style>
</head>
<body>
<div class="ticket-wrap">
  {top_teeth_svg}
  <div class="paper">
    <div class="hdr">
      <div class="store-title">{e(store_name)}</div>
      <div class="store-sub">{e(store_sub)}</div>
      <div class="meta-line">
        <span>DATE: {e(gen_ts)}</span>
        <span>PERIOD: {e(str(data.get("period") or "ALL").upper())}</span>
        <span>FX: {e(data["exchange_rate"]["currency_pair"])}</span>
      </div>
    </div>

    <div class="receipt-body">
      <div>
        <div class="col-hdr"><span>{e(col_hdr[0])}</span><span>{e(col_hdr[1])}</span></div>
        {''.join(item_rows)}
      </div>

      <div>
        <div class="totals-block">
          <div class="t-line"><span>{e(gross_lbl)}</span><span>{e(gross_val)}</span></div>
          <div class="t-line discount"><span>{e(disc_lbl)}</span><span>{e(disc_val)}</span></div>
          <div class="t-grand"><span>{e(net_lbl)}</span><span>{e(net_val)}</span></div>
          <div class="t-sub">{e(net_sub)}</div>
        </div>

        <div class="stamp-box">
          <div class="stamp-top">
            <span class="stamp-tier">{e(tier_title)}</span>
            <span class="stamp-code">{e(tier_code)}</span>
          </div>
          <div class="stamp-roi">{e(roi["headline"])}</div>
          <div class="stamp-sub">{e(roi["subline"])}</div>
        </div>

        <div class="eq-box">
          <div class="eq-title">{e(eq_hdr)}</div>
          {eq_html}
        </div>
      </div>
    </div>

    <div class="foot">
      <div class="foot-info">
        <div class="foot-cta">{e(scan_cta)}</div>
        <div class="foot-url">{e(REPO_SHORT_LABEL)}</div>
        {barcode_svg}
      </div>
      <div>{qr_svg}</div>
    </div>
  </div>
  {bot_teeth_svg}
</div>
</body>
</html>"""
    return doc, width, height


def build_card_html(
    report: dict[str, Any],
    *,
    privacy: bool = True,
    top_models: int = 6,
    style: str = "blackgold",
    lang: str = "zh",
    ratio: str | None = None,
    sub_monthly_usd: float = 200.0,
    sub_months: float | None = None,
) -> tuple[str, int]:
    """Build standalone HTML card and return (html_string, height_px)."""
    html_doc, _, height = build_card_document(
        report,
        privacy=privacy,
        style=style,
        lang=lang,
        ratio=ratio,
        sub_monthly_usd=sub_monthly_usd,
        sub_months=sub_months,
    )
    return html_doc, height


def build_card_document(
    report: dict[str, Any],
    *,
    privacy: bool = True,
    style: str = "blackgold",
    lang: str = "zh",
    ratio: str | None = None,
    sub_monthly_usd: float = 200.0,
    sub_months: float | None = None,
) -> tuple[str, int, int]:
    """Build standalone shareable HTML card and return (html_string, width_px, height_px)."""
    data = apply_privacy_mask(report) if privacy else report
    norm_style = (style or "blackgold").strip().lower()
    norm_lang = "en" if (lang or "zh").strip().lower().startswith("en") else "zh"
    width, height, eff_ratio = _resolve_dimensions(norm_style, ratio)

    if norm_style == "receipt":
        return _build_receipt_html(
            data,
            lang=norm_lang,
            width=width,
            height=height,
            ratio=eff_ratio,
            sub_monthly_usd=sub_monthly_usd,
            sub_months=sub_months,
        )
    return _build_blackgold_html(
        data,
        lang=norm_lang,
        width=width,
        height=height,
        ratio=eff_ratio,
        sub_monthly_usd=sub_monthly_usd,
        sub_months=sub_months,
    )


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
    style: str = "blackgold",
    lang: str = "zh",
    ratio: str | None = None,
    sub_monthly_usd: float = 200.0,
    sub_months: float | None = None,
    chrome_bin: str | None = None,
    html_only: bool = False,
) -> dict[str, Any]:
    """Render report to a compact 2x/4x Retina social card PNG via isolated headless Chrome."""
    target = Path(out_path).expanduser().resolve()
    target.parent.mkdir(parents=True, exist_ok=True)

    html_str, card_w, card_h = build_card_document(
        report,
        privacy=privacy,
        style=style,
        lang=lang,
        ratio=ratio,
        sub_monthly_usd=sub_monthly_usd,
        sub_months=sub_months,
    )
    html_path = target if target.suffix.lower() == ".html" else target.with_suffix(".html")
    html_path.write_text(html_str, encoding="utf-8")

    if html_only or target.suffix.lower() == ".html":
        return {
            "mode": "html",
            "html_path": str(html_path),
            "png_path": None,
            "width_px": card_w,
            "height_px": card_h,
        }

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
            f"--window-size={card_w},{card_h}",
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
        "width_px": card_w * eff_scale,
        "height_px": card_h * eff_scale,
    }
