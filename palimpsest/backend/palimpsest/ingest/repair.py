import hashlib
import json
from pathlib import Path

from sqlalchemy import select

from palimpsest.adapters.detect import parser_for_source
from palimpsest.core.time import shanghai_day
from palimpsest.db.models import IngestCursor, Message, RawEvent, SourceFile
from palimpsest.search.segment import search_document


def repair_source(session, name, path):
    source = session.scalar(
        select(SourceFile).where(
            SourceFile.source_name == name, SourceFile.normalized_path == str(path.resolve())
        )
    )
    if source is None:
        return {"messages": 0, "changed": 0}
    parser = parser_for_source(name)
    identity = {}
    offsets = {}
    with path.open("rb") as stream:
        first = stream.readline()
        if name.endswith("codex"):
            header = json.loads(first)
            if header.get("type") == "session_meta":
                identity = {
                    key: value
                    for key, value in header.get("payload", {}).items()
                    if key in {"source", "originator", "id", "cwd"}
                }
        stream.seek(0)
        line_number = 0
        while True:
            offset = stream.tell()
            line = stream.readline()
            if not line or not line.endswith(b"\n"):
                break
            line_number += 1
            offsets[offset] = line_number
        offsets[offset] = line_number
    rows = session.execute(
        select(Message, RawEvent)
        .join(RawEvent, RawEvent.id == Message.raw_event_id)
        .where(RawEvent.source_file_id == source.id)
        .order_by(RawEvent.source_offset)
    ).all()
    changed = 0
    for message, raw in rows:
        with Path(raw.raw_archive_path).open("rb") as archive:
            archive.seek(raw.archive_offset)
            content = archive.readline()
        if hashlib.sha256(content).hexdigest() != raw.raw_sha256:
            raise ValueError(f"raw hash mismatch for record {raw.id}")
        record = json.loads(content)
        parsed = parser(
            {**record, "_session_identity": identity},
            source_path=raw.source_path,
            offset=raw.source_offset,
            line_number=offsets.get(raw.source_offset, raw.source_line),
        )
        if parsed is None:
            continue
        if (message.authorship_kind, message.excluded_from_diary) != (
            parsed.authorship_kind,
            parsed.excluded_from_diary,
        ):
            changed += 1
        for field in [
            "actor_role",
            "speaker_type",
            "authorship_kind",
            "content_text",
            "content_blocks",
            "excluded_from_diary",
            "timestamp_utc",
        ]:
            setattr(message, field, getattr(parsed, field))
        message.day_shanghai = shanghai_day(parsed.timestamp_utc)
        message.conversation_id = parsed.conversation_id or identity.get("id")
        message.session_id = parsed.session_id or identity.get("id")
        message.uncertainty = {
            **parsed.uncertainty,
            "source_identity": {**parsed.uncertainty.get("source_identity", {}), **identity},
            "reclassified": "execution01",
        }
        message.search_document = (
            search_document(parsed.content_text)
            if parsed.speaker_type in {"human", "assistant"}
            else ""
        )
        raw.source_event_id = parsed.source_event_id
        raw.source_line = parsed.source_line
    for cursor in session.scalars(
        select(IngestCursor).where(IngestCursor.source_file_id == source.id)
    ):
        if cursor.offset_bytes in offsets:
            cursor.completed_line = offsets[cursor.offset_bytes]
    session.commit()
    return {"messages": len(rows), "changed": changed}
