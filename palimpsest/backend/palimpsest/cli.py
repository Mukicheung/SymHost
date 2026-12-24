from __future__ import annotations

import json
import re
import shutil
import time as time_module
from datetime import date, datetime, timedelta
from pathlib import Path
from typing import Annotated

import typer
from sqlalchemy import create_engine, func, select, text
from sqlalchemy.orm import Session

from palimpsest.adapters.authorship import OWNER_AUTHORSHIP_KINDS
from palimpsest.adapters.base import looks_like_instruction_wrapper, strip_instruction_wrappers
from palimpsest.core.config import get_settings
from palimpsest.core.time import SHANGHAI, local_timezone_name
from palimpsest.db.migrations import run_migrations
from palimpsest.db.models import EvidenceItem, Message, RawEvent
from palimpsest.db.session import session_factory
from palimpsest.diary.daily_log import generate_daily_log_draft, latest_daily_log
from palimpsest.diary.service import import_validated_ai_draft, selected_draft
from palimpsest.diary.writer import DEFAULT_PAYLOAD_MAX_BYTES, generate_ai_diary_draft
from palimpsest.ingest.archive import QuarantineWriter, RawArchive
from palimpsest.ingest.inventory import default_sources, inventory_sources, iter_source_files
from palimpsest.ingest.pipeline import ingest_jsonl_file
from palimpsest.search.segment import search_document
from palimpsest.services.export import export_artifact_bundle, export_json, export_markdown
from palimpsest.workers.jobs import PgJobStore, run_pg_job_once

app = typer.Typer(no_args_is_help=True, pretty_exceptions_show_locals=False)
RESTORE_DB_NAME_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]{0,62}$")
DROPDB_BIN = shutil.which("dropdb") or "/opt/homebrew/bin/dropdb"
CREATEDB_BIN = shutil.which("createdb") or "/opt/homebrew/bin/createdb"
PSQL_BIN = shutil.which("psql") or "/opt/homebrew/bin/psql"


def _day_range(start: str, end: str) -> list[str]:
    start_date = date.fromisoformat(start)
    end_date = date.fromisoformat(end)
    if end_date < start_date:
        raise typer.BadParameter("end must be on or after start")
    days: list[str] = []
    current = start_date
    while current <= end_date:
        days.append(current.isoformat())
        current += timedelta(days=1)
    return days


def _default_generation_day() -> str:
    return (datetime.now(SHANGHAI).date() - timedelta(days=1)).isoformat()


def _enqueue_daily_work(
    session: Session,
    *,
    day: str | None,
    scan_key: str,
    diary_dry_run: bool,
) -> dict[str, object]:
    store = PgJobStore(session)
    collection = store.enqueue(
        "collect_all", {}, idempotency_key=f"collect:{scan_key}", max_attempts=5
    )
    reconcile = store.enqueue(
        "reconcile_days",
        {"dry_run": diary_dry_run, "day": day},
        idempotency_key=f"reconcile:{scan_key}:{day or 'catchup'}",
        depends_on=[collection],
    )
    knowledge = store.enqueue(
        "build_knowledge", {}, idempotency_key=f"knowledge:{scan_key}", depends_on=[collection]
    )
    return {
        "day": day,
        "scan_key": scan_key,
        "ingest_jobs": {"all": collection},
        "reconcile_job_id": reconcile,
        "knowledge_job_id": knowledge,
    }


def _artifact_payload(session: Session, day: str) -> dict[str, object]:
    diary = selected_draft(session, day)
    log = latest_daily_log(session, day) or generate_daily_log_draft(session, day)
    message_ids = [int(item) for item in (log.evidence_ids or [])]
    evidence = []
    if message_ids:
        rows = session.execute(
            select(Message, RawEvent)
            .join(RawEvent, RawEvent.id == Message.raw_event_id)
            .where(Message.id.in_(message_ids))
            .order_by(Message.id.asc())
        ).all()
        evidence = [
            {
                "message_id": message.id,
                "source_path": raw.source_path,
                "source_line": raw.source_line,
                "source_offset": raw.source_offset,
                "raw_sha256": raw.raw_sha256,
            }
            for message, raw in rows
        ]
    return {
        "day": day,
        "diary": {
            "id": diary.id,
            "kind": diary.kind,
            "status": diary.status,
            "body_markdown": diary.body_markdown,
            "evidence_ids": diary.evidence_ids,
        }
        if diary
        else None,
        "log": {
            "id": log.id,
            "kind": log.kind,
            "status": log.status,
            "body_markdown": log.body_markdown,
            "evidence_ids": log.evidence_ids,
        },
        "evidence": evidence,
    }


def _mentions_project_root(path: Path, project_root: Path) -> bool:
    marker = str(project_root).encode("utf-8")
    try:
        with path.open("rb") as handle:
            for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                if marker in chunk:
                    return True
    except OSError:
        return True
    return False


@app.command()
def migrate() -> None:
    settings = get_settings()
    run_migrations(settings.database_url)
    typer.echo("migrations_applied")


@app.command()
def inventory(
    output: Annotated[Path | None, typer.Option("--output", "-o")] = None,
    json_output: Annotated[bool, typer.Option("--json")] = False,
) -> None:
    rows = [row.as_dict() for row in inventory_sources()]
    settings = get_settings()
    destination = output or settings.data_root / "reports/source_inventory.json"
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    destination.chmod(0o600)
    if json_output:
        typer.echo(json.dumps(rows, ensure_ascii=False, indent=2))
    else:
        for row in rows:
            typer.echo(
                f"{row['name']}: files={row['file_count']} bytes={row['bytes_total']} "
                f"root={row['root']}"
            )


@app.command()
def ingest(
    source: Annotated[str, typer.Option("--source", "-s")] = "codex",
    limit_files: Annotated[int | None, typer.Option("--limit-files")] = None,
    limit_rows: Annotated[int | None, typer.Option("--limit-rows")] = None,
    replay_from_start: Annotated[
        bool,
        typer.Option(
            "--replay-from-start",
            help=(
                "Verification mode: reprocess selected files from offset zero "
                "without deleting data."
            ),
        ),
    ] = False,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    spec = next((item for item in default_sources() if item.name == source), None)
    if spec is None:
        raise typer.BadParameter(f"unknown source {source}")
    if not spec.ingestable:
        raise typer.BadParameter(f"source {source} is inventory-only: {spec.coverage_gap}")
    files = iter_source_files(spec)
    if limit_files is not None:
        files = files[:limit_files]
    archive = RawArchive(settings.archive_root)
    quarantine = QuarantineWriter(settings.quarantine_root)
    with factory() as session:
        totals = {
            "files": 0,
            "skipped_current_project": 0,
            "rows_inserted": 0,
            "messages_inserted": 0,
            "invalid_rows": 0,
        }
        for path in files:
            if _mentions_project_root(path, settings.project_root):
                totals["skipped_current_project"] += 1
                continue
            if replay_from_start:
                from palimpsest.db.models import IngestCursor

                cursor = session.scalar(
                    select(IngestCursor).where(
                        IngestCursor.source_name == source,
                        IngestCursor.source_path == str(path.resolve()),
                    )
                )
                if cursor is not None:
                    cursor.offset_bytes = 0
                    session.commit()
            result = ingest_jsonl_file(
                session,
                path,
                source_name=source,
                archive=archive,
                quarantine=quarantine,
                limit_rows=limit_rows,
            )
            totals["files"] += 1
            totals["rows_inserted"] += result.rows_inserted
            totals["messages_inserted"] += result.messages_inserted
            totals["invalid_rows"] += result.invalid_rows
        typer.echo(json.dumps(totals, ensure_ascii=False, indent=2))


@app.command("export-day")
def export_day(
    day: str,
    fmt: Annotated[str, typer.Option("--format")] = "markdown",
    name: Annotated[str | None, typer.Option("--name")] = None,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        rows = list(
            session.scalars(
                select(Message)
                .where(
                    Message.day_shanghai == day,
                    Message.authorship_kind.in_(OWNER_AUTHORSHIP_KINDS),
                    Message.excluded_from_diary.is_(False),
                )
                .order_by(Message.timestamp_utc.asc().nullslast(), Message.id.asc())
            )
        )
        if fmt == "json":
            path = export_json(
                settings.export_root,
                name or f"{day}.json",
                {
                    "day": day,
                    "messages": [{"id": row.id, "text": row.content_text} for row in rows],
                },
            )
        else:
            body = "\n\n".join(f"- {settings.author_name}: {row.content_text}" for row in rows)
            path = export_markdown(
                settings.export_root, name or f"{day}.md", f"# {day}\n\n{body}\n"
            )
        from palimpsest.services.portable import export_portable

        portable = export_portable(session, settings.export_root, [day])
        typer.echo(json.dumps({"text_path": str(path), "portable_bundle": str(portable)}))


@app.command("generate-log")
def generate_log(day: str) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        draft = generate_daily_log_draft(session, day)
    typer.echo(json.dumps({"draft_id": draft.id, "kind": draft.kind}, ensure_ascii=False))


@app.command("generate-diary")
def generate_diary(
    day: str,
    dry_run: Annotated[bool, typer.Option("--dry-run")] = False,
    max_payload_bytes: Annotated[
        int, typer.Option("--max-payload-bytes")
    ] = DEFAULT_PAYLOAD_MAX_BYTES,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        result = generate_ai_diary_draft(
            session,
            day,
            dry_run=dry_run,
            max_payload_bytes=max_payload_bytes,
        )
        output = {
            "draft_id": result.draft.id if result.draft else None,
            "ledger_id": result.ledger.id,
            "ledger_status": result.ledger.status,
            "provider": result.ledger.provider,
            "bytes_sent": result.ledger.bytes_sent,
            "cost_usd": result.ledger.cost_usd,
            "payload": json.loads(result.payload.as_json()) if dry_run and result.payload else None,
        }
    typer.echo(json.dumps(output, ensure_ascii=False, indent=2))


@app.command("run-day")
def run_day(
    day: str,
    diary_dry_run: Annotated[bool, typer.Option("--diary-dry-run")] = False,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        log = generate_daily_log_draft(session, day)
        diary = generate_ai_diary_draft(session, day, dry_run=diary_dry_run)
        output = {
            "day": day,
            "log_draft_id": log.id,
            "diary_draft_id": diary.draft.id if diary.draft else None,
            "ledger_id": diary.ledger.id,
            "ledger_status": diary.ledger.status,
        }
    typer.echo(json.dumps(output, ensure_ascii=False, indent=2))


@app.command("enqueue-day")
def enqueue_day(
    day: str,
    diary_dry_run: Annotated[bool, typer.Option("--diary-dry-run")] = False,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        store = PgJobStore(session)
        log_job = store.enqueue(
            "generate_daily_log",
            {"day": day},
            idempotency_key=f"daily-log:{day}",
            max_attempts=3,
        )
        diary_job = store.enqueue(
            "generate_ai_diary",
            {"day": day, "dry_run": diary_dry_run},
            idempotency_key=f"ai-diary:{day}:dry={diary_dry_run}",
            max_attempts=3,
            depends_on=[log_job],
        )
    typer.echo(json.dumps({"log_job_id": log_job, "diary_job_id": diary_job}, ensure_ascii=False))


@app.command("schedule-daily")
def schedule_daily(
    day: Annotated[str | None, typer.Option("--day")] = None,
    scan_key: Annotated[str | None, typer.Option("--scan-key")] = None,
    diary_dry_run: Annotated[bool, typer.Option("--diary-dry-run")] = False,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    effective_scan_key = scan_key or datetime.now(SHANGHAI).strftime("%Y%m%d%H")
    with factory() as session:
        output = _enqueue_daily_work(
            session,
            day=day,
            scan_key=effective_scan_key,
            diary_dry_run=diary_dry_run,
        )
    typer.echo(json.dumps(output, ensure_ascii=False, indent=2))


@app.command("work-once")
def work_once(
    max_jobs: Annotated[int, typer.Option("--max-jobs")] = 1,
    worker_id: Annotated[str, typer.Option("--worker-id")] = "palimpsest-cli",
    reclaim_stale_seconds: Annotated[int, typer.Option("--reclaim-stale-seconds")] = 3600,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    results: list[dict[str, object]] = []
    with factory() as session:
        store = PgJobStore(session)
        reclaimed = store.reclaim_stale_leases(max_age_seconds=reclaim_stale_seconds)
        for _ in range(max(1, max_jobs)):
            result = run_pg_job_once(session, worker_id=worker_id)
            if result is None:
                break
            results.append(result)
    typer.echo(
        json.dumps({"reclaimed": reclaimed, "results": results}, ensure_ascii=False, indent=2)
    )


@app.command("worker-loop")
def worker_loop(
    interval_seconds: Annotated[int, typer.Option("--interval-seconds")] = 900,
    max_jobs_per_tick: Annotated[int, typer.Option("--max-jobs-per-tick")] = 20,
    worker_id: Annotated[str, typer.Option("--worker-id")] = "palimpsest-daily-worker",
    day: Annotated[str | None, typer.Option("--day")] = None,
    diary_dry_run: Annotated[bool, typer.Option("--diary-dry-run")] = False,
    run_once: Annotated[bool, typer.Option("--run-once")] = False,
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    from palimpsest.workers.observer import WorkerObserver

    observer = WorkerObserver(
        settings.data_root, worker_id, automatic=not (day or diary_dry_run or run_once)
    )
    reclaimed_on_start = 0
    if observer.previous_lease_id:
        with factory() as session:
            reclaimed_on_start = PgJobStore(session).reclaim_stale_leases(
                max_age_seconds=0, worker_id=observer.previous_lease_id
            )
    observer.update(reclaimed_on_start=reclaimed_on_start)
    while True:
        now_shanghai = datetime.now(SHANGHAI)
        scan_key = now_shanghai.strftime("%Y%m%d%H")
        results: list[dict[str, object]] = []
        with factory() as session:
            scheduled = _enqueue_daily_work(
                session,
                day=day,
                scan_key=scan_key,
                diary_dry_run=diary_dry_run,
            )
            store = PgJobStore(session)
            reclaimed = store.reclaim_stale_leases(max_age_seconds=max(interval_seconds * 4, 3600))
            for _ in range(max(1, max_jobs_per_tick)):
                try:
                    result = run_pg_job_once(
                        session, worker_id=observer.lease_id, on_lease=observer.on_lease
                    )
                except Exception as exc:
                    results.append({"failed": True, "error_type": type(exc).__name__})
                    continue
                if result is None:
                    break
                results.append(result)
            observer.certify(session)
        payload = {
            "ok": not any(item.get("failed") for item in results),
            "meaning": "worker tick status, not proof of generated diary",
            "worker_id": worker_id,
            "scheduled": scheduled,
            "reclaimed": reclaimed,
            "results": results,
            "checked_at": now_shanghai.isoformat(),
            "timezone": local_timezone_name(),
        }
        observer.update(state="sleeping", job_id=None, job_kind=None, **payload)
        typer.echo(json.dumps(payload, ensure_ascii=False))
        if run_once:
            observer.close()
            break
        time_module.sleep(max(interval_seconds, 30))


@app.command("export-artifacts")
def export_artifacts(
    start: Annotated[str | None, typer.Option("--start")] = None,
    end: Annotated[str | None, typer.Option("--end")] = None,
    all_days: Annotated[bool, typer.Option("--all-days")] = False,
    fmt: Annotated[str, typer.Option("--format")] = "markdown",
) -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        if all_days:
            days = list(
                session.scalars(
                    select(Message.day_shanghai)
                    .where(Message.day_shanghai.is_not(None))
                    .distinct()
                    .order_by(Message.day_shanghai.asc())
                )
            )
        else:
            if start is None:
                raise typer.BadParameter("--start is required unless --all-days is set")
            days = _day_range(start, end or start)
        paths = [
            export_artifact_bundle(
                settings.export_root,
                day=day,
                fmt=fmt,
                payload=_artifact_payload(session, day),
            )
            for day in days
            if day is not None
        ]
        from palimpsest.services.portable import export_portable

        portable = export_portable(session, settings.export_root, days)
    typer.echo(
        json.dumps(
            {
                "count": len(paths),
                "paths": [str(path) for path in paths],
                "complete_portable_archive": str(portable),
            },
            indent=2,
        )
    )


@app.command("import-draft")
def import_draft(path: Path) -> None:
    if not path.exists():
        raise typer.BadParameter("draft JSON file missing")
    payload = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(payload, dict):
        raise typer.BadParameter("draft JSON must be an object")
    day = payload.get("day")
    body_markdown = payload.get("body_markdown")
    paragraphs = payload.get("paragraphs")
    if (
        not isinstance(day, str)
        or not isinstance(body_markdown, str)
        or not isinstance(paragraphs, list)
    ):
        raise typer.BadParameter("draft JSON requires day, body_markdown and paragraphs")
    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        draft = import_validated_ai_draft(
            session,
            day=day,
            body_markdown=body_markdown,
            paragraphs=paragraphs,
        )
    typer.echo(json.dumps({"draft_id": draft.id, "version": draft.version}, ensure_ascii=False))


@app.command("sanitize-visible-text")
def sanitize_visible_text() -> None:
    settings = get_settings()
    factory = session_factory(settings.database_url)
    changed_text = 0
    excluded_wrappers = 0
    with factory() as session:
        rows = session.scalars(select(Message).order_by(Message.id.asc())).yield_per(1000)
        for message in rows:
            original = message.content_text or ""
            visible = strip_instruction_wrappers(original)
            is_wrapper = looks_like_instruction_wrapper(original)
            if visible != original:
                message.content_text = visible
                message.search_document = search_document(visible)
                message.content_blocks = [
                    {
                        **block,
                        "text": strip_instruction_wrappers(str(block.get("text", ""))),
                    }
                    if isinstance(block, dict)
                    else block
                    for block in (message.content_blocks or [])
                ]
                changed_text += 1
            if is_wrapper and message.speaker_type != "system":
                message.speaker_type = "system"
                message.excluded_from_diary = True
                message.uncertainty = {
                    **(message.uncertainty or {}),
                    "bridge_instruction_wrapper": True,
                }
                excluded_wrappers += 1
        session.commit()
    typer.echo(
        json.dumps(
            {
                "changed_text": changed_text,
                "excluded_instruction_wrappers": excluded_wrappers,
            },
            ensure_ascii=False,
            indent=2,
        )
    )


def _authorship_report(session: Session) -> dict[str, object]:
    by_kind = {
        str(kind): int(count)
        for kind, count in session.execute(
            select(Message.authorship_kind, func.count(Message.id)).group_by(
                Message.authorship_kind
            )
        )
    }
    return {
        "messages_total": int(session.scalar(select(func.count(Message.id))) or 0),
        "transport_human_diary_candidates": int(
            session.scalar(
                select(func.count(Message.id)).where(
                    Message.speaker_type == "human",
                    Message.excluded_from_diary.is_(False),
                )
            )
            or 0
        ),
        "owner_diary_candidates": int(
            session.scalar(
                select(func.count(Message.id)).where(
                    Message.authorship_kind.in_(OWNER_AUTHORSHIP_KINDS),
                    Message.excluded_from_diary.is_(False),
                )
            )
            or 0
        ),
        "evidence_items": int(session.scalar(select(func.count(EvidenceItem.id))) or 0),
        "by_authorship_kind": by_kind,
    }


@app.command("backfill-authorship")
def backfill_authorship() -> None:
    from palimpsest.db.models import SourceFile
    from palimpsest.ingest.repair import repair_source

    settings = get_settings()
    factory = session_factory(settings.database_url)
    with factory() as session:
        before = _authorship_report(session)
        reports = []
        for source in session.scalars(select(SourceFile).order_by(SourceFile.id)).all():
            reports.append(
                {
                    "source_file_id": source.id,
                    **repair_source(session, source.source_name, Path(source.normalized_path)),
                }
            )
        after = _authorship_report(session)
    typer.echo(
        json.dumps(
            {"before": before, "after": after, "sources": reports, "pruned_evidence_items": 0},
            ensure_ascii=False,
            indent=2,
        )
    )


@app.command("restore-check")
def restore_check(backup: Path, database_name: str = "palimpsest_restore_check") -> None:
    settings = get_settings()
    if backup.is_dir():
        from palimpsest.services.backup import restore_bundle

        typer.echo(
            json.dumps(restore_bundle(settings.database_url, backup, database_name), indent=2)
        )
        return
    if not backup.exists():
        raise typer.BadParameter("backup file missing")
    production_name = settings.database_url.rsplit("/", 1)[-1].split("?", 1)[0]
    if (
        not RESTORE_DB_NAME_RE.fullmatch(database_name)
        or not database_name.startswith("palimpsest_restore_")
        or database_name == production_name
    ):
        raise typer.BadParameter("only dedicated palimpsest_restore_ databases are allowed")
    raise typer.BadParameter(
        "standalone SQL dumps are not accepted; use a verified backup-bundle directory"
    )


@app.command("backup-bundle")
def backup_bundle(destination: Path) -> None:
    from palimpsest.services.backup import create_backup

    settings = get_settings()
    result = create_backup(
        settings.database_url, settings.data_root, destination, settings.project_root
    )
    typer.echo(json.dumps(result, ensure_ascii=False, indent=2))


@app.command("collect-all")
def collect_all_sources() -> None:
    from palimpsest.ingest.collectors import collect_all

    settings = get_settings()
    with session_factory(settings.database_url)() as session:
        typer.echo(json.dumps(collect_all(session), ensure_ascii=False, indent=2))


@app.command("build-knowledge")
def build_knowledge_command() -> None:
    from palimpsest.services.knowledge import build_knowledge

    settings = get_settings()
    with session_factory(settings.database_url)() as session:
        typer.echo(json.dumps(build_knowledge(session), ensure_ascii=False, indent=2))


@app.command("export-portable")
def export_portable_command(start: str | None = None, end: str | None = None) -> None:
    from palimpsest.services.portable import export_portable

    settings = get_settings()
    with session_factory(settings.database_url)() as session:
        query = select(Message.day_shanghai).where(Message.day_shanghai.is_not(None)).distinct()
        if start:
            date.fromisoformat(start)
            query = query.where(Message.day_shanghai >= start)
        if end:
            date.fromisoformat(end)
            query = query.where(Message.day_shanghai <= end)
        typer.echo(
            str(export_portable(session, settings.export_root, list(session.scalars(query))))
        )


@app.command()
def status() -> None:
    settings = get_settings()
    engine = create_engine(settings.database_url)
    with engine.connect() as conn:
        db = conn.execute(text("select current_database()")).scalar()
        count = conn.execute(text("select count(*) from information_schema.tables")).scalar()
    typer.echo(json.dumps({"database": db, "table_count": count}, ensure_ascii=False, indent=2))
