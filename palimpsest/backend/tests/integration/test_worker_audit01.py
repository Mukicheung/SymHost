from datetime import UTC, datetime, timedelta

from palimpsest.db.models import GenerationLedger, Job
from palimpsest.workers.jobs import PgJobStore, run_pg_job_once


def test_failed_ingest_blocks_dependent_generation(db_session):
    store = PgJobStore(db_session)
    ingest = store.enqueue("ingest", {}, idempotency_key="ingest", max_attempts=1)
    store.enqueue("generate_ai_diary", {}, idempotency_key="diary", depends_on=[ingest])
    assert store.lease(worker_id="fixture").id == ingest
    store.fail(ingest, "synthetic collection failure")
    assert store.lease(worker_id="fixture") is None


def test_reclaim_after_process_restart_preserves_dependency(db_session):
    store = PgJobStore(db_session)
    first = store.enqueue("ingest", {}, idempotency_key="first")
    dependent = store.enqueue("generate_daily_log", {}, idempotency_key="after", depends_on=[first])
    leased = store.lease(worker_id="dead-process")
    leased.leased_at = datetime.now(UTC) - timedelta(hours=2)
    db_session.commit()
    restarted = PgJobStore(db_session)
    assert restarted.reclaim_stale_leases(max_age_seconds=60) == 1
    assert restarted.lease(worker_id="new-process").id == first
    restarted.complete(first)
    assert restarted.lease(worker_id="new-process").id == dependent
    assert db_session.get(Job, first).status == "completed"


def test_committed_generation_is_not_repeated_after_process_crash(db_session, monkeypatch):
    store = PgJobStore(db_session)
    job_id = store.enqueue(
        "generate_ai_diary", {"day": "2026-09-15"}, idempotency_key="crash-proof-key"
    )
    db_session.add(
        GenerationLedger(
            day_shanghai="2026-09-15",
            provider="fixture",
            status="generated",
            bytes_sent=10,
            metadata_json={"job_key": "crash-proof-key"},
        )
    )
    db_session.commit()

    def forbidden(*args, **kwargs):
        raise AssertionError("already committed writer was called again")

    monkeypatch.setattr("palimpsest.diary.writer.generate_ai_diary_draft", forbidden)
    result = run_pg_job_once(db_session, worker_id="restarted-process")
    assert result["result"]["recovered"]
    assert db_session.get(Job, job_id).status == "completed"


def test_fallback_retries_instead_of_false_completion(db_session, monkeypatch):
    from types import SimpleNamespace

    import pytest

    store = PgJobStore(db_session)
    job_id = store.enqueue("generate_ai_diary", {"day": "2026-09-15"}, idempotency_key="fallback")
    monkeypatch.setattr(
        "palimpsest.diary.writer.generate_ai_diary_draft",
        lambda *args, **kwargs: SimpleNamespace(
            ledger=SimpleNamespace(status="fallback_unavailable", id=1)
        ),
    )
    with pytest.raises(RuntimeError, match="retry required"):
        run_pg_job_once(db_session, worker_id="fixture")
    assert db_session.get(Job, job_id).status == "retry"


def test_daily_log_committed_before_worker_crash_is_recovered(db_session, monkeypatch):
    import pytest
    from sqlalchemy import func, select
    from test_api_db import seed_messages

    from palimpsest.db.models import DiaryDraft

    seed_messages(db_session)
    store = PgJobStore(db_session)
    job_id = store.enqueue("generate_daily_log", {"day": "2026-09-15"}, idempotency_key="log-crash")
    original = PgJobStore.complete
    def crash(*args):
        raise RuntimeError("crash")

    monkeypatch.setattr(PgJobStore, "complete", crash)
    with pytest.raises(RuntimeError, match="crash"):
        run_pg_job_once(db_session, worker_id="before-crash")
    monkeypatch.setattr(PgJobStore, "complete", original)
    job = db_session.get(Job, job_id)
    job.leased_at = datetime.now(UTC) - timedelta(hours=2)
    db_session.commit()
    store.reclaim_stale_leases(max_age_seconds=3600)
    result = run_pg_job_once(db_session, worker_id="restarted")
    assert result["result"]["recovered"]
    assert db_session.scalar(
        select(func.count()).select_from(DiaryDraft).where(DiaryDraft.kind == "daily_log")
    ) == 1


def test_historical_backlog_cannot_starve_new_collection_and_latest_day(db_session):
    store = PgJobStore(db_session)
    store.enqueue("generate_ai_diary", {"day": "2026-03-23"}, idempotency_key="oldest")
    latest = store.enqueue("generate_daily_log", {"day": "2026-09-16"}, idempotency_key="latest")
    collect = store.enqueue("collect_all", {}, idempotency_key="fresh-collection")
    assert store.lease(worker_id="test").id == collect
    store.complete(collect)
    assert store.lease(worker_id="test").id == latest


def test_restart_reclaims_only_the_previous_worker_instance(db_session):
    store = PgJobStore(db_session)
    first = store.enqueue("ingest", {}, idempotency_key="old-instance")
    second = store.enqueue("ingest", {}, idempotency_key="other-live-instance")
    assert store.lease(worker_id="previous").id == first
    assert store.lease(worker_id="unrelated-live").id == second
    assert store.reclaim_stale_leases(max_age_seconds=0, worker_id="previous") == 1
    assert db_session.get(Job, first).status == "retry"
    assert db_session.get(Job, second).status == "leased"
