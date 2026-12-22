"""Google Antigravity local transcript collector.

Scans ~/.gemini/antigravity/brain/<conversation_id>/.system_generated/logs/transcript.jsonl,
extracting token usage from PLANNER_RESPONSE and any token-bearing steps (such as CHECKPOINT),
deduplicating strictly by (conversation_id, step_index), and mapping model families.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import socket
from pathlib import Path
from typing import Any

from collectors import (
    CollectorResult,
    DEFAULT_TZ,
    UsageEvent,
    as_dict,
    safe_nonneg_int,
    safe_parse_timestamp,
    safe_str,
)


def classify_antigravity_family(model: str) -> dict[str, str]:
    """Map raw Antigravity model IDs to normalized model name, family, and vendor."""
    raw = safe_str(model)
    low = raw.lower()
    if not raw or low == "(unknown)":
        return {"model": "gemini-4-neon", "family": "Gemini 4 Neon", "vendor": "Google"}
    if low.startswith("model_placeholder_"):
        return {"model": raw, "family": "Gemini 4 Preview", "vendor": "Google"}
    if low.startswith("gemini-4-carbon"):
        return {"model": raw, "family": "Gemini 4 Carbon", "vendor": "Google"}
    if low.startswith("gemini-4-argon"):
        return {"model": raw, "family": "Gemini 4 Argon", "vendor": "Google"}
    if low.startswith("gemini-4-neon"):
        return {"model": raw, "family": "Gemini 4 Neon", "vendor": "Google"}
    if low.startswith("gemini-4-hydrogen"):
        return {"model": raw, "family": "Gemini 4 Hydrogen", "vendor": "Google"}
    if low.startswith(("gemini-4-helium", "gemini-helium")):
        return {"model": raw, "family": "Gemini 4 Helium", "vendor": "Google"}
    if low.startswith("gemini-4"):
        return {"model": raw, "family": "Gemini 4", "vendor": "Google"}
    if low.startswith(("gemini-3.1-pro", "gemini-3-pro")):
        return {"model": raw, "family": "Gemini 3 Pro", "vendor": "Google"}
    if low.startswith("gemini-3"):
        return {"model": raw, "family": "Gemini 3 Flash", "vendor": "Google"}
    if low.startswith("gemini-2.5-pro"):
        return {"model": raw, "family": "Gemini 2.5 Pro", "vendor": "Google"}
    if low.startswith("gemini-2.5-flash"):
        return {"model": raw, "family": "Gemini 2.5 Flash", "vendor": "Google"}
    if low.startswith("gemini-"):
        return {"model": raw, "family": "Gemini", "vendor": "Google"}
    if low.startswith("claude-opus"):
        return {"model": raw, "family": "Claude Opus", "vendor": "Anthropic"}
    if low.startswith("claude-sonnet"):
        return {"model": raw, "family": "Claude Sonnet", "vendor": "Anthropic"}
    if low.startswith("claude-haiku"):
        return {"model": raw, "family": "Claude Haiku", "vendor": "Anthropic"}
    if low.startswith("claude-"):
        return {"model": raw, "family": "Claude", "vendor": "Anthropic"}
    if low.startswith(("gpt-", "o1", "o3", "o4", "codex")):
        return {"model": raw, "family": "OpenAI GPT", "vendor": "OpenAI"}
    return {"model": raw, "family": raw, "vendor": "Google"}


def _extract_tokens(obj: dict[str, Any]) -> tuple[int, int, int, int]:
    """Extract (input_tokens, output_tokens, cache_write_tokens, cache_read_tokens)."""
    usage = as_dict(obj.get("usage"))
    meta = as_dict(obj.get("metadata"))
    meta_usage = as_dict(meta.get("token_usage"))

    def pick(*keys: str) -> int:
        for src in (obj, usage, meta_usage):
            for k in keys:
                val = src.get(k)
                if val is not None and not isinstance(val, (bool, dict, list, tuple, set)):
                    n = safe_nonneg_int(val)
                    if n > 0 or val in (0, "0", 0.0):
                        return n
        return 0

    inp = pick("input_tokens", "inputTokens")
    out = pick("output_tokens", "outputTokens")
    cw = pick("cache_write_tokens", "cache_creation_tokens", "cacheCreationInputTokens")
    cr = pick("cache_read_tokens", "cacheReadTokens", "cache_read_input_tokens")
    return inp, out, cw, cr


def _normalize_step_key(conv_id: str, raw_step: Any, anon_seq: int) -> tuple[tuple[str, Any], int]:
    """Normalize step_index of any fuzz type into a deterministic hashable dedup key."""
    if isinstance(raw_step, int) and not isinstance(raw_step, bool):
        return (conv_id, raw_step), anon_seq
    if isinstance(raw_step, str):
        s = raw_step.strip()
        if s:
            if s.lstrip("-").isdigit():
                try:
                    return (conv_id, int(s)), anon_seq
                except ValueError:
                    pass
            return (conv_id, f"str_{s}"), anon_seq
    anon_seq += 1
    return (conv_id, f"anon_{anon_seq}"), anon_seq


def collect_antigravity(
    brain_dir: Path | str | None = None,
    *,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
    host_label: str | None = None,
) -> CollectorResult:
    """Scan local Google Antigravity transcripts and return deduplicated UsageEvents."""
    root = Path(
        brain_dir
        or os.environ.get("ANTIGRAVITY_BRAIN_DIR")
        or (Path.home() / ".gemini" / "antigravity" / "brain")
    ).expanduser()
    host = host_label or socket.gethostname() or "local"

    try:
        if not root.exists() or not root.is_dir():
            return CollectorResult(
                source="antigravity",
                available=False,
                diagnostics={"brain_dir": str(root), "reason": "directory_not_found"},
            )
    except OSError as exc:
        return CollectorResult(
            source="antigravity",
            available=False,
            diagnostics={"brain_dir": str(root), "error": str(exc)},
        )

    mtime_floor = (start_dt - dt.timedelta(days=2)).timestamp() if start_dt else None
    events: list[UsageEvent] = []
    counted_sessions: set[str] = set()
    deduplicated = 0
    files_scanned = 0
    unreadable_files = 0
    family_totals: dict[str, int] = {}

    try:
        with os.scandir(root) as it:
            conv_entries = sorted(list(it), key=lambda e: e.name)
    except OSError as exc:
        return CollectorResult(
            source="antigravity",
            available=False,
            diagnostics={"brain_dir": str(root), "error": str(exc)},
        )

    for entry in conv_entries:
        try:
            if not entry.is_dir(follow_symlinks=False):
                continue
        except OSError:
            continue

        conv_id = entry.name
        transcript_path = Path(entry.path) / ".system_generated" / "logs" / "transcript.jsonl"
        try:
            st = transcript_path.stat()
        except OSError:
            continue

        if mtime_floor is not None and st.st_mtime < mtime_floor:
            continue

        try:
            fh = transcript_path.open("r", encoding="utf-8", errors="ignore")
        except OSError:
            unreadable_files += 1
            continue

        files_scanned += 1
        conv_steps: dict[tuple[str, Any], dict[str, Any]] = {}
        first_known_model: str = ""
        last_known_model: str = ""
        anon_seq = 0

        try:
            with fh:
                for line in fh:
                    if "tokens" not in line and "Tokens" not in line and '"model"' not in line:
                        continue
                    try:
                        obj = json.loads(line)
                    except (ValueError, TypeError, RecursionError):
                        continue
                    if not isinstance(obj, dict):
                        continue

                    raw_model = safe_str(obj.get("model"))
                    if raw_model:
                        if not first_known_model:
                            first_known_model = raw_model
                        last_known_model = raw_model

                    inp, out, cw, cr = _extract_tokens(obj)
                    total = inp + out + cw + cr
                    if total <= 0:
                        continue

                    dedup_key, anon_seq = _normalize_step_key(conv_id, obj.get("step_index"), anon_seq)
                    stamp = safe_parse_timestamp(
                        obj.get("created_at") if obj.get("created_at") is not None else obj.get("timestamp"),
                        st.st_mtime,
                        tz,
                    )
                    if stamp is None:
                        continue

                    rec_data = {
                        "stamp": stamp,
                        "raw_model": raw_model or last_known_model,
                        "inp": inp,
                        "out": out,
                        "cw": cw,
                        "cr": cr,
                        "total": total,
                    }

                    if dedup_key in conv_steps:
                        deduplicated += 1
                        if total >= conv_steps[dedup_key]["total"]:
                            conv_steps[dedup_key] = rec_data
                    else:
                        conv_steps[dedup_key] = rec_data
        except OSError:
            unreadable_files += 1
            continue

        for rec in conv_steps.values():
            stamp = rec["stamp"]
            if start_dt is not None and stamp < start_dt:
                continue
            if end_dt is not None and stamp >= end_dt:
                continue

            effective_raw_model = rec["raw_model"] or first_known_model or "gemini-4-neon"
            meta = classify_antigravity_family(effective_raw_model)
            norm_model = meta["model"]
            family_totals[meta["family"]] = family_totals.get(meta["family"], 0) + rec["total"]
            counted_sessions.add(conv_id)

            events.append(
                UsageEvent(
                    source="antigravity",
                    host=host,
                    day=stamp.date().isoformat(),
                    timestamp_iso=stamp.isoformat(),
                    model=norm_model,
                    session_id=conv_id,
                    project="",
                    deployment="cloud",
                    input_tokens=rec["inp"],
                    output_tokens=rec["out"],
                    cache_write_5m_tokens=rec["cw"],
                    cache_write_1h_tokens=0,
                    cache_read_tokens=rec["cr"],
                    requests=1,
                )
            )

    return CollectorResult(
        source="antigravity",
        available=True,
        events=events,
        counted_sessions=counted_sessions,
        deduplicated_records=deduplicated,
        files_scanned=files_scanned,
        diagnostics={
            "families": dict(sorted(family_totals.items(), key=lambda kv: -kv[1])),
            "unreadable_files": unreadable_files,
        },
    )
