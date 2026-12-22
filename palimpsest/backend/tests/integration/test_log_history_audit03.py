from fastapi.testclient import TestClient
from sqlalchemy import func, select
from test_api_db import seed_messages

from palimpsest.api.app import create_app
from palimpsest.core.config import Settings
from palimpsest.db.models import DiaryDraft, GenerationLedger, ProvenanceRepair
from palimpsest.diary.daily_log import generate_daily_log_draft
from palimpsest.diary.service import generate_extractive_draft, selected_draft
from palimpsest.ingest.authorship_repair import record_repair


def test_history_is_authenticated_read_only_and_preserves_all_repairs(db_session, database_url):
    seed_messages(db_session)
    selected = generate_extractive_draft(db_session, "2026-09-15")
    old = generate_daily_log_draft(db_session, "2026-09-15")
    old_body = old.body_markdown
    old.status = "semantics_superseded"
    current = generate_daily_log_draft(db_session, "2026-09-15")
    current.parent_draft_id = old.id
    record_repair(
        db_session,
        "daily_log",
        old.id,
        {"status": "generated"},
        {"replacement_draft_id": current.id},
        reason="conservative event states",
    )
    db_session.add(
        ProvenanceRepair(
            entity_type="daily_log",
            entity_id=old.id,
            rule_version="older-history",
            reason="previous repair",
            before_json={},
            after_json={},
        )
    )
    db_session.commit()
    counts = [
        db_session.scalar(select(func.count()).select_from(model))
        for model in (DiaryDraft, GenerationLedger, ProvenanceRepair)
    ]
    settings = Settings(database_url=database_url, session_token="test-secret")
    with TestClient(create_app(settings)) as client:
        assert client.get("/api/log-history/2026-09-15").status_code == 401
        response = client.get(
            "/api/log-history/2026-09-15", headers={"X-Palimpsest-Token": "test-secret"}
        )
        assert response.status_code == 200
        payload = response.json()
        assert payload["current_draft_id"] == current.id
        items = {item["id"]: item for item in payload["items"]}
        assert items[old.id]["body_markdown"] == old_body
        assert items[old.id]["created_at"] and items[old.id]["updated_at"]
        assert not items[old.id]["is_current"]
        assert items[current.id]["is_current"]
        assert items[current.id]["parent_draft_id"] == old.id
        assert len(items[old.id]["repairs"]) == 2
        assert all(item["reason"] and item["created_at"] for item in items[old.id]["repairs"])
        empty = client.get(
            "/api/log-history/2026-09-01", headers={"X-Palimpsest-Token": "test-secret"}
        ).json()
        assert empty == {"items": [], "current_draft_id": None}
        listing = client.get(
            "/api/log-history/2026-09-15?include_body=false",
            headers={"X-Palimpsest-Token": "test-secret"},
        ).json()
        assert all("body_markdown" not in item for item in listing["items"])
        body = client.get(
            f"/api/log-history/2026-09-15/{old.id}",
            headers={"X-Palimpsest-Token": "test-secret"},
        )
        assert body.status_code == 200 and body.json()["body_markdown"] == old_body
        assert client.get(
            f"/api/log-history/2026-09-01/{old.id}",
            headers={"X-Palimpsest-Token": "test-secret"},
        ).status_code == 404
        assert client.get(
            f"/api/log-history/2026-09-15/{selected.id}",
            headers={"X-Palimpsest-Token": "test-secret"},
        ).status_code == 404
        assert client.get(f"/api/log-history/2026-09-15/{old.id}").status_code == 401
    db_session.expire_all()
    assert selected_draft(db_session, "2026-09-15").id == selected.id
    assert counts == [
        db_session.scalar(select(func.count()).select_from(model))
        for model in (DiaryDraft, GenerationLedger, ProvenanceRepair)
    ]
