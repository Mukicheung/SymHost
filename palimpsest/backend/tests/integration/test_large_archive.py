from fastapi.testclient import TestClient
from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.api.app import create_app
from palimpsest.core.config import Settings
from palimpsest.db.models import Message


def test_large_search_document_is_not_truncated_or_rejected(db_session, database_url):
    seed_messages(db_session)
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    content = " ".join(f"fixtureword{index}" for index in range(90000)) + " 尾部仍能搜到"
    message.content_text = content
    message.search_document = content
    db_session.commit()
    db_session.refresh(message)
    assert message.content_text == content and message.search_document == content
    client = TestClient(
        create_app(Settings(database_url=database_url, session_token="fixture-key"))
    )
    response = client.get(
        "/api/search", params={"q": "尾部仍能搜到"}, headers={"X-Palimpsest-Token": "fixture-key"}
    )
    assert response.status_code == 200 and response.json()["items"][0]["id"] == message.id
