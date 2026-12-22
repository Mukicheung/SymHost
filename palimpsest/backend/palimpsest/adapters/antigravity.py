from __future__ import annotations

import re
from pathlib import Path
from typing import Any

from palimpsest.adapters.authorship import (
    AUTHORSHIP_RULE_VERSION,
    classify_authorship,
    is_owner_authorship,
    normalize_owner_blocks,
)
from palimpsest.adapters.base import (
    NormalizedEvent,
    blocks_to_text,
    parse_timestamp,
)

_TAG_STRIP_RE = re.compile(
    r"</?(?:USER_REQUEST|ADDITIONAL_METADATA|USER_SETTINGS_CHANGE)[^>]*>"
)


def _extract_conv_id(source_path: str) -> str | None:
    parts = Path(source_path).parts
    for idx, part in enumerate(parts):
        if part in {"brain", "antigravity"} and idx + 1 < len(parts):
            cand = parts[idx + 1]
            if len(cand) >= 8 and cand != ".system_generated":
                return cand
    return None


def _clean_user_input(raw: str) -> str:
    text = raw
    if "<ADDITIONAL_METADATA>" in text:
        text = text.split("<ADDITIONAL_METADATA>", 1)[0]
    if "<USER_SETTINGS_CHANGE>" in text:
        text = text.split("<USER_SETTINGS_CHANGE>", 1)[0]
    text = _TAG_STRIP_RE.sub("", text)
    return text.strip()


def parse_antigravity_record(
    record: dict[str, Any], *, source_path: str, offset: int, line_number: int
) -> NormalizedEvent | None:
    source = str(record.get("source") or "")
    event_type = str(record.get("type") or "unknown")
    content = record.get("content")
    step_index = record.get("step_index")
    conv_id = _extract_conv_id(source_path)
    source_event_id = (
        f"{conv_id}:{step_index}" if conv_id and step_index is not None else None
    )
    ts = parse_timestamp(record.get("created_at") or record.get("timestamp"))

    if source == "USER_EXPLICIT" and event_type == "USER_INPUT":
        if not isinstance(content, str) or not content.strip():
            return None
        cleaned = _clean_user_input(content)
        if not cleaned:
            return None
        text, blocks, has_tool, has_private = blocks_to_text(cleaned)
        if not text:
            return None
        authorship = classify_authorship(
            source_name="antigravity",
            source_path=source_path,
            actor_role="user",
            speaker_type="human",
            event_kind=event_type,
            text=text,
            has_tool=has_tool,
            has_private=has_private,
            source_identity={
                "source": source,
                "type": event_type,
                "step_index": step_index,
                "conversation_id": conv_id,
            },
        )
        if is_owner_authorship(authorship.kind):
            text = authorship.text
            blocks = normalize_owner_blocks(blocks)
        excluded = bool(authorship.excluded_from_diary)
        return NormalizedEvent(
            source_name="antigravity",
            event_kind=event_type,
            actor_role="user",
            speaker_type="human",
            authorship_kind=authorship.kind,
            content_text=text,
            content_blocks=blocks,
            timestamp_utc=ts,
            session_id=conv_id,
            conversation_id=conv_id,
            source_event_id=source_event_id,
            source_path=source_path,
            source_offset_start=offset,
            source_line=line_number,
            provenance_kind="observed",
            excluded_from_diary=excluded,
            uncertainty={
                **authorship.uncertainty,
                "authorship_rule_version": AUTHORSHIP_RULE_VERSION,
                "source_identity": {
                    "source": source,
                    "type": event_type,
                    "step_index": step_index,
                    "conversation_id": conv_id,
                },
                **(
                    {"role_is_human_candidate": True}
                    if is_owner_authorship(authorship.kind)
                    else {}
                ),
            },
        )

    if source == "MODEL" and event_type == "PLANNER_RESPONSE":
        if not isinstance(content, str) or not content.strip():
            return None
        text, blocks, _, _ = blocks_to_text(content)
        if not text:
            return None
        return NormalizedEvent(
            source_name="antigravity",
            event_kind=event_type,
            actor_role="assistant",
            speaker_type="assistant",
            authorship_kind="assistant",
            content_text=text,
            content_blocks=blocks,
            timestamp_utc=ts,
            session_id=conv_id,
            conversation_id=conv_id,
            source_event_id=source_event_id,
            source_path=source_path,
            source_offset_start=offset,
            source_line=line_number,
            provenance_kind="observed",
            excluded_from_diary=True,
            uncertainty={
                "authorship_rule_version": AUTHORSHIP_RULE_VERSION,
                "model": record.get("model"),
                "step_index": step_index,
            },
        )

    return None
