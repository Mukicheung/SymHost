from __future__ import annotations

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
    classify_speaker,
    parse_timestamp,
)


def parse_claude_record(
    record: dict[str, Any], *, source_path: str, offset: int, line_number: int
) -> NormalizedEvent | None:
    event_type = str(record.get("type") or record.get("operation") or "unknown")
    message = record.get("message")
    role = str(record.get("role") or event_type)
    content: Any = record.get("content")
    if isinstance(message, dict):
        role = str(message.get("role") or role)
        content = message.get("content", content)
    text, blocks, has_tool, has_private = blocks_to_text(content)
    speaker_type, excluded = classify_speaker(
        role, has_tool=has_tool, has_private=has_private, event_type=event_type
    )
    authorship = classify_authorship(
        source_name="claude",
        source_path=source_path,
        actor_role=role,
        speaker_type=speaker_type,
        event_kind=event_type,
        text=text,
        has_tool=has_tool,
        has_private=has_private,
        source_identity={
            key: record[key]
            for key in ("isMeta", "isSidechain", "userType", "sessionId", "agentId", "uuid")
            if key in record
        },
    )
    if is_owner_authorship(authorship.kind):
        text = authorship.text
        blocks = normalize_owner_blocks(blocks)
    excluded = excluded or authorship.excluded_from_diary
    if not text and speaker_type not in {"tool", "system"}:
        return None
    return NormalizedEvent(
        source_name="claude",
        event_kind=event_type,
        actor_role=role,
        speaker_type=speaker_type,
        authorship_kind=authorship.kind,
        content_text=text,
        content_blocks=blocks,
        timestamp_utc=parse_timestamp(record.get("timestamp") or record.get("createdAt")),
        session_id=str(record.get("sessionId")) if record.get("sessionId") else None,
        conversation_id=str(record.get("conversationId") or record.get("sessionId") or "") or None,
        parent_uuid=str(record.get("parentUuid")) if record.get("parentUuid") else None,
        source_event_id=str(record.get("uuid") or record.get("id") or "") or None,
        source_path=source_path,
        source_offset_start=offset,
        source_line=line_number,
        provenance_kind="observed",
        excluded_from_diary=excluded,
        uncertainty={
            **authorship.uncertainty,
            "authorship_rule_version": AUTHORSHIP_RULE_VERSION,
            "source_identity": {
                key: record[key]
                for key in ("isMeta", "isSidechain", "userType", "sessionId", "agentId", "uuid")
                if key in record
            },
            **(
                {"role_is_human_candidate": True}
                if speaker_type == "human" and is_owner_authorship(authorship.kind)
                else {}
            ),
        },
    )
