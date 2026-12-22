import pytest
from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.db.models import Message
from palimpsest.diary.service import evidence_for_day, import_validated_ai_draft


def test_model_inline_citations_are_canonical_and_cannot_smuggle_unknown_refs(db_session):
    seed_messages(db_session)
    identifier = evidence_for_day(db_session, "2026-09-15")[0].id
    paragraph = f"我整理了日记入口。[{identifier}]"
    draft = import_validated_ai_draft(
        db_session,
        day="2026-09-15",
        body_markdown="AI 初稿\n\n" + paragraph,
        paragraphs=[{"text": paragraph, "evidence_ids": [identifier]}],
    )
    assert f"[{identifier}]" not in draft.body_markdown
    assert draft.body_markdown.count(f"[^{identifier}]") == 1
    with pytest.raises(ValueError, match="inline"):
        import_validated_ai_draft(
            db_session,
            day="2026-09-15",
            body_markdown="AI 初稿\n\n别的出处。[999999]",
            paragraphs=[{"text": "别的出处。[999999]", "evidence_ids": [identifier]}],
        )


def test_same_day_but_unsent_evidence_cannot_be_used_by_writer(db_session):
    seed_messages(db_session)
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "assistant"))
    message.authorship_kind = "primary_user"
    message.excluded_from_diary = False
    message.day_shanghai = "2026-09-15"
    message.content_text = "另一个没有发给模型的独立决定。"
    db_session.commit()
    evidence = evidence_for_day(db_session, "2026-09-15")
    assert len(evidence) == 2
    with pytest.raises(ValueError):
        import_validated_ai_draft(
            db_session, day="2026-09-15", body_markdown="AI 初稿\n\n我有另一个决定。",
            paragraphs=[{"text": "我有另一个决定。", "evidence_ids": [evidence[1].id]}],
            allowed_evidence_ids={evidence[0].id},
        )
