"""Unified data structures, safe fuzz-resistant parsers, and collector protocol."""
from __future__ import annotations

import datetime as dt
import math
from dataclasses import dataclass, field
from typing import Any

DEFAULT_TZ = dt.timezone(dt.timedelta(hours=8), "Asia/Shanghai")


def as_dict(val: Any) -> dict[str, Any]:
    """Return val if it is a dict, otherwise an empty dict (prevents truthy list/str .get crashes)."""
    return val if isinstance(val, dict) else {}


def safe_str(val: Any, default: str = "") -> str:
    """Safely coerce scalar strings/numbers while rejecting nested containers and booleans."""
    if isinstance(val, str):
        s = val.strip()
        return s if s else default
    if isinstance(val, (int, float)) and not isinstance(val, bool):
        if isinstance(val, float) and not math.isfinite(val):
            return default
        return str(val)
    return default


def safe_int(val: Any, default: int = 0) -> int:
    """Safely parse integers while filtering out booleans, NaN/Inf, lists, and dicts."""
    if val is None or isinstance(val, bool) or isinstance(val, (dict, list, tuple, set)):
        return default
    if isinstance(val, int):
        return val
    if isinstance(val, float):
        if not math.isfinite(val):
            return default
        return int(val)
    if isinstance(val, str):
        s = val.strip()
        if not s:
            return default
        try:
            return int(s)
        except ValueError:
            try:
                f = float(s)
                return int(f) if math.isfinite(f) else default
            except (ValueError, OverflowError):
                return default
    return default


def safe_nonneg_int(val: Any) -> int:
    """Parse a non-negative integer token count, clamping negatives and garbage to 0."""
    n = safe_int(val, 0)
    return n if n > 0 else 0


def _epoch_to_datetime(raw_num: float, tz: dt.timezone) -> dt.datetime | None:
    if not math.isfinite(raw_num) or raw_num <= 0:
        return None
    # Auto-scale epoch by magnitude: nanoseconds / microseconds / milliseconds / seconds
    if raw_num >= 1e17:
        sec = raw_num / 1e9
    elif raw_num >= 1e14:
        sec = raw_num / 1e6
    elif raw_num >= 1e11:
        sec = raw_num / 1e3
    else:
        sec = raw_num
    try:
        return dt.datetime.fromtimestamp(sec, tz=dt.timezone.utc).astimezone(tz)
    except (ValueError, OSError, OverflowError):
        return None


def safe_parse_timestamp(
    raw_ts: Any,
    fallback_mtime: float | None,
    tz: dt.timezone = DEFAULT_TZ,
) -> dt.datetime | None:
    """Parse ISO-8601 strings or s/ms/us/ns epoch timestamps without crashing on malformed inputs."""
    if not isinstance(raw_ts, (bool, dict, list, tuple, set)):
        if isinstance(raw_ts, (int, float)):
            dt_val = _epoch_to_datetime(float(raw_ts), tz)
            if dt_val is not None:
                return dt_val
        elif isinstance(raw_ts, str):
            s = raw_ts.strip()
            if s:
                # Numeric string epoch (including nanosecond strings)
                if s.isdigit() or (s.replace(".", "", 1).isdigit() and s.count(".") <= 1):
                    try:
                        dt_val = _epoch_to_datetime(float(s), tz)
                        if dt_val is not None:
                            return dt_val
                    except (ValueError, OverflowError):
                        pass
                iso = s[:-1] + "+00:00" if s.endswith(("Z", "z")) else s
                try:
                    parsed = dt.datetime.fromisoformat(iso)
                    if parsed.tzinfo is None:
                        parsed = parsed.replace(tzinfo=dt.timezone.utc)
                    return parsed.astimezone(tz)
                except (ValueError, TypeError, OSError, OverflowError):
                    pass

    if fallback_mtime is not None:
        dt_fb = _epoch_to_datetime(float(fallback_mtime), tz)
        if dt_fb is not None:
            return dt_fb
    return None


@dataclass
class UsageEvent:
    """Normalized atomic or daily-aggregated token usage slice.

    Invariant:
        input_tokens + output_tokens + cache_write_5m_tokens + cache_write_1h_tokens + cache_read_tokens
        == total_tokens
    """

    source: str
    host: str
    day: str  # YYYY-MM-DD in target timezone
    timestamp_iso: str
    model: str
    session_id: str = ""
    project: str = ""
    deployment: str = "cloud"  # "cloud" | "local_oss"
    input_tokens: int = 0
    output_tokens: int = 0
    cache_write_5m_tokens: int = 0
    cache_write_1h_tokens: int = 0
    cache_read_tokens: int = 0
    requests: int = 1
    recorded_cost_usd: float | None = None
    is_estimated: bool = False

    @property
    def cache_write_tokens(self) -> int:
        return self.cache_write_5m_tokens + self.cache_write_1h_tokens

    @property
    def total_tokens(self) -> int:
        return (
            self.input_tokens
            + self.output_tokens
            + self.cache_write_5m_tokens
            + self.cache_write_1h_tokens
            + self.cache_read_tokens
        )

    def to_dict(self) -> dict[str, Any]:
        return {
            "source": self.source,
            "host": self.host,
            "day": self.day,
            "timestamp_iso": self.timestamp_iso,
            "model": self.model,
            "session_id": self.session_id,
            "project": self.project,
            "deployment": self.deployment,
            "input_tokens": self.input_tokens,
            "output_tokens": self.output_tokens,
            "cache_write_5m_tokens": self.cache_write_5m_tokens,
            "cache_write_1h_tokens": self.cache_write_1h_tokens,
            "cache_read_tokens": self.cache_read_tokens,
            "requests": self.requests,
            "recorded_cost_usd": self.recorded_cost_usd,
            "is_estimated": self.is_estimated,
        }

    @classmethod
    def from_dict(cls, raw: dict[str, Any]) -> "UsageEvent":
        d = as_dict(raw)
        day_str = safe_str(d.get("day"), "1970-01-01")
        return cls(
            source=safe_str(d.get("source"), "unknown"),
            host=safe_str(d.get("host"), "local"),
            day=day_str,
            timestamp_iso=safe_str(d.get("timestamp_iso"), f"{day_str}T00:00:00+08:00"),
            model=safe_str(d.get("model"), "(unknown)"),
            session_id=safe_str(d.get("session_id"), ""),
            project=safe_str(d.get("project"), ""),
            deployment=safe_str(d.get("deployment"), "cloud"),
            input_tokens=safe_nonneg_int(d.get("input_tokens")),
            output_tokens=safe_nonneg_int(d.get("output_tokens")),
            cache_write_5m_tokens=safe_nonneg_int(d.get("cache_write_5m_tokens")),
            cache_write_1h_tokens=safe_nonneg_int(d.get("cache_write_1h_tokens")),
            cache_read_tokens=safe_nonneg_int(d.get("cache_read_tokens")),
            requests=max(1, safe_int(d.get("requests"), 1)),
            recorded_cost_usd=(
                float(d["recorded_cost_usd"])
                if isinstance(d.get("recorded_cost_usd"), (int, float))
                and not isinstance(d.get("recorded_cost_usd"), bool)
                else None
            ),
            is_estimated=bool(d.get("is_estimated", False)),
        )


@dataclass
class CollectorResult:
    """Output returned by an individual source collector."""

    source: str
    available: bool = True
    events: list[UsageEvent] = field(default_factory=list)
    counted_sessions: set[str] = field(default_factory=set)
    gateway_sessions: set[str] = field(default_factory=set)
    skipped_gateway_sessions: int = 0
    deduplicated_records: int = 0
    files_scanned: int = 0
    diagnostics: dict[str, Any] = field(default_factory=dict)

    def to_wire_dict(self) -> dict[str, Any]:
        return {
            "source": self.source,
            "available": self.available,
            "events": [e.to_dict() for e in self.events],
            "counted_sessions": sorted(self.counted_sessions),
            "gateway_sessions": sorted(self.gateway_sessions),
            "skipped_gateway_sessions": self.skipped_gateway_sessions,
            "deduplicated_records": self.deduplicated_records,
            "files_scanned": self.files_scanned,
            "diagnostics": self.diagnostics,
        }

    @classmethod
    def from_wire_dict(cls, raw: dict[str, Any]) -> "CollectorResult":
        d = as_dict(raw)
        raw_events = d.get("events") if isinstance(d.get("events"), list) else []
        raw_counted = d.get("counted_sessions") if isinstance(d.get("counted_sessions"), list) else []
        raw_gw = d.get("gateway_sessions") if isinstance(d.get("gateway_sessions"), list) else []
        return cls(
            source=safe_str(d.get("source"), "unknown"),
            available=bool(d.get("available", True)),
            events=[UsageEvent.from_dict(e) for e in raw_events if isinstance(e, dict)],
            counted_sessions={safe_str(s) for s in raw_counted if safe_str(s)},
            gateway_sessions={safe_str(s) for s in raw_gw if safe_str(s)},
            skipped_gateway_sessions=safe_nonneg_int(d.get("skipped_gateway_sessions")),
            deduplicated_records=safe_nonneg_int(d.get("deduplicated_records")),
            files_scanned=safe_nonneg_int(d.get("files_scanned")),
            diagnostics=dict(as_dict(d.get("diagnostics"))),
        )
