from __future__ import annotations

import hashlib
import json
import re

from sqlalchemy import func, select

from palimpsest.db.models import (
    DiaryDraft,
    DiaryRevision,
    EvidenceItem,
    Message,
    ParagraphEvidence,
    ProvenanceRepair,
    RawEvent,
)
from palimpsest.diary.daily_log import latest_daily_log
from palimpsest.diary.service import selected_draft
from palimpsest.services.portable import row_data


def encoded_json(document):
    return (json.dumps(document, ensure_ascii=False, indent=2, default=str) + "\n").encode()


def repaired_day_overlays(session, document):
    day = document["day"]
    stored = {item["message"]["id"]: item for item in document["messages"]}
    rows = session.execute(
        select(
            Message.id,
            Message.authorship_kind,
            Message.excluded_from_diary,
            Message.uncertainty,
            Message.source_host,
            func.md5(Message.content_text),
            RawEvent.raw_sha256,
        )
        .join(RawEvent, RawEvent.id == Message.raw_event_id)
        .where(Message.day_shanghai == day)
    ).all()
    if set(stored) != {row[0] for row in rows}:
        raise ValueError(f"{day}: historical staging membership differs; fresh day export required")
    overlays = {}
    for identifier, kind, excluded, uncertainty, host, content_md5, raw_sha in rows:
        item = stored[identifier]
        if (
            hashlib.md5(item["message"]["content_text"].encode(), usedforsecurity=False).hexdigest()
            != content_md5
            or item["raw_event"]["raw_sha256"] != raw_sha
        ):
            raise ValueError(f"{day}: source content differs from historical staging")
        updates = {
            "authorship_kind": kind,
            "excluded_from_diary": excluded,
            "uncertainty": uncertainty,
            "source_host": host,
        }
        if any(item["message"][key] != value for key, value in updates.items()):
            item["message"].update(updates)
            overlays[f"{day}/messages/{identifier}.json"] = encoded_json(item)
    selected = selected_draft(session, day)
    drafts = list(
        session.scalars(
            select(DiaryDraft).where(DiaryDraft.day_shanghai == day).order_by(DiaryDraft.id)
        )
    )
    draft_ids = [item.id for item in drafts]
    evidence = list(
        session.scalars(
            select(EvidenceItem).where(EvidenceItem.day_shanghai == day).order_by(EvidenceItem.id)
        )
    )
    document.update(
        {
            "format": "palimpsest-portable-v2-authorship-repaired",
            "selected_draft": row_data(selected) if selected else None,
            "drafts": [row_data(item) for item in drafts],
            "versions": [
                row_data(item)
                for item in session.scalars(
                    select(DiaryRevision)
                    .where(DiaryRevision.draft_id.in_(draft_ids))
                    .order_by(DiaryRevision.id)
                )
            ],
            "paragraph_evidence": [
                row_data(item)
                for item in session.scalars(
                    select(ParagraphEvidence)
                    .where(ParagraphEvidence.draft_id.in_(draft_ids))
                    .order_by(ParagraphEvidence.id)
                )
            ],
            "evidence": [row_data(item) for item in evidence],
            "provenance_repairs": [
                row_data(item)
                for item in session.scalars(
                    select(ProvenanceRepair)
                    .where(
                        ProvenanceRepair.entity_type == "daily_log",
                        ProvenanceRepair.entity_id.in_(draft_ids),
                    )
                    .order_by(ProvenanceRepair.id)
                )
            ],
        }
    )
    for item in evidence:
        overlays[f"{day}/evidence/{item.id}.md"] = (
            f"# 证据 {item.id}\n\n"
            f"状态：{'来源失效，仅保留历史' if item.invalidated_at else '可追溯原话'}\n\n"
            f"{item.excerpt}\n\n[原始消息](../messages/{item.message_id}.md)\n"
        ).encode()
    log = latest_daily_log(session, day)
    markdown = (
        f"# {day}\n\n## 日记\n\n"
        f"{selected.body_markdown if selected else '没有日记。'}\n\n"
        f"## 日志\n\n{log.body_markdown if log else '没有日志。'}\n"
    )
    markdown = re.sub(r"\[msg:(\d+)\](?!:)", r"[msg:\1](messages/\1.md)", markdown)
    markdown = re.sub(r"\[\d+\](?=(?:\[\d+\])*\[\^\d+\])", "", markdown)
    markdown += "\n## 证据\n\n" + "\n".join(
        f"[^{item.id}]: [原始证据](evidence/{item.id}.md)" for item in evidence
    )
    markdown += "\n\n## 全部原始消息\n\n" + "\n".join(
        f"- [消息 {item['message']['id']}](messages/{item['message']['id']}.md)"
        for item in document["messages"]
    )
    overlays[f"{day}/index.md"] = (markdown + "\n").encode()
    overlays[f"{day}/index.json"] = encoded_json(document)
    return overlays
