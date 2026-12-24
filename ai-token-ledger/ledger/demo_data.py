"""Deterministic 90-day multi-vendor flagship demo dataset generator.

Features recognizable flagship models (`claude-opus-4-6`, `claude-sonnet-4-6`,
`gemini-3.1-pro`, `gemini-2.5-pro`, `gpt-5.4`, `o3-pro`, `deepseek-r1`) across
Claude Code, Google Antigravity, OpenAI Codex CLI, and Cursor IDE at a heavyweight
power-user scale (~1.48B Tokens, ~$6,420 / ¥46,545 official API list-price equivalent)
so fresh machines can preview the full dashboard and 2026 Wrapped ROI cards in <1s.
"""
from __future__ import annotations

import datetime as dt
import math

from collectors import CollectorResult, DEFAULT_TZ, UsageEvent

SYNTHETIC_WORKSPACES = (
    "/workspace/symhost-core-runtime",
    "/workspace/distributed-vector-engine",
    "/workspace/apple-calm-design-kit",
    "/workspace/multimodal-pipeline",
    "/workspace/agent-eval-harness",
)

SYNTHETIC_HOSTS = (
    "studio-ultra",
    "macbook-pro",
)


def build_demo_results(
    *,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    now: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
) -> list[CollectorResult]:
    """Generate 90 days of realistic ~1.48B-token flagship multi-vendor CollectorResults."""
    ref = (now or dt.datetime.now(tz)).astimezone(tz)
    today = ref.date()

    ag_events: list[UsageEvent] = []
    cc_events: list[UsageEvent] = []
    cx_events: list[UsageEvent] = []
    cu_events: list[UsageEvent] = []

    ag_sessions: set[str] = set()
    cc_sessions: set[str] = set()
    cx_sessions: set[str] = set()
    cu_sessions: set[str] = set()

    num_days = 90
    for idx in range(num_days):
        day_date = today - dt.timedelta(days=(num_days - 1 - idx))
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

        # Deterministic S-curve growth + weekday/weekend rhythm (average scale across 90 days ~= 1.073)
        progress = (idx + 1) / float(num_days)
        growth = 0.45 + 1.35 * (progress ** 1.45)
        weekday_wave = 1.12 if day_date.weekday() < 5 else 0.78
        ripple = 1.0 + 0.16 * math.sin(idx * 0.63) + 0.08 * math.cos(idx * 1.17)
        scale = growth * weekday_wave * ripple

        ws_primary = SYNTHETIC_WORKSPACES[idx % len(SYNTHETIC_WORKSPACES)]
        ws_secondary = SYNTHETIC_WORKSPACES[(idx * 2 + 1) % len(SYNTHETIC_WORKSPACES)]
        host_a = SYNTHETIC_HOSTS[0 if idx % 3 != 2 else 1]

        # 1. Claude Code (~650M over 90 days: claude-opus-4-6 & claude-sonnet-4-6)
        cc_sid = f"demo-cc-{day_str}-{(idx % 7) + 1:02d}"
        cc_sessions.add(cc_sid)
        cc_model = "claude-opus-4-6" if idx % 3 != 1 else "claude-sonnet-4-6"
        cc_base = int(6_740_000 * scale)
        cc_cr = int(cc_base * 0.735)
        cc_cw_1h = int(cc_base * 0.052)
        cc_cw_5m = int(cc_base * 0.063)
        cc_out = int(cc_base * 0.112)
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
                requests=max(32, int(240 * scale)),
            )
        )

        # 2. Google Antigravity (~465M over 90 days: gemini-3.1-pro & gemini-2.5-pro)
        ag_ramp = 0.42 if idx < 22 else (0.86 + 0.95 * ((idx - 22) / 68.0))
        ag_base = int(4_260_000 * scale * ag_ramp)
        ag_sid = f"demo-ag-{day_str}-{(idx % 5) + 1:02d}"
        ag_sessions.add(ag_sid)
        ag_model = "gemini-3.1-pro" if idx % 4 != 3 else "gemini-2.5-pro"
        ag_cr = int(ag_base * 0.815)
        ag_out = int(ag_base * 0.095)
        ag_in = ag_base - ag_cr - ag_out
        ag_events.append(
            UsageEvent(
                source="antigravity",
                host="studio-ultra",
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
                requests=max(24, int(195 * scale * ag_ramp)),
            )
        )

        # 3. OpenAI Codex CLI (~315M over 90 days: gpt-5.4 & o3-pro + deepseek-r1 eval)
        cx_sid = f"demo-cx-{day_str}-{(idx % 6) + 1:02d}"
        cx_sessions.add(cx_sid)
        is_o3 = idx % 2 == 0
        cx_model = "o3-pro" if is_o3 else "gpt-5.4"
        cx_base = int((2_480_000 if is_o3 else 3_620_000) * scale)
        cx_cr = int(cx_base * (0.642 if is_o3 else 0.795))
        cx_out = int(cx_base * (0.198 if is_o3 else 0.105))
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
                requests=max(16, int(130 * scale)),
            )
        )

        if idx % 5 == 0:
            oss_base = int(1_150_000 * scale)
            oss_cr = int(oss_base * 0.82)
            oss_out = int(oss_base * 0.06)
            oss_in = oss_base - oss_cr - oss_out
            cx_events.append(
                UsageEvent(
                    source="codex_cli",
                    host="studio-ultra",
                    day=day_str,
                    timestamp_iso=ts_iso,
                    model="deepseek-r1",
                    session_id=f"{cx_sid}-oss",
                    project="/workspace/agent-eval-harness",
                    deployment="local_oss",
                    input_tokens=oss_in,
                    output_tokens=oss_out,
                    cache_write_5m_tokens=0,
                    cache_write_1h_tokens=0,
                    cache_read_tokens=oss_cr,
                    requests=18,
                )
            )

        # 4. Cursor IDE (~52M estimated dialogue tokens over 90 days)
        if idx % 2 == 0:
            cu_sid = f"cursor:demo-cu-{day_str}"
            cu_sessions.add(cu_sid)
            cu_base = int(1_080_000 * scale)
            cu_out = int(cu_base * 0.24)
            cu_in = cu_base - cu_out
            cu_events.append(
                UsageEvent(
                    source="cursor_ide",
                    host="macbook-pro",
                    day=day_str,
                    timestamp_iso=ts_iso,
                    model="claude-sonnet-4-6" if idx % 4 == 0 else "gpt-5.4",
                    session_id=cu_sid,
                    project=ws_secondary,
                    deployment="cloud",
                    input_tokens=cu_in,
                    output_tokens=cu_out,
                    requests=max(12, int(48 * scale)),
                    is_estimated=True,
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
            deduplicated_records=184,
            files_scanned=len(ag_sessions),
            diagnostics={"demo": True},
        ),
        CollectorResult(
            source="claude_code",
            available=True,
            events=cc_events,
            counted_sessions=cc_sessions,
            deduplicated_records=412,
            files_scanned=len(cc_sessions),
            diagnostics={"demo": True},
        ),
        CollectorResult(
            source="codex_cli",
            available=True,
            events=cx_events,
            counted_sessions=cx_sessions,
            deduplicated_records=236,
            files_scanned=len(cx_sessions),
            diagnostics={"demo": True},
        ),
        CollectorResult(
            source="cursor_ide",
            available=True,
            events=cu_events,
            counted_sessions=cu_sessions,
            deduplicated_records=39,
            files_scanned=4,
            diagnostics={"demo": True, "estimated_tokens": sum(e.total_tokens for e in cu_events)},
        ),
    ]
