from __future__ import annotations

import hashlib
import json
import socket
from dataclasses import dataclass
from pathlib import Path

from sqlalchemy import select
from sqlalchemy.orm import Session

from palimpsest.adapters.detect import parser_for_source
from palimpsest.core.time import shanghai_day
from palimpsest.db.models import IngestCursor, Message, RawEvent, SourceFile, utcnow
from palimpsest.ingest.archive import JsonlSafeReader, QuarantineWriter, RawArchive, sha256_bytes
from palimpsest.search.segment import search_document


@dataclass(slots=True)
class IngestResult:
    source_name: str
    path: str
    rows_seen: int = 0
    rows_inserted: int = 0
    messages_inserted: int = 0
    invalid_rows: int = 0
    partial_trailing_bytes: int = 0
    reset_cursor: bool = False


def first_chunk_sha(path: Path, size: int = 4096) -> str:
    with path.open("rb") as handle:
        return hashlib.sha256(handle.read(size)).hexdigest()


def _get_or_create_source_file(session: Session, source_name: str, path: Path) -> SourceFile:
    normalized = str(path.resolve())
    row = session.scalar(
        select(SourceFile).where(
            SourceFile.source_name == source_name, SourceFile.normalized_path == normalized
        )
    )
    if row is None:
        row = SourceFile(source_name=source_name, normalized_path=normalized)
        session.add(row)
        session.flush()
    return row


def _get_or_create_cursor(
    session: Session, source_file: SourceFile, source_name: str, path: Path
) -> IngestCursor:
    normalized = str(path.resolve())
    cursor = session.scalar(
        select(IngestCursor).where(
            IngestCursor.source_name == source_name, IngestCursor.source_path == normalized
        )
    )
    if cursor is None:
        cursor = IngestCursor(
            source_file_id=source_file.id, source_name=source_name, source_path=normalized
        )
        session.add(cursor)
        session.flush()
    return cursor


def ingest_jsonl_file(
    session: Session,
    path: Path,
    *,
    source_name: str,
    archive: RawArchive,
    quarantine: QuarantineWriter | None = None,
    limit_rows: int | None = None,
    batch_size: int = 1000,
    source_host: str | None = None,
    original_path: str | None = None,
) -> IngestResult:
    path = path.resolve()
    parser = parser_for_source(source_name)
    source_file = _get_or_create_source_file(session, source_name, path)
    cursor = _get_or_create_cursor(session, source_file, source_name, path)
    stat = path.stat()
    result = IngestResult(source_name=source_name, path=str(path))
    if (
        source_file.size_bytes == stat.st_size
        and source_file.mtime_ns == stat.st_mtime_ns
        and cursor.offset_bytes == stat.st_size
    ):
        session.commit()
        return result
    current_first_sha = first_chunk_sha(path, min(cursor.file_size_bytes or stat.st_size, 4096))
    if (
        cursor.offset_bytes > stat.st_size
        or (cursor.first_chunk_sha256 and cursor.first_chunk_sha256 != current_first_sha)
        or (
            cursor.offset_bytes
            and source_file.size_bytes == stat.st_size
            and source_file.mtime_ns != stat.st_mtime_ns
        )
    ):
        cursor.offset_bytes = 0
        cursor.completed_line = 0
        result.reset_cursor = True
    archive_start = cursor.offset_bytes
    snapshot = archive.snapshot_range(
        path, source_name=source_name, offset=archive_start, end=stat.st_size
    )
    final_first_sha = first_chunk_sha(path, min(stat.st_size, 4096))
    source_file.size_bytes = stat.st_size
    source_file.mtime_ns = stat.st_mtime_ns
    source_file.content_sha256 = snapshot.sha256
    source_file.snapshot_path = str(snapshot.path)
    source_file.updated_at = utcnow()
    reader = JsonlSafeReader(
        snapshot.path, base_offset=archive_start, start_line=cursor.completed_line
    )
    host = source_host or socket.gethostname()
    source_path = original_path or str(path)
    identity = {}
    if source_name.endswith("codex"):
        with path.open("rb") as handle:
            try:
                header = json.loads(handle.readline())
                if header.get("type") == "session_meta":
                    metadata = header.get("payload", {})
                    identity = {
                        key: metadata[key]
                        for key in ["source", "originator", "id", "cwd"]
                        if key in metadata
                    }
            except ValueError:
                pass
    pending = 0
    for row in reader.iter_complete_json():
        if limit_rows is not None and result.rows_seen >= limit_rows:
            break
        result.rows_seen += 1
        raw_sha = sha256_bytes(row.raw_bytes)
        content_sha = sha256_bytes(row.record.get("content", row.raw_bytes).__repr__().encode())
        existing = session.scalar(
            select(RawEvent.id).where(
                RawEvent.source_name == source_name,
                RawEvent.source_path == source_path,
                RawEvent.source_offset == row.offset,
                RawEvent.raw_sha256 == raw_sha,
            )
        )
        if existing is not None:
            cursor.offset_bytes = row.next_offset
            cursor.completed_line = row.line_number
            cursor.file_size_bytes = stat.st_size
            cursor.first_chunk_sha256 = final_first_sha
            cursor.updated_at = utcnow()
            pending += 1
            if pending >= batch_size:
                session.commit()
                pending = 0
            continue
        normalized = parser(
            {**row.record, "_session_identity": identity},
            source_path=source_path,
            offset=row.offset,
            line_number=row.line_number,
        )
        raw = RawEvent(
            source_file_id=source_file.id,
            source_name=source_name,
            source_path=source_path,
            source_offset=row.offset,
            source_line=row.line_number,
            source_event_id=normalized.source_event_id if normalized else None,
            raw_sha256=raw_sha,
            content_sha256=content_sha,
            raw_archive_path=str(snapshot.path),
            archive_offset=row.offset - archive_start,
            event_kind=normalized.event_kind
            if normalized
            else str(row.record.get("type", "unknown")),
        )
        session.add(raw)
        session.flush()
        result.rows_inserted += 1
        if normalized is not None:
            normalized.source_offset_end = row.next_offset
            superseded = []
            if normalized.source_event_id and source_name in {"metabot", "feishu"}:
                superseded = list(
                    session.scalars(
                        select(Message)
                        .join(RawEvent, RawEvent.id == Message.raw_event_id)
                        .where(
                            RawEvent.source_file_id == source_file.id,
                            RawEvent.source_event_id == normalized.source_event_id,
                            Message.excluded_from_diary.is_(False),
                        )
                    )
                )
            session.add(
                Message(
                    raw_event_id=raw.id,
                    conversation_id=normalized.conversation_id or identity.get("id"),
                    session_id=normalized.session_id or identity.get("id"),
                    parent_uuid=normalized.parent_uuid,
                    source_host=host,
                    source_path=source_path,
                    channel_id=row.record.get("chat_id"),
                    sender_id=row.record.get("sender_id"),
                    source_offset_start=row.offset,
                    source_offset_end=row.next_offset,
                    timestamp_utc=normalized.timestamp_utc,
                    day_shanghai=shanghai_day(normalized.timestamp_utc),
                    actor_role=normalized.actor_role,
                    speaker_type=normalized.speaker_type,
                    authorship_kind=normalized.authorship_kind,
                    content_text=normalized.content_text,
                    content_blocks=normalized.content_blocks,
                    search_document=(
                        search_document(normalized.content_text)
                        if normalized.speaker_type in {"human", "assistant"}
                        else ""
                    ),
                    provenance_kind=normalized.provenance_kind,
                    excluded_from_diary=normalized.excluded_from_diary,
                    uncertainty={
                        **normalized.uncertainty,
                        "source_identity": {
                            **normalized.uncertainty.get("source_identity", {}),
                            **identity,
                            **(
                                {"original_source": row.record["source_table"]}
                                if row.record.get("source_table")
                                else {}
                            ),
                        },
                    },
                )
            )
            result.messages_inserted += 1
            if superseded:
                session.flush()
                replacement = session.scalar(
                    select(Message.id).where(Message.raw_event_id == raw.id)
                )
                for prior in superseded:
                    prior.excluded_from_diary = True
                    prior.uncertainty = {**(prior.uncertainty or {}), "superseded_by": replacement}
        cursor.offset_bytes = row.next_offset
        cursor.completed_line = row.line_number
        cursor.file_size_bytes = stat.st_size
        cursor.first_chunk_sha256 = final_first_sha
        cursor.updated_at = utcnow()
        pending += 1
        if pending >= batch_size:
            session.commit()
            pending = 0
    if quarantine is not None:
        quarantine.write_invalid_rows(
            source_name=source_name,
            source_path=str(path),
            rows=reader.invalid_rows,
        )
    result.invalid_rows = len(reader.invalid_rows)
    result.partial_trailing_bytes = len(reader.partial_trailing_bytes)
    cursor.offset_bytes = max(cursor.offset_bytes, reader.end_offset)
    cursor.completed_line = max(cursor.completed_line, reader.end_line)
    cursor.file_size_bytes = stat.st_size
    cursor.first_chunk_sha256 = final_first_sha
    cursor.updated_at = utcnow()
    session.commit()
    return result
