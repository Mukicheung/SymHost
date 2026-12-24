from __future__ import annotations

import os
from collections.abc import Iterator
from datetime import UTC, datetime
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select, text
from sqlalchemy.orm import Session, sessionmaker

from palimpsest.api.app import create_app
from palimpsest.core.config import Settings
from palimpsest.db.migrations import run_migrations
from palimpsest.db.models import GenerationLedger, Message, RawEvent, SourceFile
from palimpsest.diary.daily_log import generate_daily_log_draft, validate_log_citations
from palimpsest.diary.service import evidence_for_day, import_validated_ai_draft, update_revision
from palimpsest.diary.writer import (
    WriterProviderUnavailable,
    WriterResult,
    generate_ai_diary_draft,
)


def _test_db_user() -> str:
    return os.getenv("PALIMPSEST_DB_USER") or os.getenv("PGUSER") or os.getenv("USER") or "palimpsest"


@pytest.fixture(scope="session")
def admin_url() -> str:
    return f"postgresql+psycopg://{_test_db_user()}@127.0.0.1:55432/postgres"


@pytest.fixture()
def database_url(admin_url: str) -> Iterator[str]:
    admin = create_engine(admin_url, isolation_level="AUTOCOMMIT")
    db_name = f"palimpsest_test_{uuid4().hex}"
    with admin.connect() as conn:
        conn.execute(text(f'CREATE DATABASE "{db_name}"'))
    try:
        url = f"postgresql+psycopg://{_test_db_user()}@127.0.0.1:55432/{db_name}"
        run_migrations(url)
        yield url
    finally:
        with admin.connect() as conn:
            conn.execute(text(f'DROP DATABASE IF EXISTS "{db_name}" WITH (FORCE)'))
        admin.dispose()


@pytest.fixture()
def db_session(database_url: str) -> Iterator[Session]:
    engine = create_engine(database_url)
    SessionLocal = sessionmaker(bind=engine)
    with SessionLocal() as session:
        yield session
    engine.dispose()


def seed_messages(session: Session) -> None:
    source_file = SourceFile(source_name="fixture", normalized_path="/tmp/fixture.jsonl")
    session.add(source_file)
    session.flush()
    raw = RawEvent(
        source_file_id=source_file.id,
        source_name="fixture",
        source_path="/tmp/fixture.jsonl",
        source_offset=0,
        source_line=1,
        source_event_id="event-1",
        raw_sha256="a" * 64,
        content_sha256="b" * 64,
        raw_archive_path="raw/fixture.jsonl",
        event_kind="event_msg",
    )
    session.add(raw)
    session.flush()
    session.add_all(
        [
            Message(
                raw_event_id=raw.id,
                conversation_id="fixture-conversation",
                session_id="fixture-session",
                source_host="workstation.local",
                source_path="/tmp/fixture.jsonl",
                source_offset_start=0,
                source_offset_end=20,
                timestamp_utc=datetime(2026, 9, 15, 15, 30, tzinfo=UTC),
                day_shanghai="2026-09-15",
                actor_role="user",
                speaker_type="human",
                authorship_kind="primary_user",
                content_text="今天把留白做成一个本地日记入口。",
                search_document="今天 留白 本地 日记 入口",
                provenance_kind="observed",
                excluded_from_diary=False,
            ),
            Message(
                raw_event_id=raw.id,
                conversation_id="fixture-conversation",
                session_id="fixture-session",
                source_host="workstation.local",
                source_path="/tmp/fixture.jsonl",
                source_offset_start=21,
                source_offset_end=40,
                timestamp_utc=datetime(2026, 9, 15, 16, 0, tzinfo=UTC),
                day_shanghai="2026-09-16",
                actor_role="assistant",
                speaker_type="assistant",
                authorship_kind="assistant",
                content_text="我会保持证据引用。",
                search_document="保持 证据 引用",
                provenance_kind="observed",
                excluded_from_diary=True,
            ),
        ]
    )
    session.commit()


def test_api_requires_local_token(database_url: str) -> None:
    settings = Settings(database_url=database_url, session_token="secret-token")
    app = create_app(settings)
    client = TestClient(app)

    assert client.get("/api/search", params={"q": "留白"}).status_code == 401
    assert client.get("/health").status_code == 200


def test_api_search_timeline_diary_and_revision_conflict(
    database_url: str, db_session: Session
) -> None:
    seed_messages(db_session)
    settings = Settings(database_url=database_url, session_token="secret-token")
    client = TestClient(create_app(settings), headers={"X-Palimpsest-Token": "secret-token"})

    search = client.get("/api/search", params={"q": "留白"})
    assert search.status_code == 200
    assert search.json()["items"][0]["content_text"].startswith("今天把留白")

    timeline = client.get("/api/timeline", params={"day": "2026-09-15"})
    assert timeline.status_code == 200
    assert len(timeline.json()["items"]) == 1

    generated = client.post("/api/diary/2026-09-15/generate-extractive")
    assert generated.status_code == 200
    draft = generated.json()
    assert draft["kind"] == "extractive_preview"
    assert draft["version"] == 1

    updated = client.put(
        f"/api/diary/{draft['id']}/revision",
        json={"body_markdown": "我手动改过的版本。", "expected_version": 1, "status": "edited"},
    )
    assert updated.status_code == 200
    conflict = client.put(
        f"/api/diary/{draft['id']}/revision",
        json={"body_markdown": "旧版本覆盖。", "expected_version": 1, "status": "edited"},
    )
    assert conflict.status_code == 409


def test_import_validated_ai_draft_requires_same_day_evidence(db_session: Session) -> None:
    seed_messages(db_session)
    evidence = evidence_for_day(db_session, "2026-09-15")

    draft = import_validated_ai_draft(
        db_session,
        day="2026-09-15",
        body_markdown="# AI 草稿\n\n我今天先把留白入口打通。[^1]",
        paragraphs=[{"text": "我今天先把留白入口打通。", "evidence_ids": [evidence[0].id]}],
    )

    assert draft.kind == "ai_import"
    assert draft.evidence_ids == [evidence[0].id]

    with pytest.raises(ValueError, match="selected day"):
        import_validated_ai_draft(
            db_session,
            day="2026-09-15",
            body_markdown="# AI 草稿\n\n错误引用。[^999]",
            paragraphs=[{"text": "错误引用。", "evidence_ids": [999]}],
        )


def test_evidence_for_day_uses_only_owner_authorship_and_deduplicates(
    db_session: Session,
) -> None:
    seed_messages(db_session)
    raw = db_session.scalar(select(RawEvent).where(RawEvent.source_event_id == "event-1"))
    assert raw is not None
    db_session.add_all(
        [
            Message(
                raw_event_id=raw.id,
                conversation_id="fixture-conversation",
                session_id="fixture-session",
                source_host="workstation.local",
                source_path="/tmp/fixture.jsonl",
                source_offset_start=41,
                source_offset_end=60,
                timestamp_utc=datetime(2026, 9, 15, 15, 31, tzinfo=UTC),
                day_shanghai="2026-09-15",
                actor_role="user",
                speaker_type="human",
                authorship_kind="primary_user",
                content_text="今天把留白做成一个本地日记入口。",
                search_document="今天 留白 本地 日记 入口",
                provenance_kind="observed",
                excluded_from_diary=False,
            ),
            Message(
                raw_event_id=raw.id,
                conversation_id="fixture-conversation",
                session_id="fixture-session",
                source_host="workstation.local",
                source_path="/tmp/fixture.jsonl",
                source_offset_start=61,
                source_offset_end=80,
                timestamp_utc=datetime(2026, 9, 15, 15, 32, tzinfo=UTC),
                day_shanghai="2026-09-15",
                actor_role="user",
                speaker_type="human",
                authorship_kind="agent_task_brief",
                content_text="【本轮需求】按下面的格式输出计划。",
                search_document="本轮需求 输出 计划",
                provenance_kind="observed",
                excluded_from_diary=True,
            ),
            Message(
                raw_event_id=raw.id,
                conversation_id="fixture-conversation",
                session_id="fixture-session",
                source_host="workstation.local",
                source_path="/tmp/fixture.jsonl",
                source_offset_start=81,
                source_offset_end=100,
                timestamp_utc=datetime(2026, 9, 15, 15, 33, tzinfo=UTC),
                day_shanghai="2026-09-15",
                actor_role="user",
                speaker_type="human",
                authorship_kind="uncertain",
                content_text="Read task_plan.md and continue.",
                search_document="Read task_plan continue",
                provenance_kind="observed",
                excluded_from_diary=True,
            ),
        ]
    )
    db_session.commit()

    evidence = evidence_for_day(db_session, "2026-09-15")

    assert [item.excerpt for item in evidence] == ["今天把留白做成一个本地日记入口。"]


def test_evidence_for_day_refreshes_existing_excerpts(db_session: Session) -> None:
    seed_messages(db_session)
    evidence = evidence_for_day(db_session, "2026-09-15")
    message = db_session.get(Message, evidence[0].message_id)
    assert message is not None

    message.content_text = "已经剥掉桥接时间，只留下真实句子。"
    message.search_document = "剥掉 桥接 时间 真实 句子"
    db_session.commit()

    refreshed = evidence_for_day(db_session, "2026-09-15")

    assert refreshed[0].excerpt == "已经剥掉桥接时间，只留下真实句子。"


def test_daily_log_is_deterministic_and_cites_user_assistant_and_tool_messages(
    db_session: Session,
) -> None:
    seed_messages(db_session)
    raw = db_session.scalar(select(RawEvent).where(RawEvent.source_event_id == "event-1"))
    assert raw is not None
    db_session.add_all(
        [
            Message(
                raw_event_id=raw.id,
                conversation_id="fixture-conversation",
                session_id="fixture-session",
                source_host="workstation.local",
                source_path="/tmp/fixture.jsonl",
                source_offset_start=81,
                source_offset_end=120,
                timestamp_utc=datetime(2026, 9, 15, 15, 40, tzinfo=UTC),
                day_shanghai="2026-09-15",
                actor_role="assistant",
                speaker_type="assistant",
                authorship_kind="assistant",
                content_text="已执行 pytest，报告 25 passed。",
                search_document="pytest 25 passed",
                provenance_kind="observed",
                excluded_from_diary=True,
            ),
            Message(
                raw_event_id=raw.id,
                conversation_id="fixture-conversation",
                session_id="fixture-session",
                source_host="workstation.local",
                source_path="/tmp/fixture.jsonl",
                source_offset_start=121,
                source_offset_end=160,
                timestamp_utc=datetime(2026, 9, 15, 15, 41, tzinfo=UTC),
                day_shanghai="2026-09-15",
                actor_role="tool",
                speaker_type="tool",
                authorship_kind="tool",
                content_text="Process exited with code 0\n25 passed",
                search_document="Process exited code 0 25 passed",
                provenance_kind="observed",
                excluded_from_diary=True,
            ),
        ]
    )
    db_session.commit()

    draft = generate_daily_log_draft(db_session, "2026-09-15")

    assert draft.kind == "daily_log"
    assert "确定性日志" in draft.body_markdown
    assert "我 原话" in draft.body_markdown
    assert "assistant reported" in draft.body_markdown
    assert "tool output observed（正文不能证明执行成功）" in draft.body_markdown
    assert "状态：observed_success" not in draft.body_markdown
    from palimpsest.core.time import local_timezone_name

    assert "- 23:30 我 原话" in draft.body_markdown
    assert local_timezone_name() in draft.body_markdown
    assert "[msg:" in draft.body_markdown
    assert validate_log_citations(db_session, "2026-09-15", draft.body_markdown) == []


class _SpyProvider:
    name = "spy"

    def __init__(self) -> None:
        self.calls = 0

    def generate(self, prompt: str) -> WriterResult:
        self.calls += 1
        return WriterResult(
            body_markdown="AI 初稿\n\n我今天把留白入口打通。[^1]",
            paragraphs=[{"text": "我今天把留白入口打通。", "evidence_ids": [1]}],
            duration_ms=12,
            cost_usd=None,
        )


class _UnavailableProvider:
    name = "unavailable"

    def generate(self, prompt: str) -> WriterResult:
        raise WriterProviderUnavailable("missing cli")


def test_diary_generation_dry_run_sends_nothing_and_writes_auditable_ledger(
    db_session: Session,
) -> None:
    seed_messages(db_session)
    provider = _SpyProvider()

    result = generate_ai_diary_draft(db_session, "2026-09-15", provider=provider, dry_run=True)

    assert result.draft is None
    assert result.payload is not None
    assert provider.calls == 0
    ledger = db_session.scalar(select(GenerationLedger).order_by(GenerationLedger.id.desc()))
    assert ledger is not None
    assert ledger.day_shanghai == "2026-09-15"
    assert ledger.provider == "spy"
    assert ledger.status == "dry_run"
    assert ledger.bytes_sent == 0
    assert ledger.metadata_json["planned_bytes"] == result.payload.bytes_sent
    assert ledger.cost_usd is None


def test_diary_generation_imports_ai_initial_draft_label(db_session: Session) -> None:
    seed_messages(db_session)

    result = generate_ai_diary_draft(
        db_session,
        "2026-09-15",
        provider=_SpyProvider(),
        dry_run=False,
    )

    assert result.draft is not None
    assert result.draft.kind == "ai_import"
    assert result.draft.body_markdown.startswith("AI 初稿")
    assert result.ledger.status == "generated"
    assert result.payload is not None
    from palimpsest.diary.gateway import request_bytes
    from palimpsest.diary.writer import build_writer_prompt

    assert result.ledger.bytes_sent == len(request_bytes(build_writer_prompt(result.payload)))


def test_diary_generation_sanitizes_provider_error_before_storing_ledger(
    db_session: Session,
) -> None:
    class _LeakyUnavailableProvider:
        name = "leaky"

        def generate(self, prompt: str) -> WriterResult:
            raise WriterProviderUnavailable(
                "token=sk-live-secret Authorization: Bearer abc.def.ghi "
                "/Users/alice/.codex/auth.json"
            )

    seed_messages(db_session)

    result = generate_ai_diary_draft(
        db_session,
        "2026-09-15",
        provider=_LeakyUnavailableProvider(),
        dry_run=False,
    )

    assert result.ledger.status == "fallback_unavailable"
    assert result.ledger.error is not None
    assert "sk-live-secret" not in result.ledger.error
    assert "abc.def.ghi" not in result.ledger.error
    assert "/Users/alice" not in result.ledger.error
    assert "$HOME/.codex/auth.json" in result.ledger.error


def test_diary_generation_fallback_and_regeneration_do_not_clobber_user_edits(
    db_session: Session,
) -> None:
    seed_messages(db_session)

    fallback = generate_ai_diary_draft(
        db_session,
        "2026-09-15",
        provider=_UnavailableProvider(),
        dry_run=False,
    )
    assert fallback.draft is not None
    assert fallback.draft.kind == "extractive_preview"
    assert "不是文学性 AI 日记" in fallback.draft.body_markdown

    edited = update_revision(
        db_session,
        fallback.draft.id,
        expected_version=1,
        body_markdown="我手动改过的版本。",
        status="edited",
    )
    protected = generate_ai_diary_draft(
        db_session,
        "2026-09-15",
        provider=_SpyProvider(),
        dry_run=False,
    )

    assert protected.draft is not None
    assert protected.draft.id == edited.id
    assert protected.draft.body_markdown == "我手动改过的版本。"
    ledger = db_session.scalar(select(GenerationLedger).order_by(GenerationLedger.id.desc()))
    assert ledger is not None
    assert ledger.status == "protected_existing_edit"
