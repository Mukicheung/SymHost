from __future__ import annotations

from typing import Any

from palimpsest.adapters.authorship import (
    classify_authorship,
    is_owner_authorship,
    normalize_owner_blocks,
)
from palimpsest.adapters.base import (
    NormalizedEvent,
    blocks_to_text,
    classify_speaker,
    looks_like_instruction_wrapper,
    parse_timestamp,
)

SYSTEM_EVENT_TYPES = {"session_meta", "turn_context"}


def parse_codex_record(
    record: dict[str, Any], *, source_path: str, offset: int, line_number: int
) -> NormalizedEvent | None:
    event_type = str(record.get("type") or "unknown")
    payload = record.get("payload") if isinstance(record.get("payload"), dict) else {}
    role = str(payload.get("role") or record.get("role") or "system")
    content: Any = payload.get("content", record.get("content"))
    if event_type == "event_msg" and payload.get("type") == "user_message":
        role = "user"
        content = payload.get("message", "")
    if event_type == "event_msg" and payload.get("type") == "agent_message":
        role = "assistant"
        content = payload.get("message", "")
    if payload.get("type") in {"message", "reasoning"}:
        role = str(payload.get("role") or role)
        content = payload.get("content")
    text, blocks, has_tool, has_private = blocks_to_text(content or payload)
    if event_type in SYSTEM_EVENT_TYPES:
        speaker_type, excluded = "system", True
    else:
        speaker_type, excluded = classify_speaker(
            role, has_tool=has_tool, has_private=has_private, event_type=event_type
        )
    instruction_wrapper = looks_like_instruction_wrapper(
        content if isinstance(content, str) else text
    )
    if instruction_wrapper:
        speaker_type, excluded = "system", True
    if event_type == "response_item" and payload.get("type") == "reasoning":
        text = ""
        blocks = [{"type": "reasoning", "text": ""}]
        speaker_type, excluded = "system", True
    authorship = classify_authorship(
        source_name="codex",
        source_path=source_path,
        actor_role=role,
        speaker_type=speaker_type,
        event_kind=event_type,
        text=content if isinstance(content, str) else text,
        has_tool=has_tool,
        has_private=has_private,
        source_identity=record.get("_session_identity"),
    )
    if is_owner_authorship(authorship.kind):
        text = authorship.text
        blocks = normalize_owner_blocks(blocks)
    excluded = excluded or authorship.excluded_from_diary
    return NormalizedEvent(
        source_name="codex",
        event_kind=event_type,
        actor_role=role,
        speaker_type=speaker_type,
        authorship_kind=authorship.kind,
        content_text=text,
        content_blocks=blocks,
        timestamp_utc=parse_timestamp(record.get("timestamp") or payload.get("timestamp")),
        session_id=str(payload.get("session_id") or payload.get("id") or "") or None,
        conversation_id=str(payload.get("conversation_id") or payload.get("session_id") or "")
        or None,
        parent_uuid=str(payload.get("parent_uuid")) if payload.get("parent_uuid") else None,
        source_event_id=str(payload.get("id") or record.get("id") or record.get("ordinal") or "")
        or None,
        source_path=source_path,
        source_offset_start=offset,
        source_line=line_number,
        provenance_kind="observed",
        excluded_from_diary=excluded,
        uncertainty=(
            {
                **authorship.uncertainty,
                **({"bridge_instruction_wrapper": True} if instruction_wrapper else {}),
                **(
                    {"event_msg_user_is_human_candidate": True}
                    if speaker_type == "human" and is_owner_authorship(authorship.kind)
                    else {}
                ),
            }
        ),
    )
