"""Web AI conversation export importer (ChatGPT, Claude Web, DeepSeek `conversations.json`).

Supports both CLI (`--import-json <path>`) and Web Dashboard (`:8795` drag-and-drop)
without any third-party dependencies. Automatically detects export format and estimates
token usage (`chars / 4`, marked `is_estimated=True`) when exact API usage is absent.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import socket
from pathlib import Path
from typing import Any, Sequence

from collectors import (
    CollectorResult,
    DEFAULT_TZ,
    UsageEvent,
    as_dict,
    safe_nonneg_int,
    safe_parse_timestamp,
    safe_str,
)
from collectors.cursor_windsurf import estimate_text_tokens


def _normalize_export_model(raw_model: str, platform: str, has_thinking: bool = False) -> str:
    m = safe_str(raw_model).strip()
    low = m.lower()
    if platform == "deepseek":
        if has_thinking or "reasoner" in low or "r1" in low:
            return "deepseek-r1"
        if not m or low in ("default", "deepseek", "deepseek_chat"):
            return "deepseek-v3"
        return m
    if platform == "claude":
        if not m or low in ("default", "claude"):
            return "claude-sonnet-4-6"
        return m
    # ChatGPT / generic OpenAI export
    if not m or low in ("default", "auto", "text-davinci-002-render-sha"):
        return "gpt-4o"
    if low.startswith("gpt-4o-mini"):
        return "gpt-4o-mini"
    if low.startswith("gpt-4o"):
        return "gpt-4o"
    if low.startswith("gpt-4-"):
        return "gpt-4.1"
    return m


def _ordered_mapping_nodes(mapping: dict[str, Any]) -> list[tuple[str, dict[str, Any]]]:
    """Traverse ChatGPT/DeepSeek `mapping` DAG in conversation order (root -> children)."""
    children_map: dict[str, list[str]] = {}
    roots: list[str] = []
    for nid, node in mapping.items():
        if not isinstance(node, dict):
            continue
        parent = node.get("parent")
        if not parent or parent not in mapping:
            roots.append(str(nid))
        else:
            p_str = str(parent)
            children_map.setdefault(p_str, []).append(str(nid))

    visited: set[str] = set()
    ordered: list[tuple[str, dict[str, Any]]] = []
    stack = list(reversed(roots))
    while stack:
        nid = stack.pop()
        if nid in visited:
            continue
        visited.add(nid)
        node = mapping.get(nid)
        if isinstance(node, dict):
            ordered.append((nid, node))
            kids = children_map.get(nid) or node.get("children") or []
            if isinstance(kids, list):
                for kid in reversed(kids):
                    ks = str(kid)
                    if ks in mapping and ks not in visited:
                        stack.append(ks)

    for nid, node in mapping.items():
        ns = str(nid)
        if ns not in visited and isinstance(node, dict):
            ordered.append((ns, node))
    return ordered


def _extract_chatgpt_or_deepseek_mapping(
    conv: dict[str, Any],
    *,
    conv_idx: int,
    fallback_mtime: float,
    tz: dt.timezone,
    host: str,
    seen_keys: set[str],
) -> tuple[list[UsageEvent], str, int]:
    mapping = conv.get("mapping")
    if not isinstance(mapping, dict):
        return [], "", 0

    cid = safe_str(conv.get("id") or conv.get("conversation_id") or conv.get("uuid"), f"conv-{conv_idx}")
    conv_ts = conv.get("create_time") or conv.get("inserted_at") or conv.get("created_at") or conv.get("update_time")
    default_slug = safe_str(conv.get("default_model_slug") or conv.get("model"))

    # Detect DeepSeek mapping by checking whether any node message carries `fragments` or `inserted_at`
    is_deepseek = bool(conv.get("inserted_at")) or "deepseek" in default_slug.lower()
    for node in mapping.values():
        if isinstance(node, dict) and isinstance(node.get("message"), dict):
            msg_probe = node["message"]
            if isinstance(msg_probe.get("fragments"), list) or "reasoning_content" in msg_probe:
                is_deepseek = True
                break

    platform = "deepseek" if is_deepseek else "chatgpt"
    events: list[UsageEvent] = []
    dedup = 0

    for n_idx, (nid, node) in enumerate(_ordered_mapping_nodes(mapping)):
        msg = node.get("message")
        if not isinstance(msg, dict):
            continue
        meta = as_dict(msg.get("metadata"))
        if meta.get("is_visually_hidden_from_conversation") is True:
            continue

        msg_ts = msg.get("create_time") or msg.get("inserted_at") or msg.get("created_at") or conv_ts
        stamp = safe_parse_timestamp(msg_ts, fallback_mtime, tz)
        if stamp is None:
            continue

        # Case 1: DeepSeek official `fragments` array (`REQUEST`, `RESPONSE`, `THINK`)
        fragments = msg.get("fragments")
        if isinstance(fragments, list) and fragments:
            req_chars = 0
            resp_chars = 0
            has_think = False
            for frag in fragments:
                if not isinstance(frag, dict):
                    continue
                ftype = safe_str(frag.get("type")).upper()
                fcontent = safe_str(frag.get("content"))
                if not fcontent:
                    continue
                if ftype in ("REQUEST", "USER", "PROMPT"):
                    req_chars += estimate_text_tokens(fcontent)
                elif ftype in ("THINK", "REASONING"):
                    has_think = True
                    resp_chars += estimate_text_tokens(fcontent)
                elif ftype in ("RESPONSE", "ASSISTANT", "TEXT"):
                    resp_chars += estimate_text_tokens(fcontent)
            if req_chars + resp_chars <= 0:
                continue
            dedup_key = f"deepseek:{cid}:{safe_str(msg.get('id'), nid)}"
            if dedup_key in seen_keys:
                dedup += 1
                continue
            seen_keys.add(dedup_key)
            model_name = _normalize_export_model(
                safe_str(msg.get("model") or meta.get("model_slug") or default_slug),
                "deepseek",
                has_thinking=has_think,
            )
            events.append(
                UsageEvent(
                    source="web_chat_import",
                    host=host,
                    day=stamp.date().isoformat(),
                    timestamp_iso=stamp.isoformat(),
                    model=model_name,
                    session_id=f"deepseek:{cid}",
                    project="Web Export (DeepSeek)",
                    deployment="cloud",
                    input_tokens=req_chars,
                    output_tokens=resp_chars,
                    requests=1 if resp_chars > 0 else 0,
                    is_estimated=True,
                )
            )
            continue

        # Case 2: ChatGPT (or standard author/role node)
        author = as_dict(msg.get("author"))
        role = safe_str(author.get("role") or msg.get("role")).lower()
        if role not in ("user", "assistant", "human"):
            continue
        is_user = role in ("user", "human")

        content_obj = msg.get("content")
        text_parts: list[str] = []
        if isinstance(content_obj, str):
            text_parts.append(content_obj)
        elif isinstance(content_obj, dict):
            ctype = safe_str(content_obj.get("content_type")).lower()
            if ctype in ("user_editable_context", "system_error", "thoughts"):
                if ctype != "thoughts":
                    continue
            parts = content_obj.get("parts")
            if isinstance(parts, list):
                for p in parts:
                    if isinstance(p, str) and p.strip():
                        text_parts.append(p)
                    elif isinstance(p, dict) and isinstance(p.get("text"), str) and p["text"].strip():
                        text_parts.append(p["text"])
            elif isinstance(content_obj.get("text"), str):
                text_parts.append(content_obj["text"])

        reasoning_txt = safe_str(msg.get("reasoning_content"))
        if reasoning_txt:
            text_parts.append(reasoning_txt)

        joined = "\n".join(text_parts).strip()
        if not joined:
            continue

        usage = as_dict(msg.get("usage")) or as_dict(meta.get("usage"))
        exact_in = safe_nonneg_int(usage.get("prompt_tokens") or usage.get("input_tokens"))
        exact_out = safe_nonneg_int(usage.get("completion_tokens") or usage.get("output_tokens"))
        if exact_in + exact_out > 0:
            inp, out, is_est = exact_in, exact_out, False
        else:
            est = estimate_text_tokens(joined)
            inp = est if is_user else 0
            out = 0 if is_user else est
            is_est = True

        mid = safe_str(msg.get("id"), f"{nid}-{n_idx}")
        dedup_key = f"{platform}:{cid}:{mid}"
        if dedup_key in seen_keys:
            dedup += 1
            continue
        seen_keys.add(dedup_key)

        raw_m = safe_str(meta.get("model_slug") or meta.get("default_model_slug") or msg.get("model") or default_slug)
        model_name = _normalize_export_model(raw_m, platform, has_thinking=bool(reasoning_txt))
        proj_label = "Web Export (DeepSeek)" if platform == "deepseek" else "Web Export (ChatGPT)"

        events.append(
            UsageEvent(
                source="web_chat_import",
                host=host,
                day=stamp.date().isoformat(),
                timestamp_iso=stamp.isoformat(),
                model=model_name,
                session_id=f"{platform}:{cid}",
                project=proj_label,
                deployment="cloud",
                input_tokens=inp,
                output_tokens=out,
                requests=0 if is_user else 1,
                is_estimated=is_est,
            )
        )

    return events, f"{platform}:{cid}" if events else "", dedup


def _extract_claude_or_flat_messages(
    conv: dict[str, Any],
    *,
    conv_idx: int,
    fallback_mtime: float,
    tz: dt.timezone,
    host: str,
    seen_keys: set[str],
) -> tuple[list[UsageEvent], str, int]:
    is_claude = isinstance(conv.get("chat_messages"), list)
    msg_list = conv.get("chat_messages") if is_claude else (conv.get("messages") or conv.get("history"))
    if not isinstance(msg_list, list):
        return [], "", 0

    cid = safe_str(
        conv.get("uuid") or conv.get("id") or conv.get("conversation_id") or conv.get("session_id"),
        f"flat-{conv_idx}",
    )
    conv_ts = conv.get("created_at") or conv.get("inserted_at") or conv.get("create_time") or conv.get("updated_at")
    conv_model = safe_str(conv.get("model"))

    if is_claude:
        platform = "claude"
    elif "deepseek" in conv_model.lower() or any(
        isinstance(m, dict) and ("reasoning_content" in m or "deepseek" in safe_str(m.get("model")).lower())
        for m in msg_list[:6]
    ):
        platform = "deepseek"
    elif "claude" in conv_model.lower():
        platform = "claude"
    else:
        platform = "chatgpt"

    proj_labels = {
        "claude": "Web Export (Claude)",
        "deepseek": "Web Export (DeepSeek)",
        "chatgpt": "Web Export (ChatGPT)",
    }

    events: list[UsageEvent] = []
    dedup = 0

    for m_idx, m in enumerate(msg_list):
        if not isinstance(m, dict):
            continue
        sender = safe_str(m.get("sender") or m.get("role") or as_dict(m.get("author")).get("role")).lower()
        if sender in ("human", "user"):
            is_user = True
        elif sender in ("assistant", "ai", "model", "bot"):
            is_user = False
        else:
            continue

        txt = m.get("text") if isinstance(m.get("text"), str) else ""
        if not txt:
            c_field = m.get("content")
            if isinstance(c_field, str):
                txt = c_field
            elif isinstance(c_field, list):
                parts = []
                for blk in c_field:
                    if isinstance(blk, str):
                        parts.append(blk)
                    elif isinstance(blk, dict) and safe_str(blk.get("type")) in ("text", "thinking", ""):
                        t_sub = blk.get("text") or blk.get("thinking") or blk.get("content")
                        if isinstance(t_sub, str):
                            parts.append(t_sub)
                txt = "\n".join(parts)

        reasoning = safe_str(m.get("reasoning_content"))
        if reasoning:
            txt = f"{txt}\n{reasoning}".strip()
        txt = txt.strip()
        if not txt:
            continue

        m_ts = m.get("created_at") or m.get("inserted_at") or m.get("timestamp") or m.get("create_time") or conv_ts
        stamp = safe_parse_timestamp(m_ts, fallback_mtime, tz)
        if stamp is None:
            continue

        mid = safe_str(m.get("uuid") or m.get("id"), f"m-{m_idx}")
        dedup_key = f"{platform}:{cid}:{mid}"
        if dedup_key in seen_keys:
            dedup += 1
            continue
        seen_keys.add(dedup_key)

        usage = as_dict(m.get("usage"))
        exact_in = safe_nonneg_int(usage.get("input_tokens") or usage.get("prompt_tokens"))
        exact_out = safe_nonneg_int(usage.get("output_tokens") or usage.get("completion_tokens"))
        if exact_in + exact_out > 0:
            inp, out, is_est = exact_in, exact_out, False
        else:
            est = estimate_text_tokens(txt)
            inp = est if is_user else 0
            out = 0 if is_user else est
            is_est = True

        model_name = _normalize_export_model(
            safe_str(m.get("model") or conv_model),
            platform,
            has_thinking=bool(reasoning),
        )
        events.append(
            UsageEvent(
                source="web_chat_import",
                host=host,
                day=stamp.date().isoformat(),
                timestamp_iso=stamp.isoformat(),
                model=model_name,
                session_id=f"{platform}:{cid}",
                project=proj_labels[platform],
                deployment="cloud",
                input_tokens=inp,
                output_tokens=out,
                requests=0 if is_user else 1,
                is_estimated=is_est,
            )
        )

    return events, f"{platform}:{cid}" if events else "", dedup


def parse_web_export_payload(
    payload: Any,
    *,
    fallback_mtime: float | None = None,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
    host_label: str | None = None,
    seen_keys: set[str] | None = None,
) -> tuple[list[UsageEvent], set[str], int]:
    """Parse decoded JSON payload (list or wrapper dict) from ChatGPT / Claude / DeepSeek export."""
    if isinstance(payload, (bytes, bytearray)):
        payload = json.loads(payload.decode("utf-8", errors="ignore"))
    elif isinstance(payload, str):
        payload = json.loads(payload)

    if isinstance(payload, dict):
        if isinstance(payload.get("conversations"), list):
            convs = payload["conversations"]
        elif isinstance(payload.get("data"), list):
            convs = payload["data"]
        elif "mapping" in payload or "chat_messages" in payload or "messages" in payload:
            convs = [payload]
        else:
            convs = []
    elif isinstance(payload, list):
        convs = payload
    else:
        convs = []

    eff_mtime = fallback_mtime if fallback_mtime is not None else dt.datetime.now(tz).timestamp()
    host = host_label or socket.gethostname() or "local"
    dedup_set = seen_keys if seen_keys is not None else set()

    out_events: list[UsageEvent] = []
    sessions: set[str] = set()
    dedup_total = 0

    for idx, conv in enumerate(convs):
        if not isinstance(conv, dict):
            continue
        if isinstance(conv.get("mapping"), dict):
            evs, sid, dup = _extract_chatgpt_or_deepseek_mapping(
                conv,
                conv_idx=idx,
                fallback_mtime=eff_mtime,
                tz=tz,
                host=host,
                seen_keys=dedup_set,
            )
        else:
            evs, sid, dup = _extract_claude_or_flat_messages(
                conv,
                conv_idx=idx,
                fallback_mtime=eff_mtime,
                tz=tz,
                host=host,
                seen_keys=dedup_set,
            )
        dedup_total += dup
        for ev in evs:
            try:
                ev_dt = dt.datetime.fromisoformat(ev.timestamp_iso)
            except ValueError:
                continue
            if start_dt is not None and ev_dt < start_dt:
                continue
            if end_dt is not None and ev_dt >= end_dt:
                continue
            out_events.append(ev)
            if sid:
                sessions.add(sid)

    return out_events, sessions, dedup_total


def collect_web_exports(
    json_paths: Sequence[Path | str] | Path | str | None = None,
    *,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
    host_label: str | None = None,
) -> CollectorResult:
    """Load one or more exported `conversations.json` files (ChatGPT / Claude / DeepSeek)."""
    raw_list: list[Path] = []
    if isinstance(json_paths, (str, Path)):
        raw_list.append(Path(json_paths).expanduser())
    elif isinstance(json_paths, Sequence):
        for p in json_paths:
            if p:
                raw_list.append(Path(p).expanduser())

    env_paths = os.environ.get("LEDGER_IMPORT_JSON", "").strip()
    if env_paths:
        for part in env_paths.split(os.pathsep):
            if part.strip():
                raw_list.append(Path(part.strip()).expanduser())

    if not raw_list:
        return CollectorResult(
            source="web_chat_import",
            available=False,
            diagnostics={"reason": "not_configured"},
        )

    seen_keys: set[str] = set()
    events: list[UsageEvent] = []
    sessions: set[str] = set()
    dedup = 0
    files_scanned = 0
    errors: list[str] = []

    for fp in raw_list:
        try:
            if fp.is_dir():
                candidates = sorted(fp.glob("*.json"))
            else:
                candidates = [fp]
        except OSError as exc:
            errors.append(f"{fp}: {exc}")
            continue

        for cand in candidates:
            try:
                st = cand.stat()
                raw_bytes = cand.read_bytes()
                evs, sess, dup = parse_web_export_payload(
                    raw_bytes,
                    fallback_mtime=st.st_mtime,
                    start_dt=start_dt,
                    end_dt=end_dt,
                    tz=tz,
                    host_label=host_label,
                    seen_keys=seen_keys,
                )
                files_scanned += 1
                events.extend(evs)
                sessions.update(sess)
                dedup += dup
            except Exception as exc:
                errors.append(f"{cand.name}: {exc}")

    return CollectorResult(
        source="web_chat_import",
        available=files_scanned > 0,
        events=events,
        counted_sessions=sessions,
        deduplicated_records=dedup,
        files_scanned=files_scanned,
        diagnostics={
            "estimated_tokens": sum(e.total_tokens for e in events if e.is_estimated),
            "errors": errors,
        },
    )
