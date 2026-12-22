import hashlib
import json
import zipfile
from io import BytesIO

from fastapi.testclient import TestClient
from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.api.app import create_app
from palimpsest.core.config import Settings
from palimpsest.db.models import RawEvent


def test_export_preparation_is_persistent_private_and_stream_downloadable(
    db_session, database_url, tmp_path, monkeypatch
):
    from palimpsest.services import export_jobs

    seed_messages(db_session)
    original = b'{"fixture":"complete raw bytes"}\n'
    source = tmp_path / "source.jsonl"
    source.write_bytes(original)
    for raw in db_session.scalars(select(RawEvent)):
        raw.raw_archive_path = str(source)
        raw.archive_offset = 0
        raw.raw_sha256 = hashlib.sha256(original).hexdigest()
    db_session.commit()
    settings = Settings(database_url=database_url, data_root=tmp_path, session_token="fixture-key")
    launched = []
    monkeypatch.setattr(export_jobs, "launch", lambda *arguments: launched.append(arguments))
    client = TestClient(create_app(settings))
    assert client.post("/api/exports", json={}).status_code == 401
    client.headers["X-Palimpsest-Token"] = "fixture-key"
    response = client.post("/api/exports", json={"start": "2026-09-15", "end": "2026-09-15"})
    assert response.status_code == 202
    job = response.json()
    assert job["state"] == "queued" and len(launched) == 1
    duplicate = client.post("/api/exports", json={"start": "2026-09-15", "end": "2026-09-15"})
    assert duplicate.json()["id"] == job["id"] and len(launched) == 1
    restarted = TestClient(create_app(settings))
    assert restarted.get(f"/api/exports/{job['id']}").status_code == 401
    restarted.headers["X-Palimpsest-Token"] = "fixture-key"
    assert restarted.get(f"/api/exports/{job['id']}").json()["state"] == "queued"
    assert export_jobs.run(settings, job["id"]) is True
    ready = restarted.get(f"/api/exports/{job['id']}").json()
    assert ready["state"] == "ready" and ready["bytes"] > 0
    response = restarted.get(ready["download_url"])
    assert response.status_code == 200 and "attachment" in response.headers["content-disposition"]
    with zipfile.ZipFile(BytesIO(response.content)) as archive:
        manifest = json.loads(archive.read("manifest.json"))
        for name, expected in manifest["files"].items():
            assert hashlib.sha256(archive.read(name)).hexdigest() == expected
    assert client.post("/api/exports", json={"start": "not-a-date"}).status_code == 422


def test_dead_export_is_failed_and_retryable_without_a_false_download(
    db_session, database_url, tmp_path, monkeypatch
):
    from palimpsest.services import export_jobs

    seed_messages(db_session)
    settings = Settings(database_url=database_url, data_root=tmp_path, session_token="fixture-key")
    monkeypatch.setattr(export_jobs, "launch", lambda *arguments: None)
    client = TestClient(create_app(settings))
    client.headers["X-Palimpsest-Token"] = "fixture-key"
    job = client.post("/api/exports", json={}).json()
    state_path = settings.export_root / "jobs" / job["id"] / "state.json"
    state = json.loads(state_path.read_text())
    state.update(state="running", pid=99999999, heartbeat_at="2000-01-01T00:00:00+00:00")
    state_path.write_text(json.dumps(state))
    with export_jobs.locked(state_path.parent / "worker.lock"):
        assert client.get(f"/api/exports/{job['id']}").json()["state"] == "running"
    assert client.get(f"/api/exports/{job['id']}").json()["state"] == "failed"
    assert client.get(f"/api/exports/{job['id']}/download").status_code == 409
    retried = client.post("/api/exports", json={}).json()
    assert retried["state"] == "queued" and retried["attempt"] == 2
