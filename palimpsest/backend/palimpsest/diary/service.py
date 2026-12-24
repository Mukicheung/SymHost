from __future__ import annotations

import hashlib
import re
from datetime import date

from sqlalchemy import select, text, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from palimpsest.adapters.authorship import NON_OWNER_AUTHORSHIP_KINDS
from palimpsest.db.models import (
    DiaryDraft,
    DiaryRevision,
    DiarySelection,
    EvidenceItem,
    Message,
    ParagraphEvidence,
    utcnow,
)
from palimpsest.diary.citations import validate_paragraph_references
from palimpsest.diary.extractive import build_extractive_preview, dedupe_evidence


def _hash_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def evidence_for_day(session: Session, day: str) -> list[EvidenceItem]:
    messages = list(
        session.scalars(
            select(Message)
            .where(
                Message.day_shanghai == day,
                Message.excluded_from_diary.is_(False),
                Message.authorship_kind.is_not(None),
                Message.authorship_kind.not_in(NON_OWNER_AUTHORSHIP_KINDS),
                ~select(EvidenceItem.id)
                .where(
                    EvidenceItem.message_id == Message.id,
                    EvidenceItem.invalidated_at.is_not(None),
                )
                .exists(),
            )
            .order_by(Message.timestamp_utc.asc().nullslast(), Message.id.asc())
        )
    )
    evidence: list[EvidenceItem] = []
    selected_messages = dedupe_evidence(
        [{"message": message, "text": message.content_text} for message in messages]
    )
    for item in selected_messages:
        message = item["message"]
        if not isinstance(message, Message):
            continue
        existing = session.scalar(
            select(EvidenceItem).where(
                EvidenceItem.message_id == message.id, EvidenceItem.day_shanghai == day
            )
        )
        if existing is None:
            identifier = session.execute(
                insert(EvidenceItem)
                .values(
                    message_id=message.id,
                    day_shanghai=day,
                    excerpt=message.content_text,
                    content_sha256=_hash_text(message.content_text),
                    confidence=1.0,
                )
                .on_conflict_do_update(
                    index_elements=["message_id", "day_shanghai"],
                    set_={
                        "excerpt": message.content_text,
                        "content_sha256": _hash_text(message.content_text),
                    },
                )
                .returning(EvidenceItem.id)
            ).scalar_one()
            existing = session.get(EvidenceItem, identifier)
        else:
            excerpt = message.content_text
            content_sha = _hash_text(message.content_text)
            if existing.excerpt != excerpt or existing.content_sha256 != content_sha:
                existing.excerpt = excerpt
                existing.content_sha256 = content_sha
        evidence.append(existing)
    session.commit()
    return evidence


def generate_extractive_draft(
    session: Session,
    day: str,
    *,
    commit: bool = True,
    expected_selection: tuple[int, int] | None = None,
) -> DiaryDraft:
    parsed_day = date.fromisoformat(day)
    evidence = evidence_for_day(session, day)
    preview = build_extractive_preview(
        parsed_day, [{"id": item.id, "text": item.excerpt} for item in evidence]
    )
    draft = DiaryDraft(
        day_shanghai=day,
        kind=preview.kind,
        status="draft",
        body_markdown=preview.body_markdown,
        evidence_ids=preview.evidence_ids,
        version=1,
    )
    return save_generated_draft(
        session, draft, expected_selection=expected_selection, commit=commit
    )


def lock_day(session: Session, day: str) -> None:
    session.execute(text("SELECT pg_advisory_xact_lock(hashtextextended(:day, 17))"), {"day": day})
    session.expire_all()


def selected_draft(session: Session, day: str) -> DiaryDraft | None:
    selection = session.get(DiarySelection, day, populate_existing=True)
    if selection:
        return session.get(DiaryDraft, selection.draft_id, populate_existing=True)
    return session.scalar(
        select(DiaryDraft)
        .where(DiaryDraft.day_shanghai == day, DiaryDraft.kind != "daily_log")
        .order_by(
            DiaryDraft.status.in_(["edited", "approved"]).desc(),
            DiaryDraft.updated_at.desc(),
            DiaryDraft.id.desc(),
        )
        .execution_options(populate_existing=True)
    )


def is_user_draft(draft: DiaryDraft | None) -> bool:
    return draft is not None and (
        draft.kind == "user_edit" or draft.status in {"edited", "approved"}
    )


def snapshot(session: Session, draft: DiaryDraft) -> int:
    session.execute(
        insert(DiaryRevision)
        .values(
            draft_id=draft.id,
            version=draft.version,
            body_markdown=draft.body_markdown,
            kind=draft.kind,
            status=draft.status,
            evidence_ids=draft.evidence_ids,
        )
        .on_conflict_do_nothing(index_elements=["draft_id", "version"])
    )
    return session.scalar(
        select(DiaryRevision.id).where(
            DiaryRevision.draft_id == draft.id, DiaryRevision.version == draft.version
        )
    )


def select_draft(session: Session, draft: DiaryDraft) -> None:
    revision_id = session.scalar(
        select(DiaryRevision.id).where(
            DiaryRevision.draft_id == draft.id, DiaryRevision.version == draft.version
        )
    )
    session.execute(
        insert(DiarySelection)
        .values(day_shanghai=draft.day_shanghai, draft_id=draft.id, revision_id=revision_id)
        .on_conflict_do_update(
            index_elements=["day_shanghai"], set_={"draft_id": draft.id, "revision_id": revision_id}
        )
    )


def save_generated_draft(
    session: Session,
    draft: DiaryDraft,
    paragraphs: list[dict[str, object]] | None = None,
    expected_selection: tuple[int, int] | None = None,
    commit: bool = True,
    select_new: bool = True,
) -> DiaryDraft:
    lock_day(session, draft.day_shanghai)
    selected = selected_draft(session, draft.day_shanghai)
    if is_user_draft(selected) or (
        expected_selection is not None
        and ((selected.id, selected.version) if selected else (0, 0)) != expected_selection
    ):
        selected._generation_saved = False
        if commit:
            session.commit()
        return selected
    draft.parent_draft_id = selected.id if selected else None
    session.add(draft)
    session.flush()
    revision_id = snapshot(session, draft)
    for index, paragraph in enumerate(paragraphs or []):
        for evidence_id in set(paragraph["evidence_ids"]):
            session.add(
                ParagraphEvidence(
                    draft_id=draft.id,
                    revision_id=revision_id,
                    paragraph_index=index,
                    evidence_id=evidence_id,
                )
            )
    if select_new:
        select_draft(session, draft)
    if commit:
        session.commit()
    session.refresh(draft)
    draft._generation_saved = True
    return draft


def update_revision(
    session: Session, draft_id: int, *, expected_version: int, body_markdown: str, status: str
) -> DiaryDraft:
    draft = session.get(DiaryDraft, draft_id)
    if draft is None:
        raise KeyError("draft not found")
    lock_day(session, draft.day_shanghai)
    session.refresh(draft)
    if draft.version != expected_version:
        session.rollback()
        raise RuntimeError("revision conflict")
    snapshot(session, draft)
    changed = session.execute(
        update(DiaryDraft)
        .where(DiaryDraft.id == draft_id, DiaryDraft.version == expected_version)
        .values(
            body_markdown=body_markdown,
            status=status,
            kind="user_edit",
            version=expected_version + 1,
            updated_at=utcnow(),
        )
    )
    if changed.rowcount != 1:
        session.rollback()
        raise RuntimeError("revision conflict")
    session.refresh(draft)
    snapshot(session, draft)
    select_draft(session, draft)
    session.commit()
    session.refresh(draft)
    return draft


def import_validated_ai_draft(
    session: Session,
    *,
    day: str,
    body_markdown: str,
    paragraphs: list[dict[str, object]],
    allowed_evidence_ids: set[int] | None = None,
    expected_selection: tuple[int, int] | None = None,
    commit: bool = True,
    select_new: bool = True,
) -> DiaryDraft:
    date.fromisoformat(day)
    if (
        "AI 初稿" not in body_markdown
        and "AI 草稿" not in body_markdown
        and "AI draft" not in body_markdown
    ):
        raise ValueError("imported draft must be clearly labelled as an AI draft")
    allowed_ids = set(
        session.scalars(
            select(EvidenceItem.id)
            .join(Message, Message.id == EvidenceItem.message_id)
            .where(
                EvidenceItem.day_shanghai == day,
                EvidenceItem.invalidated_at.is_(None),
                Message.authorship_kind.in_(OWNER_AUTHORSHIP_KINDS),
                Message.excluded_from_diary.is_(False),
            )
        )
    )
    if allowed_evidence_ids is not None:
        allowed_ids &= allowed_evidence_ids
    try:
        validate_paragraph_references(paragraphs, allowed_evidence_ids=allowed_ids)
    except ValueError as exc:
        raise ValueError(f"paragraph evidence must belong to selected day: {exc}") from exc
    canonical = []
    for paragraph in paragraphs:
        paragraph_text = str(paragraph["text"])
        inline_ids = {int(value) for value in re.findall(r"\[\^?(\d+)\]", paragraph_text)}
        if not inline_ids <= set(paragraph["evidence_ids"]):
            raise ValueError("inline citation is not in paragraph evidence")
        canonical.append({**paragraph, "text": re.sub(r"\[\^?\d+\]", "", paragraph_text).strip()})
    validate_paragraph_references(canonical, allowed_evidence_ids=allowed_ids)
    all_refs = {reference for paragraph in canonical for reference in paragraph["evidence_ids"]}
    if not {int(value) for value in re.findall(r"\[\^?(\d+)\]", body_markdown)} <= all_refs:
        raise ValueError("inline body citation is not in paragraph evidence")
    paragraphs = canonical
    prose = "\n\n".join(str(paragraph["text"]).strip() for paragraph in paragraphs)
    supplied = re.sub(r"^\s*#*\s*AI (?:初稿|草稿|draft)\s*", "", body_markdown).strip()
    supplied = re.sub(r"\[\^?\d+\]", "", supplied)
    if supplied != prose:
        raise ValueError("body must match verified paragraphs")
    evidence_ids: list[int] = []
    for paragraph in paragraphs:
        for evidence_id in paragraph.get("evidence_ids") or []:
            parsed = int(evidence_id)
            if parsed not in evidence_ids:
                evidence_ids.append(parsed)
    draft = DiaryDraft(
        day_shanghai=day,
        kind="ai_import",
        status="draft",
        body_markdown="AI 初稿\n\n"
        + "\n\n".join(
            str(paragraph["text"]).strip()
            + "".join(f"[^{ref}]" for ref in dict.fromkeys(paragraph["evidence_ids"]))
            for paragraph in paragraphs
        ),
        evidence_ids=evidence_ids,
        version=1,
    )
    return save_generated_draft(
        session, draft, paragraphs, expected_selection, commit=commit, select_new=select_new
    )
