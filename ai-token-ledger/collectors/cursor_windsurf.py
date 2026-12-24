"""Cursor & Windsurf local SQLite (`state.vscdb`) read-only conversation & token collector.

Probes standard Cursor and Windsurf `globalStorage/state.vscdb` and
`workspaceStorage/*/state.vscdb` databases in strict read-only mode.
Uses exact token counts when recorded by the IDE, or falls back to transparent
`chars / 4` token estimation (`is_estimated=True`) so Cursor/Windsurf users get
out-of-the-box usage and ROI cards without altering exact CLI source accounting.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import socket
import sqlite3
import sys
import urllib.parse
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


def estimate_text_tokens(text: str) -> int:
    """Estimate token count from character length (ceil(chars / 4), minimum 1 for non-empty)."""
    s = (text or "").strip()
    if not s:
        return 0
    return max(1, (len(s) + 3) // 4)


def default_ide_user_dirs(app_name: str) -> list[Path]:
    """Return standard OS-specific User directories for Cursor or Windsurf."""
    home = Path.home()
    candidates: list[Path] = []
    if sys.platform == "darwin":
        candidates.append(home / "Library" / "Application Support" / app_name / "User")
    elif os.name == "nt":
        appdata = os.environ.get("APPDATA")
        if appdata:
            candidates.append(Path(appdata) / app_name / "User")
        candidates.append(home / "AppData" / "Roaming" / app_name / "User")
    else:
        xdg = os.environ.get("XDG_CONFIG_HOME")
        if xdg:
            candidates.append(Path(xdg) / app_name / "User")
        candidates.append(home / ".config" / app_name / "User")
        candidates.append(home / f".{app_name.lower()}" / "User")
    out: list[Path] = []
    seen: set[str] = set()
    for c in candidates:
        key = str(c)
        if key not in seen:
            seen.add(key)
            out.append(c)
    return out


def discover_vscdb_files(root_dir: Path) -> list[tuple[Path, str]]:
    """Find `(state_vscdb_path, workspace_hint)` under a User dir, storage dir, or direct file."""
    found: list[tuple[Path, str]] = []
    try:
        if not root_dir.exists():
            return found
        if root_dir.is_file() and root_dir.name.endswith(".vscdb"):
            return [(root_dir, "")]
        if not root_dir.is_dir():
            return found
    except OSError:
        return found

    direct = root_dir / "state.vscdb"
    try:
        if direct.is_file():
            found.append((direct, _read_workspace_json_folder(root_dir)))
    except OSError:
        pass

    gs = root_dir / "globalStorage" / "state.vscdb"
    try:
        if gs.is_file():
            found.append((gs, ""))
    except OSError:
        pass

    ws_root = root_dir / "workspaceStorage"
    try:
        if ws_root.is_dir():
            with os.scandir(ws_root) as it:
                entries = sorted(list(it), key=lambda e: e.name)
            for entry in entries:
                try:
                    if not entry.is_dir(follow_symlinks=False):
                        continue
                    db_p = Path(entry.path) / "state.vscdb"
                    if db_p.is_file():
                        found.append((db_p, _read_workspace_json_folder(Path(entry.path))))
                except OSError:
                    continue
    except OSError:
        pass

    return found


def _read_workspace_json_folder(ws_dir: Path) -> str:
    wj = ws_dir / "workspace.json"
    try:
        if not wj.is_file():
            return ""
        doc = json.loads(wj.read_text(encoding="utf-8", errors="ignore"))
        if not isinstance(doc, dict):
            return ""
        raw_uri = safe_str(doc.get("folder") or doc.get("workspace"))
        if raw_uri.startswith("file://"):
            parsed = urllib.parse.urlparse(raw_uri)
            return urllib.parse.unquote(parsed.path)
        return raw_uri
    except Exception:
        return ""


def _decode_blob(val: Any) -> Any:
    if val is None:
        return None
    if isinstance(val, bytes):
        try:
            s = val.decode("utf-8", errors="ignore").strip()
        except Exception:
            return None
    elif isinstance(val, str):
        s = val.strip()
    else:
        return None
    if not s or s[0] not in ("{", "["):
        return None
    try:
        return json.loads(s)
    except Exception:
        return None


def _normalize_ide_model(raw_model: str, ide_brand: str) -> str:
    m = safe_str(raw_model).strip()
    if not m or m.lower() in ("default", "auto", "unknown", "(unknown)", "cursor-small", "fast"):
        return "claude-sonnet-4-6"
    low = m.lower()
    # Map common Cursor / Windsurf display labels to canonical pricing keys
    alias_map = {
        "claude-3.5-sonnet": "claude-3-5-sonnet",
        "claude-3.7-sonnet": "claude-3-7-sonnet",
        "claude-3.7-sonnet-thinking": "claude-3-7-sonnet",
        "claude-4-sonnet": "claude-sonnet-4",
        "claude-4.5-sonnet": "claude-sonnet-4-5",
        "claude-4.6-sonnet": "claude-sonnet-4-6",
        "claude-4-opus": "claude-opus-4",
        "claude-4.6-opus": "claude-opus-4-6",
        "SWE-1": "claude-sonnet-4-6",
        "swe-1": "claude-sonnet-4-6",
        "cascade-base": "claude-sonnet-4-6",
    }
    if m in alias_map:
        return alias_map[m]
    if low in alias_map:
        return alias_map[low]
    return m


def _extract_bubble_text(bubble: dict[str, Any]) -> str:
    for key in ("text", "rawText", "markdown", "content", "message", "response"):
        val = bubble.get(key)
        if isinstance(val, str) and val.strip():
            return val.strip()
        if isinstance(val, list):
            parts = []
            for item in val:
                if isinstance(item, str) and item.strip():
                    parts.append(item.strip())
                elif isinstance(item, dict):
                    t = item.get("text") or item.get("content")
                    if isinstance(t, str) and t.strip():
                        parts.append(t.strip())
            if parts:
                return "\n".join(parts)
    return ""


def _normalize_bubble_role(bubble: dict[str, Any]) -> str:
    raw_type = bubble.get("type")
    if raw_type in (1, "1", "user", "human", "USER", "HUMAN"):
        return "user"
    if raw_type in (2, "2", "ai", "assistant", "bot", "model", "AI", "ASSISTANT"):
        return "assistant"
    raw_role = safe_str(bubble.get("role") or bubble.get("speaker") or bubble.get("sender")).lower()
    if raw_role in ("user", "human"):
        return "user"
    if raw_role in ("assistant", "ai", "model", "bot"):
        return "assistant"
    return ""


def _extract_bubble_tokens(bubble: dict[str, Any], role: str, text: str) -> tuple[int, int, int, bool]:
    """Return (input_tokens, output_tokens, cache_read_tokens, is_estimated)."""
    tc = as_dict(bubble.get("tokenCount")) or as_dict(bubble.get("usage"))
    if tc:
        inp = safe_nonneg_int(tc.get("inputTokens") if tc.get("inputTokens") is not None else tc.get("input_tokens"))
        out = safe_nonneg_int(tc.get("outputTokens") if tc.get("outputTokens") is not None else tc.get("output_tokens"))
        cr = safe_nonneg_int(
            tc.get("cacheReadTokens")
            if tc.get("cacheReadTokens") is not None
            else tc.get("cache_read_input_tokens")
        )
        if inp + out + cr > 0:
            return inp, out, cr, False

    est = estimate_text_tokens(text)
    if est <= 0:
        return 0, 0, 0, True
    if role == "user":
        return est, 0, 0, True
    return 0, est, 0, True


def _extract_from_vscdb(
    db_path: Path,
    *,
    ide_brand: str,
    workspace_hint: str,
    fallback_mtime: float,
    tz: dt.timezone,
    seen_turn_keys: set[str],
) -> tuple[list[UsageEvent], set[str], int, str]:
    """Extract deduplicated UsageEvents from a single `state.vscdb` file."""
    events: list[UsageEvent] = []
    sessions: set[str] = set()
    dedup = 0
    host = socket.gethostname() or "local"

    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=3.0)
    except sqlite3.Error:
        return events, sessions, dedup, "open_failed"

    try:
        tables = {
            str(r[0])
            for r in conn.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
        }

        def record_bubble(
            conv_id: str,
            turn_id: str,
            bubble: dict[str, Any],
            default_model: str,
            conv_ts: Any,
            project: str,
        ) -> None:
            nonlocal dedup
            role = _normalize_bubble_role(bubble)
            if not role:
                return
            text = _extract_bubble_text(bubble)
            inp, out, cr, is_est = _extract_bubble_tokens(bubble, role, text)
            if inp + out + cr <= 0:
                return

            dedup_key = f"{ide_brand}:{conv_id}:{turn_id}"
            if dedup_key in seen_turn_keys:
                dedup += 1
                return
            seen_turn_keys.add(dedup_key)

            raw_ts = (
                bubble.get("createdAt")
                or bubble.get("timestamp")
                or bubble.get("time")
                or as_dict(bubble.get("timingInfo")).get("clientStartTime")
                or conv_ts
            )
            stamp = safe_parse_timestamp(raw_ts, fallback_mtime, tz)
            if stamp is None:
                return

            b_model = (
                safe_str(bubble.get("modelType"))
                or safe_str(bubble.get("model"))
                or safe_str(as_dict(bubble.get("modelInfo")).get("modelName"))
                or default_model
            )
            norm_model = _normalize_ide_model(b_model, ide_brand)
            sid = f"{ide_brand}:{conv_id}"
            sessions.add(sid)
            events.append(
                UsageEvent(
                    source="cursor_ide",
                    host=host,
                    day=stamp.date().isoformat(),
                    timestamp_iso=stamp.isoformat(),
                    model=norm_model,
                    session_id=sid,
                    project=project,
                    deployment="cloud",
                    input_tokens=inp,
                    output_tokens=out,
                    cache_write_5m_tokens=0,
                    cache_write_1h_tokens=0,
                    cache_read_tokens=cr,
                    requests=1 if role == "assistant" else 0,
                    is_estimated=is_est,
                )
            )

        # 1. ItemTable (chatdata / composerData / Windsurf cascade)
        if "ItemTable" in tables:
            rows = conn.execute(
                "SELECT key, value FROM ItemTable WHERE "
                "key IN ('workbench.panel.aichat.view.aichat.chatdata', 'composer.composerData', "
                "'codeium.windsurf.cascadePanelState') "
                "OR key LIKE '%chatdata%' OR key LIKE '%composerData%' OR key LIKE '%cascade%'"
            ).fetchall()
            for key, raw_val in rows:
                doc = _decode_blob(raw_val)
                if not isinstance(doc, dict):
                    continue
                tabs = doc.get("tabs")
                if isinstance(tabs, list):
                    for t_idx, tab in enumerate(tabs):
                        if not isinstance(tab, dict):
                            continue
                        cid = safe_str(tab.get("tabId") or tab.get("id"), f"tab-{t_idx}")
                        c_ts = tab.get("lastSendTime") or tab.get("createdAt")
                        c_model = safe_str(tab.get("modelType") or tab.get("model"))
                        bubbles = tab.get("bubbles") or tab.get("messages") or []
                        if isinstance(bubbles, list):
                            for b_idx, b in enumerate(bubbles):
                                if isinstance(b, dict):
                                    bid = safe_str(b.get("id") or b.get("bubbleId"), f"b-{b_idx}")
                                    record_bubble(cid, bid, b, c_model, c_ts, workspace_hint)

                composers = doc.get("allComposers") or doc.get("composers") or doc.get("conversations")
                if isinstance(composers, list):
                    for c_idx, comp in enumerate(composers):
                        if not isinstance(comp, dict):
                            continue
                        cid = safe_str(
                            comp.get("composerId") or comp.get("id") or comp.get("cascadeId"),
                            f"comp-{c_idx}",
                        )
                        c_ts = comp.get("lastUpdatedAt") or comp.get("createdAt")
                        c_model = safe_str(
                            comp.get("model")
                            or as_dict(comp.get("modelConfig")).get("modelName")
                        )
                        conv = comp.get("conversation") or comp.get("messages") or comp.get("steps") or []
                        if isinstance(conv, list):
                            for m_idx, b in enumerate(conv):
                                if isinstance(b, dict):
                                    bid = safe_str(b.get("bubbleId") or b.get("id"), f"m-{m_idx}")
                                    record_bubble(cid, bid, b, c_model, c_ts, workspace_hint)

        # 2. cursorDiskKV (Cursor 0.43+ / 1.x globalStorage split composerData & bubbleId rows)
        if "cursorDiskKV" in tables:
            comp_meta: dict[str, tuple[str, Any, str]] = {}
            inline_bubbles: list[tuple[str, str, dict[str, Any], str, Any, str]] = []
            for key, raw_val in conn.execute(
                "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'composerData:%'"
            ).fetchall():
                key_s = safe_str(key)
                cid = key_s.split(":", 1)[1] if ":" in key_s else key_s
                doc = _decode_blob(raw_val)
                if not isinstance(doc, dict):
                    continue
                c_ts = doc.get("createdAt") or doc.get("lastUpdatedAt")
                c_model = safe_str(
                    doc.get("model") or as_dict(doc.get("modelConfig")).get("modelName")
                )
                c_proj = safe_str(doc.get("workspacePath") or workspace_hint)
                comp_meta[cid] = (c_model, c_ts, c_proj)
                conv = doc.get("conversation")
                if isinstance(conv, list):
                    for m_idx, b in enumerate(conv):
                        if isinstance(b, dict):
                            bid = safe_str(b.get("bubbleId") or b.get("id"), f"kv-{m_idx}")
                            inline_bubbles.append((cid, bid, b, c_model, c_ts, c_proj))

            for cid, bid, b, c_model, c_ts, c_proj in inline_bubbles:
                record_bubble(cid, bid, b, c_model, c_ts, c_proj)

            for key, raw_val in conn.execute(
                "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'bubbleId:%'"
            ).fetchall():
                parts = safe_str(key).split(":", 2)
                if len(parts) < 3:
                    continue
                _, cid, bid = parts
                b = _decode_blob(raw_val)
                if not isinstance(b, dict):
                    continue
                c_model, c_ts, c_proj = comp_meta.get(cid, ("", None, workspace_hint))
                record_bubble(cid, bid, b, c_model, c_ts, c_proj)
    except sqlite3.Error:
        pass
    finally:
        try:
            conn.close()
        except Exception:
            pass

    # Ensure every session with only user prompts still counts >=1 request when events exist
    for ev in events:
        if ev.requests < 0:
            ev.requests = 0
    return events, sessions, dedup, "ok"


def collect_cursor_windsurf(
    cursor_dir: Path | str | None = None,
    windsurf_dir: Path | str | None = None,
    *,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
    host_label: str | None = None,
    allow_default_home_probe: bool = True,
) -> CollectorResult:
    """Scan local Cursor & Windsurf SQLite state.vscdb stores safely in read-only mode."""
    host = host_label or socket.gethostname() or "local"
    roots: list[tuple[str, Path]] = []

    env_cursor = os.environ.get("CURSOR_STORAGE_DIR", "").strip()
    env_windsurf = os.environ.get("WINDSURF_STORAGE_DIR", "").strip()

    if cursor_dir is not None:
        roots.append(("cursor", Path(cursor_dir).expanduser()))
    elif env_cursor:
        roots.append(("cursor", Path(env_cursor).expanduser()))
    elif allow_default_home_probe:
        for p in default_ide_user_dirs("Cursor"):
            roots.append(("cursor", p))

    if windsurf_dir is not None:
        roots.append(("windsurf", Path(windsurf_dir).expanduser()))
    elif env_windsurf:
        roots.append(("windsurf", Path(env_windsurf).expanduser()))
    elif allow_default_home_probe:
        for p in default_ide_user_dirs("Windsurf"):
            roots.append(("windsurf", p))

    db_candidates: list[tuple[str, Path, str, float]] = []
    seen_db_paths: set[str] = set()
    for brand, root in roots:
        for db_p, ws_hint in discover_vscdb_files(root):
            try:
                resolved = str(db_p.resolve())
                st = db_p.stat()
            except OSError:
                continue
            if resolved in seen_db_paths:
                continue
            seen_db_paths.add(resolved)
            db_candidates.append((brand, db_p, ws_hint, st.st_mtime))

    if not db_candidates:
        return CollectorResult(
            source="cursor_ide",
            available=False,
            diagnostics={"reason": "no_vscdb_found"},
        )

    seen_turn_keys: set[str] = set()
    all_events: list[UsageEvent] = []
    counted_sessions: set[str] = set()
    deduplicated = 0
    files_scanned = 0

    for brand, db_p, ws_hint, mtime in db_candidates:
        files_scanned += 1
        evs, _, dedup, _ = _extract_from_vscdb(
            db_p,
            ide_brand=brand,
            workspace_hint=ws_hint,
            fallback_mtime=mtime,
            tz=tz,
            seen_turn_keys=seen_turn_keys,
        )
        deduplicated += dedup
        for ev in evs:
            ev.host = host
            try:
                ev_dt = dt.datetime.fromisoformat(ev.timestamp_iso)
            except ValueError:
                continue
            if start_dt is not None and ev_dt < start_dt:
                continue
            if end_dt is not None and ev_dt >= end_dt:
                continue
            all_events.append(ev)
            if ev.session_id:
                counted_sessions.add(ev.session_id)

    estimated_tok = sum(e.total_tokens for e in all_events if e.is_estimated)
    exact_tok = sum(e.total_tokens for e in all_events if not e.is_estimated)

    return CollectorResult(
        source="cursor_ide",
        available=True,
        events=all_events,
        counted_sessions=counted_sessions,
        deduplicated_records=deduplicated,
        files_scanned=files_scanned,
        diagnostics={
            "estimated_tokens": estimated_tok,
            "exact_tokens": exact_tok,
        },
    )
