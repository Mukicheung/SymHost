from __future__ import annotations

import re

import jieba

TOKEN_RE = re.compile(r"[\w\u4e00-\u9fff]+", re.UNICODE)


def segment_for_search(text: str) -> list[str]:
    terms: list[str] = []
    seen: set[str] = set()
    for chunk in TOKEN_RE.findall(text or ""):
        if chunk.isascii():
            candidates = [chunk]
        else:
            candidates = []
            for start in range(0, len(chunk), 2048):
                fragment = chunk[max(0, start - 32) : start + 2048]
                candidates.extend(jieba.cut(fragment, cut_all=False))
                candidates.extend(jieba.cut_for_search(fragment))
        for term in candidates:
            cleaned = term.strip().lower()
            if len(cleaned) < 2 and not ("\u4e00" <= cleaned <= "\u9fff"):
                continue
            if cleaned and cleaned not in seen:
                terms.append(cleaned)
                seen.add(cleaned)
    return terms


def search_document(text: str) -> str:
    return " ".join(segment_for_search(text))
