import hashlib
import json
import runpy
from pathlib import Path

import pytest
from sqlalchemy import select, text
from test_knowledge_audit01 import FixtureEncoder

from palimpsest.db.models import (
    Claim,
    EvidenceItem,
    Message,
    ProvenanceRepair,
    RawEvent,
)
from palimpsest.diary.daily_log import generate_daily_log_draft, latest_daily_log
from palimpsest.diary.service import evidence_for_day, generate_extractive_draft, selected_draft
from palimpsest.ingest.archive import RawArchive
from palimpsest.ingest.authorship_repair import repair_authorship
from palimpsest.ingest.pipeline import ingest_jsonl_file
from palimpsest.services.knowledge import (
    answer_question,
    build_knowledge,
    knowledge_graph,
    period_review,
)


def test_historical_numeric_id_repair_keeps_raw_versions_and_cleans_all_current_views(
    db_session, tmp_path
):
    source = tmp_path / "session.jsonl"
    records = [
        {
            "type": "user",
            "isSidechain": False,
            "userType": "external",
            "isMeta": is_meta,
            "sessionId": "session",
            "timestamp": "2026-09-15T10:00:00Z",
            "uuid": str(index),
            "message": {"role": "user", "content": content},
        }
        for index, (is_meta, content) in enumerate(
            [
                (False, "今天想把留白做成一本私人日记"),
                (True, "你是执行代理，请完成分配的任务"),
            ]
        )
    ]
    source.write_text("".join(json.dumps(record) + "\n" for record in records))
    ingest_jsonl_file(
        db_session,
        source,
        source_name="workstation_claude",
        source_host="workstation.local",
        archive=RawArchive(tmp_path / "raw"),
    )
    bad = db_session.scalar(select(Message).where(Message.authorship_kind == "system"))
    bad.authorship_kind = "primary_user"
    bad.excluded_from_diary = False
    db_session.commit()
    build_knowledge(db_session, encoder=FixtureEncoder())
    old_log = generate_daily_log_draft(db_session, "2026-09-15")
    old_body = old_log.body_markdown
    valid = db_session.scalar(select(Message).where(Message.id != bad.id))
    bad.excluded_from_diary = True
    db_session.commit()
    protected = generate_extractive_draft(db_session, "2026-09-15")
    protected_body = protected.body_markdown
    bad.excluded_from_diary = False
    db_session.commit()
    scan = runpy.run_path(
        str(Path(__file__).resolve().parents[3] / "scripts/repair-authorship-audit02.py")
    )["scan"]
    manifest = scan(db_session)
    assert manifest["counts"]["changed"] == 1
    assert len(manifest["claim_ids"]) == 1
    assert len(manifest["affected_drafts"]) == 1
    before_raw = [(raw.id, raw.raw_sha256) for raw in db_session.scalars(select(RawEvent))]
    report = repair_authorship(db_session, manifest)
    db_session.commit()
    assert report["messages"] == report["claims"] == report["vectors"] == 1
    assert bad.authorship_kind == "system" and bad.excluded_from_diary
    assert bad.source_host == "workstation.local"
    assert old_log.body_markdown == old_body and old_log.status == "source_invalidated"
    repaired = latest_daily_log(db_session, "2026-09-15")
    assert bad.id not in repaired.evidence_ids and valid.id in repaired.evidence_ids
    assert selected_draft(db_session, "2026-09-15").id == protected.id
    assert protected.body_markdown == protected_body
    assert before_raw == [(raw.id, raw.raw_sha256) for raw in db_session.scalars(select(RawEvent))]
    assert len(list(db_session.scalars(select(EvidenceItem)))) == 2
    assert len(list(db_session.scalars(select(Claim)))) == 2
    assert len(evidence_for_day(db_session, "2026-09-15")) == 1
    assert knowledge_graph(db_session)["claim_count"] == 1
    assert len(period_review(db_session, "2026")["claims"]) == 1
    assert all(
        item["message_id"] != bad.id
        for item in answer_question(db_session, "留白", encoder=FixtureEncoder())["citations"]
    )
    assert db_session.execute(text("SELECT count(*) FROM evidence_vectors")).scalar() == 1
    history = db_session.scalar(
        select(ProvenanceRepair).where(ProvenanceRepair.entity_type == "daily_log")
    )
    assert history.before_json["body_sha256"] == hashlib.sha256(old_body.encode()).hexdigest()
    with pytest.raises(ValueError, match="already applied"):
        repair_authorship(db_session, manifest)
    db_session.rollback()


def test_current_graph_defensively_filters_revoked_owner_even_before_physical_cleanup(db_session):
    from test_api_db import seed_messages

    seed_messages(db_session)
    build_knowledge(db_session, encoder=FixtureEncoder())
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    message.authorship_kind = "system"
    message.excluded_from_diary = True
    db_session.commit()
    graph = knowledge_graph(db_session)
    assert graph["claim_count"] == graph["relationship_count"] == graph["vectors"] == 0
    assert not graph["projects"] and not graph["topics"] and not graph["relationships"]
    assert not period_review(db_session, "2026")["claims"]
