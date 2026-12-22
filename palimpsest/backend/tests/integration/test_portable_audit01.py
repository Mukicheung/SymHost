import base64
import hashlib
import json
import zipfile

from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.db.models import Message, RawEvent
from palimpsest.diary.service import generate_extractive_draft, update_revision
from palimpsest.services.portable import _attachments, export_portable


def test_legacy_export_day_also_emits_complete_portable_bundle(
    db_session, database_url, tmp_path, monkeypatch
):
    from typer.testing import CliRunner

    from palimpsest.cli import app
    from palimpsest.core.config import Settings

    seed_messages(db_session)
    monkeypatch.setattr("palimpsest.cli.get_settings", lambda: Settings(
        database_url=database_url, data_root=tmp_path, export_root=tmp_path / "exports"
    ))
    calls = []

    def portable(session, root, days):
        calls.append(days)
        return export_portable(session, root, days, require_raw=False)

    monkeypatch.setattr("palimpsest.services.portable.export_portable", portable)
    result = CliRunner().invoke(app, ["export-day", "2026-09-15"])
    assert result.exit_code == 0, result.exception
    assert calls == [["2026-09-15"]]
    assert ".zip" in result.stdout


def test_zip_has_full_evidence_attachment_and_version_map(db_session, tmp_path):
    seed_messages(db_session)
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    message.content_blocks = [
        {
            "type": "image",
            "source": {
                "type": "base64",
                "media_type": "image/png",
                "data": base64.b64encode(b"synthetic-image-bytes").decode(),
            },
        }
    ]
    db_session.commit()
    original = generate_extractive_draft(db_session, "2026-09-15")
    update_revision(
        db_session, original.id, expected_version=1, body_markdown="我编辑的版本。", status="edited"
    )
    result = export_portable(db_session, tmp_path, ["2026-09-15"], require_raw=False)
    with zipfile.ZipFile(result) as archive:
        names = archive.namelist()
        document = json.loads(archive.read("2026-09-15/index.json"))
        assert document["selected_draft"]["body_markdown"] == "我编辑的版本。"
        assert len(document["versions"]) == 2
        assert any(name.endswith(".png") for name in names)
        evidence_file = next(
            name for name in names if "/messages/" in name and name.endswith(".md")
        )
        assert "今天把留白" in archive.read(evidence_file).decode()


def test_codex_data_url_and_relative_feishu_attachment_export(tmp_path, monkeypatch):
    monkeypatch.setenv("PALIMPSEST_DATA_ROOT", str(tmp_path))
    attachment_root = tmp_path / "attachments"
    attachment_root.mkdir()
    (attachment_root / "photo.png").write_bytes(b"photo-bytes")
    output = tmp_path / "output"
    output.mkdir()
    message = Message(
        content_blocks=[
            {
                "type": "input_image",
                "image_url": "data:image/png;base64," + base64.b64encode(b"codex-image").decode(),
            }
        ]
    )
    attachments = _attachments(message, {"resources": [{"local_path": "photo.png"}]}, output)
    assert len(attachments) == 2
    assert {(output / item["path"]).read_bytes() for item in attachments} == {
        b"photo-bytes",
        b"codex-image",
    }


def test_portable_retains_original_raw_bytes_not_just_reserialized_json(db_session, tmp_path):
    seed_messages(db_session)
    original = b'{ "original" : "verbatim bytes" }\n'
    rows = list(db_session.scalars(select(RawEvent)))
    for raw in rows:
        path = tmp_path / f"source-{raw.id}.jsonl"
        path.write_bytes(original)
        raw.raw_archive_path = str(path)
        raw.archive_offset = 0
        raw.raw_sha256 = hashlib.sha256(original).hexdigest()
    db_session.commit()
    output = export_portable(db_session, tmp_path / "exports", ["2026-09-15"])
    with zipfile.ZipFile(output) as archive:
        exported = [name for name in archive.namelist() if "/raw-events/" in name]
        assert exported
        assert all(archive.read(name) == original for name in exported)
