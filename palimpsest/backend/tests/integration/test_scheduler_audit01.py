from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.db.models import Message, WorkerState
from palimpsest.workers.scheduler import catch_up_days, reconcile_days


def test_three_day_shutdown_and_late_arrival_are_idempotent(db_session):
    seed_messages(db_session)
    db_session.add(
        WorkerState(name="daily_reconcile", value={"last_day": "2026-09-12", "last_raw_id": 0})
    )
    db_session.commit()
    assert catch_up_days("2026-09-12", "2026-09-16") == ["2026-09-13", "2026-09-14", "2026-09-15"]
    first = reconcile_days(db_session, today="2026-09-16")
    assert {item["day"] for item in first["jobs"]} == {"2026-09-13", "2026-09-14", "2026-09-15"}
    assert reconcile_days(db_session, today="2026-09-16")["days"] == 0
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    message.content_text += "迟到的新决定。"
    db_session.commit()
    late = reconcile_days(db_session, day="2026-09-15", today="2026-09-16")
    old = next(item for item in first["jobs"] if item["day"] == "2026-09-15")
    assert late["jobs"][0]["diary"] != old["diary"]


def test_explicit_day_does_not_consume_global_backlog(db_session):
    seed_messages(db_session)
    state = WorkerState(name="daily_reconcile", value={"last_day": "2026-09-12", "last_raw_id": 0})
    db_session.add(state)
    db_session.commit()
    reconcile_days(db_session, day="2026-09-15", today="2026-09-16")
    assert state.value == {"last_day": "2026-09-12", "last_raw_id": 0}
    assert {item["day"] for item in reconcile_days(db_session, today="2026-09-16")["jobs"]} == {
        "2026-09-13", "2026-09-14", "2026-09-15"
    }


def test_long_outage_failed_diary_is_not_lost_after_transport_recovers(db_session):
    from datetime import UTC, datetime, timedelta

    from palimpsest.db.models import Job

    job = Job(kind="generate_ai_diary", payload={"day": "2026-09-15"},
              idempotency_key="network-outage", status="failed", attempts=5, max_attempts=5,
              updated_at=datetime.now(UTC) - timedelta(hours=2))
    db_session.add(job)
    db_session.commit()
    reconcile_days(db_session, today="2026-09-17")
    db_session.refresh(job)
    assert job.status == "retry" and job.attempts == 5 and job.max_attempts == 10
    reconcile_days(db_session, today="2026-09-17")
    assert job.max_attempts == 10
