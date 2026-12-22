"""OpenAI Codex CLI collector (sessions JSONL + optional state_5.sqlite).

Key invariants:
1. Splits cached_input_tokens out of input_tokens into cache_read_tokens so uncached
   input is never inflated and uncached_input + cache_read + output == total_tokens.
2. Distinguishes OpenAI cloud models (gpt*, o1*, o3*, o4*, codex*) from local
   open-source models (qwen*, llama*, deepseek*, glm*, mistral*, etc.).
3. Deduplicates against gateway session_ids and prevents overlap between JSONL rollouts
   and migrated state_5.sqlite thread rows.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import re
import socket
import sqlite3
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

CLOUD_OPENAI_PREFIXES = ("gpt", "o1", "o3", "o4", "codex", "chatgpt")
LOCAL_OSS_PREFIXES = ("qwen", "llama", "deepseek", "glm", "mistral", "gemma", "phi", "yi-", "codestral")
UUID_TAIL_RE = re.compile(r"([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$")


def classify_codex_model(model: Any, provider: Any = None) -> tuple[str, str]:
    """Return (normalized_model, deployment) where deployment is 'cloud' or 'local_oss'."""
    m = safe_str(model)
    prov = safe_str(provider).lower()
    low = m.lower()

    if low.startswith(LOCAL_OSS_PREFIXES):
        return m, "local_oss"
    if low.startswith(CLOUD_OPENAI_PREFIXES):
        return m, "cloud"
    if prov and prov not in ("openai", "azure", ""):
        return (m or f"{prov}-local"), "local_oss"
    if not m:
        return "gpt-codex", "cloud"
    return m, "cloud"


def _extract_session_id_from_filename(fp: Path) -> str:
    stem = fp.stem
    match = UUID_TAIL_RE.search(stem)
    return match.group(1) if match else stem


def collect_codex_cli(
    codex_dir: Path | str | None = None,
    *,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    skip_sessions: set[str] | None = None,
    include_sqlite: bool = True,
    sqlite_cache_read_ratio: float = 0.90,
    sqlite_output_ratio: float = 0.015,
    tz: dt.timezone = DEFAULT_TZ,
    host_label: str | None = None,
) -> CollectorResult:
    """Scan Codex CLI session JSONL files and optional state_5.sqlite database."""
    root = Path(
        codex_dir
        or os.environ.get("CODEX_HOME")
        or (Path.home() / ".codex")
    ).expanduser()
    host = host_label or socket.gethostname() or "local"

    try:
        if not root.exists():
            return CollectorResult(
                source="codex_cli",
                available=False,
                diagnostics={"codex_dir": str(root), "reason": "directory_not_found"},
            )
    except OSError as exc:
        return CollectorResult(
            source="codex_cli",
            available=False,
            diagnostics={"codex_dir": str(root), "error": str(exc)},
        )

    if root.name == "sessions":
        session_dirs = [root]
        sqlite_path = root.parent / "state_5.sqlite"
    else:
        session_dirs = [root / "sessions", root / "archived_sessions"]
        sqlite_path = root / "state_5.sqlite"

    skip = set(skip_sessions or ())
    events: list[UsageEvent] = []
    counted_sessions: set[str] = set()
    skipped_gateway: set[str] = set()
    seen_jsonl_sessions: set[str] = set()
    seen_rollout_paths: set[str] = set()
    deduplicated = 0
    files_scanned = 0
    unreadable_files = 0
    resets = 0
    sqlite_threads_counted = 0

    def _on_walk_err(_err: OSError) -> None:
        nonlocal unreadable_files
        unreadable_files += 1

    for sdir in session_dirs:
        try:
            if not sdir.exists() or not sdir.is_dir():
                continue
        except OSError:
            continue

        for dirpath, _, filenames in os.walk(sdir, onerror=_on_walk_err):
            for fn in sorted(filenames):
                if not fn.endswith(".jsonl"):
                    continue
                fp = Path(dirpath) / fn
                try:
                    st = fp.stat()
                except OSError:
                    unreadable_files += 1
                    continue

                sid = _extract_session_id_from_filename(fp)
                seen_rollout_paths.add(str(fp))
                try:
                    seen_rollout_paths.add(str(fp.resolve()))
                except OSError:
                    pass

                if sid in skip:
                    skipped_gateway.add(sid)
                    seen_jsonl_sessions.add(sid)
                    continue

                try:
                    fh = fp.open("r", encoding="utf-8", errors="ignore")
                except OSError:
                    unreadable_files += 1
                    continue

                files_scanned += 1
                model: str = ""
                provider: str = ""
                cwd: str = ""
                previous: dict[str, int] | None = None
                session_skipped = False
                file_events: list[UsageEvent] = []

                try:
                    with fh:
                        for line in fh:
                            try:
                                rec = json.loads(line)
                            except (ValueError, TypeError, RecursionError):
                                continue
                            if not isinstance(rec, dict):
                                continue

                            rec_type = safe_str(rec.get("type"))
                            payload = as_dict(rec.get("payload"))

                            if rec_type == "session_meta":
                                meta_id = safe_str(payload.get("id"))
                                if meta_id:
                                    sid = meta_id
                                if sid in skip:
                                    skipped_gateway.add(sid)
                                    seen_jsonl_sessions.add(sid)
                                    session_skipped = True
                                    break
                                p_cwd = safe_str(payload.get("cwd"))
                                if p_cwd:
                                    cwd = p_cwd
                                p_prov = safe_str(payload.get("model_provider"))
                                if p_prov:
                                    provider = p_prov
                                p_mdl = safe_str(payload.get("model"))
                                if p_mdl:
                                    model = p_mdl
                                continue

                            p_mdl = safe_str(payload.get("model")) or safe_str(rec.get("model"))
                            if p_mdl:
                                model = p_mdl
                            p_cwd = safe_str(payload.get("cwd"))
                            if p_cwd and not cwd:
                                cwd = p_cwd

                            is_tok = (safe_str(payload.get("type")) == "token_count") or (rec_type == "token_count")
                            if not is_tok:
                                continue

                            info = as_dict(payload.get("info")) or as_dict(rec.get("info"))
                            tot = as_dict(info.get("total_token_usage"))
                            if not tot:
                                continue

                            # Note: OpenAI responses/Codex may also include `input_tokens_details` (sometimes dict or malformed list);
                            # always check cached_input_tokens at top-level or inside as_dict(input_tokens_details).
                            in_details = as_dict(tot.get("input_tokens_details"))
                            cached_val = tot.get("cached_input_tokens")
                            if cached_val is None or isinstance(cached_val, (bool, dict, list)):
                                cached_val = in_details.get("cached_tokens", 0)

                            current = {
                                "input": safe_nonneg_int(tot.get("input_tokens")),
                                "cached": safe_nonneg_int(cached_val),
                                "output": safe_nonneg_int(tot.get("output_tokens")),
                            }

                            if previous is not None and current == previous:
                                deduplicated += 1
                                continue

                            is_reset = previous is not None and (
                                current["input"] < previous["input"]
                                or current["output"] < previous["output"]
                                or current["cached"] < previous["cached"]
                            )
                            if previous is None:
                                delta = dict(current)
                            elif is_reset:
                                resets += 1
                                last = as_dict(info.get("last_token_usage"))
                                if last:
                                    last_details = as_dict(last.get("input_tokens_details"))
                                    last_cached = last.get("cached_input_tokens")
                                    if last_cached is None or isinstance(last_cached, (bool, dict, list)):
                                        last_cached = last_details.get("cached_tokens", 0)
                                    delta = {
                                        "input": min(current["input"], safe_nonneg_int(last.get("input_tokens"))),
                                        "cached": min(current["cached"], safe_nonneg_int(last_cached)),
                                        "output": min(current["output"], safe_nonneg_int(last.get("output_tokens"))),
                                    }
                                else:
                                    delta = dict(current)
                            else:
                                delta = {
                                    "input": current["input"] - previous["input"],
                                    "cached": current["cached"] - previous["cached"],
                                    "output": current["output"] - previous["output"],
                                }

                            previous = current
                            stamp = safe_parse_timestamp(rec.get("timestamp"), st.st_mtime, tz)
                            if stamp is None:
                                continue

                            raw_in = max(0, delta["input"])
                            cached_read = min(raw_in, max(0, delta["cached"]))
                            uncached_in = raw_in - cached_read
                            out_tok = max(0, delta["output"])
                            if uncached_in + cached_read + out_tok <= 0:
                                continue

                            if start_dt is not None and stamp < start_dt:
                                continue
                            if end_dt is not None and stamp >= end_dt:
                                continue

                            norm_model, deployment = classify_codex_model(model, provider)
                            file_events.append(
                                UsageEvent(
                                    source="codex_cli",
                                    host=host,
                                    day=stamp.date().isoformat(),
                                    timestamp_iso=stamp.isoformat(),
                                    model=norm_model,
                                    session_id=sid,
                                    project=cwd,
                                    deployment=deployment,
                                    input_tokens=uncached_in,
                                    output_tokens=out_tok,
                                    cache_write_5m_tokens=0,
                                    cache_write_1h_tokens=0,
                                    cache_read_tokens=cached_read,
                                    requests=1,
                                )
                            )
                except OSError:
                    unreadable_files += 1
                    continue

                if not session_skipped:
                    seen_jsonl_sessions.add(sid)
                    if file_events:
                        for ev in file_events:
                            ev.session_id = sid
                        events.extend(file_events)
                        counted_sessions.add(sid)

    # Optional SQLite state fallback for threads whose rollout JSONL files were migrated/pruned
    try:
        has_sqlite = include_sqlite and sqlite_path.exists()
    except OSError:
        has_sqlite = False

    if has_sqlite:
        try:
            conn = sqlite3.connect(f"file:{sqlite_path}?mode=ro", uri=True)
            conn.row_factory = sqlite3.Row
            try:
                rows = conn.execute(
                    """
                    SELECT id, rollout_path, created_at, created_at_ms,
                           model_provider, model, cwd, tokens_used
                    FROM threads
                    WHERE tokens_used > 0
                    """
                ).fetchall()
            finally:
                conn.close()

            cr_ratio = max(0.0, min(0.98, float(sqlite_cache_read_ratio)))
            out_ratio = max(0.0, min(1.0 - cr_ratio, float(sqlite_output_ratio)))

            for r in rows:
                tid = safe_str(r["id"])
                rpath = safe_str(r["rollout_path"])
                if tid in skip:
                    skipped_gateway.add(tid)
                    continue
                if tid in seen_jsonl_sessions or (rpath and rpath in seen_rollout_paths):
                    continue

                raw_epoch = r["created_at_ms"] if r["created_at_ms"] is not None else r["created_at"]
                stamp = safe_parse_timestamp(raw_epoch, None, tz)
                if stamp is None:
                    continue

                if start_dt is not None and stamp < start_dt:
                    continue
                if end_dt is not None and stamp >= end_dt:
                    continue

                total_tok = safe_nonneg_int(r["tokens_used"])
                if total_tok <= 0:
                    continue

                cr_tok = int(total_tok * cr_ratio)
                out_tok = int(total_tok * out_ratio)
                in_tok = total_tok - cr_tok - out_tok

                norm_model, deployment = classify_codex_model(r["model"], r["model_provider"])
                events.append(
                    UsageEvent(
                        source="codex_cli",
                        host=host,
                        day=stamp.date().isoformat(),
                        timestamp_iso=stamp.isoformat(),
                        model=norm_model,
                        session_id=tid,
                        project=safe_str(r["cwd"]),
                        deployment=deployment,
                        input_tokens=in_tok,
                        output_tokens=out_tok,
                        cache_write_5m_tokens=0,
                        cache_write_1h_tokens=0,
                        cache_read_tokens=cr_tok,
                        requests=1,
                    )
                )
                if tid:
                    counted_sessions.add(tid)
                sqlite_threads_counted += 1
        except (sqlite3.Error, OSError) as exc:
            return CollectorResult(
                source="codex_cli",
                available=True,
                events=events,
                counted_sessions=counted_sessions,
                skipped_gateway_sessions=len(skipped_gateway),
                deduplicated_records=deduplicated,
                files_scanned=files_scanned,
                diagnostics={
                    "sqlite_error": str(exc),
                    "resets": resets,
                    "unreadable_files": unreadable_files,
                },
            )

    cloud_tokens = sum(e.total_tokens for e in events if e.deployment == "cloud")
    local_oss_tokens = sum(e.total_tokens for e in events if e.deployment == "local_oss")

    return CollectorResult(
        source="codex_cli",
        available=True,
        events=events,
        counted_sessions=counted_sessions,
        skipped_gateway_sessions=len(skipped_gateway),
        deduplicated_records=deduplicated,
        files_scanned=files_scanned,
        diagnostics={
            "resets": resets,
            "sqlite_threads_counted": sqlite_threads_counted,
            "cloud_tokens": cloud_tokens,
            "local_oss_tokens": local_oss_tokens,
            "unreadable_files": unreadable_files,
        },
    )
