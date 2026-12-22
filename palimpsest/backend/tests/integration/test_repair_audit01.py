import json

from sqlalchemy import select

from palimpsest.db.models import EvidenceItem, Message
from palimpsest.diary.service import evidence_for_day
from palimpsest.ingest.archive import RawArchive
from palimpsest.ingest.pipeline import ingest_jsonl_file
from palimpsest.ingest.repair import repair_source


def test_structural_reclassification_keeps_historical_evidence(db_session, tmp_path):
    source = tmp_path / "session.jsonl"
    records = [
        {"type": "session_meta", "payload": {"source": "exec", "id": "machine-session"}},
        {
            "type": "event_msg",
            "timestamp": "2026-09-15T10:00:00Z",
            "payload": {"type": "user_message", "message": "执行这份机器任务书"},
        },
    ]
    source.write_text("".join(json.dumps(record) + "\n" for record in records))
    ingest_jsonl_file(db_session, source, source_name="codex", archive=RawArchive(tmp_path / "raw"))
    message = db_session.scalar(select(Message).where(Message.actor_role == "user"))
    message.authorship_kind = "primary_user"
    message.excluded_from_diary = False
    db_session.commit()
    evidence = evidence_for_day(db_session, "2026-09-15")[0]
    repair_source(db_session, "codex", source)
    db_session.refresh(message)
    assert message.authorship_kind == "agent_task_brief"
    assert message.excluded_from_diary is True
    assert db_session.get(EvidenceItem, evidence.id) is not None
    assert source.read_text() == "".join(json.dumps(record) + "\n" for record in records)
