from datetime import UTC, datetime

from fastapi.testclient import TestClient
from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.api.app import create_app
from palimpsest.core.config import Settings
from palimpsest.db.models import Message


def test_cross_machine_out_of_id_order_pagination_has_no_gaps(db_session, database_url):
    seed_messages(db_session)
    messages = list(db_session.scalars(select(Message).order_by(Message.id)))
    for index, message in enumerate(messages):
        message.day_shanghai = "2026-09-15"
        message.timestamp_utc = datetime(2026, 9, 15, 10 - index, tzinfo=UTC)
        message.content_text = "共同搜索词"
    db_session.commit()
    client = TestClient(create_app(Settings(database_url=database_url, session_token="fixture")))
    client.headers["X-Palimpsest-Token"] = "fixture"
    for path in ["/api/timeline?day=2026-09-15", "/api/search?q=共同搜索词"]:
        identifiers = []
        cursor = None
        for _ in range(5):
            page = client.get(path + "&limit=1" + (f"&cursor={cursor}" if cursor else "")).json()
            identifiers.extend(item["id"] for item in page["items"])
            cursor = page["next_cursor"]
            if cursor is None:
                break
        assert len(identifiers) == len(set(identifiers)) == len(messages)
        assert set(identifiers) == {message.id for message in messages}
