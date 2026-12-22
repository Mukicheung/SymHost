from __future__ import annotations

from collections.abc import Iterable
from typing import Any


def validate_paragraph_references(
    paragraphs: Iterable[dict[str, Any]], *, allowed_evidence_ids: set[int]
) -> None:
    paragraphs = list(paragraphs)
    if not paragraphs:
        raise ValueError("paragraphs must not be empty")
    for index, paragraph in enumerate(paragraphs):
        if not isinstance(paragraph, dict) or not str(paragraph.get("text") or "").strip():
            raise ValueError(f"paragraph {index} has no text")
        refs = paragraph.get("evidence_ids") or []
        if not isinstance(refs, list) or not refs:
            raise ValueError(f"paragraph {index} has no evidence references")
        for ref in refs:
            if type(ref) is not int or ref not in allowed_evidence_ids:
                raise ValueError(f"paragraph {index} references unknown evidence {ref}")
