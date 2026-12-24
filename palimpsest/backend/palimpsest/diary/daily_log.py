from __future__ import annotations

import re
from collections import defaultdict
from dataclasses import dataclass

from sqlalchemy import func, select
from sqlalchemy.orm import Load, Session

from palimpsest.adapters.authorship import PRIMARY_AUTHORSHIP_KIND, is_owner_authorship
from palimpsest.core.config import get_settings
from palimpsest.core.time import to_shanghai
from palimpsest.db.models import DiaryDraft, Message, RawEvent, SourceFile

MSG_REF_RE = re.compile(r"\[msg:(\d+)\]")
EVENT_STATE_RULE_VERSION = "conservative-context-v3"


@dataclass(slots=True)
class LogLine:
    message_id: int
    thread_key: str
    timestamp_label: str
    label: str
    excerpt: str


def _time_label(message: Message) -> str:
    if message.timestamp_utc is None:
        return "time_unknown"
    return to_shanghai(message.timestamp_utc).strftime("%H:%M")


def _thread_key(message: Message) -> str:
    return (
        message.conversation_id
        or message.session_id
        or f"{message.source_path}:{message.source_offset_start}"
    )


def _excerpt(text: str, limit: int = 220) -> str:
    return text or ""


def event_state(text: str, authorship: str) -> str:
    if authorship == "tool":
        return "observed"
    if authorship == "assistant":
        return "reported"
    sentences = re.split(r"[。；;！？!?\n]|…+|(?<!\d)\.(?!\d)", text)
    if len([part for part in sentences if part.strip()]) > 1:
        return "discussed"
    if re.search(
        r"(?:不|没|未|否|并非|还需|待定|暂定|再想|等等|先别|先不要|是否|要不要|考虑|"
        r"如果|假如|假设|假定|假若|假使|倘若|要是|前提|万一|也许|可能|或许|打算|计划|希望|部分|一半|仍在|还在|"
        r"举.{0,3}例|示例|例子|例句|例如|比如|比方|譬如|演示|示范|模拟|台词|设想|"
        r"他说|她说|对方说|"
        r"他说过|他问|她问|转述|据说|声称|引用|原话|[？?]|[“”‘’「」『』\"'])",
        text,
    ) or re.search(r"我已经在(?:讨论|思考|研究)", text):
        return "discussed"
    if re.search(r"(?:失败|没成功|报错|做不到|未完成)", text):
        return "reported_failure"
    if re.match(r"\s*(?:我决定|就这么定|确定采用|决定用|定了)", text):
        return "decided"
    if re.match(r"\s*(?:我(?:已经)?(?:完成了|做完了|搞定了|修好了)|已经(?:做完|完成))", text):
        return "reported_completed"
    if re.search(r"(?:帮我|我要|需要|请|想要)", text):
        return "requested"
    return "discussed"


def _line_for_message(message: Message) -> LogLine | None:
    text = message.content_text or ""
    if not text.strip():
        return None
    if is_owner_authorship(message.authorship_kind) and not message.excluded_from_diary:
        label = f"{get_settings().author_name} 原话"
    elif message.speaker_type == "tool" or message.authorship_kind == "tool":
        label = "tool output observed（正文不能证明执行成功）"
    elif message.authorship_kind == "assistant" or message.speaker_type == "assistant":
        label = "assistant reported"
    else:
        return None
    return LogLine(
        message_id=message.id,
        thread_key=_thread_key(message),
        timestamp_label=_time_label(message),
        label=label,
        excerpt=_excerpt(text)
        if is_owner_authorship(message.authorship_kind) or len(text) <= 500
        else text[:500] + "…（节选，完整原文见出处）",
    )


def _source_summary(session: Session, day: str) -> list[str]:
    rows = session.execute(
        select(
            RawEvent.source_name,
            SourceFile.normalized_path,
            func.count(Message.id),
            func.min(Message.timestamp_utc),
            func.max(Message.timestamp_utc),
        )
        .join(Message, Message.raw_event_id == RawEvent.id)
        .join(SourceFile, SourceFile.id == RawEvent.source_file_id)
        .where(Message.day_shanghai == day)
        .group_by(RawEvent.source_name, SourceFile.normalized_path)
        .order_by(RawEvent.source_name.asc(), SourceFile.normalized_path.asc())
    ).all()
    lines: list[str] = []
    tz_label = local_timezone_name()
    for source_name, path, count, first_seen, last_seen in rows[:24]:
        first = to_shanghai(first_seen).isoformat() if first_seen else "unknown"
        last = to_shanghai(last_seen).isoformat() if last_seen else "unknown"
        lines.append(f"- {source_name}: {count} messages, {path}, {first}..{last} {tz_label}")
    if len(rows) > 24:
        lines.append(f"- ... {len(rows) - 24} additional source files omitted from display")
    return lines


def build_daily_log_markdown(session: Session, day: str) -> tuple[str, list[int]]:
    messages = list(
        session.scalars(
            select(Message)
            .options(
                Load(Message).load_only(
                    Message.id,
                    Message.timestamp_utc,
                    Message.conversation_id,
                    Message.session_id,
                    Message.source_path,
                    Message.source_offset_start,
                    Message.content_text,
                    Message.authorship_kind,
                    Message.excluded_from_diary,
                    Message.speaker_type,
                )
            )
            .where(Message.day_shanghai == day)
            .order_by(Message.timestamp_utc.asc().nullslast(), Message.id.asc())
        )
    )
    lines_by_thread: dict[str, list[LogLine]] = defaultdict(list)
    message_by_id = {message.id: message for message in messages}
    for message in messages:
        line = _line_for_message(message)
        if line is not None:
            lines_by_thread[line.thread_key].append(line)

    evidence_ids: list[int] = []
    body = [
        f"# {day} 日志",
        "",
        (
            "> 确定性日志：不调用模型，不推断意图或心情；"
            "assistant 内容只标为 reported，工具输出只标为 observed。"
        ),
        "",
        "## 覆盖",
    ]
    body.extend(_source_summary(session, day) or ["- 这一天没有可归档来源。"])
    body.extend(["", "## 线程"])
    if not lines_by_thread:
        body.append("- 这一天没有可用于日志展示的用户、助手或工具消息。")
    for index, (thread_key, thread_lines) in enumerate(lines_by_thread.items(), start=1):
        body.extend(["", f"### Thread {index}", f"- key: `{thread_key}`"])
        for line in thread_lines:
            evidence_ids.append(line.message_id)
            body.append(
                f'- {line.timestamp_label} {line.label}: "{line.excerpt}" [msg:{line.message_id}]'
            )
            matching = message_by_id[line.message_id]
            body.append(
                f"  状态：{event_state(line.excerpt, matching.authorship_kind)}"
                "（原始表述，不推断完成）"
            )

    body.extend(["", "## 出处"])
    if evidence_ids:
        citation_rows = session.execute(
            select(Message.id, RawEvent)
            .join(RawEvent, RawEvent.id == Message.raw_event_id)
            .where(Message.id.in_(evidence_ids))
            .order_by(Message.id.asc())
        ).all()
        for message_id, raw in citation_rows:
            body.append(
                f"[msg:{message_id}]: {raw.source_name} {raw.source_path} "
                f"line={raw.source_line} offset={raw.source_offset} sha={raw.raw_sha256[:16]}"
            )
    else:
        body.append("无。")
    return "\n".join(body).strip() + "\n", evidence_ids


def validate_log_citations(session: Session, day: str, body_markdown: str) -> list[int]:
    refs = {int(match) for match in MSG_REF_RE.findall(body_markdown)}
    if not refs:
        return []
    found = set(
        session.scalars(select(Message.id).where(Message.id.in_(refs), Message.day_shanghai == day))
    )
    return sorted(refs - found)


def generate_daily_log_draft(session: Session, day: str, *, commit: bool = True) -> DiaryDraft:
    body, message_ids = build_daily_log_markdown(session, day)
    draft = DiaryDraft(
        day_shanghai=day,
        kind="daily_log",
        status="generated",
        body_markdown=body,
        evidence_ids=message_ids,
        version=1,
    )
    session.add(draft)
    session.flush()
    if commit:
        session.commit()
        session.refresh(draft)
    return draft


def latest_daily_log(session: Session, day: str) -> DiaryDraft | None:
    return session.scalar(
        select(DiaryDraft)
        .where(
            DiaryDraft.day_shanghai == day,
            DiaryDraft.kind == "daily_log",
            DiaryDraft.status.not_in(["source_invalidated", "semantics_superseded"]),
        )
        .order_by(DiaryDraft.updated_at.desc(), DiaryDraft.id.desc())
    )
