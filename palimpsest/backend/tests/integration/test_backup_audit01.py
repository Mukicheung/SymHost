import hashlib
import json
import subprocess
from uuid import uuid4

import pytest
from sqlalchemy import create_engine, text

from palimpsest.ingest.archive import RawArchive
from palimpsest.ingest.pipeline import ingest_jsonl_file
from palimpsest.services.backup import create_backup, restore_bundle, validate_bundle


def test_backup_restores_content_hashes_and_raw_references(database_url, db_session, tmp_path):
    root = tmp_path / "data"
    source = tmp_path / "source.jsonl"
    source.write_text(
        json.dumps(
            {
                "type": "user",
                "uuid": "fixture",
                "message": {"role": "user", "content": "真实字节关联测试"},
            }
        )
        + "\n"
    )
    ingest_jsonl_file(
        db_session, source, source_name="claude", archive=RawArchive(root / "raw_archive")
    )
    destination = tmp_path / "backup"
    project = tmp_path / "project"
    model = project / ".cache/huggingface/models--intfloat--multilingual-e5-small"
    model.mkdir(parents=True)
    (model / "weights.bin").write_bytes(b"fixture-public-model")
    (model.parent / "token").write_text("fixture-secret-must-not-be-copied")
    unfinished = root / "exports/portable-inflight"
    unfinished.mkdir(parents=True)
    (unfinished / "partial.json").write_text("unfinished")
    create_backup(database_url, root, destination, project)
    restored_model = (
        destination / "project/.cache/huggingface/models--intfloat--multilingual-e5-small"
    )
    assert (restored_model / "weights.bin").read_bytes() == b"fixture-public-model"
    assert not (restored_model.parent / "token").exists()
    assert not (destination / "data/exports/portable-inflight").exists()
    target = "palimpsest_restore_" + uuid4().hex
    try:
        result = restore_bundle(database_url, destination, target)
        assert result["passed"] and result["raw_events_verified"] == 1
    finally:
        admin = create_engine(
            database_url.rsplit("/", 1)[0] + "/postgres", isolation_level="AUTOCOMMIT"
        )
        with admin.connect() as connection:
            connection.execute(text(f'DROP DATABASE IF EXISTS "{target}" WITH (FORCE)'))
        admin.dispose()
    (destination / "database.dump").write_bytes(b"corrupt")
    with pytest.raises(ValueError, match="integrity mismatch"):
        validate_bundle(destination)
    with pytest.raises(ValueError, match="non-production"):
        restore_bundle(database_url, destination, "palimpsest")
    manifest = json.loads((destination / "manifest.json").read_text())
    manifest["files"]["database.dump"] = {
        "bytes": 7,
        "sha256": hashlib.sha256(b"corrupt").hexdigest(),
    }
    (destination / "manifest.json").write_text(json.dumps(manifest))
    try:
        with pytest.raises(subprocess.CalledProcessError):
            restore_bundle(database_url, destination, target)
    finally:
        admin = create_engine(
            database_url.rsplit("/", 1)[0] + "/postgres", isolation_level="AUTOCOMMIT"
        )
        with admin.connect() as connection:
            connection.execute(text(f'DROP DATABASE IF EXISTS "{target}" WITH (FORCE)'))
        admin.dispose()
