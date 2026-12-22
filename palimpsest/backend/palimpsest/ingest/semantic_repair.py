from __future__ import annotations

import hashlib

from sqlalchemy import select, text
from sqlalchemy.orm import Session

from palimpsest.adapters.authorship import OWNER_AUTHORSHIP_KINDS, PRIMARY_AUTHORSHIP_KIND
from palimpsest.db.models import Claim, DiaryDraft, EvidenceItem, Message, ProvenanceRepair
from palimpsest.diary.daily_log import (
    EVENT_STATE_RULE_VERSION,
    build_daily_log_markdown,
    event_state,
    latest_daily_log,
)
from palimpsest.diary.service import lock_day
from palimpsest.ingest.authorship_repair import record_repair


def repair_event_semantics(session: Session) -> dict:
    session.execute(text("SELECT pg_advisory_xact_lock(20260917, 3)"))
    report = {"claim_states": [], "log_replacements": []}
    for repair in session.scalars(
        select(ProvenanceRepair)
        .where(
            ProvenanceRepair.entity_type == "daily_log",
            ProvenanceRepair.rule_version == EVENT_STATE_RULE_VERSION,
        )
        .order_by(ProvenanceRepair.id)
    ):
        old = session.get(DiaryDraft, repair.entity_id)
        if old.status == repair.after_json["status"]:
            continue
        if (
            old.status != repair.before_json["status"]
            or hashlib.sha256(old.body_markdown.encode()).hexdigest()
            != repair.before_json["body_sha256"]
        ):
            raise ValueError("recorded semantic repair source changed")
        record_repair(
            session,
            "daily_log_status",
            old.id,
            {"status": old.status},
            {"status": repair.after_json["status"], "repair_id": repair.id},
            reason="persist recorded invalidation before expiring ORM state",
            rule_version=EVENT_STATE_RULE_VERSION,
        )
        old.status = repair.after_json["status"]
        report.setdefault("status_repairs", []).append(old.id)
    session.flush()
    for claim, evidence in session.execute(
        select(Claim, EvidenceItem)
        .join(EvidenceItem, EvidenceItem.id == Claim.source_evidence_id)
        .join(Message, Message.id == EvidenceItem.message_id)
        .where(
            Claim.invalidated_at.is_(None),
            EvidenceItem.invalidated_at.is_(None),
            Message.authorship_kind.in_(OWNER_AUTHORSHIP_KINDS),
            Message.excluded_from_diary.is_(False),
        )
        .order_by(Claim.id)
    ):
        state = event_state(evidence.excerpt, PRIMARY_AUTHORSHIP_KIND)
        if claim.state == state:
            continue
        record_repair(
            session,
            "claim_state",
            claim.id,
            {"state": claim.state},
            {"state": state},
            reason="example, quotation, conditional and multi-sentence scope",
            rule_version=EVENT_STATE_RULE_VERSION,
        )
        report["claim_states"].append({"id": claim.id, "before": claim.state, "after": state})
        claim.state = state
    days = list(
        session.scalars(
            select(DiaryDraft.day_shanghai)
            .where(DiaryDraft.kind == "daily_log")
            .distinct()
            .order_by(DiaryDraft.day_shanghai)
        )
    )
    for day in days:
        session.flush()
        lock_day(session, day)
        old = latest_daily_log(session, day)
        if old is None:
            continue
        body, identifiers = build_daily_log_markdown(session, day)
        if old.body_markdown == body:
            continue
        replacement = DiaryDraft(
            day_shanghai=day,
            kind="daily_log",
            status="generated",
            body_markdown=body,
            evidence_ids=identifiers,
            parent_draft_id=old.id,
            version=1,
        )
        session.add(replacement)
        session.flush()
        record_repair(
            session,
            "daily_log",
            old.id,
            {
                "status": old.status,
                "body_sha256": hashlib.sha256(old.body_markdown.encode()).hexdigest(),
            },
            {"status": "semantics_superseded", "replacement_draft_id": replacement.id},
            reason="example, quotation, conditional and multi-sentence scope",
            rule_version=EVENT_STATE_RULE_VERSION,
        )
        old.status = "semantics_superseded"
        report["log_replacements"].append({"day": day, "old_id": old.id, "new_id": replacement.id})
    session.flush()
    return report
