from __future__ import annotations

import hashlib
import json

from sqlalchemy import delete, select, text

from palimpsest.adapters.authorship import AUTHORSHIP_RULE_VERSION
from palimpsest.adapters.claude import parse_claude_record
from palimpsest.core.config import resolve_raw_path
from palimpsest.db.models import (
    Claim,
    DiaryDraft,
    EvidenceItem,
    Message,
    ProvenanceRepair,
    RawEvent,
    Relationship,
    utcnow,
)
from palimpsest.diary.daily_log import generate_daily_log_draft
from palimpsest.diary.service import lock_day


def record_repair(
    session, kind, identifier, before, after, *, reason="source authorship invalidated",
    rule_version=AUTHORSHIP_RULE_VERSION,
):
    session.add(
        ProvenanceRepair(
            entity_type=kind,
            entity_id=identifier,
            rule_version=rule_version,
            reason=reason,
            before_json=before,
            after_json=after,
        )
    )


def repair_authorship(session, manifest):
    if manifest["rule_version"] != AUTHORSHIP_RULE_VERSION:
        raise ValueError("repair manifest rule mismatch")
    if any(item["kind"] != "daily_log" for item in manifest["affected_drafts"]):
        raise ValueError("non-log contamination requires a separately reviewed repair plan")
    session.execute(text("SELECT pg_advisory_xact_lock(20260917, 2)"))
    if session.scalar(
        select(ProvenanceRepair.id)
        .where(ProvenanceRepair.rule_version == AUTHORSHIP_RULE_VERSION)
        .limit(1)
    ):
        raise ValueError(
            "repair already applied; inspect its immutable history instead of replaying"
        )
    changed_ids = {item["id"] for item in manifest["changed_messages"]}
    for item in manifest["candidates"]:
        message = session.get(Message, item["id"])
        raw = session.get(RawEvent, item["raw_id"])
        if message is None or raw is None or message.raw_event_id != raw.id:
            raise ValueError("repair source changed")
        if (message.authorship_kind, message.excluded_from_diary, message.source_host) != (
            item["before_kind"],
            item["before_excluded"],
            item["source_host"],
        ):
            raise ValueError("repair classification changed since manifest")
        with resolve_raw_path(raw.raw_archive_path).open("rb") as stream:
            stream.seek(raw.archive_offset)
            content = stream.readline()
        if (
            hashlib.sha256(content).hexdigest() != raw.raw_sha256
            or raw.raw_sha256 != item["raw_sha256"]
        ):
            raise ValueError("repair raw hash mismatch")
        parsed = parse_claude_record(
            json.loads(content),
            source_path=raw.source_path,
            offset=raw.source_offset,
            line_number=raw.source_line,
        )
        if parsed is None or (parsed.authorship_kind, parsed.excluded_from_diary) != (
            item["after_kind"],
            item["after_excluded"],
        ):
            raise ValueError("manifest does not match current parser")
        before = {
            "authorship_kind": message.authorship_kind,
            "excluded_from_diary": message.excluded_from_diary,
            "uncertainty": message.uncertainty,
            "source_host": message.source_host,
        }
        message.authorship_kind = parsed.authorship_kind
        message.excluded_from_diary = parsed.excluded_from_diary
        message.uncertainty = {
            **message.uncertainty,
            **parsed.uncertainty,
            "reclassified": AUTHORSHIP_RULE_VERSION,
        }
        record_repair(
            session,
            "message",
            message.id,
            before,
            {
                "authorship_kind": parsed.authorship_kind,
                "excluded_from_diary": parsed.excluded_from_diary,
                "raw_sha256": raw.raw_sha256,
                "source_host": message.source_host,
            },
        )
    evidence_ids = set(
        session.scalars(select(EvidenceItem.id).where(EvidenceItem.message_id.in_(changed_ids)))
    )
    if evidence_ids != set(manifest["evidence_ids"]):
        raise ValueError("downstream evidence changed since manifest")
    now = utcnow()
    for evidence in session.scalars(select(EvidenceItem).where(EvidenceItem.id.in_(evidence_ids))):
        record_repair(
            session,
            "evidence",
            evidence.id,
            {"invalidated_at": None},
            {"invalidated_at": now.isoformat()},
        )
        evidence.invalidated_at = now
    claims = [
        claim
        for claim in session.scalars(select(Claim))
        if evidence_ids.intersection(map(int, claim.evidence_ids))
        or claim.source_evidence_id in evidence_ids
    ]
    if {claim.id for claim in claims} != set(manifest["claim_ids"]):
        raise ValueError("downstream claims changed since manifest")
    claim_ids = {claim.id for claim in claims}
    for claim in claims:
        record_repair(
            session,
            "claim",
            claim.id,
            {"invalidated_at": None},
            {"invalidated_at": now.isoformat()},
        )
        claim.invalidated_at = now
    vectors = (
        session.execute(
            text(
                "SELECT evidence_id,content_sha256,model,embedding::text AS embedding "
                "FROM evidence_vectors WHERE evidence_id = ANY(:ids)"
            ),
            {"ids": sorted(evidence_ids)},
        )
        .mappings()
        .all()
    )
    for vector in vectors:
        record_repair(session, "vector", vector["evidence_id"], dict(vector), {"active": False})
    session.execute(
        text("DELETE FROM evidence_vectors WHERE evidence_id = ANY(:ids)"),
        {"ids": sorted(evidence_ids)},
    )
    relationships = list(session.scalars(select(Relationship)))
    remaining = [
        relation
        for relation in relationships
        if not (
            relation.object_type == "claim"
            and relation.object_id in claim_ids
            or relation.subject_type == "claim"
            and relation.subject_id in claim_ids
        )
    ]
    project_claims = {}
    topic_claims = {}
    for relation in remaining:
        if relation.object_type == "claim":
            groups = project_claims if relation.subject_type == "project" else topic_claims
            groups.setdefault(relation.subject_id, set()).add(relation.object_id)
    removed = []
    for relation in relationships:
        unsupported_pair = (
            relation.subject_type == "project"
            and relation.object_type == "topic"
            and not project_claims.get(relation.subject_id, set()).intersection(
                topic_claims.get(relation.object_id, set())
            )
        )
        if relation not in remaining or unsupported_pair:
            before = {
                column.name: getattr(relation, column.name)
                for column in Relationship.__table__.columns
            }
            record_repair(session, "relationship", relation.id, before, {"active": False})
            removed.append(relation.id)
    session.execute(delete(Relationship).where(Relationship.id.in_(removed)))
    logs = [
        session.get(DiaryDraft, item["id"])
        for item in manifest["affected_drafts"]
        if item["kind"] == "daily_log"
    ]
    replacements = {}
    for day in sorted({draft.day_shanghai for draft in logs}):
        lock_day(session, day)
        replacement = generate_daily_log_draft(session, day, commit=False)
        replacements[day] = replacement.id
    for draft in logs:
        record_repair(
            session,
            "daily_log",
            draft.id,
            {
                "status": draft.status,
                "body_sha256": hashlib.sha256(draft.body_markdown.encode()).hexdigest(),
            },
            {
                "status": "source_invalidated",
                "replacement_draft_id": replacements[draft.day_shanghai],
            },
        )
        draft.status = "source_invalidated"
    session.flush()
    return {
        "messages": len(changed_ids),
        "evidence": len(evidence_ids),
        "claims": len(claim_ids),
        "vectors": len(vectors),
        "relationships": len(removed),
        "invalidated_logs": len(logs),
        "replacement_logs": replacements,
        "rule_version": AUTHORSHIP_RULE_VERSION,
    }
