from __future__ import annotations

import json
from pathlib import Path
from typing import Any


def safe_export_path(root: Path, requested_name: str) -> Path:
    root = root.resolve()
    root.mkdir(parents=True, exist_ok=True)
    candidate = (root / requested_name).resolve()
    if root != candidate and root not in candidate.parents:
        raise ValueError("Unsafe export path")
    return candidate


def export_markdown(root: Path, name: str, body: str) -> Path:
    path = safe_export_path(root, name)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(body, encoding="utf-8")
    path.chmod(0o600)
    return path


def export_json(root: Path, name: str, payload: dict[str, Any]) -> Path:
    path = safe_export_path(root, name)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    path.chmod(0o600)
    return path


def export_artifact_bundle(root: Path, *, day: str, fmt: str, payload: dict[str, Any]) -> Path:
    if len(day) != 10 or day[4] != "-" or day[7] != "-":
        raise ValueError("day must be YYYY-MM-DD")
    year, month = day[:4], day[5:7]
    if fmt == "json":
        return export_json(root, f"{year}/{month}/{day}.json", payload)
    if fmt == "markdown":
        body = [
            f"# {day}",
            "",
            "## 日记",
            "",
            str((payload.get("diary") or {}).get("body_markdown") or "无。").strip(),
            "",
            "## 日志",
            "",
            str((payload.get("log") or {}).get("body_markdown") or "无。").strip(),
            "",
            "## 证据",
        ]
        for item in payload.get("evidence") or []:
            if not isinstance(item, dict):
                continue
            body.append(
                f"- message_id={item.get('message_id')} source={item.get('source_path')} "
                f"line={item.get('source_line')}"
            )
        return export_markdown(root, f"{year}/{month}/{day}.md", "\n".join(body).strip() + "\n")
    raise ValueError("fmt must be markdown or json")
