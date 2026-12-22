"""Optional multi-host SSH fleet collector.

When `config/hosts.json` or `--hosts` is configured with enabled `remote_hosts`,
streams a self-contained pure-stdlib Python 3.9+ compatible bundle over
`ssh <target> python3 -` so remote workstations/laptops require zero pre-installed packages.
When not configured, returns an empty list with zero network activity.
"""
from __future__ import annotations

import datetime as dt
import json
import subprocess
from pathlib import Path
from typing import Any

from collectors import CollectorResult

_COLLECTOR_DIR = Path(__file__).resolve().parent


def load_hosts_config(hosts_path: Path | str | None) -> dict[str, Any] | None:
    if hosts_path is None:
        return None
    p = Path(hosts_path).expanduser()
    try:
        if not p.exists():
            return None
        return json.loads(p.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _build_remote_bundle(
    payload: dict[str, Any],
) -> str:
    """Assemble a self-contained Python 3.9+ stdlib-only script from local collector modules."""
    init_src = (_COLLECTOR_DIR / "__init__.py").read_text(encoding="utf-8")
    ag_src = (_COLLECTOR_DIR / "antigravity.py").read_text(encoding="utf-8")
    cc_src = (_COLLECTOR_DIR / "claude_code.py").read_text(encoding="utf-8")
    cx_src = (_COLLECTOR_DIR / "codex_cli.py").read_text(encoding="utf-8")

    payload_json = json.dumps(payload, ensure_ascii=False)
    return f"""from __future__ import annotations
import sys, types, json, datetime as dt

pkg = types.ModuleType("collectors")
sys.modules["collectors"] = pkg
exec(compile({init_src!r}, "collectors/__init__.py", "exec"), pkg.__dict__)

for mod_name, fname, src in [
    ("collectors.antigravity", "collectors/antigravity.py", {ag_src!r}),
    ("collectors.claude_code", "collectors/claude_code.py", {cc_src!r}),
    ("collectors.codex_cli", "collectors/codex_cli.py", {cx_src!r}),
]:
    m = types.ModuleType(mod_name)
    sys.modules[mod_name] = m
    exec(compile(src, fname, "exec"), m.__dict__)

from collectors.antigravity import collect_antigravity
from collectors.claude_code import collect_claude_code
from collectors.codex_cli import collect_codex_cli

cfg = json.loads({payload_json!r})
tz = dt.timezone(dt.timedelta(minutes=int(cfg["tz_offset_minutes"])))
start_dt = dt.datetime.fromisoformat(cfg["start_iso"]) if cfg.get("start_iso") else None
end_dt = dt.datetime.fromisoformat(cfg["end_iso"]) if cfg.get("end_iso") else None
skip = set(cfg.get("skip_sessions") or [])
paths = cfg.get("paths") or {{}}
host = cfg.get("host_label") or None

out = [
    collect_antigravity(paths.get("antigravity_brain"), start_dt=start_dt, end_dt=end_dt, tz=tz, host_label=host).to_wire_dict(),
    collect_claude_code(paths.get("claude_projects"), start_dt=start_dt, end_dt=end_dt, skip_sessions=skip, tz=tz, host_label=host).to_wire_dict(),
    collect_codex_cli(paths.get("codex_home"), start_dt=start_dt, end_dt=end_dt, skip_sessions=skip, tz=tz, host_label=host).to_wire_dict(),
]
print(json.dumps(out, ensure_ascii=False))
"""


def collect_remote_hosts(
    hosts_cfg: dict[str, Any] | None,
    *,
    start_dt: dt.datetime | None,
    end_dt: dt.datetime | None,
    skip_sessions: set[str],
    tz: dt.timezone,
) -> tuple[list[CollectorResult], list[dict[str, Any]]]:
    """Collect usage from enabled SSH hosts; returns (results, host_statuses)."""
    if not hosts_cfg:
        return [], []

    remote_list = hosts_cfg.get("remote_hosts") or []
    results: list[CollectorResult] = []
    statuses: list[dict[str, Any]] = []

    offset_td = tz.utcoffset(None) or dt.timedelta(hours=8)
    tz_minutes = int(offset_td.total_seconds() // 60)

    for entry in remote_list:
        if not isinstance(entry, dict) or not entry.get("enabled", False):
            continue
        name = str(entry.get("name") or entry.get("ssh_target") or "remote")
        ssh_target = str(entry.get("ssh_target") or "").strip()
        if not ssh_target:
            continue
        timeout_sec = max(3, int(entry.get("connect_timeout_sec") or 8))
        payload = {
            "host_label": name,
            "tz_offset_minutes": tz_minutes,
            "start_iso": start_dt.isoformat() if start_dt else None,
            "end_iso": end_dt.isoformat() if end_dt else None,
            "skip_sessions": sorted(skip_sessions),
            "paths": entry.get("paths") or {},
        }
        script = _build_remote_bundle(payload)
        try:
            proc = subprocess.run(
                [
                    "ssh",
                    "-o",
                    "BatchMode=yes",
                    "-o",
                    f"ConnectTimeout={timeout_sec}",
                    ssh_target,
                    "python3",
                    "-",
                ],
                input=script,
                text=True,
                capture_output=True,
                timeout=max(30, timeout_sec * 10),
                check=True,
            )
            wire_items = json.loads(proc.stdout)
            host_tokens = 0
            for item in wire_items:
                cr = CollectorResult.from_wire_dict(item)
                host_tokens += sum(e.total_tokens for e in cr.events)
                results.append(cr)
            statuses.append({"host": name, "ok": True, "tokens": host_tokens})
        except Exception as exc:
            statuses.append({"host": name, "ok": False, "error": str(exc)})

    return results, statuses
