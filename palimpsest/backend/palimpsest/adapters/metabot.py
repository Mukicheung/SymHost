from __future__ import annotations

from typing import Any

from palimpsest.adapters.authorship import (
    AuthorshipClassification,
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


def parse_metabot_record(
    record: dict[str, Any], *, source_path: str, offset: int, line_number: int
) -> NormalizedEvent | None:
    role = str(record.get("role") or record.get("sender_role") or record.get("from") or "unknown")
    content = record.get("content") or record.get("text") or record.get("message")
    text, blocks, has_tool, has_private = blocks_to_text(content)
    speaker_type, excluded = classify_speaker(role, has_tool=has_tool, has_private=has_private)
    authorship = classify_authorship(
        source_name="metabot",
        source_path=source_path,
        actor_role=role,
        speaker_type=speaker_type,
        event_kind=str(record.get("type") or record.get("event") or "message"),
        text=text,
        has_tool=has_tool,
        has_private=has_private,
        source_identity={
            "owner_verified": bool(record.get("_owner_verified")),
            "sender_id": record.get("sender_id"),
        },
    )
    if role == "user" and not record.get("_owner_verified"):
        authorship = AuthorshipClassification(
            "uncertain", True, text, {"sender_not_verified": True}
        )
    if record.get("deleted"):
        authorship = AuthorshipClassification("system", True, text, {"source_deleted": True})
    if is_owner_authorship(authorship.kind):
        text = authorship.text
        blocks = normalize_owner_blocks(blocks)
    excluded = excluded or authorship.excluded_from_diary
    if not text:
        return None
    return NormalizedEvent(
        source_name="metabot",
        event_kind=str(record.get("type") or record.get("event") or "message"),
        actor_role=role,
        speaker_type=speaker_type,
        authorship_kind=authorship.kind,
        content_text=text,
        content_blocks=blocks,
        timestamp_utc=parse_timestamp(
            record.get("timestamp") or record.get("created_at") or record.get("create_time")
        ),
        session_id=str(record.get("session_id") or record.get("chat_id") or "") or None,
        conversation_id=str(record.get("conversation_id") or record.get("chat_id") or "") or None,
        source_event_id=str(record.get("id") or record.get("message_id") or "") or None,
        source_path=source_path,
        source_offset_start=offset,
        source_line=line_number,
        provenance_kind="observed",
        excluded_from_diary=excluded,
        uncertainty={"generic_metabot_schema": True, **authorship.uncertainty},
    )
