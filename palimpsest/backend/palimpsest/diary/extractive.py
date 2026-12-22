from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date
from difflib import SequenceMatcher


@dataclass(slots=True)
class ExtractivePreview:
    day: str
    kind: str
    body_markdown: str
    evidence_ids: list[int]


def _excerpt(text: str, limit: int = 180) -> str:
    cleaned = " ".join((text or "").split())
    if len(cleaned) <= limit:
        return cleaned
    return f"{cleaned[:limit].rstrip()}..."


def _dedupe_key(text: str) -> str:
    return re.sub(r"[\W_]+", "", (text or "").lower(), flags=re.UNICODE)


def dedupe_evidence(evidence: list[dict[str, object]]) -> list[dict[str, object]]:
    selected: list[dict[str, object]] = []
    keys: list[str] = []
    exact_keys: set[str] = set()
    for item in evidence:
        key = _dedupe_key(str(item.get("text", "")))
        if not key:
            continue
        if key in exact_keys:
            continue
        exact_keys.add(key)
        duplicate = False
        if len(key) <= 4096:
            for seen in keys:
                if len(seen) > 4096 or 2 * min(len(key), len(seen)) / (len(key) + len(seen)) < 0.92:
                    continue
                matcher = SequenceMatcher(None, key, seen)
                if matcher.quick_ratio() >= 0.92 and matcher.ratio() >= 0.92:
                    duplicate = True
                    break
        if duplicate:
            continue
        selected.append(item)
        keys.append(key)
    return selected


def build_extractive_preview(
    target_day: date, evidence: list[dict[str, object]]
) -> ExtractivePreview:
    lines = [
        f"# {target_day.isoformat()}",
        "",
        (
            "> 这是确定性证据摘录，不是文学性 AI 日记。"
            "它只整理已选中的本地材料，不推断天气、心情或未出现的事件。"
        ),
        "",
    ]
    evidence_ids: list[int] = []
    for index, item in enumerate(dedupe_evidence(evidence)[:8], start=1):
        evidence_id = int(item["id"])
        evidence_ids.append(evidence_id)
        lines.append(f"{index}. {_excerpt(str(item.get('text', '')))} [^{evidence_id}]")
    if not evidence_ids:
        lines.append("今天还没有可用于日记的人工证据。")
    lines.append("")
    for evidence_id in evidence_ids:
        lines.append(f"[^{evidence_id}]: 本地证据 #{evidence_id}")
    return ExtractivePreview(
        day=target_day.isoformat(),
        kind="extractive_preview",
        body_markdown="\n".join(lines).strip() + "\n",
        evidence_ids=evidence_ids,
    )
