import json
from datetime import UTC, datetime, timedelta

from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.adapters.base import parse_timestamp
from palimpsest.adapters.codex import parse_codex_record
from palimpsest.db.models import Message, RawEvent
from palimpsest.diary.daily_log import build_daily_log_markdown
from palimpsest.diary.service import evidence_for_day
from palimpsest.diary.writer import build_writer_payload
from palimpsest.ingest.archive import RawArchive
from palimpsest.ingest.pipeline import ingest_jsonl_file


def test_feishu_millisecond_string_timestamp_is_not_lost():
    assert parse_timestamp("1789473600000") is not None


def test_structural_codex_identity_and_image_caption():
    record = {
        "type": "response_item",
        "_session_identity": {"source": "cli"},
        "payload": {
            "role": "user",
            "type": "message",
            "content": [
                {
                    "type": "input_text",
                    "text": "这张图需要改哪儿？\n[Image saved at: /tmp/photo.png]",
                }
            ],
        },
    }
    parsed = parse_codex_record(
        record, source_path="/sessions/rollout.jsonl", offset=0, line_number=1
    )
    assert parsed.authorship_kind == "primary_user"
    assert parsed.content_text == "这张图需要改哪儿？"
    record["_session_identity"] = {"source": "exec"}
    record["payload"]["content"][0]["text"] = "[当前时间：2026-09-15]\n实现任务并持续汇报。"
    parsed = parse_codex_record(
        record, source_path="/sessions/rollout.jsonl", offset=0, line_number=1
    )
    assert parsed.authorship_kind == "agent_task_brief"
    assert parsed.excluded_from_diary


def test_verified_interactive_human_is_not_excluded_by_business_vocabulary():
    record = {
        "type": "event_msg",
        "_session_identity": {"source": "cli"},
        "payload": {"type": "user_message", "message": "帮我做个冷备份，只读检查目录。"},
    }
    event = parse_codex_record(record, source_path="/sessions/human.jsonl", offset=0, line_number=1)
    assert event.authorship_kind == "primary_user" and not event.excluded_from_diary


def test_incremental_read_avoids_unchanged_snapshot_and_keeps_line_numbers(
    db_session, tmp_path, monkeypatch
):
    source = tmp_path / "source.jsonl"

    def entry(number):
        return (
            json.dumps(
                {
                    "type": "user",
                    "uuid": str(number),
                    "message": {"role": "user", "content": f"原话{number}"},
                }
            )
            + "\n"
        )

    source.write_text(entry(1))
    archive = RawArchive(tmp_path / "archive")
    ingest_jsonl_file(db_session, source, source_name="claude", archive=archive)
    original_snapshot = archive.snapshot_file

    def forbidden(*args, **kwargs):
        raise AssertionError("unchanged file was read in full")

    monkeypatch.setattr(archive, "snapshot_file", forbidden)
    assert (
        ingest_jsonl_file(db_session, source, source_name="claude", archive=archive).rows_seen == 0
    )
    monkeypatch.setattr(archive, "snapshot_file", original_snapshot)
    with source.open("a") as stream:
        stream.write(entry(2))
    result = ingest_jsonl_file(db_session, source, source_name="claude", archive=archive)
    assert not result.reset_cursor
    assert result.rows_seen == 1
    assert list(db_session.scalars(select(RawEvent.source_line).order_by(RawEvent.id))) == [1, 2]


def test_full_quote_and_all_day_sampling(db_session):
    seed_messages(db_session)
    base = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    quote = "我保留  两个空格。\n\n" + "原话很长也不能截断。" * 100
    base.content_text = quote
    base.timestamp_utc = datetime(2026, 9, 14, 16, tzinfo=UTC)
    for hour in [6, 12, 18, 23]:
        db_session.add(
            Message(
                raw_event_id=base.raw_event_id,
                source_path=base.source_path,
                source_host=base.source_host,
                actor_role="user",
                speaker_type="human",
                authorship_kind="primary_user",
                content_text=f"这是{hour}点的真实原话。" * 80,
                source_offset_start=hour,
                source_offset_end=hour + 1,
                day_shanghai="2026-09-15",
                timestamp_utc=base.timestamp_utc + timedelta(hours=hour),
                excluded_from_diary=False,
            )
        )
    db_session.commit()
    assert evidence_for_day(db_session, "2026-09-15")[0].excerpt == quote
    log, _ = build_daily_log_markdown(db_session, "2026-09-15")
    assert quote in log
    payload = build_writer_payload(db_session, "2026-09-15", max_bytes=6000)
    assert len(payload.evidence) == 5
    assert datetime.fromisoformat(payload.evidence[-1]["time"]).astimezone(UTC).hour == 15


def test_trailing_invalid_record_advances_cursor_and_edits_supersede_old_message(
    db_session, tmp_path
):
    source = tmp_path / "feishu.jsonl"
    record = {
        "id": "event-edit",
        "role": "user",
        "content": "第一版原话",
        "_owner_verified": True,
        "timestamp": "2026-09-15T10:00:00Z",
        "sender_id": "owner",
        "chat_id": "chat",
    }
    source.write_text(json.dumps(record) + "\n")
    archive = RawArchive(tmp_path / "raw")
    ingest_jsonl_file(db_session, source, source_name="feishu", archive=archive)
    with source.open("a") as stream:
        stream.write(json.dumps({**record, "content": "编辑后的原话"}) + "\nINVALID\n")
    ingest_jsonl_file(db_session, source, source_name="feishu", archive=archive)
    messages = list(db_session.scalars(select(Message).order_by(Message.id)))
    assert messages[0].excluded_from_diary
    assert messages[0].uncertainty["superseded_by"] == messages[1].id
    assert not messages[1].excluded_from_diary
    again = ingest_jsonl_file(db_session, source, source_name="feishu", archive=archive)
    assert again.rows_seen == 0 and again.invalid_rows == 0


def test_live_append_cannot_be_parsed_beyond_immutable_snapshot(db_session, tmp_path, monkeypatch):
    source = tmp_path / "live.jsonl"

    def entry(identifier):
        return (json.dumps({"type": "user", "uuid": identifier,
                "message": {"role": "user", "content": "原话" + identifier}}) + "\n").encode()

    source.write_bytes(entry("first"))
    archive = RawArchive(tmp_path / "archive")
    original = archive.snapshot_range

    def append_after_snapshot(*args, **kwargs):
        snapshot = original(*args, **kwargs)
        with source.open("ab") as stream:
            stream.write(entry("later"))
        return snapshot

    monkeypatch.setattr(archive, "snapshot_range", append_after_snapshot)
    first = ingest_jsonl_file(db_session, source, source_name="claude", archive=archive)
    assert first.rows_seen == 1
    monkeypatch.setattr(archive, "snapshot_range", original)
    second = ingest_jsonl_file(db_session, source, source_name="claude", archive=archive)
    assert second.rows_seen == 1 and not second.reset_cursor
    from hashlib import sha256
    from pathlib import Path

    for raw in db_session.scalars(select(RawEvent)):
        with Path(raw.raw_archive_path).open("rb") as stream:
            stream.seek(raw.archive_offset)
            assert sha256(stream.readline()).hexdigest() == raw.raw_sha256
