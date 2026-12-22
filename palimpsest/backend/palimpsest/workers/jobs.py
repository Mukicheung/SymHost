from __future__ import annotations

from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from typing import Any

from sqlalchemy import case, select, text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from palimpsest.db.models import GenerationLedger, Job, JobDependency, utcnow


@dataclass(slots=True)
class MemoryJob:
    id: int
    kind: str
    payload: dict[str, Any]
    idempotency_key: str
    status: str
    attempts: int
    max_attempts: int
    last_error: str | None = None
    leased_by: str | None = None


class JobStore:
    def __init__(self) -> None:
        self.jobs: dict[int, MemoryJob] = {}
        self.keys: dict[str, int] = {}
        self.next_id = 1

    @classmethod
    def in_memory(cls) -> JobStore:
        return cls()

    def enqueue(
        self, kind: str, payload: dict[str, Any], *, idempotency_key: str, max_attempts: int = 3
    ) -> int:
        if idempotency_key in self.keys:
            return self.keys[idempotency_key]
        job_id = self.next_id
        self.next_id += 1
        self.jobs[job_id] = MemoryJob(
            id=job_id,
            kind=kind,
            payload=payload,
            idempotency_key=idempotency_key,
            status="queued",
            attempts=0,
            max_attempts=max_attempts,
        )
        self.keys[idempotency_key] = job_id
        return job_id

    def lease(self, *, worker_id: str) -> MemoryJob | None:
        for job in self.jobs.values():
            if job.status in {"queued", "retry"} and job.attempts < job.max_attempts:
                job.status = "leased"
                job.leased_by = worker_id
                job.attempts += 1
                return job
        return None

    def fail(self, job_id: int, error: str) -> None:
        job = self.jobs[job_id]
        job.last_error = error
        job.status = "failed" if job.attempts >= job.max_attempts else "retry"

    def complete(self, job_id: int) -> None:
        self.jobs[job_id].status = "completed"

    def get(self, job_id: int) -> MemoryJob:
        return self.jobs[job_id]


class PgJobStore:
    def __init__(self, session: Session) -> None:
        self.session = session

    def enqueue(
        self,
        kind: str,
        payload: dict[str, Any],
        *,
        idempotency_key: str,
        max_attempts: int = 3,
        depends_on: list[int] | None = None,
    ) -> int:
        existing = self.session.scalar(select(Job).where(Job.idempotency_key == idempotency_key))
        if existing is not None:
            return existing.id
        job = Job(
            kind=kind,
            payload=payload,
            idempotency_key=idempotency_key,
            max_attempts=max_attempts,
        )
        self.session.add(job)
        try:
            self.session.flush()
            for dependency in depends_on or []:
                self.session.add(JobDependency(job_id=job.id, depends_on=dependency))
            self.session.commit()
        except IntegrityError:
            self.session.rollback()
            existing = self.session.scalar(
                select(Job).where(Job.idempotency_key == idempotency_key)
            )
            if existing is None:
                raise
            return existing.id
        return job.id

    def lease(self, *, worker_id: str) -> Job | None:
        now = datetime.now(UTC)
        job = self.session.scalar(
            select(Job)
            .where(
                Job.status.in_(["queued", "retry"]),
                Job.attempts < Job.max_attempts,
                Job.run_after <= now,
                text(
                    "NOT EXISTS (SELECT 1 FROM job_dependencies dependency JOIN jobs parent "
                    "ON parent.id=dependency.depends_on WHERE dependency.job_id=jobs.id "
                    "AND parent.status <> 'completed')"
                ),
            )
            .order_by(
                case(
                    (Job.kind.in_(["collect_all", "ingest"]), 0),
                    (Job.kind == "reconcile_days", 1),
                    (Job.kind == "build_knowledge", 2),
                    else_=3,
                ),
                Job.payload["day"].astext.desc().nullslast(),
                Job.run_after.asc(), Job.id.asc(),
            )
            .with_for_update(skip_locked=True)
        )
        if job is None:
            return None
        job.status = "leased"
        job.leased_by = worker_id
        job.leased_at = now
        job.attempts += 1
        job.updated_at = utcnow()
        self.session.commit()
        self.session.refresh(job)
        return job

    def fail(self, job_id: int, error: str) -> None:
        job = self.session.get(Job, job_id)
        if job is None:
            return
        job.last_error = error[:4000]
        job.status = "failed" if job.attempts >= job.max_attempts else "retry"
        job.updated_at = utcnow()
        job.run_after = utcnow() + timedelta(seconds=min(300, 2**job.attempts))
        self.session.commit()

    def complete(self, job_id: int) -> None:
        job = self.session.get(Job, job_id)
        if job is None:
            return
        job.status = "completed"
        job.updated_at = utcnow()
        self.session.commit()

    def reclaim_stale_leases(self, *, max_age_seconds: int, worker_id: str | None = None) -> int:
        cutoff = datetime.now(UTC) - timedelta(seconds=max_age_seconds)
        rows = list(
            self.session.scalars(
                select(Job)
                .where(
                    Job.status == "leased", Job.leased_at.is_not(None), Job.leased_at < cutoff,
                    Job.leased_by == worker_id if worker_id else True,
                )
                .with_for_update(skip_locked=True)
            )
        )
        for job in rows:
            job.status = "failed" if job.attempts >= job.max_attempts else "retry"
            job.leased_by = None
            job.leased_at = None
            job.last_error = "lease reclaimed after worker timeout"
            job.updated_at = utcnow()
        self.session.commit()
        return len(rows)


def handle_job(session: Session, job: Job) -> dict[str, Any]:
    if job.kind == "collect_all":
        from palimpsest.ingest.collectors import collect_all

        return collect_all(session)
    if job.kind == "reconcile_days":
        from palimpsest.workers.scheduler import reconcile_days

        return reconcile_days(
            session, day=job.payload.get("day"), dry_run=bool(job.payload.get("dry_run", False))
        )
    if job.kind == "build_knowledge":
        from palimpsest.services.knowledge import build_knowledge

        return build_knowledge(session)
    if job.kind == "generate_daily_log":
        from palimpsest.diary.daily_log import generate_daily_log_draft

        existing = session.scalar(select(GenerationLedger).where(
            GenerationLedger.metadata_json["job_key"].astext == job.idempotency_key,
            GenerationLedger.status == "deterministic_log",
        ))
        if existing:
            return {"draft_id": existing.draft_id, "ledger_id": existing.id, "recovered": True}
        day = str(job.payload["day"])
        draft = generate_daily_log_draft(session, day, commit=False)
        ledger = GenerationLedger(
            day_shanghai=day, provider="deterministic", status="deterministic_log",
            bytes_sent=0, draft_id=draft.id, metadata_json={"job_key": job.idempotency_key},
        )
        session.add(ledger)
        session.commit()
        return {"draft_id": draft.id, "kind": draft.kind, "ledger_id": ledger.id}
    if job.kind == "generate_ai_diary":
        from palimpsest.diary.writer import generate_ai_diary_draft

        existing = session.scalar(
            select(GenerationLedger).where(
                GenerationLedger.metadata_json["job_key"].astext == job.idempotency_key,
                GenerationLedger.status.in_(
                    ["generated", "protected_existing_edit", "dry_run", "superseded",
                     "no_human_evidence"]
                ),
            )
        )
        if existing:
            return {"ledger_id": existing.id, "draft_id": existing.draft_id, "recovered": True}
        day = str(job.payload["day"])
        dry_run = bool(job.payload.get("dry_run", False))
        result = generate_ai_diary_draft(session, day, dry_run=dry_run, job_key=job.idempotency_key)
        if result.ledger.status.startswith("fallback"):
            raise RuntimeError(
                f"writer retry required; ledger={result.ledger.id}; {result.ledger.status}"
            )
        return {
            "draft_id": result.draft.id if result.draft else None,
            "ledger_id": result.ledger.id,
            "ledger_status": result.ledger.status,
        }
    if job.kind == "ingest":
        from palimpsest.core.config import get_settings
        from palimpsest.ingest.archive import QuarantineWriter, RawArchive
        from palimpsest.ingest.inventory import default_sources, iter_source_files
        from palimpsest.ingest.pipeline import ingest_jsonl_file

        settings = get_settings()
        source = str(job.payload.get("source", "codex"))
        limit_files = job.payload.get("limit_files")
        spec = next((item for item in default_sources() if item.name == source), None)
        if spec is None:
            raise ValueError(f"unknown source {source}")
        if not spec.ingestable:
            raise ValueError(f"source {source} is inventory-only: {spec.coverage_gap}")
        files = iter_source_files(spec)
        if isinstance(limit_files, int):
            files = files[:limit_files]
        archive = RawArchive(settings.archive_root)
        quarantine = QuarantineWriter(settings.quarantine_root)
        totals = {"files": 0, "rows_inserted": 0, "messages_inserted": 0, "invalid_rows": 0}
        for path in files:
            result = ingest_jsonl_file(
                session,
                path,
                source_name=source,
                archive=archive,
                quarantine=quarantine,
            )
            totals["files"] += 1
            totals["rows_inserted"] += result.rows_inserted
            totals["messages_inserted"] += result.messages_inserted
            totals["invalid_rows"] += result.invalid_rows
        return totals
    raise ValueError(f"unknown job kind {job.kind}")


def run_pg_job_once(session: Session, *, worker_id: str, on_lease=None) -> dict[str, Any] | None:
    store = PgJobStore(session)
    job = store.lease(worker_id=worker_id)
    if job is None:
        return None
    if on_lease:
        on_lease(job)
    try:
        result = handle_job(session, job)
    except Exception as exc:
        session.rollback()
        from palimpsest.diary.budget import BudgetExceeded

        if isinstance(exc, BudgetExceeded):
            job = session.get(Job, job.id)
            job.status = "retry"
            job.attempts -= 1
            job.last_error = str(exc)
            job.run_after = utcnow() + timedelta(hours=1)
            session.commit()
            return {"job_id": job.id, "deferred": "budget", "not_completed": True}
        store.fail(job.id, str(exc))
        raise
    store.complete(job.id)
    return {"job_id": job.id, "kind": job.kind, "result": result}
