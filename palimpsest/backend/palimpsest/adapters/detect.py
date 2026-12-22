from __future__ import annotations

from collections.abc import Callable

from palimpsest.adapters.antigravity import parse_antigravity_record
from palimpsest.adapters.base import NormalizedEvent
from palimpsest.adapters.claude import parse_claude_record
from palimpsest.adapters.codex import parse_codex_record
from palimpsest.adapters.metabot import parse_metabot_record

Parser = Callable[..., NormalizedEvent | None]


def parser_for_source(source_name: str) -> Parser:
    lowered = source_name.lower()
    if "antigravity" in lowered:
        return parse_antigravity_record
    if lowered.endswith("claude"):
        return parse_claude_record
    if lowered.endswith("codex"):
        return parse_codex_record
    if lowered in {"metabot", "feishu"}:
        return parse_metabot_record
    raise ValueError(f"Unsupported source adapter: {source_name}")
