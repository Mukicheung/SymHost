"""Deterministic 90-day multi-vendor synthetic demo dataset generator.

Contains 100% synthetic generic open-source workspace names and deterministic curves
across Anthropic (Claude), Google (Gemini 4 / Antigravity), and OpenAI (Codex CLI)
so fresh empty machines can experience the full ledger, growth curves, and HD cards
within 1 second via `--demo` or the web empty-state preview toggle.
"""
from __future__ import annotations

import datetime as dt
import math

from collectors import CollectorResult, DEFAULT_TZ, UsageEvent

SYNTHETIC_WORKSPACES = (
    "/workspace/acme-cloud-platform",
    "/workspace/realtime-analytics-engine",
    "/workspace/design-system-kit",
    "/workspace/mobile-superapp",
    "/workspace/agent-orchestrator-sdk",
)

SYNTHETIC_HOSTS = (
    "workstation-pro",
    "laptop-dev",
)


def build_demo_results(
    *,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    now: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
) -> list[CollectorResult]:
    """Generate 90 days of realistic multi-vendor synthetic CollectorResults."""
    ref = (now or dt.datetime.now(tz)).astimezone(tz)
    today = ref.date()

    ag_events: list[UsageEvent] = []
    cc_events: list[UsageEvent] = []
    cx_events: list[UsageEvent] = []

    ag_sessions: set[str] = set()
    cc_sessions: set[str] = set()
    cx_sessions: set[str] = set()

    # 90 days ending today -> spans 3~4 calendar months with organic ramp-up
    num_days = 90
    for idx in range(num_days):
        day_date = today - dt.timedelta(days=(num_days - 1 - idx))
        # Midday timestamp on each day; for today use 1 hour before ref (clamped to today_start)
        if day_date == today:
            today_start = ref.replace(hour=0, minute=0, second=0, microsecond=0)
            stamp = today_start + (ref - today_start) * 0.5
        else:
            stamp = dt.datetime.combine(day_date, dt.time(14, 30), tzinfo=tz)

        if start_dt is not None and stamp < start_dt:
            continue
        if end_dt is not None and stamp >= end_dt:
            continue

        day_str = day_date.isoformat()
        ts_iso = stamp.isoformat()

        # Smooth S-curve growth + realistic weekday/weekend rhythm (zero randomness, 100% deterministic)
        progress = (idx + 1) / float(num_days)
        growth = 0.45 + 1.35 * (progress ** 1.45)
        weekday_wave = 1.12 if day_date.weekday() < 5 else 0.78
        ripple = 1.0 + 0.16 * math.sin(idx * 0.63) + 0.08 * math.cos(idx * 1.17)
        scale = growth * weekday_wave * ripple

        ws_primary = SYNTHETIC_WORKSPACES[idx % len(SYNTHETIC_WORKSPACES)]
        ws_secondary = SYNTHETIC_WORKSPACES[(idx * 2 + 1) % len(SYNTHETIC_WORKSPACES)]
        host_a = SYNTHETIC_HOSTS[0 if idx % 3 != 2 else 1]

        # 1. Claude Code (~24M over 90 days)
        cc_sid = f"demo-cc-{day_str}-{(idx % 7) + 1:02d}"
        cc_sessions.add(cc_sid)
        cc_model = "claude-opus-5-5" if idx >= 38 else ("claude-opus-4-6" if idx % 2 == 0 else "claude-sonnet-4-6")
        cc_base = int(245_000 * scale)
        cc_cr = int(cc_base * 0.895)
        cc_cw_1h = int(cc_base * 0.018)
        cc_cw_5m = int(cc_base * 0.032)
        cc_out = int(cc_base * 0.011)
        cc_in = cc_base - cc_cr - cc_cw_1h - cc_cw_5m - cc_out
        cc_events.append(
            UsageEvent(
                source="claude_code",
                host=host_a,
                day=day_str,
                timestamp_iso=ts_iso,
                model=cc_model,
                session_id=cc_sid,
                project=ws_primary,
                deployment="cloud",
                input_tokens=cc_in,
                output_tokens=cc_out,
                cache_write_5m_tokens=cc_cw_5m,
                cache_write_1h_tokens=cc_cw_1h,
                cache_read_tokens=cc_cr,
                requests=max(12, int(95 * scale)),
            )
        )

        # 2. Google Antigravity (~16M over 90 days)
        ag_ramp = 0.25 if idx < 25 else (0.85 + 1.15 * ((idx - 25) / 65.0))
        ag_base = int(180_000 * scale * ag_ramp)
        ag_sid = f"demo-ag-{day_str}-{(idx % 5) + 1:02d}"
        ag_sessions.add(ag_sid)
        ag_model = (
            "gemini-4-carbon-high"
            if idx % 3 == 0
            else ("gemini-4-carbon-medium" if idx % 3 == 1 else "gemini-4-neon-high")
        )
        ag_cr = int(ag_base * 0.935)
        ag_out = int(ag_base * 0.009)
        ag_in = ag_base - ag_cr - ag_out
        ag_events.append(
            UsageEvent(
                source="antigravity",
                host="workstation-pro",
                day=day_str,
                timestamp_iso=ts_iso,
                model=ag_model,
                session_id=ag_sid,
                project=ws_secondary,
                deployment="cloud",
                input_tokens=ag_in,
                output_tokens=ag_out,
                cache_write_5m_tokens=0,
                cache_write_1h_tokens=0,
                cache_read_tokens=ag_cr,
                requests=max(10, int(110 * scale * ag_ramp)),
            )
        )

        # 3. OpenAI Codex CLI (~13M over 90 days)
        cx_sid = f"demo-cx-{day_str}-{(idx % 6) + 1:02d}"
        cx_sessions.add(cx_sid)
        cx_model = "gpt-6.3-astra" if idx % 4 == 0 else "gpt-6.1-sol"
        cx_base = int(132_500 * scale)
        cx_cr = int(cx_base * 0.905)
        cx_out = int(cx_base * 0.014)
        cx_in = cx_base - cx_cr - cx_out
        cx_events.append(
            UsageEvent(
                source="codex_cli",
                host=host_a,
                day=day_str,
                timestamp_iso=ts_iso,
                model=cx_model,
                session_id=cx_sid,
                project=ws_primary,
                deployment="cloud",
                input_tokens=cx_in,
                output_tokens=cx_out,
                cache_write_5m_tokens=0,
                cache_write_1h_tokens=0,
                cache_read_tokens=cx_cr,
                requests=max(8, int(68 * scale)),
            )
        )

        if idx % 5 == 0:
            oss_base = int(60_000 * scale)
            oss_cr = int(oss_base * 0.82)
            oss_out = int(oss_base * 0.04)
            oss_in = oss_base - oss_cr - oss_out
            cx_events.append(
                UsageEvent(
                    source="codex_cli",
                    host="workstation-pro",
                    day=day_str,
                    timestamp_iso=ts_iso,
                    model="qwen3-coder-32b",
                    session_id=f"{cx_sid}-oss",
                    project="/workspace/local-eval-bench",
                    deployment="local_oss",
                    input_tokens=oss_in,
                    output_tokens=oss_out,
                    cache_write_5m_tokens=0,
                    cache_write_1h_tokens=0,
                    cache_read_tokens=oss_cr,
                    requests=6,
                )
            )

    return [
        CollectorResult(
            source="sub2api_pg",
            available=False,
            diagnostics={"reason": "demo_mode"},
        ),
        CollectorResult(
            source="antigravity",
            available=True,
            events=ag_events,
            counted_sessions=ag_sessions,
            deduplicated_records=18,
            files_scanned=len(ag_sessions),
            diagnostics={"demo": True},
        ),
        CollectorResult(
            source="claude_code",
            available=True,
            events=cc_events,
            counted_sessions=cc_sessions,
            deduplicated_records=42,
            files_scanned=len(cc_sessions),
            diagnostics={"demo": True},
        ),
        CollectorResult(
            source="codex_cli",
            available=True,
            events=cx_events,
            counted_sessions=cx_sessions,
            deduplicated_records=27,
            files_scanned=len(cx_sessions),
            diagnostics={"demo": True},
        ),
    ]
