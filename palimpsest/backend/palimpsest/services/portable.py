from __future__ import annotations

import base64
import hashlib
import json
import mimetypes
import re
import shutil
import tempfile
import zipfile
from datetime import date
from pathlib import Path

from sqlalchemy import select

from palimpsest.core.config import get_settings, resolve_raw_path
from palimpsest.db.models import (
    DiaryDraft,
    DiaryRevision,
    EvidenceItem,
    Message,
    ParagraphEvidence,
    ProvenanceRepair,
    RawEvent,
)
from palimpsest.diary.service import evidence_for_day, selected_draft


def row_data(row) -> dict:
    return {column.name: getattr(row, column.name) for column in row.__table__.columns}


def write_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, default=str) + "\n")
    path.chmod(0o600)


def _attachments(message: Message, raw: dict | None, root: Path) -> list[dict]:
    result = []
    for block in message.content_blocks or []:
        if not isinstance(block, dict):
            continue
        source = block.get("source", {}) if isinstance(block, dict) else {}
        image_url = block.get("image_url")
        if isinstance(image_url, dict):
            image_url = image_url.get("url")
        if (
            isinstance(image_url, str)
            and image_url.startswith("data:image/")
            and ";base64," in image_url
        ):
            header, data = image_url.split(";base64,", 1)
            source = {"type": "base64", "media_type": header[5:], "data": data}
            block = {"type": "image"}
        if block.get("type") == "image" and source.get("type") == "base64":
            content = base64.b64decode(source.get("data", ""), validate=True)
            suffix = mimetypes.guess_extension(source.get("media_type", "image/png")) or ".bin"
            digest = hashlib.sha256(content).hexdigest()
            path = root / "attachments" / (digest + suffix)
            path.parent.mkdir(exist_ok=True, mode=0o700)
            path.write_bytes(content)
            path.chmod(0o600)
            result.append(
                {"path": str(path.relative_to(root)), "sha256": digest, "bytes": len(content)}
            )
    for resource in (raw or {}).get("resources", []):
        original = resource.get("local_path") or resource.get("path") or resource.get("file_path")
        if not original:
            if resource.get("error"):
                raise ValueError("referenced attachment download failed")
            continue
        attachment_root = (get_settings().data_root / "attachments").resolve()
        path = Path(original)
        if (
            path.is_absolute()
            and attachment_root not in path.parents
            and "attachments" in path.parts
        ):
            path = attachment_root.joinpath(*path.parts[path.parts.index("attachments") + 1 :])
        path = (path if path.is_absolute() else attachment_root / path).resolve()
        if attachment_root not in path.parents or not path.is_file():
            raise ValueError("referenced attachment missing or outside attachment root")
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        target = root / "attachments" / (digest + path.suffix)
        target.parent.mkdir(exist_ok=True, mode=0o700)
        shutil.copy2(path, target)
        result.append(
            {"path": str(target.relative_to(root)), "sha256": digest, "bytes": path.stat().st_size}
        )
    return result


def export_portable(session, root: Path, days: list[str], *, require_raw: bool = True) -> Path:
    if not days:
        raise ValueError("暂无可导出的归档日期，请先扫描导入本机对话。")
    for day in days:
        date.fromisoformat(day)
    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.TemporaryDirectory(prefix="portable-", dir=root) as temporary:
        bundle = Path(temporary)
        for day in sorted(set(days)):
            directory = bundle / day
            directory.mkdir(mode=0o700)
            selected = selected_draft(session, day)
            drafts = list(
                session.scalars(
                    select(DiaryDraft).where(DiaryDraft.day_shanghai == day).order_by(DiaryDraft.id)
                )
            )
            revisions = list(
                session.scalars(
                    select(DiaryRevision)
                    .where(DiaryRevision.draft_id.in_([item.id for item in drafts]))
                    .order_by(DiaryRevision.draft_id, DiaryRevision.version)
                )
            )
            evidence_for_day(session, day)
            all_evidence = list(
                session.scalars(select(EvidenceItem).where(EvidenceItem.day_shanghai == day))
            )
            paragraphs = list(
                session.scalars(
                    select(ParagraphEvidence).where(
                        ParagraphEvidence.draft_id.in_([item.id for item in drafts])
                    )
                )
            )
            rows = session.execute(
                select(Message, RawEvent)
                .join(RawEvent, RawEvent.id == Message.raw_event_id)
                .where(Message.day_shanghai == day)
                .order_by(Message.timestamp_utc, Message.id)
            ).all()
            messages = []
            for message, raw in rows:
                original = None
                raw_export_path = None
                raw_path = resolve_raw_path(raw.raw_archive_path)
                if raw_path.is_file():
                    with raw_path.open("rb") as stream:
                        stream.seek(raw.archive_offset)
                        line = stream.readline()
                    if hashlib.sha256(line).hexdigest() != raw.raw_sha256:
                        raise ValueError("raw archive content integrity failure")
                    original = json.loads(line)
                    raw_export_path = f"raw-events/{raw.id}.jsonl"
                    exported_raw = directory / raw_export_path
                    exported_raw.parent.mkdir(exist_ok=True, mode=0o700)
                    exported_raw.write_bytes(line)
                elif require_raw:
                    raise ValueError("required raw source is missing")
                attachments = _attachments(message, original, directory)
                item = {
                    "message": row_data(message),
                    "raw_event": row_data(raw),
                    "original_record": original,
                    "raw_export_path": raw_export_path,
                    "attachments": attachments,
                }
                messages.append(item)
                write_json(directory / "messages" / f"{message.id}.json", item)
                markdown = (
                    f"# 原始消息 {message.id}\n\n机器：{message.source_host}\n\n"
                    f"来源：{raw.source_path}\n\n事件：{raw.source_event_id}\n\n"
                    f"行：{raw.source_line}，字节：{raw.source_offset}，"
                    f"SHA256：{raw.raw_sha256}\n\n{message.content_text}\n"
                )
                for attachment in attachments:
                    markdown += f"\n[附件](../{attachment['path']})\n"
                (directory / "messages" / f"{message.id}.md").write_text(markdown)
            for item in all_evidence:
                path = directory / "evidence" / f"{item.id}.md"
                path.parent.mkdir(exist_ok=True)
                path.write_text(
                    f"# 证据 {item.id}\n\n"
                    f"状态：{'来源失效，仅保留历史' if item.invalidated_at else '可追溯原话'}\n\n"
                    f"{item.excerpt}\n\n"
                    f"[原始消息](../messages/{item.message_id}.md)\n"
                )
            document = {
                "format": "palimpsest-portable-v1",
                "day": day,
                "selected_draft": row_data(selected) if selected else None,
                "drafts": [row_data(item) for item in drafts],
                "versions": [row_data(item) for item in revisions],
                "paragraph_evidence": [row_data(item) for item in paragraphs],
                "evidence": [row_data(item) for item in all_evidence],
                "provenance_repairs": [
                    row_data(item)
                    for item in session.scalars(
                        select(ProvenanceRepair).where(
                            (ProvenanceRepair.entity_type == "daily_log")
                            & ProvenanceRepair.entity_id.in_([item.id for item in drafts])
                        )
                    )
                ],
                "messages": messages,
            }
            write_json(directory / "index.json", document)
            log = next(
                (
                    item
                    for item in reversed(drafts)
                    if item.kind == "daily_log"
                    and item.status not in {"source_invalidated", "semantics_superseded"}
                ),
                None,
            )
            markdown = (
                f"# {day}\n\n## 日记\n\n"
                f"{selected.body_markdown if selected else '没有日记。'}\n\n"
                f"## 日志\n\n{log.body_markdown if log else '没有日志。'}\n"
            )
            markdown = re.sub(r"\[msg:(\d+)\](?!:)", r"[msg:\1](messages/\1.md)", markdown)
            markdown = re.sub(r"\[\d+\](?=(?:\[\d+\])*\[\^\d+\])", "", markdown)
            markdown += "\n## 证据\n\n" + "\n".join(
                f"[^{item.id}]: [原始证据](evidence/{item.id}.md)" for item in all_evidence
            )
            markdown += "\n\n## 全部原始消息\n\n" + "\n".join(
                f"- [消息 {message.id}](messages/{message.id}.md)" for message, _ in rows
            )
            (directory / "index.md").write_text(markdown + "\n")
        manifest = {
            str(path.relative_to(bundle)): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in bundle.rglob("*")
            if path.is_file()
        }
        write_json(bundle / "manifest.json", {"files": manifest, "database_required": False})
        target = root / f"palimpsest-{min(days)}--{max(days)}.zip"
        temporary_zip = target.with_suffix(".tmp")
        with zipfile.ZipFile(temporary_zip, "w", zipfile.ZIP_DEFLATED) as archive:
            for path in sorted(bundle.rglob("*")):
                if path.is_file():
                    archive.write(path, str(path.relative_to(bundle)))
        temporary_zip.chmod(0o600)
        temporary_zip.replace(target)
        return target
