from __future__ import annotations

import os
from datetime import UTC, datetime, tzinfo
from pathlib import Path
from zoneinfo import ZoneInfo


def _detect_local_timezone() -> tuple[tzinfo, str]:
    for env_key in ("PALIMPSEST_TIMEZONE", "TZ"):
        raw = (os.getenv(env_key) or "").strip()
        if raw:
            try:
                return ZoneInfo(raw), raw
            except Exception:
                pass

    localtime_path = Path("/etc/localtime")
    if localtime_path.exists():
        try:
            resolved = str(localtime_path.resolve()).replace("\\", "/")
            if "zoneinfo/" in resolved:
                iana = resolved.split("zoneinfo/", 1)[1].strip("/")
                if iana:
                    return ZoneInfo(iana), iana
        except Exception:
            pass

    tz_file = Path("/etc/timezone")
    if tz_file.is_file():
        try:
            iana = tz_file.read_text(encoding="utf-8").strip()
            if iana:
                return ZoneInfo(iana), iana
        except Exception:
            pass

    now_local = datetime.now().astimezone()
    sys_tz = now_local.tzinfo or UTC
    key = getattr(sys_tz, "key", None) or now_local.tzname() or "local"
    return sys_tz, str(key)


LOCAL_TZ, LOCAL_TZ_NAME = _detect_local_timezone()
# Backward-compatible symbol alias for internal callers
SHANGHAI = LOCAL_TZ


def local_timezone_name() -> str:
    return LOCAL_TZ_NAME


def ensure_utc(value: datetime | None) -> datetime | None:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def to_local(value: datetime) -> datetime:
    utc_value = ensure_utc(value)
    assert utc_value is not None
    return utc_value.astimezone(LOCAL_TZ)


def local_day(value: datetime | None) -> str | None:
    utc_value = ensure_utc(value)
    if utc_value is None:
        return None
    return utc_value.astimezone(LOCAL_TZ).date().isoformat()


to_shanghai = to_local
shanghai_day = local_day
