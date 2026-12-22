from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.db.models import Claim, DiaryDraft, ProvenanceRepair
from palimpsest.diary.daily_log import generate_daily_log_draft, latest_daily_log
from palimpsest.diary.service import evidence_for_day, generate_extractive_draft, selected_draft
from palimpsest.ingest.authorship_repair import record_repair


def test_semantic_repair_preserves_old_values_bodies_and_selection_and_is_idempotent(db_session):
    from palimpsest.ingest.semantic_repair import repair_event_semantics

    seed_messages(db_session)
    selected = generate_extractive_draft(db_session, "2026-09-15")
    evidence = evidence_for_day(db_session, "2026-09-15")[0]
    evidence.excerpt = "我决定用这个方案只是举例"
    claim = Claim(statement=evidence.excerpt, state="decided", source_evidence_id=evidence.id)
    db_session.add(claim)
    db_session.flush()
    record_repair(db_session, "claim_state", claim.id, {"state": "planned"}, {"state": "decided"})
    old = generate_daily_log_draft(db_session, "2026-09-15")
    old.body_markdown += "旧语义状态：decided\n"
    db_session.commit()
    body = old.body_markdown
    selected_body = selected.body_markdown
    report = repair_event_semantics(db_session)
    assert claim.state == "discussed"
    assert report["claim_states"] == [{"id": claim.id, "before": "decided", "after": "discussed"}]
    assert old.status == "semantics_superseded"
    assert old.body_markdown == body
    assert latest_daily_log(db_session, "2026-09-15").parent_draft_id == old.id
    repairs = list(
        db_session.scalars(
            select(ProvenanceRepair)
            .where(
                ProvenanceRepair.entity_id == claim.id,
                ProvenanceRepair.entity_type == "claim_state",
            )
            .order_by(ProvenanceRepair.id)
        )
    )
    assert len(repairs) == 2 and repairs[-1].before_json == {"state": "decided"}
    assert repairs[-1].rule_version != repairs[0].rule_version
    assert selected_draft(db_session, "2026-09-15").id == selected.id
    assert db_session.get(DiaryDraft, selected.id).body_markdown == selected_body
    assert repair_event_semantics(db_session) == {"claim_states": [], "log_replacements": []}


def test_later_day_lock_cannot_discard_prior_log_invalidation(db_session):
    from palimpsest.ingest.semantic_repair import repair_event_semantics

    seed_messages(db_session)
    old = generate_daily_log_draft(db_session, "2026-09-15")
    old.body_markdown += "旧语义状态：decided\n"
    generate_daily_log_draft(db_session, "2026-09-16")
    db_session.commit()
    identifier = old.id
    repair_event_semantics(db_session)
    db_session.commit()
    db_session.expire_all()
    assert db_session.get(DiaryDraft, identifier).status == "semantics_superseded"


def test_existing_repair_marker_recovers_status_without_new_log_or_lost_history(db_session):
    from palimpsest.ingest.semantic_repair import repair_event_semantics

    seed_messages(db_session)
    old = generate_daily_log_draft(db_session, "2026-09-15")
    old.body_markdown += "旧语义状态：decided\n"
    db_session.commit()
    first = repair_event_semantics(db_session)
    db_session.commit()
    old.status = "generated"
    db_session.commit()
    recovered = repair_event_semantics(db_session)
    db_session.commit()
    db_session.expire_all()
    assert old.status == "semantics_superseded"
    assert recovered["log_replacements"] == []
    assert recovered["status_repairs"] == [old.id]
    assert latest_daily_log(db_session, "2026-09-15").id == first["log_replacements"][0]["new_id"]
