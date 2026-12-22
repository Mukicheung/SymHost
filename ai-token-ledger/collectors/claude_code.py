"""Claude Code local JSONL transcript collector.

Scans ~/.claude/projects/**/*.jsonl, deduplicates strictly by message.id to prevent
streaming/replay inflation, splits 5m vs 1h prompt cache creation tokens, and skips
any session_id already accounted for by an upstream API gateway (Sub2API).
"""
from __future__ import annotations

import datetime as dt
import json
import os
import socket
from pathlib import Path

from collectors import (
    CollectorResult,
    DEFAULT_TZ,
    UsageEvent,
    as_dict,
    safe_nonneg_int,
    safe_parse_timestamp,
    safe_str,
)


def collect_claude_code(
    projects_dir: Path | str | None = None,
    *,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    skip_sessions: set[str] | None = None,
    tz: dt.timezone = DEFAULT_TZ,
    host_label: str | None = None,
) -> CollectorResult:
    """Scan Claude Code transcripts and return deduplicated UsageEvents."""
    root = Path(
        projects_dir
        or os.environ.get("CLAUDE_PROJECTS_DIR")
        or (Path.home() / ".claude" / "projects")
    ).expanduser()
    host = host_label or socket.gethostname() or "local"

    try:
        if not root.exists() or not root.is_dir():
            return CollectorResult(
                source="claude_code",
                available=False,
                diagnostics={"projects_dir": str(root), "reason": "directory_not_found"},
            )
    except OSError as exc:
        return CollectorResult(
            source="claude_code",
            available=False,
            diagnostics={"projects_dir": str(root), "error": str(exc)},
        )

    skip = set(skip_sessions or ())
    mtime_floor = (start_dt - dt.timedelta(days=2)).timestamp() if start_dt else None

    jsonl_files: list[tuple[Path, float]] = []
    unreadable_files = 0

    def _on_walk_err(_err: OSError) -> None:
        nonlocal unreadable_files
        unreadable_files += 1

    for dirpath, _, filenames in os.walk(root, onerror=_on_walk_err):
        for fn in sorted(filenames):
            if not fn.endswith(".jsonl"):
                continue
            fp = Path(dirpath) / fn
            try:
                st = fp.stat()
            except OSError:
                unreadable_files += 1
                continue
            if mtime_floor is not None and st.st_mtime < mtime_floor:
                continue
            jsonl_files.append((fp, st.st_mtime))

    by_msg_id: dict[str, UsageEvent] = {}
    skipped_session_ids: set[str] = set()
    counted_sessions: set[str] = set()
    deduplicated = 0
    files_scanned = 0
    anon_counter = 0

    for fp, mtime in jsonl_files:
        file_sid = fp.stem
        if file_sid in skip:
            skipped_session_ids.add(file_sid)
            continue

        try:
            fh = fp.open("r", encoding="utf-8", errors="ignore")
        except OSError:
            unreadable_files += 1
            continue

        files_scanned += 1
        project_folder = fp.parent.name if fp.parent != root else ""

        try:
            with fh:
                for line in fh:
                    if '"usage"' not in line:
                        continue
                    try:
                        rec = json.loads(line)
                    except (ValueError, TypeError, RecursionError):
                        continue
                    if not isinstance(rec, dict):
                        continue

                    sid = safe_str(rec.get("sessionId"), file_sid)
                    if sid in skip:
                        skipped_session_ids.add(sid)
                        continue

                    msg = as_dict(rec.get("message"))
                    usage = as_dict(msg.get("usage")) or as_dict(rec.get("usage"))
                    if not usage:
                        continue

                    stamp = safe_parse_timestamp(rec.get("timestamp"), mtime, tz)
                    if stamp is None:
                        continue

                    inp = safe_nonneg_int(usage.get("input_tokens"))
                    out = safe_nonneg_int(usage.get("output_tokens"))
                    cw_total = safe_nonneg_int(usage.get("cache_creation_input_tokens"))
                    cr = safe_nonneg_int(usage.get("cache_read_input_tokens"))
                    total = inp + out + cw_total + cr
                    if total <= 0:
                        continue

                    cc_sub = as_dict(usage.get("cache_creation"))
                    cw_1h = min(cw_total, safe_nonneg_int(cc_sub.get("ephemeral_1h_input_tokens")))
                    cw_5m = cw_total - cw_1h

                    raw_model = safe_str(msg.get("model")) or safe_str(rec.get("model")) or "claude-sonnet-4-6"
                    if raw_model == "<synthetic>":
                        raw_model = "claude-sonnet-4-6"

                    mid = safe_str(msg.get("id")) or safe_str(rec.get("uuid"))
                    if not mid:
                        anon_counter += 1
                        mid = f"anon_{file_sid}_{anon_counter}"

                    project_path = safe_str(rec.get("cwd"), project_folder)
                    ev = UsageEvent(
                        source="claude_code",
                        host=host,
                        day=stamp.date().isoformat(),
                        timestamp_iso=stamp.isoformat(),
                        model=raw_model,
                        session_id=sid,
                        project=project_path,
                        deployment="cloud",
                        input_tokens=inp,
                        output_tokens=out,
                        cache_write_5m_tokens=cw_5m,
                        cache_write_1h_tokens=cw_1h,
                        cache_read_tokens=cr,
                        requests=1,
                    )

                    existing = by_msg_id.get(mid)
                    if existing is not None:
                        deduplicated += 1
                        if ev.total_tokens >= existing.total_tokens:
                            by_msg_id[mid] = ev
                    else:
                        by_msg_id[mid] = ev
        except OSError:
            unreadable_files += 1
            continue

    events: list[UsageEvent] = []
    for ev in by_msg_id.values():
        try:
            ev_dt = dt.datetime.fromisoformat(ev.timestamp_iso)
        except ValueError:
            continue
        if start_dt is not None and ev_dt < start_dt:
            continue
        if end_dt is not None and ev_dt >= end_dt:
            continue
        events.append(ev)
        if ev.session_id:
            counted_sessions.add(ev.session_id)

    return CollectorResult(
        source="claude_code",
        available=True,
        events=events,
        counted_sessions=counted_sessions,
        skipped_gateway_sessions=len(skipped_session_ids),
        deduplicated_records=deduplicated,
        files_scanned=files_scanned,
        diagnostics={
            "skipped_session_ids_count": len(skipped_session_ids),
            "unreadable_files": unreadable_files,
        },
    )
