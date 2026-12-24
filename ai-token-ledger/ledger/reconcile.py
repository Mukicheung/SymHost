"""Multi-source aggregation, cross-gateway session_id deduplication, and reconciliation."""
from __future__ import annotations

import copy
import datetime as dt
from decimal import Decimal
from pathlib import Path
from typing import Any, Sequence

from collectors import CollectorResult, DEFAULT_TZ
from collectors.antigravity import collect_antigravity
from collectors.claude_code import collect_claude_code
from collectors.codex_cli import collect_codex_cli
from collectors.cursor_windsurf import collect_cursor_windsurf
from collectors.ssh_fleet import collect_remote_hosts, load_hosts_config
from collectors.sub2api_pg import collect_sub2api_pg
from collectors.web_exports import collect_web_exports
from ledger.demo_data import build_demo_results
from ledger.pricing import MILLION, PricingEngine

SOURCE_LABELS = {
    "antigravity": "Google Antigravity",
    "claude_code": "Claude Code",
    "codex_cli": "OpenAI Codex CLI",
    "cursor_ide": "Cursor / Windsurf",
    "web_chat_import": "Web Chat Export",
    "sub2api_pg": "Sub2API Gateway",
}

OPTIONAL_SOURCES = ("sub2api_pg", "cursor_ide", "web_chat_import")

VENDOR_ORDER = ("Anthropic", "Google", "OpenAI", "Open-Source", "Other")


class ReconciliationError(AssertionError):
    """Raised when any token conservation or gateway zero-overlap invariant fails."""


def resolve_period(
    period: str,
    *,
    now: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
) -> tuple[dt.datetime | None, dt.datetime | None, str]:
    """Return (start_dt, end_dt, human_label) for a period spec."""
    ref = (now or dt.datetime.now(tz)).astimezone(tz)
    today_start = ref.replace(hour=0, minute=0, second=0, microsecond=0)
    p = (period or "today").strip().lower()

    if p == "all":
        return None, None, "全周期累计"
    if p == "today":
        return today_start, ref, f"今日 ({today_start:%Y-%m-%d})"
    if p == "yesterday":
        y_start = today_start - dt.timedelta(days=1)
        return y_start, today_start, f"昨日 ({y_start:%Y-%m-%d})"
    if p == "ytd":
        y0 = today_start.replace(month=1, day=1)
        return y0, ref, f"{y0.year} 年度累计"
    if p.endswith("d") and p[:-1].isdigit():
        days = max(1, int(p[:-1]))
        s = today_start - dt.timedelta(days=days - 1)
        return s, ref, f"近 {days} 天 ({s:%Y-%m-%d} 至 {today_start:%Y-%m-%d})"
    if ".." in p:
        left, right = p.split("..", 1)
        d0 = dt.date.fromisoformat(left.strip())
        d1 = dt.date.fromisoformat(right.strip())
        s = dt.datetime.combine(d0, dt.time.min, tzinfo=tz)
        e = dt.datetime.combine(d1 + dt.timedelta(days=1), dt.time.min, tzinfo=tz)
        return s, e, f"{d0.isoformat()} 至 {d1.isoformat()}"
    d = dt.date.fromisoformat(p)
    s = dt.datetime.combine(d, dt.time.min, tzinfo=tz)
    e = s + dt.timedelta(days=1)
    return s, e, d.isoformat()


def format_zh_tokens(n: int, *, short: bool = True) -> str:
    abs_n = abs(int(n))
    units = [
        (100_000_000, "亿"),
        (10_000_000, "千万"),
        (1_000_000, "百万"),
        (10_000, "万"),
    ]
    for size, label in units:
        if abs_n >= size:
            val = n / size
            if abs(val) >= 100 or float(val).is_integer():
                s = f"{val:,.0f} {label}"
            elif abs(val) >= 10:
                s = f"{val:,.1f} {label}"
            else:
                s = f"{val:,.2f} {label}"
            return s if short else f"{s} ({n:,})"
    return f"{n:,}"


def format_en_tokens(n: int) -> str:
    abs_n = abs(int(n))
    if abs_n >= 1_000_000_000:
        val = n / 1_000_000_000.0
        return f"{val:,.1f}B" if abs(val) >= 100 else f"{val:,.2f}B"
    if abs_n >= 1_000_000:
        val = n / 1_000_000.0
        return f"{val:,.0f}M" if abs(val) >= 100 else f"{val:,.1f}M"
    if abs_n >= 1_000:
        val = n / 1_000.0
        return f"{val:,.0f}K" if abs(val) >= 100 else f"{val:,.1f}K"
    return f"{int(n):,}"


def _round_usd(d: Decimal) -> float:
    return float(round(d, 4))


def _round_cny(d: Decimal, rate: Decimal) -> float:
    return float(round(d * rate, 2))


def _new_source_entry(src_key: str, src_label: str, available: bool = False) -> dict[str, Any]:
    return {
        "source": src_key,
        "label": src_label,
        "available": available,
        "input_tokens": 0,
        "output_tokens": 0,
        "cache_write_tokens": 0,
        "cache_write_5m_tokens": 0,
        "cache_write_1h_tokens": 0,
        "cache_read_tokens": 0,
        "total_tokens": 0,
        "exact_tokens": 0,
        "estimated_tokens": 0,
        "is_estimated": False,
        "requests": 0,
        "sessions_count": 0,
        "skipped_gateway_sessions": 0,
        "deduplicated_records": 0,
        "files_scanned": 0,
        "cost_usd_dec": Decimal("0"),
    }


def aggregate_results(
    results: list[CollectorResult],
    pricing: PricingEngine,
    *,
    period: str = "all",
    period_label: str = "全周期累计",
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    host_statuses: list[dict[str, Any]] | None = None,
    generated_at: dt.datetime | None = None,
    is_demo: bool = False,
) -> dict[str, Any]:
    """Aggregate collector outputs, price every event, and enforce hard reconciliation."""
    rate = pricing.usd_to_cny
    now_iso = (generated_at or dt.datetime.now(DEFAULT_TZ)).isoformat()

    gateway_sessions: set[str] = set()
    local_cli_sessions: set[str] = set()
    for cr in results:
        if cr.source == "sub2api_pg":
            gateway_sessions |= cr.gateway_sessions
        elif cr.source in ("claude_code", "codex_cli"):
            local_cli_sessions |= cr.counted_sessions

    overlap_sessions = sorted(local_cli_sessions & gateway_sessions)

    tot_in = 0
    tot_out = 0
    tot_cw5 = 0
    tot_cw1 = 0
    tot_cr = 0
    tot_exact = 0
    tot_estimated = 0
    tot_reqs = 0
    cache_saved_dec = Decimal("0")

    g_cost = {
        "input": Decimal("0"),
        "output": Decimal("0"),
        "cache_write": Decimal("0"),
        "cache_read": Decimal("0"),
        "total": Decimal("0"),
    }

    source_map: dict[str, dict[str, Any]] = {
        src_key: _new_source_entry(src_key, src_label, False)
        for src_key, src_label in SOURCE_LABELS.items()
    }

    vendor_map: dict[str, dict[str, Any]] = {
        v: {
            "vendor": v,
            "input_tokens": 0,
            "output_tokens": 0,
            "cache_write_tokens": 0,
            "cache_read_tokens": 0,
            "total_tokens": 0,
            "requests": 0,
            "cost_usd_dec": Decimal("0"),
        }
        for v in VENDOR_ORDER
    }

    model_map: dict[str, dict[str, Any]] = {}
    daily_map: dict[str, dict[str, Any]] = {}
    monthly_map: dict[str, dict[str, Any]] = {}
    workspace_map: dict[str, dict[str, Any]] = {}
    host_map: dict[str, dict[str, Any]] = {}
    unpriced_models: set[str] = set()

    source_session_sets: dict[str, set[str]] = {k: set() for k in SOURCE_LABELS}

    for cr in results:
        sm = source_map.setdefault(
            cr.source,
            _new_source_entry(cr.source, SOURCE_LABELS.get(cr.source, cr.source), cr.available),
        )
        sm["available"] = sm["available"] or cr.available
        sm["skipped_gateway_sessions"] += cr.skipped_gateway_sessions
        sm["deduplicated_records"] += cr.deduplicated_records
        sm["files_scanned"] += cr.files_scanned
        source_session_sets.setdefault(cr.source, set()).update(cr.counted_sessions)

        for ev in cr.events:
            ev_tot = ev.total_tokens
            if ev_tot <= 0:
                continue

            m_rate, b_cost = pricing.price_tokens(
                ev.model,
                input_tokens=ev.input_tokens,
                output_tokens=ev.output_tokens,
                cache_write_5m_tokens=ev.cache_write_5m_tokens,
                cache_write_1h_tokens=ev.cache_write_1h_tokens,
                cache_read_tokens=ev.cache_read_tokens,
                deployment=ev.deployment,
            )
            if not m_rate.priced:
                unpriced_models.add(ev.model)

            if ev.cache_read_tokens > 0 and m_rate.input_per_1m > m_rate.cache_read_per_1m:
                cache_saved_dec += (
                    Decimal(ev.cache_read_tokens)
                    * (m_rate.input_per_1m - m_rate.cache_read_per_1m)
                    / MILLION
                )

            vendor = m_rate.vendor if m_rate.vendor in vendor_map else "Other"
            cw = ev.cache_write_tokens

            tot_in += ev.input_tokens
            tot_out += ev.output_tokens
            tot_cw5 += ev.cache_write_5m_tokens
            tot_cw1 += ev.cache_write_1h_tokens
            tot_cr += ev.cache_read_tokens
            if ev.is_estimated:
                tot_estimated += ev_tot
                sm["estimated_tokens"] += ev_tot
            else:
                tot_exact += ev_tot
                sm["exact_tokens"] += ev_tot
            tot_reqs += ev.requests
            for bk in ("input", "output", "cache_write", "cache_read", "total"):
                g_cost[bk] += b_cost[bk]

            sm["input_tokens"] += ev.input_tokens
            sm["output_tokens"] += ev.output_tokens
            sm["cache_write_tokens"] += cw
            sm["cache_write_5m_tokens"] += ev.cache_write_5m_tokens
            sm["cache_write_1h_tokens"] += ev.cache_write_1h_tokens
            sm["cache_read_tokens"] += ev.cache_read_tokens
            sm["total_tokens"] += ev_tot
            sm["requests"] += ev.requests
            sm["cost_usd_dec"] += b_cost["total"]

            vm = vendor_map[vendor]
            vm["input_tokens"] += ev.input_tokens
            vm["output_tokens"] += ev.output_tokens
            vm["cache_write_tokens"] += cw
            vm["cache_read_tokens"] += ev.cache_read_tokens
            vm["total_tokens"] += ev_tot
            vm["requests"] += ev.requests
            vm["cost_usd_dec"] += b_cost["total"]

            mm = model_map.setdefault(
                ev.model,
                {
                    "model": ev.model,
                    "vendor": vendor,
                    "family": m_rate.family,
                    "matched_pricing_key": m_rate.matched_key,
                    "deployment": ev.deployment,
                    "input_tokens": 0,
                    "output_tokens": 0,
                    "cache_write_tokens": 0,
                    "cache_read_tokens": 0,
                    "total_tokens": 0,
                    "estimated_tokens": 0,
                    "requests": 0,
                    "cost_usd_dec": Decimal("0"),
                },
            )
            mm["input_tokens"] += ev.input_tokens
            mm["output_tokens"] += ev.output_tokens
            mm["cache_write_tokens"] += cw
            mm["cache_read_tokens"] += ev.cache_read_tokens
            mm["total_tokens"] += ev_tot
            if ev.is_estimated:
                mm["estimated_tokens"] += ev_tot
            mm["requests"] += ev.requests
            mm["cost_usd_dec"] += b_cost["total"]

            day_key = ev.day
            month_key = day_key[:7]
            for t_map, t_key in ((daily_map, day_key), (monthly_map, month_key)):
                bucket = t_map.setdefault(
                    t_key,
                    {
                        "period": t_key,
                        "input_tokens": 0,
                        "output_tokens": 0,
                        "cache_write_tokens": 0,
                        "cache_read_tokens": 0,
                        "total_tokens": 0,
                        "requests": 0,
                        "cost_usd_dec": Decimal("0"),
                        "vendors": {v: 0 for v in VENDOR_ORDER},
                        "vendor_cost_usd_dec": {v: Decimal("0") for v in VENDOR_ORDER},
                    },
                )
                bucket["input_tokens"] += ev.input_tokens
                bucket["output_tokens"] += ev.output_tokens
                bucket["cache_write_tokens"] += cw
                bucket["cache_read_tokens"] += ev.cache_read_tokens
                bucket["total_tokens"] += ev_tot
                bucket["requests"] += ev.requests
                bucket["cost_usd_dec"] += b_cost["total"]
                bucket["vendors"][vendor] += ev_tot
                bucket["vendor_cost_usd_dec"][vendor] += b_cost["total"]

            proj_key = (ev.project or "").strip()
            if proj_key:
                wm = workspace_map.setdefault(
                    proj_key,
                    {"workspace": proj_key, "total_tokens": 0, "requests": 0, "cost_usd_dec": Decimal("0")},
                )
                wm["total_tokens"] += ev_tot
                wm["requests"] += ev.requests
                wm["cost_usd_dec"] += b_cost["total"]

            h_key = ev.host or "local"
            hm = host_map.setdefault(
                h_key,
                {"host": h_key, "total_tokens": 0, "requests": 0, "cost_usd_dec": Decimal("0")},
            )
            hm["total_tokens"] += ev_tot
            hm["requests"] += ev.requests
            hm["cost_usd_dec"] += b_cost["total"]

    for src_key, s_set in source_session_sets.items():
        if src_key in source_map:
            source_map[src_key]["sessions_count"] = len(s_set)

    tot_cw = tot_cw5 + tot_cw1
    tot_tokens = tot_in + tot_out + tot_cw + tot_cr
    prompt_side = tot_in + tot_cw + tot_cr
    cache_hit_rate = round((tot_cr / prompt_side) * 100.0, 2) if prompt_side > 0 else 0.0
    total_cost_dec = g_cost["total"]

    def _pct_tokens(n: int) -> float:
        return round((n / tot_tokens) * 100.0, 2) if tot_tokens > 0 else 0.0

    def _pct_cost(c: Decimal) -> float:
        return round(float((c / total_cost_dec) * Decimal("100")), 2) if total_cost_dec > 0 else 0.0

    sources_out: list[dict[str, Any]] = []
    total_skipped_gw = 0
    total_dedup_records = 0
    for s in source_map.values():
        c_dec = s.pop("cost_usd_dec")
        total_skipped_gw += s["skipped_gateway_sessions"]
        total_dedup_records += s["deduplicated_records"]
        s["is_estimated"] = bool(
            s["estimated_tokens"] > 0 or s["source"] in ("cursor_ide", "web_chat_import")
        )
        s["share_pct"] = _pct_tokens(s["total_tokens"])
        s["cost_usd"] = _round_usd(c_dec)
        s["cost_cny"] = _round_cny(c_dec, rate)
        s["cost_share_pct"] = _pct_cost(c_dec)
        sources_out.append(s)

    vendors_out: list[dict[str, Any]] = []
    for v_name in VENDOR_ORDER:
        v = vendor_map[v_name]
        c_dec = v.pop("cost_usd_dec")
        if v["total_tokens"] == 0 and v_name in ("Open-Source", "Other"):
            continue
        v["share_pct"] = _pct_tokens(v["total_tokens"])
        v["cost_usd"] = _round_usd(c_dec)
        v["cost_cny"] = _round_cny(c_dec, rate)
        v["cost_share_pct"] = _pct_cost(c_dec)
        vendors_out.append(v)

    models_raw = sorted(
        model_map.values(),
        key=lambda x: (x["cost_usd_dec"], x["total_tokens"]),
        reverse=True,
    )
    models_out: list[dict[str, Any]] = []
    for m in models_raw:
        c_dec = m.pop("cost_usd_dec")
        m["is_estimated"] = bool(m["estimated_tokens"] > 0 and m["estimated_tokens"] == m["total_tokens"])
        m["share_pct"] = _pct_tokens(m["total_tokens"])
        m["cost_usd"] = _round_usd(c_dec)
        m["cost_cny"] = _round_cny(c_dec, rate)
        m["cost_share_pct"] = _pct_cost(c_dec)
        models_out.append(m)

    def _build_timeline(t_map: dict[str, dict[str, Any]]) -> list[dict[str, Any]]:
        cum_tok = 0
        cum_cost = Decimal("0")
        cum_vendors = {v: 0 for v in VENDOR_ORDER}
        out_list: list[dict[str, Any]] = []
        for k in sorted(t_map.keys()):
            item = t_map[k]
            c_dec = item.pop("cost_usd_dec")
            v_cost_dec = item.pop("vendor_cost_usd_dec")
            cum_tok += item["total_tokens"]
            cum_cost += c_dec
            for v in VENDOR_ORDER:
                cum_vendors[v] += item["vendors"][v]
            item["cumulative_tokens"] = cum_tok
            item["cost_usd"] = _round_usd(c_dec)
            item["cost_cny"] = _round_cny(c_dec, rate)
            item["cumulative_cost_usd"] = _round_usd(cum_cost)
            item["cumulative_cost_cny"] = _round_cny(cum_cost, rate)
            item["cumulative_vendors"] = dict(cum_vendors)
            item["vendor_cost_cny"] = {v: _round_cny(v_cost_dec[v], rate) for v in VENDOR_ORDER}
            out_list.append(item)
        return out_list

    daily_out = _build_timeline(daily_map)
    monthly_out = _build_timeline(monthly_map)

    workspaces_raw = sorted(
        workspace_map.values(),
        key=lambda x: (x["total_tokens"], x["cost_usd_dec"]),
        reverse=True,
    )
    workspaces_out: list[dict[str, Any]] = []
    for idx, w in enumerate(workspaces_raw[:20], start=1):
        c_dec = w.pop("cost_usd_dec")
        w["masked_alias"] = f"Workspace-{idx:02d}"
        w["share_pct"] = _pct_tokens(w["total_tokens"])
        w["cost_usd"] = _round_usd(c_dec)
        w["cost_cny"] = _round_cny(c_dec, rate)
        workspaces_out.append(w)

    hosts_raw = sorted(
        host_map.values(),
        key=lambda x: x["total_tokens"],
        reverse=True,
    )
    hosts_out: list[dict[str, Any]] = []
    for idx, h in enumerate(hosts_raw, start=1):
        c_dec = h.pop("cost_usd_dec")
        h["masked_alias"] = f"Host-{idx:02d}"
        h["share_pct"] = _pct_tokens(h["total_tokens"])
        h["cost_usd"] = _round_usd(c_dec)
        h["cost_cny"] = _round_cny(c_dec, rate)
        hosts_out.append(h)

    report: dict[str, Any] = {
        "schema_version": "1.1",
        "is_demo": bool(is_demo),
        "generated_at": now_iso,
        "period": period,
        "period_label": f"{period_label} (示例账单)" if is_demo else period_label,
        "period_start": start_dt.isoformat() if start_dt else None,
        "period_end": end_dt.isoformat() if end_dt else None,
        "exchange_rate": {
            "usd_to_cny": float(rate),
            "currency_pair": "1 USD = " + str(rate) + " CNY",
        },
        "totals": {
            "total_tokens": tot_tokens,
            "total_tokens_zh": format_zh_tokens(tot_tokens, short=True),
            "total_tokens_en": format_en_tokens(tot_tokens),
            "exact_tokens": tot_exact,
            "estimated_tokens": tot_estimated,
            "input_tokens": tot_in,
            "output_tokens": tot_out,
            "cache_write_tokens": tot_cw,
            "cache_write_5m_tokens": tot_cw5,
            "cache_write_1h_tokens": tot_cw1,
            "cache_read_tokens": tot_cr,
            "cache_hit_rate_pct": cache_hit_rate,
            "cache_saved_usd": _round_usd(cache_saved_dec),
            "cache_saved_cny": _round_cny(cache_saved_dec, rate),
            "requests": tot_reqs,
            "sessions_count": sum(s["sessions_count"] for s in sources_out),
            "skipped_gateway_sessions": total_skipped_gw,
            "deduplicated_records": total_dedup_records,
            "cost_usd": _round_usd(total_cost_dec),
            "cost_cny": _round_cny(total_cost_dec, rate),
            "bucket_cost_usd": {k: _round_usd(g_cost[k]) for k in ("input", "output", "cache_write", "cache_read")},
            "bucket_cost_cny": {k: _round_cny(g_cost[k], rate) for k in ("input", "output", "cache_write", "cache_read")},
        },
        "sources": sources_out,
        "vendors": vendors_out,
        "models": models_out,
        "daily_timeline": daily_out,
        "monthly_timeline": monthly_out,
        "workspaces": workspaces_out,
        "hosts": hosts_out,
        "fleet_statuses": host_statuses or [],
        "unpriced_models": sorted(unpriced_models),
        "_gateway_overlap_sessions": overlap_sessions,
    }

    report["reconciliation"] = verify_reconciliation(report)
    report.pop("_gateway_overlap_sessions", None)
    return report


def verify_reconciliation(report: dict[str, Any]) -> dict[str, Any]:
    """Enforce zero-discrepancy accounting across buckets, sources, vendors, models, and timelines."""
    tot = report["totals"]
    total_tokens = int(tot["total_tokens"])
    bucket_sum = (
        int(tot["input_tokens"])
        + int(tot["output_tokens"])
        + int(tot["cache_write_tokens"])
        + int(tot["cache_read_tokens"])
    )
    bucket_diff = bucket_sum - total_tokens

    cw_sub_diff = (
        int(tot["cache_write_5m_tokens"])
        + int(tot["cache_write_1h_tokens"])
        - int(tot["cache_write_tokens"])
    )

    exact_est_diff = 0
    if "exact_tokens" in tot and "estimated_tokens" in tot:
        exact_est_diff = int(tot["exact_tokens"]) + int(tot["estimated_tokens"]) - total_tokens

    per_source_bucket_diffs = 0
    for s in report["sources"]:
        s_sum = (
            int(s["input_tokens"])
            + int(s["output_tokens"])
            + int(s["cache_write_tokens"])
            + int(s["cache_read_tokens"])
        )
        per_source_bucket_diffs += abs(s_sum - int(s["total_tokens"]))

    source_sum = sum(int(s["total_tokens"]) for s in report["sources"])
    source_diff = source_sum - total_tokens

    source_in_diff = sum(int(s["input_tokens"]) for s in report["sources"]) - int(tot["input_tokens"])
    source_out_diff = sum(int(s["output_tokens"]) for s in report["sources"]) - int(tot["output_tokens"])
    source_cw_diff = sum(int(s["cache_write_tokens"]) for s in report["sources"]) - int(tot["cache_write_tokens"])
    source_cr_diff = sum(int(s["cache_read_tokens"]) for s in report["sources"]) - int(tot["cache_read_tokens"])

    vendor_sum = sum(int(v["total_tokens"]) for v in report["vendors"])
    vendor_diff = vendor_sum - total_tokens

    model_sum = sum(int(m["total_tokens"]) for m in report["models"])
    model_diff = model_sum - total_tokens

    daily_sum = sum(int(d["total_tokens"]) for d in report["daily_timeline"])
    daily_diff = daily_sum - total_tokens
    if report["daily_timeline"] and int(report["daily_timeline"][-1]["cumulative_tokens"]) != total_tokens:
        daily_diff = int(report["daily_timeline"][-1]["cumulative_tokens"]) - total_tokens

    monthly_sum = sum(int(m["total_tokens"]) for m in report["monthly_timeline"])
    monthly_diff = monthly_sum - total_tokens
    if report["monthly_timeline"] and int(report["monthly_timeline"][-1]["cumulative_tokens"]) != total_tokens:
        monthly_diff = int(report["monthly_timeline"][-1]["cumulative_tokens"]) - total_tokens

    overlap_sessions = report.get("_gateway_overlap_sessions") or []
    gateway_overlap = len(overlap_sessions)

    checks = {
        "bucket_diff": bucket_diff,
        "cache_write_sub_diff": cw_sub_diff,
        "exact_vs_estimated_diff": exact_est_diff,
        "per_source_bucket_diffs": per_source_bucket_diffs,
        "source_diff": source_diff,
        "source_bucket_diffs": abs(source_in_diff) + abs(source_out_diff) + abs(source_cw_diff) + abs(source_cr_diff),
        "vendor_diff": vendor_diff,
        "model_diff": model_diff,
        "daily_timeline_diff": daily_diff,
        "monthly_timeline_diff": monthly_diff,
        "gateway_session_overlap": gateway_overlap,
    }
    passed = all(v == 0 for v in checks.values())
    if not passed:
        raise ReconciliationError(f"Token ledger reconciliation failed: {checks}")

    return {"passed": True, **checks}


def apply_privacy_mask(report: dict[str, Any]) -> dict[str, Any]:
    """Return a deep-copied report with all local project paths and hostnames anonymized."""
    masked = copy.deepcopy(report)
    masked["privacy_masked"] = True
    for w in masked.get("workspaces") or []:
        w["workspace"] = w.get("masked_alias") or "Workspace"
    for h in masked.get("hosts") or []:
        h["host"] = h.get("masked_alias") or "Host"
    for fs in masked.get("fleet_statuses") or []:
        fs["host"] = "Remote-Host"
    return masked


def collect_and_reconcile(
    *,
    period: str = "today",
    pricing_path: Path | str | None = None,
    pricing_override_path: Path | str | None = None,
    usd_to_cny: Decimal | float | str | None = None,
    antigravity_dir: Path | str | None = None,
    claude_dir: Path | str | None = None,
    codex_dir: Path | str | None = None,
    cursor_dir: Path | str | None = None,
    windsurf_dir: Path | str | None = None,
    import_json_paths: Sequence[Path | str] | Path | str | None = None,
    extra_results: Sequence[CollectorResult] | None = None,
    include_codex_sqlite: bool = True,
    pg_dsn: str | None = None,
    sub2api_config: Path | str | None = None,
    hosts_path: Path | str | None = None,
    privacy: bool = False,
    demo: bool = False,
    now: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
) -> dict[str, Any]:
    """End-to-end collection across all configured sources (or synthetic demo) + hard reconciliation."""
    start_dt, end_dt, period_label = resolve_period(period, now=now, tz=tz)
    pricing = PricingEngine(
        pricing_path=pricing_path,
        override_path=pricing_override_path,
        usd_to_cny=usd_to_cny,
    )

    if demo:
        results = build_demo_results(start_dt=start_dt, end_dt=end_dt, now=now, tz=tz)
        if extra_results:
            results.extend(extra_results)
        report = aggregate_results(
            results,
            pricing,
            period=period,
            period_label=period_label,
            start_dt=start_dt,
            end_dt=end_dt,
            host_statuses=[],
            generated_at=now,
            is_demo=True,
        )
        if privacy:
            report = apply_privacy_mask(report)
        return report

    hosts_cfg = load_hosts_config(hosts_path)
    include_local = True if not hosts_cfg else bool(hosts_cfg.get("include_local", True))
    local_label = (hosts_cfg or {}).get("local_label") or None

    # When all 3 core directories are explicitly overridden (e.g. isolated unit test sandboxes),
    # do not implicitly probe the user's real ~/Library/Application Support/Cursor unless requested.
    isolated_sandbox = (
        antigravity_dir is not None
        and claude_dir is not None
        and codex_dir is not None
        and cursor_dir is None
        and windsurf_dir is None
    )

    results = []

    gw_res = collect_sub2api_pg(
        pg_dsn=pg_dsn,
        config_yaml=sub2api_config,
        start_dt=start_dt,
        end_dt=end_dt,
        tz=tz,
    )
    results.append(gw_res)
    gateway_sessions = set(gw_res.gateway_sessions)

    if include_local:
        results.append(
            collect_antigravity(
                antigravity_dir,
                start_dt=start_dt,
                end_dt=end_dt,
                tz=tz,
                host_label=local_label,
            )
        )
        results.append(
            collect_claude_code(
                claude_dir,
                start_dt=start_dt,
                end_dt=end_dt,
                skip_sessions=gateway_sessions,
                tz=tz,
                host_label=local_label,
            )
        )
        results.append(
            collect_codex_cli(
                codex_dir,
                start_dt=start_dt,
                end_dt=end_dt,
                skip_sessions=gateway_sessions,
                include_sqlite=include_codex_sqlite,
                tz=tz,
                host_label=local_label,
            )
        )
        results.append(
            collect_cursor_windsurf(
                cursor_dir=cursor_dir,
                windsurf_dir=windsurf_dir,
                start_dt=start_dt,
                end_dt=end_dt,
                tz=tz,
                host_label=local_label,
                allow_default_home_probe=not isolated_sandbox,
            )
        )

    if import_json_paths:
        results.append(
            collect_web_exports(
                import_json_paths,
                start_dt=start_dt,
                end_dt=end_dt,
                tz=tz,
                host_label=local_label,
            )
        )

    if extra_results:
        for extra in extra_results:
            filtered_events = []
            for ev in extra.events:
                try:
                    ev_dt = dt.datetime.fromisoformat(ev.timestamp_iso)
                except ValueError:
                    continue
                if start_dt is not None and ev_dt < start_dt:
                    continue
                if end_dt is not None and ev_dt >= end_dt:
                    continue
                filtered_events.append(ev)
            results.append(
                CollectorResult(
                    source=extra.source,
                    available=extra.available,
                    events=filtered_events,
                    counted_sessions={ev.session_id for ev in filtered_events if ev.session_id},
                    deduplicated_records=extra.deduplicated_records,
                    files_scanned=extra.files_scanned,
                    diagnostics=extra.diagnostics,
                )
            )

    remote_results, fleet_statuses = collect_remote_hosts(
        hosts_cfg,
        start_dt=start_dt,
        end_dt=end_dt,
        skip_sessions=gateway_sessions,
        tz=tz,
    )
    results.extend(remote_results)

    report = aggregate_results(
        results,
        pricing,
        period=period,
        period_label=period_label,
        start_dt=start_dt,
        end_dt=end_dt,
        host_statuses=fleet_statuses,
        generated_at=now,
        is_demo=False,
    )
    if privacy:
        report = apply_privacy_mask(report)
    return report
