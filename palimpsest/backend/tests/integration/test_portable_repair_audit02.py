import json
import zipfile

import pytest
from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.db.models import Message
from palimpsest.services.portable import export_portable
from palimpsest.services.portable_repair import repaired_day_overlays


def test_historical_staging_gets_current_authorship_without_rewriting_source(db_session, tmp_path):
    seed_messages(db_session)
    archive_path = export_portable(db_session, tmp_path, ["2026-09-15"], require_raw=False)
    original_zip = archive_path.read_bytes()
    with zipfile.ZipFile(archive_path) as archive:
        document = json.loads(archive.read("2026-09-15/index.json"))
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    message.authorship_kind = "system"
    message.excluded_from_diary = True
    db_session.commit()
    overlays = repaired_day_overlays(db_session, document)
    repaired = json.loads(overlays[f"2026-09-15/messages/{message.id}.json"])
    assert repaired["message"]["authorship_kind"] == "system"
    assert repaired["message"]["excluded_from_diary"]
    assert archive_path.read_bytes() == original_zip
    assert "2026-09-15/index.md" in overlays


def test_stale_staging_content_is_not_silently_mixed_with_current_database(db_session, tmp_path):
    seed_messages(db_session)
    archive_path = export_portable(db_session, tmp_path, ["2026-09-15"], require_raw=False)
    with zipfile.ZipFile(archive_path) as archive:
        document = json.loads(archive.read("2026-09-15/index.json"))
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    message.content_text = "newer actual source content"
    db_session.commit()
    with pytest.raises(ValueError, match="source content differs"):
        repaired_day_overlays(db_session, document)
