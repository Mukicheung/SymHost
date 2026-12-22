from __future__ import annotations

from datetime import UTC, datetime
from typing import Any

from sqlalchemy import (
    BigInteger,
    Boolean,
    DateTime,
    Float,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship


def utcnow() -> datetime:
    return datetime.now(UTC)


class Base(DeclarativeBase):
    pass


class SourceFile(Base):
    __tablename__ = "source_files"
    __table_args__ = (UniqueConstraint("source_name", "normalized_path", name="uq_source_file"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    source_name: Mapped[str] = mapped_column(String(64), index=True)
    normalized_path: Mapped[str] = mapped_column(Text)
    size_bytes: Mapped[int] = mapped_column(BigInteger, default=0)
    mtime_ns: Mapped[int] = mapped_column(BigInteger, default=0)
    content_sha256: Mapped[str | None] = mapped_column(String(64))
    snapshot_path: Mapped[str | None] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(32), default="active")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    raw_events: Mapped[list[RawEvent]] = relationship(back_populates="source_file")


class IngestCursor(Base):
    __tablename__ = "ingest_cursors"
    __table_args__ = (UniqueConstraint("source_name", "source_path", name="uq_ingest_cursor"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    source_file_id: Mapped[int | None] = mapped_column(
        ForeignKey("source_files.id", ondelete="CASCADE")
    )
    source_name: Mapped[str] = mapped_column(String(64), index=True)
    source_path: Mapped[str] = mapped_column(Text)
    offset_bytes: Mapped[int] = mapped_column(BigInteger, default=0)
    file_size_bytes: Mapped[int] = mapped_column(BigInteger, default=0)
    first_chunk_sha256: Mapped[str | None] = mapped_column(String(64))
    completed_line: Mapped[int] = mapped_column(Integer, default=0)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class RawEvent(Base):
    __tablename__ = "raw_events"
    __table_args__ = (
        UniqueConstraint(
            "source_name",
            "source_path",
            "source_offset",
            "raw_sha256",
            name="uq_raw_event_identity",
        ),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    source_file_id: Mapped[int] = mapped_column(ForeignKey("source_files.id", ondelete="CASCADE"))
    source_name: Mapped[str] = mapped_column(String(64), index=True)
    source_path: Mapped[str] = mapped_column(Text)
    source_offset: Mapped[int] = mapped_column(BigInteger)
    source_line: Mapped[int] = mapped_column(Integer)
    source_event_id: Mapped[str | None] = mapped_column(String(256))
    raw_sha256: Mapped[str] = mapped_column(String(64), index=True)
    content_sha256: Mapped[str] = mapped_column(String(64), index=True)
    raw_archive_path: Mapped[str] = mapped_column(Text)
    archive_offset: Mapped[int] = mapped_column(BigInteger, default=0)
    event_kind: Mapped[str] = mapped_column(String(128), index=True)
    ingested_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    source_file: Mapped[SourceFile] = relationship(back_populates="raw_events")
    messages: Mapped[list[Message]] = relationship(back_populates="raw_event")


class Message(Base):
    __tablename__ = "messages"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    raw_event_id: Mapped[int] = mapped_column(
        ForeignKey("raw_events.id", ondelete="CASCADE"), index=True
    )
    conversation_id: Mapped[str | None] = mapped_column(String(256), index=True)
    session_id: Mapped[str | None] = mapped_column(String(256), index=True)
    parent_uuid: Mapped[str | None] = mapped_column(String(256))
    source_host: Mapped[str] = mapped_column(String(256), default="localhost")
    channel_id: Mapped[str | None] = mapped_column(String(256))
    sender_id: Mapped[str | None] = mapped_column(String(256))
    source_path: Mapped[str] = mapped_column(Text)
    source_offset_start: Mapped[int] = mapped_column(BigInteger)
    source_offset_end: Mapped[int] = mapped_column(BigInteger)
    timestamp_utc: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), index=True)
    day_shanghai: Mapped[str | None] = mapped_column(String(10), index=True)
    actor_role: Mapped[str] = mapped_column(String(64))
    speaker_type: Mapped[str] = mapped_column(String(64), index=True)
    authorship_kind: Mapped[str] = mapped_column(String(64), default="unknown", index=True)
    content_text: Mapped[str] = mapped_column(Text, default="")
    content_blocks: Mapped[list[dict[str, Any]]] = mapped_column(JSONB, default=list)
    search_document: Mapped[str] = mapped_column(Text, default="")
    provenance_kind: Mapped[str] = mapped_column(String(64), default="observed")
    excluded_from_diary: Mapped[bool] = mapped_column(Boolean, default=False, index=True)
    uncertainty: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)

    raw_event: Mapped[RawEvent] = relationship(back_populates="messages")


class DuplicateLink(Base):
    __tablename__ = "duplicate_links"
    __table_args__ = (
        UniqueConstraint("left_raw_event_id", "right_raw_event_id", name="uq_dup_pair"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    left_raw_event_id: Mapped[int] = mapped_column(ForeignKey("raw_events.id", ondelete="CASCADE"))
    right_raw_event_id: Mapped[int] = mapped_column(ForeignKey("raw_events.id", ondelete="CASCADE"))
    reason: Mapped[str] = mapped_column(String(128))
    confidence: Mapped[str] = mapped_column(String(32), default="conservative")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class EvidenceItem(Base):
    __tablename__ = "evidence_items"
    __table_args__ = (
        UniqueConstraint("message_id", "day_shanghai", name="uq_evidence_message_day"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    message_id: Mapped[int] = mapped_column(
        ForeignKey("messages.id", ondelete="CASCADE"), index=True
    )
    day_shanghai: Mapped[str] = mapped_column(String(10), index=True)
    excerpt: Mapped[str] = mapped_column(Text)
    content_sha256: Mapped[str] = mapped_column(String(64), index=True)
    confidence: Mapped[float] = mapped_column(default=1.0)
    invalidated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class DiaryDraft(Base):
    __tablename__ = "diary_drafts"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    day_shanghai: Mapped[str] = mapped_column(String(10), index=True)
    kind: Mapped[str] = mapped_column(String(64), index=True)
    status: Mapped[str] = mapped_column(String(64), default="draft")
    body_markdown: Mapped[str] = mapped_column(Text)
    evidence_ids: Mapped[list[int]] = mapped_column(JSONB, default=list)
    version: Mapped[int] = mapped_column(Integer, default=1)
    parent_draft_id: Mapped[int | None] = mapped_column(ForeignKey("diary_drafts.id"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class GenerationLedger(Base):
    __tablename__ = "generation_ledger"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    day_shanghai: Mapped[str] = mapped_column(String(10), index=True)
    provider: Mapped[str] = mapped_column(String(128), index=True)
    status: Mapped[str] = mapped_column(String(64), index=True)
    bytes_sent: Mapped[int] = mapped_column(BigInteger, default=0)
    payload_sha256: Mapped[str | None] = mapped_column(String(64), index=True)
    duration_ms: Mapped[int | None] = mapped_column(Integer)
    cost_usd: Mapped[float | None] = mapped_column(Float)
    draft_id: Mapped[int | None] = mapped_column(ForeignKey("diary_drafts.id"))
    error: Mapped[str | None] = mapped_column(Text)
    metadata_json: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class DiarySelection(Base):
    __tablename__ = "diary_selections"

    day_shanghai: Mapped[str] = mapped_column(String(10), primary_key=True)
    draft_id: Mapped[int] = mapped_column(ForeignKey("diary_drafts.id"))
    revision_id: Mapped[int | None] = mapped_column(ForeignKey("diary_revisions.id"))


class BrowserSession(Base):
    __tablename__ = "browser_sessions"

    token_hash: Mapped[str] = mapped_column(String(64), primary_key=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class DiaryRevision(Base):
    __tablename__ = "diary_revisions"
    __table_args__ = (UniqueConstraint("draft_id", "version", name="uq_revision_version"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    draft_id: Mapped[int] = mapped_column(ForeignKey("diary_drafts.id"))
    version: Mapped[int] = mapped_column(Integer)
    body_markdown: Mapped[str] = mapped_column(Text)
    kind: Mapped[str] = mapped_column(String(64))
    status: Mapped[str] = mapped_column(String(64))
    evidence_ids: Mapped[list[int]] = mapped_column(JSONB, default=list)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class ParagraphEvidence(Base):
    __tablename__ = "paragraph_evidence"
    __table_args__ = (
        UniqueConstraint("revision_id", "paragraph_index", "evidence_id", name="uq_para_evidence"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    draft_id: Mapped[int] = mapped_column(ForeignKey("diary_drafts.id", ondelete="CASCADE"))
    revision_id: Mapped[int] = mapped_column(ForeignKey("diary_revisions.id"))
    paragraph_index: Mapped[int] = mapped_column(Integer)
    evidence_id: Mapped[int] = mapped_column(ForeignKey("evidence_items.id", ondelete="CASCADE"))


class Topic(Base):
    __tablename__ = "topics"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(256), unique=True)
    provenance_kind: Mapped[str] = mapped_column(String(64), default="observed")
    confidence: Mapped[float] = mapped_column(default=0.5)


class Project(Base):
    __tablename__ = "projects"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(256), unique=True)
    state: Mapped[str] = mapped_column(String(64), default="planned")
    provenance_kind: Mapped[str] = mapped_column(String(64), default="observed")
    confidence: Mapped[float] = mapped_column(default=0.5)


class Claim(Base):
    __tablename__ = "claims"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    statement: Mapped[str] = mapped_column(Text)
    state: Mapped[str] = mapped_column(String(64), default="planned")
    provenance_kind: Mapped[str] = mapped_column(String(64), default="observed")
    confidence: Mapped[float] = mapped_column(default=0.5)
    evidence_ids: Mapped[list[int]] = mapped_column(JSONB, default=list)
    source_evidence_id: Mapped[int | None] = mapped_column(
        ForeignKey("evidence_items.id"), unique=True
    )
    invalidated_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class ProvenanceRepair(Base):
    __tablename__ = "provenance_repairs"
    __table_args__ = (
        UniqueConstraint("entity_type", "entity_id", "rule_version", name="uq_provenance_repair"),
    )

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    entity_type: Mapped[str] = mapped_column(String(64))
    entity_id: Mapped[int] = mapped_column(BigInteger)
    rule_version: Mapped[str] = mapped_column(String(128))
    reason: Mapped[str] = mapped_column(Text)
    before_json: Mapped[dict[str, Any]] = mapped_column(JSONB)
    after_json: Mapped[dict[str, Any]] = mapped_column(JSONB)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class Relationship(Base):
    __tablename__ = "relationships"

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    subject_type: Mapped[str] = mapped_column(String(64))
    subject_id: Mapped[int] = mapped_column(BigInteger)
    predicate: Mapped[str] = mapped_column(String(128))
    object_type: Mapped[str] = mapped_column(String(64))
    object_id: Mapped[int] = mapped_column(BigInteger)
    provenance_kind: Mapped[str] = mapped_column(String(64), default="observed")
    confidence: Mapped[float] = mapped_column(default=0.5)


class Job(Base):
    __tablename__ = "jobs"
    __table_args__ = (UniqueConstraint("idempotency_key", name="uq_job_idempotency_key"),)

    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=True)
    kind: Mapped[str] = mapped_column(String(128), index=True)
    payload: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict)
    idempotency_key: Mapped[str] = mapped_column(String(256))
    status: Mapped[str] = mapped_column(String(64), default="queued", index=True)
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    max_attempts: Mapped[int] = mapped_column(Integer, default=3)
    run_after: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
    leased_by: Mapped[str | None] = mapped_column(String(128))
    leased_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    last_error: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class JobDependency(Base):
    __tablename__ = "job_dependencies"

    job_id: Mapped[int] = mapped_column(ForeignKey("jobs.id"), primary_key=True)
    depends_on: Mapped[int] = mapped_column(ForeignKey("jobs.id"), primary_key=True)


class WorkerState(Base):
    __tablename__ = "worker_state"

    name: Mapped[str] = mapped_column(String(128), primary_key=True)
    value: Mapped[dict[str, Any]] = mapped_column(JSONB, default=dict)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
