from __future__ import annotations

from datetime import UTC, datetime
from zoneinfo import ZoneInfo

SHANGHAI = ZoneInfo("Asia/Shanghai")


def ensure_utc(value: datetime | None) -> datetime | None:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def to_shanghai(value: datetime) -> datetime:
    utc_value = ensure_utc(value)
    assert utc_value is not None
    return utc_value.astimezone(SHANGHAI)


def shanghai_day(value: datetime | None) -> str | None:
    utc_value = ensure_utc(value)
    if utc_value is None:
        return None
    return utc_value.astimezone(SHANGHAI).date().isoformat()
