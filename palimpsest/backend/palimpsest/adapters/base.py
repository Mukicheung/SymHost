from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from datetime import UTC, datetime
from typing import Any

INSTRUCTION_WRAPPERS = [
    re.compile(r"<recommended_plugins>.*?</recommended_plugins>", re.DOTALL | re.IGNORECASE),
    re.compile(r"<INSTRUCTIONS>.*?</INSTRUCTIONS>", re.DOTALL | re.IGNORECASE),
    re.compile(r"<environment_context>.*?</environment_context>", re.DOTALL | re.IGNORECASE),
    re.compile(r"<system-reminder>.*?</system-reminder>", re.DOTALL | re.IGNORECASE),
    re.compile(
        r"\n*\[File saved at: .*?\]\s*Please use the Read tool.*?\Z",
        re.DOTALL | re.IGNORECASE,
    ),
    re.compile(
        r"\n?---\n\n## Output Files\n.*?(?=\n\n## MetaBot API|\Z)",
        re.DOTALL | re.IGNORECASE,
    ),
    re.compile(r"\n?## MetaBot API\n.*?\Z", re.DOTALL | re.IGNORECASE),
]

INSTRUCTION_TEXT_MARKERS = (
    "按下面的计划把事情真正做完",
    "When producing output files for the user",
    "You are running as bot",
    "## MetaBot API",
)

PRIVATE_BLOCK_TYPES = {"thinking", "reasoning", "redacted_thinking"}
TOOL_BLOCK_TYPES = {"tool_result", "tool_use", "function_call", "function_call_output"}


@dataclass(slots=True)
class NormalizedEvent:
    source_name: str
    event_kind: str
    actor_role: str
    speaker_type: str
    authorship_kind: str
    content_text: str
    content_blocks: list[dict[str, Any]]
    timestamp_utc: datetime | None
    session_id: str | None = None
    conversation_id: str | None = None
    parent_uuid: str | None = None
    source_event_id: str | None = None
    source_path: str = ""
    source_offset_start: int = 0
    source_offset_end: int = 0
    source_line: int = 0
    provenance_kind: str = "observed"
    excluded_from_diary: bool = False
    uncertainty: dict[str, Any] = field(default_factory=dict)


def parse_timestamp(value: Any) -> datetime | None:
    if value in (None, ""):
        return None
    if isinstance(value, (int, float)):
        # Claude/Codex values seen locally are ISO strings, but keep epoch support conservative.
        if value > 10_000_000_000:
            value = value / 1000
        return datetime.fromtimestamp(value, UTC)
    if isinstance(value, str):
        cleaned = value.strip()
        if cleaned.isdigit():
            return parse_timestamp(int(cleaned))
        if cleaned.endswith("Z"):
            cleaned = f"{cleaned[:-1]}+00:00"
        try:
            parsed = datetime.fromisoformat(cleaned)
        except ValueError:
            return None
        if parsed.tzinfo is None:
            return parsed.replace(tzinfo=UTC)
        return parsed.astimezone(UTC)
    return None


def stable_json(data: Any) -> str:
    return json.dumps(data, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def strip_instruction_wrappers(text: str) -> str:
    visible = text
    for pattern in INSTRUCTION_WRAPPERS:
        visible = pattern.sub("", visible)
    visible = visible.replace("\x00", "")
    return re.sub(r"\n{3,}", "\n\n", visible).strip()


def looks_like_instruction_wrapper(text: str) -> bool:
    return any(marker in (text or "") for marker in INSTRUCTION_TEXT_MARKERS)


def blocks_to_text(blocks: Any) -> tuple[str, list[dict[str, Any]], bool, bool]:
    """Return visible text, normalized blocks, has_tool_marker, has_private_marker."""
    normalized: list[dict[str, Any]] = []
    has_tool = False
    has_private = False

    if blocks is None:
        return "", [], False, False
    if isinstance(blocks, str):
        text = strip_instruction_wrappers(blocks)
        return text, [{"type": "text", "text": text}], False, False
    if isinstance(blocks, dict):
        block_type = str(blocks.get("type", "object"))
        has_tool = block_type in TOOL_BLOCK_TYPES
        has_private = block_type in PRIVATE_BLOCK_TYPES
        text = blocks.get("text") or blocks.get("content") or blocks.get("message") or ""
        if not isinstance(text, str):
            text = stable_json(text)
        text = "" if has_private else strip_instruction_wrappers(text)
        return text, [{"type": block_type, "text": text}], has_tool, has_private
    if isinstance(blocks, list):
        parts: list[str] = []
        for block in blocks:
            if isinstance(block, str):
                text = strip_instruction_wrappers(block)
                normalized.append({"type": "text", "text": text})
                parts.append(text)
                continue
            if not isinstance(block, dict):
                text = stable_json(block)
                normalized.append({"type": "object", "text": text})
                parts.append(text)
                continue
            block_type = str(block.get("type", "object"))
            if block_type in TOOL_BLOCK_TYPES:
                has_tool = True
            if block_type in PRIVATE_BLOCK_TYPES:
                has_private = True
                normalized.append({"type": block_type, "text": ""})
                continue
            text = block.get("text")
            if text is None:
                text = block.get("content")
            if text is None:
                text = block.get("message")
            if text is None:
                text = ""
            if not isinstance(text, str):
                text = stable_json(text)
            text = strip_instruction_wrappers(text)
            normalized.append({"type": block_type, "text": text})
            if text:
                parts.append(text)
        return "\n\n".join(part for part in parts if part), normalized, has_tool, has_private
    text = stable_json(blocks)
    return text, [{"type": "object", "text": text}], False, False


def classify_speaker(
    role: str, *, has_tool: bool, has_private: bool, event_type: str = ""
) -> tuple[str, bool]:
    normalized_role = (role or "unknown").lower()
    if has_tool or normalized_role in {"tool", "function"} or event_type in TOOL_BLOCK_TYPES:
        return "tool", True
    if has_private:
        return "system", True
    if normalized_role in {"assistant", "ai"}:
        return "assistant", True
    if normalized_role in {"system", "developer"}:
        return "system", True
    if normalized_role == "user":
        return "human", False
    return "unknown", True
