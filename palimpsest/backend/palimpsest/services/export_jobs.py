from __future__ import annotations

import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
import threading
from contextlib import contextmanager
from datetime import UTC, date, datetime

from sqlalchemy import func, select

from palimpsest.core.config import get_settings
from palimpsest.db.models import DiaryRevision, Message, RawEvent
from palimpsest.db.session import session_factory
from palimpsest.services.portable import export_portable


@contextmanager
def locked(path):
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with path.open("a") as stream:
        path.chmod(0o600)
        fcntl.flock(stream, fcntl.LOCK_EX)
        yield


def job_root(settings, identifier):
    if not re.fullmatch(r"[a-f0-9]{64}", identifier):
        raise ValueError("invalid export identifier")
    return settings.export_root / "jobs" / identifier


def write_state(root, document):
    temporary = root / "state.tmp"
    temporary.write_text(json.dumps(document, ensure_ascii=False, indent=2))
    temporary.chmod(0o600)
    temporary.replace(root / "state.json")


def status(settings, identifier):
    root = job_root(settings, identifier)
    document = json.loads((root / "state.json").read_text())
    if document["state"] in {"queued", "running"}:
        last = datetime.fromisoformat(document.get("heartbeat_at", document["created_at"]))
        if (datetime.now(UTC) - last).total_seconds() > 120:
            with (root / "worker.lock").open("a") as stream:
                try:
                    fcntl.flock(stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    return document
                document.update(state="failed", error="导出进程已中断，请重新准备。")
                write_state(root, document)
    if document["state"] == "ready":
        artifact = root / "output" / document["filename"]
        if not artifact.is_file() or artifact.stat().st_size != document["bytes"]:
            document.update(state="failed", error="导出文件不完整，请重新准备。")
            write_state(root, document)
    return document


def launch(settings, identifier):
    environment = {
        **os.environ,
        "PALIMPSEST_DATABASE_URL": settings.database_url,
        "PALIMPSEST_DATA_ROOT": str(settings.data_root),
        "PALIMPSEST_EXPORT_ROOT": str(settings.export_root),
    }
    subprocess.Popen(
        [sys.executable, "-m", "palimpsest.services.export_jobs", identifier],
        env=environment, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, start_new_session=True,
    )


def prepare(settings, session, start=None, end=None):
    if start:
        date.fromisoformat(start)
    if end:
        date.fromisoformat(end)
    if start and end and start > end:
        raise ValueError("导出开始日期不能晚于结束日期。")
    query = select(Message.day_shanghai).where(Message.day_shanghai.is_not(None)).distinct()
    if start:
        query = query.where(Message.day_shanghai >= start)
    if end:
        query = query.where(Message.day_shanghai <= end)
    days = list(session.scalars(query.order_by(Message.day_shanghai)))
    if not days:
        raise ValueError("所选日期范围内暂无已归档的对话记录，请先扫描导入本机对话。")
    watermark = [
        session.scalar(select(func.max(model.id))) for model in [Message, RawEvent, DiaryRevision]
    ]
    identifier = hashlib.sha256(json.dumps([days, watermark]).encode()).hexdigest()
    root = job_root(settings, identifier)
    with locked(settings.export_root / "jobs" / "prepare.lock"):
        previous = status(settings, identifier) if (root / "state.json").exists() else None
        if previous and previous["state"] in {"queued", "running", "ready"}:
            return previous
        root.mkdir(parents=True, exist_ok=True, mode=0o700)
        history = previous.get("failures", []) if previous else []
        if previous:
            history = [*history, {"attempt": previous["attempt"], "error": previous.get("error")}]
        document = {
            "id": identifier, "state": "queued", "days": days, "watermark": watermark,
            "created_at": datetime.now(UTC).isoformat(),
            "attempt": (previous or {}).get("attempt", 0) + 1,
            "failures": history,
            "snapshot_note": "后台准备完整档案；完成后显示快照时间并流式下载。",
        }
        write_state(root, document)
        try:
            launch(settings, identifier)
        except OSError:
            document.update(state="failed", error="无法启动导出进程，请重试。")
            write_state(root, document)
        return document


def download(settings, identifier):
    document = status(settings, identifier)
    if document["state"] != "ready":
        raise ValueError("export is not ready")
    directory = (job_root(settings, identifier) / "output").resolve()
    path = (directory / document["filename"]).resolve()
    if path.parent != directory or not path.is_file() or path.stat().st_size != document["bytes"]:
        raise ValueError("export artifact missing or incomplete")
    return path


def run(settings, identifier):
    root = job_root(settings, identifier)
    with locked(root / "worker.lock"):
        document = json.loads((root / "state.json").read_text())
        if document["state"] == "ready":
            return True
        stopped = threading.Event()
        guard = threading.RLock()

        def update(**values):
            with guard:
                document.update(values, heartbeat_at=datetime.now(UTC).isoformat())
                write_state(root, document)

        def pulse():
            while not stopped.wait(15):
                update()

        update(pid=os.getpid())
        thread = threading.Thread(target=pulse, daemon=True)
        thread.start()
        try:
            with locked(settings.export_root / "jobs" / "execution.lock"):
                update(state="running", started_at=datetime.now(UTC).isoformat())
                with session_factory(settings.database_url)() as session:
                    session.connection(execution_options={"isolation_level": "REPEATABLE READ"})
                    path = export_portable(session, root / "output", document["days"])
                with path.open("rb") as stream:
                    digest = hashlib.file_digest(stream, "sha256").hexdigest()
                update(state="ready", filename=path.name, bytes=path.stat().st_size, sha256=digest,
                       completed_at=datetime.now(UTC).isoformat(),
                       download_url=f"/api/exports/{identifier}/download")
                return True
        except Exception as error:
            update(state="failed", error=f"导出未完成：{type(error).__name__}；原始证据未改动。")
            return False
        finally:
            stopped.set()
            thread.join(timeout=5)


if __name__ == "__main__":
    raise SystemExit(0 if run(get_settings(), sys.argv[1]) else 1)
