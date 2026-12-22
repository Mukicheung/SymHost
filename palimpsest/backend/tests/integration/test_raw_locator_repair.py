import json

from sqlalchemy import select

from palimpsest.db.models import RawEvent
from palimpsest.ingest.archive import RawArchive
from palimpsest.ingest.locators import verify_raw_locators
from palimpsest.ingest.pipeline import ingest_jsonl_file


def test_repair_rearchives_only_identical_original_bytes(db_session, tmp_path):
    source = tmp_path / "live.jsonl"
    original = (json.dumps({"type": "user", "uuid": "owner", "message": {
        "role": "user", "content": "这条原话不能改写"}}) + "\n").encode()
    source.write_bytes(original)
    archive = RawArchive(tmp_path / "archive")
    ingest_jsonl_file(db_session, source, source_name="claude", archive=archive)
    raw = db_session.scalar(select(RawEvent))
    prior = raw.raw_archive_path
    raw.archive_offset = 99999
    db_session.commit()
    report = verify_raw_locators(db_session, archive, repair=True)
    assert len(report["repairs"]) == 1
    assert report["repairs"][0]["prior_path"] == prior
    db_session.commit()
    assert source.read_bytes() == original
    assert verify_raw_locators(db_session, archive)["verified"] == 1
