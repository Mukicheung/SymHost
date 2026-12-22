from __future__ import annotations

import hashlib
from datetime import date, datetime, timedelta

from sqlalchemy import func, select

from palimpsest.core.time import SHANGHAI
from palimpsest.db.models import DiaryDraft, Job, Message, RawEvent, WorkerState, utcnow
from palimpsest.workers.jobs import PgJobStore


def catch_up_days(last_day: str, today: str) -> list[str]:
    cursor = date.fromisoformat(last_day) + timedelta(days=1)
    end = date.fromisoformat(today)
    result = []
    while cursor < end:
        result.append(cursor.isoformat())
        cursor += timedelta(days=1)
    return result


def day_fingerprint(session, day: str) -> str:
    digest = hashlib.sha256()
    for row in session.execute(
        select(
            Message.id,
            Message.authorship_kind,
            Message.excluded_from_diary,
            Message.content_text,
            RawEvent.raw_sha256,
        )
        .join(RawEvent, Message.raw_event_id == RawEvent.id)
        .where(Message.day_shanghai == day)
        .order_by(Message.id)
    ):
        digest.update(repr(tuple(row)).encode())
    return digest.hexdigest()


def reconcile_days(
    session, *, day: str | None = None, dry_run: bool = False, today: str | None = None
) -> dict:
    today = today or datetime.now(SHANGHAI).date().isoformat()
    failed = list(session.scalars(select(Job).where(
        Job.kind == "generate_ai_diary", Job.status == "failed",
        Job.updated_at < utcnow() - timedelta(hours=1),
    ).with_for_update(skip_locked=True)))
    for job in failed:
        job.status = "retry"
        job.max_attempts += 5
        job.run_after = utcnow()
        job.updated_at = utcnow()
    session.commit()
    state = session.get(WorkerState, "daily_reconcile")
    if state is None:
        first = session.scalar(select(func.min(DiaryDraft.day_shanghai))) or today
        state = WorkerState(name="daily_reconcile", value={"last_day": first, "last_raw_id": 0})
        session.add(state)
        session.commit()
    last_day = state.value["last_day"]
    target_days = set(catch_up_days(last_day, today))
    changed_days = session.scalars(
        select(Message.day_shanghai)
        .join(RawEvent, Message.raw_event_id == RawEvent.id)
        .where(RawEvent.id > state.value.get("last_raw_id", 0), Message.day_shanghai < today)
        .distinct()
    )
    target_days.update(value for value in changed_days if value)
    if day:
        target_days = {day}
    store = PgJobStore(session)
    jobs = []
    for target in sorted(target_days, reverse=True):
        fingerprint = day_fingerprint(session, target)
        log = store.enqueue(
            "generate_daily_log",
            {"day": target, "fingerprint": fingerprint},
            idempotency_key=f"daily-log:{target}:{fingerprint}",
        )
        diary = store.enqueue(
            "generate_ai_diary",
            {"day": target, "dry_run": dry_run, "fingerprint": fingerprint},
            idempotency_key=f"diary:{target}:{fingerprint}:dry={dry_run}",
            depends_on=[log],
            max_attempts=5,
        )
        jobs.append({"day": target, "log": log, "diary": diary, "fingerprint": fingerprint})
    if not day:
        state.value = {
            "last_day": (date.fromisoformat(today) - timedelta(days=1)).isoformat(),
            "last_raw_id": session.scalar(select(func.max(RawEvent.id))) or 0,
        }
        state.updated_at = utcnow()
    session.commit()
    return {"jobs": jobs, "days": len(jobs), "requeued_failed_diaries": len(failed)}
