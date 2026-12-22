from __future__ import annotations

import json
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select, text
from sqlalchemy.orm import Session
from test_api_db import seed_messages
from typer.testing import CliRunner

from palimpsest.api.app import create_app
from palimpsest.cli import app as cli
from palimpsest.core.config import Settings
from palimpsest.db.models import DiaryDraft, Message, ParagraphEvidence
from palimpsest.diary.citations import validate_paragraph_references
from palimpsest.diary.redaction import redact_sensitive_text
from palimpsest.diary.service import (
    evidence_for_day,
    generate_extractive_draft,
    import_validated_ai_draft,
    update_revision,
)
from palimpsest.diary.writer import (
    WriterResult,
    build_writer_payload,
    build_writer_prompt,
    generate_ai_diary_draft,
)


@pytest.mark.parametrize("paragraphs", [[], [{"text": " ", "evidence_ids": [1]}]])
def test_empty_prose_is_rejected(paragraphs):
    with pytest.raises(ValueError):
        validate_paragraph_references(paragraphs, allowed_evidence_ids={1})


def test_failed_refresh_does_not_replace_existing_real_prose(db_session):
    from palimpsest.diary.writer import WriterProviderUnavailable
    seed_messages(db_session)
    identifier = evidence_for_day(db_session, "2026-09-15")[0].id
    existing = import_validated_ai_draft(db_session, day="2026-09-15",
        body_markdown="AI 初稿\n\n我整理日记。",
        paragraphs=[{"text": "我整理日记。", "evidence_ids": [identifier]}])
    class Unavailable:
        name = "fixture"
        def generate(self, prompt):
            raise WriterProviderUnavailable("synthetic transient failure")
    result = generate_ai_diary_draft(db_session, "2026-09-15", provider=Unavailable())
    assert result.ledger.status == "fallback_unavailable"
    assert result.draft.id == existing.id and result.draft.kind == "ai_import"


def test_nested_json_and_headers_are_redacted():
    raw = json.dumps(
        {
            "nested": [
                {
                    "token": "SYNTHETIC_12345678",
                    "api_key": "API_PRIVATE_12345",
                    "cookie": "session=COOKIE_PRIVATE_12345; other=value",
                    "phone": "+1 (415) 555-1212",
                    "address": "123 Main Street, Boston MA 02101",
                }
            ]
        }
    )
    result = redact_sensitive_text(raw)
    for secret in (
        "SYNTHETIC_12345678",
        "API_PRIVATE_12345",
        "COOKIE_PRIVATE_12345",
        "555-1212",
        "Main Street",
    ):
        assert secret not in result


@pytest.mark.parametrize("budget", [100, 1000, 3000, 12000])
def test_final_writer_prompt_has_a_hard_budget(db_session, budget):
    seed_messages(db_session)
    try:
        payload = build_writer_payload(db_session, "2026-09-15", max_bytes=budget)
    except ValueError:
        assert budget < 1500
        return
    assert len(build_writer_prompt(payload).encode()) <= budget


def test_writer_does_not_send_tool_or_assistant_text(db_session):
    seed_messages(db_session)
    message = db_session.scalar(select(Message).where(Message.actor_role == "assistant"))
    message.day_shanghai = "2026-09-15"
    message.content_text = "RAW_TOOL_SECRET_MARKER"
    db_session.commit()
    payload = build_writer_payload(db_session, "2026-09-15")
    assert "RAW_TOOL_SECRET_MARKER" not in build_writer_prompt(payload)


def test_concurrent_evidence_materialization_is_idempotent(db_session, monkeypatch):
    from palimpsest.db.models import EvidenceItem

    seed_messages(db_session)
    barrier = Barrier(2)
    original = Session.scalar

    def synchronized(session, statement, *args, **kwargs):
        result = original(session, statement, *args, **kwargs)
        descriptions = getattr(statement, "column_descriptions", [])
        if descriptions and descriptions[0].get("entity") is EvidenceItem and result is None:
            barrier.wait(timeout=10)
        return result

    monkeypatch.setattr(Session, "scalar", synchronized)

    def materialize(_):
        with Session(db_session.bind) as session:
            return [item.id for item in evidence_for_day(session, "2026-09-15")]

    with ThreadPoolExecutor(max_workers=2) as executor:
        first, second = list(executor.map(materialize, range(2)))
    assert first == second and len(first) == 1


def test_body_must_match_verified_paragraphs(db_session):
    seed_messages(db_session)
    evidence = evidence_for_day(db_session, "2026-09-15")
    with pytest.raises(ValueError, match="body|正文"):
        import_validated_ai_draft(
            db_session,
            day="2026-09-15",
            body_markdown="AI 初稿\n\n没有证据的另一篇正文。",
            paragraphs=[{"text": "我打通入口。", "evidence_ids": [evidence[0].id]}],
        )


def test_paragraph_source_mapping_is_persisted(db_session):
    seed_messages(db_session)
    evidence = evidence_for_day(db_session, "2026-09-15")
    draft = import_validated_ai_draft(
        db_session,
        day="2026-09-15",
        body_markdown="AI 初稿\n\n我打通入口。",
        paragraphs=[{"text": "我打通入口。", "evidence_ids": [evidence[0].id]}],
    )
    mappings = list(
        db_session.scalars(select(ParagraphEvidence).where(ParagraphEvidence.draft_id == draft.id))
    )
    assert [(item.paragraph_index, item.evidence_id) for item in mappings] == [(0, evidence[0].id)]


def test_all_write_paths_preserve_selected_user_draft(db_session):
    seed_messages(db_session)
    original = generate_extractive_draft(db_session, "2026-09-15")
    edited = update_revision(
        db_session,
        original.id,
        expected_version=1,
        body_markdown="我的唯一选定稿。",
        status="edited",
    )
    regenerated = generate_extractive_draft(db_session, "2026-09-15")
    assert regenerated.id == edited.id
    evidence = evidence_for_day(db_session, "2026-09-15")
    imported = import_validated_ai_draft(
        db_session,
        day="2026-09-15",
        body_markdown="AI 初稿\n\n我打通入口。",
        paragraphs=[{"text": "我打通入口。", "evidence_ids": [evidence[0].id]}],
    )
    assert imported.id == edited.id


def test_generation_checks_again_after_model_returns(db_session):
    seed_messages(db_session)
    original = generate_extractive_draft(db_session, "2026-09-15")
    evidence = evidence_for_day(db_session, "2026-09-15")

    class ConcurrentWriter:
        name = "fixture-no-network"

        def generate(self, prompt):
            with Session(db_session.bind) as editor:
                update_revision(
                    editor,
                    original.id,
                    expected_version=1,
                    body_markdown="生成期间我编辑的稿子。",
                    status="edited",
                )
            return WriterResult(
                "AI 初稿\n\n我打通入口。",
                [{"text": "我打通入口。", "evidence_ids": [evidence[0].id]}],
                0,
                None,
            )

    result = generate_ai_diary_draft(db_session, "2026-09-15", provider=ConcurrentWriter())
    assert result.draft.id == original.id
    assert result.ledger.status == "protected_existing_edit"
    assert result.draft.body_markdown == "生成期间我编辑的稿子。"


def test_revision_cas_concurrency_and_history(db_session):
    seed_messages(db_session)
    original = generate_extractive_draft(db_session, "2026-09-15")
    old_body = original.body_markdown
    barrier = Barrier(2)

    def edit(body):
        with Session(db_session.bind) as editor:
            editor.get(DiaryDraft, original.id)
            barrier.wait(timeout=10)
            try:
                update_revision(
                    editor, original.id, expected_version=1, body_markdown=body, status="edited"
                )
                return "won"
            except RuntimeError:
                return "conflict"

    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(edit, ["修改甲", "修改乙"])) == ["conflict", "won"]
    history = db_session.execute(
        text("SELECT body_markdown FROM diary_revisions WHERE draft_id=:draft AND version=1"),
        {"draft": original.id},
    ).scalar()
    assert history == old_body


def test_direct_cookie_is_not_a_session_and_wrong_origin_is_rejected(database_url):
    client = TestClient(create_app(Settings(database_url=database_url, session_token="test-key")))
    assert client.get("/api/days", cookies={"palimpsest_session": "test-key"}).status_code == 401
    assert (
        client.post(
            "/api/diary/2026-09-15/generate-extractive",
            headers={"X-Palimpsest-Token": "test-key", "Origin": "https://evil.invalid"},
        ).status_code
        == 403
    )


@pytest.mark.parametrize("name", ["palimpsest", "postgres", "template0", "production", "test"])
def test_restore_rejects_unsafe_database_before_subprocess(tmp_path, monkeypatch, name):
    backup = tmp_path / "synthetic.sql"
    backup.write_text("SELECT 1;", encoding="utf-8")
    calls = []
    monkeypatch.setattr(
        "palimpsest.services.backup.subprocess.run", lambda *args, **kwargs: calls.append(args)
    )
    result = CliRunner().invoke(cli, ["restore-check", str(backup), "--database-name", name])
    assert result.exit_code != 0
    assert calls == []


def test_restore_rejects_unmanifested_sql_even_for_safe_target(tmp_path, monkeypatch):
    backup = tmp_path / "untrusted.sql"
    backup.write_text("\\connect palimpsest\nDROP TABLE messages;\n", encoding="utf-8")
    calls = []
    monkeypatch.setattr(
        "palimpsest.services.backup.subprocess.run", lambda *args, **kwargs: calls.append(args)
    )
    result = CliRunner().invoke(
        cli, ["restore-check", str(backup), "--database-name", "palimpsest_restore_fixture"]
    )
    assert result.exit_code != 0
    assert calls == []
