from fastapi.testclient import TestClient
from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.api.app import create_app
from palimpsest.core.config import Settings
from palimpsest.db.models import DiaryRevision, ParagraphEvidence
from palimpsest.diary.service import evidence_for_day, import_validated_ai_draft, update_revision


def test_mapping_stays_bound_to_original_revision_after_edit_and_restore(db_session, database_url):
    seed_messages(db_session)
    evidence = evidence_for_day(db_session, "2026-09-15")[0]
    draft = import_validated_ai_draft(
        db_session,
        day="2026-09-15",
        body_markdown="AI 初稿\n\n我在整理日记。",
        paragraphs=[{"text": "我在整理日记。", "evidence_ids": [evidence.id]}],
    )
    revision = db_session.scalar(select(DiaryRevision).where(DiaryRevision.draft_id == draft.id))
    mapping = db_session.scalar(
        select(ParagraphEvidence).where(ParagraphEvidence.draft_id == draft.id)
    )
    assert mapping.revision_id == revision.id
    edited = update_revision(
        db_session, draft.id, expected_version=1, body_markdown="我的修改。", status="edited"
    )
    assert db_session.get(ParagraphEvidence, mapping.id).revision_id == revision.id
    client = TestClient(create_app(Settings(database_url=database_url, session_token="test-key")))
    headers = {"X-Palimpsest-Token": "test-key"}
    response = client.post(
        f"/api/versions/{revision.id}/restore",
        headers=headers,
        json={"expected_draft_id": edited.id, "expected_version": edited.version},
    )
    assert response.status_code == 200
    restored = response.json()
    restored_mapping = db_session.scalar(
        select(ParagraphEvidence).where(ParagraphEvidence.draft_id == restored["id"])
    )
    assert restored_mapping.evidence_id == evidence.id
    assert restored_mapping.revision_id != revision.id
    assert (
        client.post(
            f"/api/versions/{revision.id}/restore",
            headers=headers,
            json={"expected_draft_id": edited.id, "expected_version": edited.version},
        ).status_code
        == 409
    )
