import json

from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.db.models import Message
from palimpsest.diary.gateway import request_bytes
from palimpsest.diary.writer import build_writer_payload, build_writer_prompt


def test_writer_gets_only_bounded_safe_states_and_owner_source_ids(db_session):
    seed_messages(db_session)
    owner = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    owner.content_text = "我不决定用这个方案。api_key=sk-test-placeholder-000000"
    tool = db_session.scalar(select(Message).where(Message.speaker_type == "tool"))
    if tool:
        tool.content_text = "TOOL_RAW_MUST_NEVER_LEAVE Process exited with code 0"
    db_session.commit()
    payload = build_writer_payload(db_session, "2026-09-15", max_bytes=8000)
    facts = json.loads(payload.daily_log_markdown)
    assert facts["facts"] and facts["scope"] == "selected_owner_evidence_only"
    assert all(fact["state"] == "discussed" for fact in facts["facts"])
    assert {fact["evidence_id"] for fact in facts["facts"]} == {
        item["id"] for item in payload.evidence
    }
    request = request_bytes(build_writer_prompt(payload))
    assert len(request) == payload.bytes_sent <= 8000
    assert b"TOOL_RAW_MUST_NEVER_LEAVE" not in request
    assert b"sk-test-placeholder-000000" not in request


def test_style_candidate_does_not_replace_selected_draft(db_session):
    from palimpsest.diary.service import (
        evidence_for_day,
        generate_extractive_draft,
        import_validated_ai_draft,
        selected_draft,
    )

    seed_messages(db_session)
    old = generate_extractive_draft(db_session, "2026-09-15")
    evidence = evidence_for_day(db_session, "2026-09-15")[0]
    draft = import_validated_ai_draft(
        db_session,
        day="2026-09-15",
        body_markdown="AI 初稿\n\n我想留一本自己的日记。",
        paragraphs=[{"text": "我想留一本自己的日记。", "evidence_ids": [evidence.id]}],
        expected_selection=(old.id, old.version),
        select_new=False,
    )
    assert draft.id != old.id
    assert selected_draft(db_session, "2026-09-15").id == old.id
