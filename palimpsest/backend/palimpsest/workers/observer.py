from __future__ import annotations

try:
    import fcntl
except ImportError:  # pragma: no cover - Windows compatibility
    fcntl = None  # type: ignore[assignment]
import hashlib
import json
import os
import threading
from datetime import datetime, timedelta
from uuid import uuid4

from sqlalchemy import select

from palimpsest.core.time import SHANGHAI, local_timezone_name
from palimpsest.db.models import DiaryDraft, GenerationLedger, Job


def cross_day_eligible(started, now, day, created):
    return (
        started.astimezone(SHANGHAI).date() < now.astimezone(SHANGHAI).date()
        and day == (now.astimezone(SHANGHAI).date() - timedelta(days=1)).isoformat()
        and created.astimezone(SHANGHAI).date() == now.astimezone(SHANGHAI).date()
        and created >= started
    )


class WorkerObserver:
    def __init__(self, data_root, worker_id, *, automatic):
        self.root = data_root
        self.automatic = automatic
        self.root.joinpath("run").mkdir(parents=True, exist_ok=True)
        self.path = self.root / "run/daily_worker_heartbeat.json"
        self.instance_lock = (self.root / "run/daily_worker.lock").open("a")
        if fcntl is not None:
            fcntl.flock(self.instance_lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        self.previous_lease_id = (
            json.loads(self.path.read_text()).get("lease_id") if self.path.exists() else None
        )
        self.lease_id = f"{worker_id}:{uuid4().hex}"
        self.lock = threading.RLock()
        self.stop = threading.Event()
        self.state = {"worker_id": worker_id, "lease_id": self.lease_id,
                      "pid": os.getpid(), "state": "starting",
                      "meaning": "process liveness, not proof of diary generation"}
        self.first = datetime.now(SHANGHAI)
        if automatic:
            observation = self.root / "run/worker-observation.json"
            if observation.exists():
                self.first = datetime.fromisoformat(
                    json.loads(observation.read_text())["first_observed_at"]
                )
            else:
                self.write(observation, {
                    "first_observed_at": self.first.isoformat(), "timezone": local_timezone_name()
                })
        self.thread = threading.Thread(target=self.pulse, daemon=True)
        self.thread.start()

    @staticmethod
    def write(path, value):
        temporary = path.with_suffix(".tmp")
        temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
        temporary.chmod(0o600)
        temporary.replace(path)

    def update(self, **values):
        with self.lock:
            self.state.update(values)
            self.write(self.path, {**self.state, "checked_at": datetime.now(SHANGHAI).isoformat()})

    def pulse(self):
        while not self.stop.is_set():
            self.update()
            self.stop.wait(15)

    def on_lease(self, job):
        self.update(state="running", job_id=job.id, job_kind=job.kind)

    def certify(self, session):
        if not self.automatic:
            return
        now = datetime.now(SHANGHAI)
        yesterday = (now.date() - timedelta(days=1)).isoformat()
        rows = session.execute(select(GenerationLedger, Job).join(
            Job, Job.idempotency_key == GenerationLedger.metadata_json["job_key"].astext
        ).where(GenerationLedger.status == "generated", GenerationLedger.day_shanghai == yesterday,
                Job.status == "completed", Job.kind == "generate_ai_diary"
                ).order_by(GenerationLedger.id.desc()))
        for ledger, job in rows:
            if not cross_day_eligible(self.first, now, yesterday, ledger.created_at):
                continue
            draft = session.get(DiaryDraft, ledger.draft_id)
            if not draft or draft.kind != "ai_import" or job.payload.get("dry_run"):
                continue
            certificate = {"passed": True, "first_observed_at": self.first.isoformat(),
                           "observed_at": now.isoformat(),
                           "generated_at": ledger.created_at.isoformat(),
                           "day": yesterday, "ledger_id": ledger.id, "job_id": job.id,
                           "job_key": job.idempotency_key, "draft_id": draft.id,
                           "body_sha256": hashlib.sha256(draft.body_markdown.encode()).hexdigest(),
                           "model": ledger.metadata_json.get("model"),
                           "bytes_sent": ledger.bytes_sent,
                           "meaning": "automatic prior-day generation after observed midnight"}
            target = self.root / "reports/execution01/natural-cross-day.json"
            target.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
            self.write(target, certificate)
            break

    def close(self):
        self.stop.set()
        self.thread.join(timeout=5)
        self.update(state="stopped")
        self.instance_lock.close()
