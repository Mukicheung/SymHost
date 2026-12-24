from __future__ import annotations

try:
    import fcntl
except ImportError:  # pragma: no cover - Windows compatibility
    fcntl = None  # type: ignore[assignment]
import hashlib
import json
import os
import shutil
import socket
import sqlite3
import subprocess
from datetime import UTC, datetime, timedelta
from pathlib import Path

from palimpsest.core.config import get_settings
from palimpsest.ingest.archive import QuarantineWriter, RawArchive
from palimpsest.ingest.inventory import SourceSpec, iter_source_files
from palimpsest.ingest.pipeline import ingest_jsonl_file
from palimpsest.ingest.remote import sync_configured_remotes


def append_records(path: Path, records: list[dict]) -> int:
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    index_path = path.with_suffix(".index.sqlite")
    with sqlite3.connect(index_path) as index:
        index.execute("CREATE TABLE IF NOT EXISTS records (identity TEXT PRIMARY KEY, digest TEXT)")
        count = 0
        with path.open("ab") as output:
            for record in records:
                raw = json.dumps(record, ensure_ascii=False, sort_keys=True).encode() + b"\n"
                digest = hashlib.sha256(raw).hexdigest()
                identity = str(record["id"])
                existing = index.execute(
                    "SELECT digest FROM records WHERE identity=?", (identity,)
                ).fetchone()
                if existing and existing[0] == digest:
                    continue
                output.write(raw)
                output.flush()
                os.fsync(output.fileno())
                index.execute(
                    "INSERT INTO records VALUES (?,?) "
                    "ON CONFLICT(identity) DO UPDATE SET digest=excluded.digest",
                    (identity, digest),
                )
                index.commit()
                count += 1
        path.chmod(0o600)
        index_path.chmod(0o600)
        return count


def _resolve_metabot_db(name: str) -> Path | None:
    settings = get_settings()
    candidates: list[Path] = []
    remotes_dir = settings.data_root / "sources" / "remote"
    if remotes_dir.is_dir():
        for host_dir in sorted(remotes_dir.iterdir()):
            candidates.append(host_dir / "metabot_db" / name)
    metabot_home = Path(
        os.getenv("PALIMPSEST_METABOT_HOME", str(Path.home() / ".metabot"))
    ).expanduser()
    candidates.append(metabot_home / name)
    for cand in candidates:
        if cand.exists() and cand.stat().st_size > 0:
            return cand
    return None


def collect_metabot(root: Path) -> dict:
    settings = get_settings()
    owner_open_id = settings.feishu_owner_open_id.strip()
    records = []
    source = _resolve_metabot_db("sessions.db")
    if source is None:
        return {"session_rows": 0, "activity_rows": 0, "appended": 0, "skipped": "no_metabot_db"}
    with sqlite3.connect(f"file:{source}?mode=ro", uri=True) as connection:
        connection.row_factory = sqlite3.Row
        for row in connection.execute("""
            SELECT message.*, session.bot_name, session.chat_id, session.working_directory
            FROM session_messages message
            LEFT JOIN sessions session ON message.session_id=session.id
            ORDER BY message.id
        """):
            records.append(
                {
                    "id": f"session_messages:{row['id']}",
                    "role": row["role"],
                    "content": row["text"],
                    "timestamp": row["timestamp"],
                    "session_id": row["session_id"],
                    "chat_id": row["chat_id"],
                    "_owner_verified": False,
                    "source_record": dict(row),
                    "source_table": str(source) + "#session_messages",
                }
            )
    added = append_records(root / "sessions.jsonl", records)
    activity = _resolve_metabot_db("activity.db")
    events = []
    if activity is not None:
        with sqlite3.connect(f"file:{activity}?mode=ro", uri=True) as connection:
            connection.row_factory = sqlite3.Row
            has_tbl = connection.execute(
                "SELECT 1 FROM sqlite_master WHERE type='table' AND name='activity_events'"
            ).fetchone()
            rows_iter = (
                connection.execute("SELECT * FROM activity_events ORDER BY timestamp,id")
                if has_tbl
                else []
            )
            for row in rows_iter:
                is_prompt = row["type"] == "task_started"
                events.append(
                    {
                        "id": "activity_events:" + row["id"],
                        "role": "user" if is_prompt else "assistant",
                        "timestamp": row["timestamp"],
                        "content": row["prompt"]
                        if is_prompt
                        else row["response_preview"] or row["error_message"] or row["type"],
                        "chat_id": row["chat_id"],
                        "sender_id": row["user_id"],
                        "_owner_verified": bool(owner_open_id and row["user_id"] == owner_open_id),
                        "source_record": dict(row),
                        "source_table": str(activity) + "#activity_events",
                    }
                )
        added += append_records(root / "activity.jsonl", events)
    return {"session_rows": len(records), "activity_rows": len(events), "appended": added}


def collect_feishu(root: Path, attachments: Path) -> dict:
    settings = get_settings()
    owner_open_id = settings.feishu_owner_open_id.strip()
    configured_chats = [
        item.strip() for item in settings.feishu_chat_ids.split(",") if item.strip()
    ]
    if not owner_open_id and not configured_chats:
        return {"chats": [], "complete": False, "skipped": "feishu_not_configured"}

    lark_bin = os.getenv("PALIMPSEST_LARK_CLI_BIN") or shutil.which("lark-cli")
    if not lark_bin:
        return {"chats": [], "complete": False, "skipped": "lark_cli_not_found"}

    root.mkdir(parents=True, exist_ok=True, mode=0o700)
    attachments.mkdir(parents=True, exist_ok=True, mode=0o700)

    chats_set = set(configured_chats)
    activity_db = _resolve_metabot_db("activity.db")
    if activity_db is not None and owner_open_id:
        with sqlite3.connect(f"file:{activity_db}?mode=ro", uri=True) as connection:
            for row in connection.execute(
                "SELECT DISTINCT chat_id FROM activity_events "
                "WHERE chat_id LIKE 'oc_%' AND user_id=?",
                (owner_open_id,),
            ):
                if row[0]:
                    chats_set.add(row[0])

    chats = sorted(chats_set)
    if not chats:
        return {"chats": [], "complete": True}

    state_path = root / "watermarks.json"
    state = json.loads(state_path.read_text(encoding="utf-8")) if state_path.exists() else {}
    reports = []
    for chat in chats:
        start = state.get(chat, "2026-01-01T00:00:00+08:00")
        command = [
            lark_bin,
            "im",
            "+chat-messages-list",
            "--chat-id",
            chat,
            "--as",
            "user",
            "--order",
            "asc",
            "--start",
            start,
            "--page-all",
            "--page-limit",
            "1000",
            "--page-size",
            "50",
            "--no-reactions",
            "--download-resources",
            "--json",
        ]
        result = subprocess.run(
            command, capture_output=True, text=True, cwd=attachments, timeout=600, check=False
        )
        if result.returncode:
            raise RuntimeError(f"Feishu collection failed for {chat}; exit={result.returncode}")
        response = json.loads(result.stdout)
        data = response.get("data", {})
        if not response.get("ok") or data.get("has_more"):
            raise RuntimeError(f"Feishu incomplete pagination for {chat}")
        messages = data.get("messages", [])
        records = []
        for message in messages:
            sender = message.get("sender", {})
            sender_id = sender.get("id") or sender.get("open_id")
            if isinstance(sender_id, dict):
                sender_id = sender_id.get("open_id")
            content = message.get("content", "")
            if isinstance(content, str):
                try:
                    parsed = json.loads(content)
                    content = parsed.get("text", content) if isinstance(parsed, dict) else content
                except ValueError:
                    pass
            records.append(
                {
                    "id": message["message_id"],
                    "role": "user" if sender.get("sender_type") == "user" else "assistant",
                    "sender_id": sender_id,
                    "_owner_verified": bool(owner_open_id and sender_id == owner_open_id),
                    "chat_id": chat,
                    "timestamp": message["create_time"],
                    "content": content,
                    "source_record": message,
                    "resources": message.get("resources", []),
                    "deleted": message.get("deleted", False),
                }
            )
        added = append_records(root / f"{chat}.jsonl", records)
        reports.append(
            {
                "chat_id": chat,
                "api_rows": len(messages),
                "appended": added,
                "owner_rows": sum(record["_owner_verified"] for record in records),
            }
        )
        state[chat] = (datetime.now(UTC) - timedelta(days=2)).isoformat()
    temporary = state_path.with_suffix(".tmp")
    temporary.write_text(json.dumps(state, indent=2), encoding="utf-8")
    temporary.chmod(0o600)
    os.replace(temporary, state_path)
    return {"chats": reports, "complete": True}


def collect_all(session) -> dict:
    settings = get_settings()
    home = Path.home()
    lock_path = settings.data_root / "run" / "collector.lock"
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    with lock_path.open("a") as lock:
        if fcntl is not None:
            fcntl.flock(lock, fcntl.LOCK_EX)
        remotes_root = settings.data_root / "sources" / "remote"
        remote_res = sync_configured_remotes(remotes_root, settings.remote_hosts)
        metabot_res = collect_metabot(settings.data_root / "sources" / "metabot")
        try:
            feishu_res = collect_feishu(
                settings.data_root / "sources" / "feishu", settings.data_root / "attachments"
            )
        except Exception as exc:
            feishu_res = {"chats": [], "complete": False, "error": str(exc)[:300]}
        report: dict[str, object] = {
            "remotes": remote_res,
            "metabot": metabot_res,
            "feishu": feishu_res,
        }

        local_host = socket.gethostname()
        specs: list[tuple[str, Path, str, str | None, str]] = [
            (
                "claude",
                Path(
                    os.getenv("PALIMPSEST_CLAUDE_PROJECTS_DIR", str(home / ".claude" / "projects"))
                ).expanduser(),
                local_host,
                None,
                "*.jsonl",
            ),
            (
                "codex",
                Path(
                    os.getenv("PALIMPSEST_CODEX_SESSIONS_DIR", str(home / ".codex" / "sessions"))
                ).expanduser(),
                local_host,
                None,
                "*.jsonl",
            ),
            (
                "antigravity",
                Path(
                    os.getenv(
                        "PALIMPSEST_ANTIGRAVITY_BRAIN_DIR",
                        str(home / ".gemini" / "antigravity" / "brain"),
                    )
                ).expanduser(),
                local_host,
                None,
                "transcript.jsonl",
            ),
            (
                "metabot",
                settings.data_root / "sources" / "metabot",
                local_host,
                None,
                "*.jsonl",
            ),
            (
                "feishu",
                settings.data_root / "sources" / "feishu",
                "feishu",
                None,
                "*.jsonl",
            ),
        ]

        if isinstance(remote_res.get("hosts"), dict):
            for alias, host_info in remote_res["hosts"].items():
                r_host = str(host_info.get("host") or f"{alias}.local")
                r_home = str(host_info.get("remote_home") or "").rstrip("/\\")
                mirror = remotes_root / alias
                specs.extend(
                    [
                        (
                            f"{alias}_claude",
                            mirror / "claude",
                            r_host,
                            f"{r_home}/.claude/projects" if r_home else None,
                            "*.jsonl",
                        ),
                        (
                            f"{alias}_codex",
                            mirror / "codex",
                            r_host,
                            f"{r_home}/.codex/sessions" if r_home else None,
                            "*.jsonl",
                        ),
                        (
                            f"{alias}_antigravity",
                            mirror / "antigravity",
                            r_host,
                            f"{r_home}/.gemini/antigravity/brain" if r_home else None,
                            "transcript.jsonl",
                        ),
                    ]
                )

        archive = RawArchive(settings.archive_root)
        quarantine = QuarantineWriter(settings.quarantine_root)
        totals = {}
        for name, source_root, host, original_root, pattern in specs:
            if not source_root.exists():
                totals[name] = {
                    "files": 0,
                    "messages_inserted": 0,
                    "invalid_rows": 0,
                    "skipped": "root_missing",
                }
                continue
            totals[name] = {"files": 0, "messages_inserted": 0, "invalid_rows": 0}
            for path in iter_source_files(SourceSpec(name, name, source_root, glob=pattern)):
                result = ingest_jsonl_file(
                    session,
                    path,
                    source_name=name,
                    archive=archive,
                    quarantine=quarantine,
                    source_host=host,
                    original_path=str(Path(original_root) / path.relative_to(source_root))
                    if original_root
                    else None,
                )
                totals[name]["files"] += 1
                totals[name]["messages_inserted"] += result.messages_inserted
                totals[name]["invalid_rows"] += result.invalid_rows
        report["ingestion"] = totals
        report["checked_at"] = datetime.now(UTC).isoformat()
        target = settings.data_root / "run" / "collection-report.json"
        target.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
        target.chmod(0o600)
        return report
