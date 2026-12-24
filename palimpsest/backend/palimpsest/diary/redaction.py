from __future__ import annotations

import json
import re
from pathlib import Path

HOME_PATH_RE = re.compile(
    r"(?:(?:/Users|/home)/[A-Za-z0-9._-]+|[A-Za-z]:[\\/]+Users[\\/]+[A-Za-z0-9._-]+)(?P<rest>(?:[\\/][^\s'\"<>]+)?)"
)
SECRET_PATTERNS = [
    re.compile(r"\bsk-[A-Za-z0-9_-]{8,}\b"),
    re.compile(r"(?i)\bauthorization\s*:\s*bearer\s+[A-Za-z0-9._~+/=-]{8,}"),
    re.compile(
        r"(?i)\b(bearer|token|api[_-]?key|cookie|session)"
        r"\s*[=:]\s*[A-Za-z0-9._~+/=-]{8,}"
    ),
]
PHONE_RE = re.compile(r"(?<!\d)(?:\+?86[-\s]?)?1[3-9]\d[-\s]?\d{4}[-\s]?\d{4}(?!\d)")
EMAIL_RE = re.compile(r"\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")
CHINESE_ADDRESS_RE = re.compile(
    r"[\u4e00-\u9fff]{2,}(?:省|市|区|县)"
    r"[\u4e00-\u9fff0-9\s-]{0,40}(?:路|街|巷|弄|号)"
    r"[\u4e00-\u9fff0-9\s-]{0,12}"
)
SENSITIVE_KEY_RE = re.compile(
    r"(?i)(token|api.?key|secret|password|passwd|authorization|cookie|session|phone|mobile|address)"
)
QUOTED_SECRET_RE = re.compile(
    r"""(?ix)(["']?(?:[\w-]*(?:token|api[_-]?key|secret|password|cookie|authorization|session)[\w-]*)["']?\s*[:=]\s*)
    (?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s,;}]+)"""
)
US_PHONE_RE = re.compile(r"(?<!\d)(?:\+?1[ .-]?)?\(?\d{3}\)?[ .-]\d{3}[ .-]\d{4}(?!\d)")


def redact_structure(value: object) -> object:
    if isinstance(value, dict):
        return {
            key: "[REDACTED_SECRET]"
            if SENSITIVE_KEY_RE.search(str(key))
            else redact_structure(item)
            for key, item in value.items()
        }
    if isinstance(value, list):
        return [redact_structure(item) for item in value]
    if isinstance(value, str):
        return _redact_text(value)
    return value


def redact_sensitive_text(text: str) -> str:
    try:
        value = json.loads(text)
    except (ValueError, TypeError):
        return _redact_text(text)
    if isinstance(value, (dict, list)):
        return json.dumps(redact_structure(value), ensure_ascii=False)
    return _redact_text(text)


def _redact_text(text: str) -> str:
    current_home = str(Path.home())
    redacted = text.replace(current_home, "$HOME") if current_home and current_home != "/" else text
    redacted = HOME_PATH_RE.sub(lambda match: f"$HOME{match.group('rest') or ''}", redacted)
    redacted = re.sub(r"(?im)\bCookie:\s*[^\r\n]+", "Cookie: [REDACTED_SECRET]", redacted)
    for pattern in SECRET_PATTERNS:
        redacted = pattern.sub("[REDACTED_SECRET]", redacted)
    redacted = QUOTED_SECRET_RE.sub(r'\1"[REDACTED_SECRET]"', redacted)
    redacted = PHONE_RE.sub("[REDACTED_PHONE]", redacted)
    redacted = US_PHONE_RE.sub("[REDACTED_PHONE]", redacted)
    redacted = EMAIL_RE.sub("[REDACTED_EMAIL]", redacted)
    redacted = CHINESE_ADDRESS_RE.sub("[REDACTED_ADDRESS]", redacted)
    return redacted


def bounded_utf8(text: str, *, max_bytes: int) -> str:
    if max_bytes <= 0:
        return ""
    encoded = text.encode("utf-8")
    if len(encoded) <= max_bytes:
        return text
    return encoded[:max_bytes].decode("utf-8", errors="ignore")
