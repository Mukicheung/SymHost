"""Optional Sub2API PostgreSQL gateway collector.

Reads aggregate token usage and distinct session_ids from Sub2API's `usage_logs` table
when SUB2API_PG_DSN or a Sub2API config.yaml is provided. Any session_id recorded by
the gateway is returned in `gateway_sessions` so local Claude Code / Codex transcripts
skip those sessions with zero overlap.
"""
from __future__ import annotations

import datetime as dt
import os
import re
import sqlite3
from pathlib import Path
from typing import Any

from collectors import (
    CollectorResult,
    DEFAULT_TZ,
    UsageEvent,
    safe_nonneg_int,
    safe_parse_timestamp,
    safe_str,
)


def _parse_database_block_from_yaml(yaml_text: str) -> dict[str, Any]:
    """Parse Sub2API config.yaml `database:` block with PyYAML or pure-stdlib fallback."""
    try:
        import yaml  # type: ignore

        loaded = yaml.safe_load(yaml_text) or {}
        if isinstance(loaded, dict) and isinstance(loaded.get("database"), dict):
            return dict(loaded["database"])
    except Exception:
        pass

    db: dict[str, Any] = {}
    in_db = False
    base_indent: int | None = None
    for raw_line in yaml_text.splitlines():
        stripped = raw_line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        indent = len(raw_line) - len(raw_line.lstrip(" "))
        if not in_db:
            if re.match(r"^database\s*:\s*$", stripped):
                in_db = True
            continue
        if base_indent is None:
            if indent == 0:
                break
            base_indent = indent
        elif indent < base_indent:
            break
        if ":" in stripped:
            k, v = stripped.split(":", 1)
            k = k.strip()
            v = v.split("#", 1)[0].strip().strip('"').strip("'")
            if k == "port" and v.isdigit():
                db[k] = int(v)
            else:
                db[k] = v
    return db


def _open_pg_connection(pg_dsn: str | None, config_yaml: Path | None) -> Any:
    dsn = (pg_dsn or "").strip()
    db_cfg: dict[str, Any] = {}
    if not dsn and config_yaml and config_yaml.exists():
        db_cfg = _parse_database_block_from_yaml(config_yaml.read_text(encoding="utf-8"))

    if not dsn and not db_cfg:
        return None

    driver = None
    for mod_name in ("psycopg", "psycopg2"):
        try:
            driver = __import__(mod_name)
            break
        except ImportError:
            continue
    if driver is None:
        raise RuntimeError(
            "PostgreSQL driver not installed; install optional dependency `pip install psycopg[binary]`"
        )

    if dsn:
        return driver.connect(dsn)
    return driver.connect(
        host=db_cfg.get("host", "127.0.0.1"),
        port=int(db_cfg.get("port", 5432)),
        user=db_cfg["user"],
        password=db_cfg.get("password", ""),
        dbname=db_cfg["dbname"],
    )


def collect_sub2api_pg(
    *,
    pg_dsn: str | None = None,
    config_yaml: Path | str | None = None,
    start_dt: dt.datetime | None = None,
    end_dt: dt.datetime | None = None,
    tz: dt.timezone = DEFAULT_TZ,
    host_label: str = "sub2api-gateway",
    conn_override: Any = None,
) -> CollectorResult:
    """Query optional Sub2API usage_logs and extract gateway session_ids for exact dedup.

    `conn_override` accepts a DB-API 2.0 connection (including sqlite3 in unit tests).
    """
    eff_dsn = pg_dsn or os.environ.get("SUB2API_PG_DSN")
    raw_cfg = config_yaml or os.environ.get("SUB2API_CONFIG")
    cfg_path = Path(raw_cfg).expanduser() if raw_cfg else None

    if conn_override is None and not eff_dsn and not (cfg_path and cfg_path.exists()):
        return CollectorResult(
            source="sub2api_pg",
            available=False,
            diagnostics={"reason": "not_configured"},
        )

    owns_conn = False
    conn = conn_override
    try:
        if conn is None:
            conn = _open_pg_connection(eff_dsn, cfg_path)
            owns_conn = True
        if conn is None:
            return CollectorResult(
                source="sub2api_pg",
                available=False,
                diagnostics={"reason": "no_connection_config"},
            )

        is_sqlite = isinstance(conn, sqlite3.Connection)
        ph = "?" if is_sqlite else "%s"

        sid_clauses = ["session_id IS NOT NULL", "session_id <> ''"]
        sid_params: list[Any] = []
        if start_dt is not None:
            lookback = start_dt - dt.timedelta(days=2)
            sid_clauses.append(f"created_at >= {ph}")
            sid_params.append(lookback.isoformat() if is_sqlite else lookback)
        if end_dt is not None:
            sid_clauses.append(f"created_at < {ph}")
            sid_params.append(end_dt.isoformat() if is_sqlite else end_dt)

        cur = conn.cursor()
        cur.execute(
            f"SELECT DISTINCT session_id FROM usage_logs WHERE {' AND '.join(sid_clauses)}",
            tuple(sid_params),
        )
        gateway_sessions = {safe_str(r[0]) for r in cur.fetchall() if r and safe_str(r[0])}

        time_clauses: list[str] = []
        time_params: list[Any] = []
        if start_dt is not None:
            time_clauses.append(f"created_at >= {ph}")
            time_params.append(start_dt.isoformat() if is_sqlite else start_dt)
        if end_dt is not None:
            time_clauses.append(f"created_at < {ph}")
            time_params.append(end_dt.isoformat() if is_sqlite else end_dt)
        where_sql = f"WHERE {' AND '.join(time_clauses)}" if time_clauses else ""

        if is_sqlite:
            cur.execute(
                f"""
                SELECT created_at,
                       coalesce(nullif(upstream_model,''), nullif(model,''), nullif(requested_model,''), '(unknown)') AS mdl,
                       coalesce(session_id, ''),
                       coalesce(input_tokens, 0),
                       coalesce(output_tokens, 0) + coalesce(image_output_tokens, 0),
                       coalesce(cache_creation_tokens, 0),
                       coalesce(cache_read_tokens, 0),
                       coalesce(total_cost, 0)
                FROM usage_logs
                {where_sql}
                """,
                tuple(time_params),
            )
            events: list[UsageEvent] = []
            for row in cur.fetchall():
                raw_ts, mdl, sid, inp, out, cw, cr, cost = row
                stamp = safe_parse_timestamp(raw_ts, None, tz)
                if stamp is None:
                    continue
                inp_i = safe_nonneg_int(inp)
                out_i = safe_nonneg_int(out)
                cw_i = safe_nonneg_int(cw)
                cr_i = safe_nonneg_int(cr)
                if inp_i + out_i + cw_i + cr_i <= 0:
                    continue
                events.append(
                    UsageEvent(
                        source="sub2api_pg",
                        host=host_label,
                        day=stamp.date().isoformat(),
                        timestamp_iso=stamp.isoformat(),
                        model=safe_str(mdl, "(unknown)"),
                        session_id=safe_str(sid),
                        deployment="cloud",
                        input_tokens=inp_i,
                        output_tokens=out_i,
                        cache_write_5m_tokens=cw_i,
                        cache_write_1h_tokens=0,
                        cache_read_tokens=cr_i,
                        requests=1,
                        recorded_cost_usd=float(cost or 0.0) if isinstance(cost, (int, float)) else 0.0,
                    )
                )
        else:
            tz_name = tz.tzname(None) or "Asia/Shanghai"
            if tz_name.startswith("UTC"):
                tz_name = "Asia/Shanghai"
            cur.execute(
                f"""
                SELECT (date_trunc('day', created_at AT TIME ZONE {ph}))::date AS d,
                       coalesce(nullif(upstream_model,''), nullif(model,''), nullif(requested_model,''), '(unknown)') AS mdl,
                       count(*) AS reqs,
                       coalesce(sum(input_tokens), 0),
                       coalesce(sum(output_tokens), 0) + coalesce(sum(coalesce(image_output_tokens, 0)), 0),
                       coalesce(sum(cache_creation_tokens), 0),
                       coalesce(sum(cache_read_tokens), 0),
                       coalesce(sum(total_cost), 0)
                FROM usage_logs
                {where_sql}
                GROUP BY 1, 2
                ORDER BY 1, 2
                """,
                (tz_name, *time_params),
            )
            events = []
            for row in cur.fetchall():
                day_val, mdl, reqs, inp, out, cw, cr, cost = row
                inp_i = safe_nonneg_int(inp)
                out_i = safe_nonneg_int(out)
                cw_i = safe_nonneg_int(cw)
                cr_i = safe_nonneg_int(cr)
                if inp_i + out_i + cw_i + cr_i <= 0:
                    continue
                day_str = str(day_val)
                events.append(
                    UsageEvent(
                        source="sub2api_pg",
                        host=host_label,
                        day=day_str,
                        timestamp_iso=f"{day_str}T12:00:00+08:00",
                        model=safe_str(mdl, "(unknown)"),
                        session_id="",
                        deployment="cloud",
                        input_tokens=inp_i,
                        output_tokens=out_i,
                        cache_write_5m_tokens=cw_i,
                        cache_write_1h_tokens=0,
                        cache_read_tokens=cr_i,
                        requests=max(1, safe_nonneg_int(reqs) or 1),
                        recorded_cost_usd=float(cost or 0.0),
                    )
                )

        cur.close()
        return CollectorResult(
            source="sub2api_pg",
            available=True,
            events=events,
            counted_sessions=set(gateway_sessions),
            gateway_sessions=gateway_sessions,
            files_scanned=1,
            diagnostics={"gateway_sessions_count": len(gateway_sessions)},
        )
    except Exception as exc:
        return CollectorResult(
            source="sub2api_pg",
            available=False,
            diagnostics={"error": str(exc)},
        )
    finally:
        if owns_conn and conn is not None:
            try:
                conn.close()
            except Exception:
                pass
