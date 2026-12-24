from __future__ import annotations

import hashlib
import json
import secrets
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta

from fastapi import Depends, FastAPI, Header, HTTPException, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy import and_, delete, func, or_, select, text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, defer, sessionmaker

from palimpsest.adapters.authorship import NON_OWNER_AUTHORSHIP_KINDS, is_owner_authorship
from palimpsest.api.schemas import DraftOut, MessageOut, RevisionIn
from palimpsest.core.config import Settings, get_settings
from palimpsest.db.models import (
    BrowserSession,
    DiaryDraft,
    DiaryRevision,
    EvidenceItem,
    Message,
    RawEvent,
    SourceFile,
)
from palimpsest.db.session import make_engine
from palimpsest.diary.daily_log import latest_daily_log
from palimpsest.diary.service import generate_extractive_draft, selected_draft, update_revision
from palimpsest.diary.writer import generate_ai_diary_draft
from palimpsest.search.segment import segment_for_search


class QuestionIn(BaseModel):
    question: str = Field(min_length=1, max_length=2000)


class ExportIn(BaseModel):
    start: str | None = None
    end: str | None = None


class RestoreRevisionIn(BaseModel):
    expected_draft_id: int
    expected_version: int = Field(ge=1)


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    engine = make_engine(settings.database_url)
    SessionLocal = sessionmaker(bind=engine, expire_on_commit=False)
    app = FastAPI(title="Palimpsest", version="0.1.0", docs_url=None, redoc_url=None)
    app.state.settings = settings
    app.state.engine = engine
    app.state.session_local = SessionLocal
    origins = set(settings.allowed_origins.split(","))
    login_attempts: dict[str, list[datetime]] = {}
    app.add_middleware(
        CORSMiddleware,
        allow_origins=sorted(origins),
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT"],
        allow_headers=["X-Palimpsest-Token", "Content-Type"],
    )

    @contextmanager
    def session_scope() -> Iterator[Session]:
        with SessionLocal() as session:
            yield session

    def get_db() -> Iterator[Session]:
        with SessionLocal() as session:
            yield session

    def page_after(statement, cursor: int, db: Session, *, descending: bool = False):
        anchor = db.get(Message, cursor)
        if anchor is None:
            raise HTTPException(status_code=422, detail="Unknown pagination cursor")
        identifier = Message.id < cursor if descending else Message.id > cursor
        if anchor.timestamp_utc is None:
            return statement.where(Message.timestamp_utc.is_(None), identifier)
        timestamp = (
            Message.timestamp_utc < anchor.timestamp_utc if descending
            else Message.timestamp_utc > anchor.timestamp_utc
        )
        return statement.where(or_(
            timestamp, and_(Message.timestamp_utc == anchor.timestamp_utc, identifier),
            Message.timestamp_utc.is_(None),
        ))

    def require_auth(
        request: Request, x_palimpsest_token: str | None = Header(default=None)
    ) -> None:
        if request.method not in {"GET", "HEAD", "OPTIONS"} and request.headers.get("origin"):
            if request.headers["origin"] not in origins:
                raise HTTPException(status_code=403, detail="Origin rejected")
        if x_palimpsest_token and secrets.compare_digest(
            x_palimpsest_token, settings.session_token
        ):
            return
        cookie = request.cookies.get("palimpsest_session", "")
        with SessionLocal() as session:
            record = session.get(BrowserSession, hashlib.sha256(cookie.encode()).hexdigest())
            if not record or record.expires_at <= datetime.now(UTC):
                raise HTTPException(status_code=401, detail="Unauthorized")
        if (
            request.method not in {"GET", "HEAD", "OPTIONS"}
            and request.headers.get("origin") not in origins
        ):
            raise HTTPException(status_code=403, detail="Origin required")

    @app.middleware("http")
    async def private_headers(request: Request, call_next):
        response = await call_next(request)
        response.headers["Cache-Control"] = "private, no-store"
        response.headers["Vary"] = "Cookie, Origin"
        response.headers["X-Content-Type-Options"] = "nosniff"
        return response

    @app.post("/auth/login")
    async def login(request: Request, response: Response, db: Session = Depends(get_db)):
        origin = request.headers.get("origin", "")
        if origin not in origins:
            raise HTTPException(status_code=403, detail="Origin rejected")
        remote = request.client.host if request.client else "unknown"
        now = datetime.now(UTC)
        attempts = [
            stamp for stamp in login_attempts.get(remote, []) if stamp > now - timedelta(minutes=5)
        ]
        if len(attempts) >= settings.login_max_attempts:
            raise HTTPException(status_code=429, detail="Try again later")
        login_attempts[remote] = attempts + [now]
        if int(request.headers.get("content-length", "0")) > 4096:
            raise HTTPException(status_code=413, detail="Request too large")
        try:
            body = await request.json()
        except ValueError as exc:
            raise HTTPException(status_code=400, detail="Invalid JSON") from exc
        token = body.get("token") if isinstance(body, dict) else None
        if not isinstance(token, str) or not secrets.compare_digest(token, settings.session_token):
            raise HTTPException(status_code=401, detail="Unauthorized")
        old_cookie = request.cookies.get("palimpsest_session", "")
        db.execute(
            delete(BrowserSession).where(
                BrowserSession.token_hash == hashlib.sha256(old_cookie.encode()).hexdigest()
            )
        )
        cookie = secrets.token_urlsafe(48)
        token_hash = hashlib.sha256(cookie.encode()).hexdigest()
        expires_at = now + timedelta(days=30)
        db.add(BrowserSession(token_hash=token_hash, expires_at=expires_at))
        db.commit()
        response.set_cookie(
            "palimpsest_session",
            cookie,
            httponly=True,
            samesite="strict",
            secure=origin.startswith("https://"),
            max_age=30 * 86400,
            path="/",
        )
        return {
            "authenticated": True, "cache_id": token_hash[:24], "expires_at": expires_at.isoformat()
        }

    @app.get("/auth/session", dependencies=[Depends(require_auth)])
    def browser_session(request: Request, db: Session = Depends(get_db)):
        cookie = request.cookies.get("palimpsest_session", "")
        token_hash = hashlib.sha256(cookie.encode()).hexdigest()
        record = db.get(BrowserSession, token_hash)
        if record is None or record.expires_at <= datetime.now(UTC):
            raise HTTPException(status_code=401, detail="Browser session required")
        return {
            "authenticated": True, "cache_id": token_hash[:24],
            "expires_at": record.expires_at.astimezone(UTC).isoformat(),
        }

    @app.post("/auth/logout")
    def logout(request: Request, response: Response, db: Session = Depends(get_db)):
        if request.headers.get("origin") not in origins:
            raise HTTPException(status_code=403, detail="Origin rejected")
        cookie = request.cookies.get("palimpsest_session", "")
        db.execute(
            delete(BrowserSession).where(
                BrowserSession.token_hash == hashlib.sha256(cookie.encode()).hexdigest()
            )
        )
        db.commit()
        response.delete_cookie("palimpsest_session", path="/", httponly=True, samesite="strict")
        response.headers["Clear-Site-Data"] = '"cache", "storage"'
        return {"authenticated": False}

    @app.get("/health")
    def health() -> dict[str, object]:
        db_ok = False
        pgvector_available = False
        pgvector_installed = False
        try:
            with engine.connect() as conn:
                conn.execute(text("SELECT 1"))
                db_ok = True
                pgvector_available = bool(
                    conn.execute(
                        text(
                            "SELECT EXISTS ("
                            "SELECT 1 FROM pg_available_extensions WHERE name='vector'"
                            ")"
                        )
                    ).scalar()
                )
                pgvector_installed = bool(
                    conn.execute(
                        text("SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname='vector')")
                    ).scalar()
                )
        except SQLAlchemyError:
            db_ok = False
        return {
            "ok": db_ok,
            "db": db_ok,
            "pgvector_available": pgvector_available,
            "pgvector_installed": pgvector_installed,
            "semantic_backend": "disabled" if not pgvector_installed else "pgvector_ready",
            "model_provider_enabled": settings.model_provider_enabled,
            "author_display_name": settings.author_name,
            "time_utc": datetime.now(UTC).isoformat(),
        }

    @app.get("/api/coverage", dependencies=[Depends(require_auth)])
    def coverage(db: Session = Depends(get_db)) -> dict[str, object]:
        sources = db.execute(
            select(
                SourceFile.source_name,
                func.count(SourceFile.id),
                func.coalesce(func.sum(SourceFile.size_bytes), 0),
                func.max(SourceFile.updated_at),
            ).group_by(SourceFile.source_name)
        ).all()
        messages = db.scalar(select(func.count(Message.id))) or 0
        evidence = db.scalar(select(func.count(EvidenceItem.id))) or 0
        return {
            "sources": [
                {
                    "source_name": row[0],
                    "file_count": row[1],
                    "bytes_total": int(row[2] or 0),
                    "last_seen_at": row[3],
                }
                for row in sources
            ],
            "message_count": messages,
            "evidence_count": evidence,
            "author_display_name": settings.author_name,
            "gaps": [
                f"required source missing: {name}"
                for name in {
                    "claude",
                    "codex",
                    "antigravity",
                }
                - {row[0] for row in sources}
            ],
            "hosts": [
                {"host": host, "messages": count}
                for host, count in db.execute(
                    select(Message.source_host, func.count(Message.id)).group_by(
                        Message.source_host
                    )
                )
            ],
        }

    @app.get("/api/days", dependencies=[Depends(require_auth)])
    def days(
        limit: int = 60, cursor: str | None = None, db: Session = Depends(get_db)
    ) -> dict[str, object]:
        limit = min(max(limit, 1), 180)
        stmt = (
            select(Message.day_shanghai, func.count(Message.id))
            .where(
                Message.day_shanghai.is_not(None),
                Message.excluded_from_diary.is_(False),
                Message.authorship_kind.is_not(None),
                Message.authorship_kind.not_in(NON_OWNER_AUTHORSHIP_KINDS),
            )
            .group_by(Message.day_shanghai)
            .order_by(Message.day_shanghai.desc())
            .limit(limit + 1)
        )
        if cursor:
            stmt = stmt.where(Message.day_shanghai < cursor)
        rows = db.execute(stmt).all()
        items = [{"day": row[0], "count": row[1]} for row in rows[:limit]]
        return {"items": items, "next_cursor": rows[limit - 1][0] if len(rows) > limit else None}

    @app.get("/api/timeline", dependencies=[Depends(require_auth)])
    def timeline(
        day: str,
        limit: int = 100,
        cursor: int | None = None,
        db: Session = Depends(get_db),
    ) -> dict[str, object]:
        limit = min(max(limit, 1), 200)
        stmt = (
            select(Message)
            .where(Message.day_shanghai == day, Message.speaker_type.in_(["human", "assistant"]))
            .order_by(Message.timestamp_utc.asc().nullslast(), Message.id.asc())
            .limit(limit + 1)
        )
        if cursor:
            stmt = page_after(stmt, cursor, db)
        rows = list(db.scalars(stmt))
        items = [MessageOut.model_validate(row).model_dump(mode="json") for row in rows[:limit]]
        return {"items": items, "next_cursor": rows[limit - 1].id if len(rows) > limit else None}

    @app.get("/api/search", dependencies=[Depends(require_auth)])
    def search(
        q: str,
        limit: int = 50,
        cursor: int | None = None,
        db: Session = Depends(get_db),
    ) -> dict[str, object]:
        query = q.strip()[:200]
        if not query:
            return {"items": [], "next_cursor": None}
        limit = min(max(limit, 1), 100)
        terms = segment_for_search(query) or [query]
        filters = [Message.content_text.ilike(f"%{query}%")]
        filters.extend(Message.search_document.ilike(f"%{term}%") for term in terms)
        stmt = (
            select(Message)
            .where(or_(*filters), Message.speaker_type.in_(["human", "assistant"]))
            .order_by(Message.timestamp_utc.desc().nullslast(), Message.id.desc())
            .limit(limit + 1)
        )
        if cursor:
            stmt = page_after(stmt, cursor, db, descending=True)
        rows = list(db.scalars(stmt))
        items = [MessageOut.model_validate(row).model_dump(mode="json") for row in rows[:limit]]
        return {"items": items, "next_cursor": rows[limit - 1].id if len(rows) > limit else None}

    @app.get("/api/source/{message_id}", dependencies=[Depends(require_auth)])
    def source(message_id: int, db: Session = Depends(get_db)) -> dict[str, object]:
        msg = db.get(Message, message_id)
        if msg is None:
            raise HTTPException(status_code=404, detail="Not found")
        raw = db.get(RawEvent, msg.raw_event_id)
        return {
            "message": MessageOut.model_validate(msg).model_dump(mode="json"),
            "raw_event": {
                "id": raw.id if raw else None,
                "source_path": raw.source_path if raw else None,
                "source_name": raw.source_name if raw else None,
                "source_event_id": raw.source_event_id if raw else None,
                "source_offset": raw.source_offset if raw else None,
                "source_line": raw.source_line if raw else None,
                "raw_sha256": raw.raw_sha256 if raw else None,
                "raw_redacted": True,
            },
        }

    @app.get("/api/evidence/{evidence_id}", dependencies=[Depends(require_auth)])
    def evidence_source(evidence_id: int, db: Session = Depends(get_db)):
        evidence = db.get(EvidenceItem, evidence_id)
        if evidence is None:
            raise HTTPException(status_code=404, detail="Not found")
        result = source(evidence.message_id, db)
        message = db.get(Message, evidence.message_id)
        result["evidence_valid"] = (
            evidence.invalidated_at is None
            and is_owner_authorship(message.authorship_kind)
            and not message.excluded_from_diary
        )
        result["invalidated_at"] = evidence.invalidated_at
        return result

    @app.get("/api/versions/{day}", dependencies=[Depends(require_auth)])
    def versions(day: str, db: Session = Depends(get_db)):
        rows = db.scalars(
            select(DiaryRevision)
            .join(DiaryDraft, DiaryDraft.id == DiaryRevision.draft_id)
            .where(DiaryDraft.day_shanghai == day, DiaryDraft.kind != "daily_log")
            .order_by(DiaryRevision.created_at.desc(), DiaryRevision.id.desc())
        )
        return {
            "items": [
                {
                    "id": row.id,
                    "draft_id": row.draft_id,
                    "version": row.version,
                    "body_markdown": row.body_markdown,
                    "kind": row.kind,
                    "status": row.status,
                }
                for row in rows
            ]
        }

    @app.post("/api/versions/{revision_id}/restore", dependencies=[Depends(require_auth)])
    def restore_version(revision_id: int, body: RestoreRevisionIn, db: Session = Depends(get_db)):
        from palimpsest.diary.service import lock_day, select_draft, snapshot

        revision = db.get(DiaryRevision, revision_id)
        original = db.get(DiaryDraft, revision.draft_id) if revision else None
        if original is None or original.kind == "daily_log":
            raise HTTPException(status_code=404, detail="Version not found")
        day = original.day_shanghai
        lock_day(db, day)
        valid_ids = set(db.scalars(
            select(EvidenceItem.id).join(Message, Message.id == EvidenceItem.message_id).where(
                EvidenceItem.id.in_(revision.evidence_ids), EvidenceItem.invalidated_at.is_(None),
                Message.authorship_kind.is_not(None),
                Message.authorship_kind.not_in(NON_OWNER_AUTHORSHIP_KINDS),
                Message.excluded_from_diary.is_(False),
            )
        ))
        if set(revision.evidence_ids) - valid_ids:
            raise HTTPException(
                status_code=409, detail="Version contains invalidated source evidence"
            )
        current = selected_draft(db, day)
        if current is None or (current.id, current.version) != (
            body.expected_draft_id,
            body.expected_version,
        ):
            raise HTTPException(status_code=409, detail="Selected version changed")
        draft = DiaryDraft(
            day_shanghai=day,
            kind=revision.kind,
            status="approved",
            body_markdown=revision.body_markdown,
            evidence_ids=revision.evidence_ids,
            version=1,
            parent_draft_id=revision.draft_id,
        )
        db.add(draft)
        db.flush()
        from palimpsest.db.models import ParagraphEvidence

        restored_revision_id = snapshot(db, draft)
        for mapping in db.scalars(
            select(ParagraphEvidence).where(ParagraphEvidence.revision_id == revision.id)
        ):
            db.add(
                ParagraphEvidence(
                    draft_id=draft.id,
                    revision_id=restored_revision_id,
                    paragraph_index=mapping.paragraph_index,
                    evidence_id=mapping.evidence_id,
                )
            )
        select_draft(db, draft)
        db.commit()
        return DraftOut.model_validate(draft).model_dump(mode="json")

    @app.post("/api/ingest/bootstrap", dependencies=[Depends(require_auth)])
    def bootstrap_local_archive(db: Session = Depends(get_db)) -> dict[str, object]:
        from palimpsest.diary.daily_log import generate_daily_log_draft
        from palimpsest.ingest.collectors import collect_all
        from palimpsest.services.knowledge import build_knowledge

        collection = collect_all(db)
        ingestion = collection.get("ingestion", {}) if isinstance(collection, dict) else {}
        files_scanned = sum(
            int(v.get("files", 0)) for v in ingestion.values() if isinstance(v, dict)
        )
        messages_inserted = sum(
            int(v.get("messages_inserted", 0)) for v in ingestion.values() if isinstance(v, dict)
        )

        recent_days = list(
            db.scalars(
                select(Message.day_shanghai)
                .where(
                    Message.day_shanghai.is_not(None),
                    Message.excluded_from_diary.is_(False),
                    Message.authorship_kind.in_(OWNER_AUTHORSHIP_KINDS),
                )
                .group_by(Message.day_shanghai)
                .order_by(Message.day_shanghai.desc())
                .limit(7)
            )
        )

        generated_days: list[str] = []
        for target_day in sorted(recent_days):
            if latest_daily_log(db, target_day) is None:
                generate_daily_log_draft(db, target_day)
            if selected_draft(db, target_day) is None:
                generate_extractive_draft(db, target_day)
            generated_days.append(target_day)

        knowledge_summary = build_knowledge(db, skip_embeddings=True)
        total_messages = int(db.scalar(select(func.count(Message.id))) or 0)
        latest_day = recent_days[0] if recent_days else None

        if generated_days:
            summary_msg = (
                f"已完成本机对话扫描（读取 {files_scanned} 个会话文件，新增 {messages_inserted} 条消息），"
                f"并生成最近 {len(generated_days)} 天的日志与首篇摘录记录。"
            )
        else:
            summary_msg = (
                "已完成本机目录扫描，暂未在 ~/.gemini / ~/.claude / ~/.codex 发现可归档的本人对话记录。"
                "开启一段 AI 对话后再点击扫描即可生成。"
            )

        return {
            "ok": True,
            "files_scanned": files_scanned,
            "messages_inserted": messages_inserted,
            "total_messages": total_messages,
            "generated_days": generated_days,
            "latest_day": latest_day,
            "knowledge": knowledge_summary,
            "message": summary_msg,
        }

    @app.get("/api/knowledge", dependencies=[Depends(require_auth)])
    def knowledge(include_relationships: bool = False, db: Session = Depends(get_db)):
        from palimpsest.services.knowledge import knowledge_graph

        return knowledge_graph(db, include_relationships=include_relationships)

    @app.get("/api/knowledge/{kind}/{entity_id}", dependencies=[Depends(require_auth)])
    def evolution(kind: str, entity_id: int, db: Session = Depends(get_db)):
        from palimpsest.services.knowledge import entity_timeline

        if kind not in {"project", "topic"}:
            raise HTTPException(status_code=404, detail="Not found")
        return entity_timeline(db, kind, entity_id)

    @app.get("/api/review/{period}", dependencies=[Depends(require_auth)])
    def review(period: str, db: Session = Depends(get_db)):
        from palimpsest.services.knowledge import period_review

        try:
            return period_review(db, period)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc

    @app.post("/api/ask", dependencies=[Depends(require_auth)])
    def ask(body: QuestionIn, db: Session = Depends(get_db)):
        from palimpsest.services.knowledge import answer_question

        return answer_question(db, body.question)

    @app.post("/api/exports", status_code=202, dependencies=[Depends(require_auth)])
    def prepare_portable_export(body: ExportIn, db: Session = Depends(get_db)):
        from palimpsest.services.export_jobs import prepare

        try:
            return prepare(settings, db, body.start, body.end)
        except ValueError as error:
            raise HTTPException(status_code=422, detail=str(error)) from error

    @app.get("/api/exports/{identifier}", dependencies=[Depends(require_auth)])
    def portable_export_status(identifier: str):
        from palimpsest.services.export_jobs import status

        try:
            return status(settings, identifier)
        except (FileNotFoundError, ValueError) as error:
            raise HTTPException(status_code=404, detail="Export not found") from error

    @app.get("/api/exports/{identifier}/download", dependencies=[Depends(require_auth)])
    def portable_export_download(identifier: str):
        from palimpsest.services.export_jobs import download

        try:
            target = download(settings, identifier)
        except FileNotFoundError as error:
            raise HTTPException(status_code=404, detail="Export not found") from error
        except ValueError as error:
            raise HTTPException(status_code=409, detail=str(error)) from error
        return FileResponse(target, media_type="application/zip", filename=target.name)

    @app.get("/api/export", dependencies=[Depends(require_auth)])
    def portable_export(
        start: str | None = None, end: str | None = None, db: Session = Depends(get_db)
    ):
        from datetime import date

        from palimpsest.services.portable import export_portable

        query = select(Message.day_shanghai).where(Message.day_shanghai.is_not(None)).distinct()
        try:
            if start:
                date.fromisoformat(start)
                query = query.where(Message.day_shanghai >= start)
            if end:
                date.fromisoformat(end)
                query = query.where(Message.day_shanghai <= end)
            days = list(db.scalars(query.order_by(Message.day_shanghai)))
            target = export_portable(db, settings.export_root, days)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail=str(exc)) from exc
        return FileResponse(target, media_type="application/zip", filename=target.name)

    @app.get("/api/diary/{day}", dependencies=[Depends(require_auth)])
    def get_diary(day: str, db: Session = Depends(get_db)) -> dict[str, object]:
        draft = selected_draft(db, day)
        return {"draft": DraftOut.model_validate(draft).model_dump(mode="json") if draft else None}

    @app.get("/api/log/{day}", dependencies=[Depends(require_auth)])
    def get_log(day: str, db: Session = Depends(get_db)) -> dict[str, object]:
        draft = latest_daily_log(db, day)
        return {"draft": DraftOut.model_validate(draft).model_dump(mode="json") if draft else None}

    @app.get("/api/log-history/{day}", dependencies=[Depends(require_auth)])
    def log_history(day: str, include_body: bool = True, db: Session = Depends(get_db)):
        from palimpsest.db.models import ProvenanceRepair

        query = select(DiaryDraft).where(
            DiaryDraft.day_shanghai == day, DiaryDraft.kind == "daily_log"
        ).order_by(DiaryDraft.id)
        if not include_body:
            query = query.options(defer(DiaryDraft.body_markdown), defer(DiaryDraft.evidence_ids))
        rows = list(db.scalars(query))
        repairs = list(db.scalars(
            select(ProvenanceRepair).where(ProvenanceRepair.entity_type == "daily_log",
                                           ProvenanceRepair.entity_id.in_([row.id for row in rows]))
            .order_by(ProvenanceRepair.created_at, ProvenanceRepair.id)
        ))
        current = max(
            (row for row in rows
             if row.status not in {"source_invalidated", "semantics_superseded"}),
            key=lambda row: (row.updated_at, row.id), default=None,
        )
        items = []
        for row in rows:
            history = [{"id": repair.id, "rule_version": repair.rule_version,
                        "reason": repair.reason, "before": repair.before_json,
                        "after": repair.after_json, "created_at": repair.created_at}
                       for repair in repairs if repair.entity_id == row.id]
            content = DraftOut.model_validate(row).model_dump(mode="json") if include_body else {
                key: getattr(row, key)
                for key in ("id", "day_shanghai", "kind", "status", "version")
            }
            items.append({**content,
                          "created_at": row.created_at, "updated_at": row.updated_at,
                          "parent_draft_id": row.parent_draft_id,
                          "is_current": current is not None and row.id == current.id,
                          "repair": history[-1]["after"] if history else None,
                          "repairs": history})
        return {"items": items, "current_draft_id": current.id if current else None}

    @app.get("/api/log-history/{day}/{draft_id}", dependencies=[Depends(require_auth)])
    def log_history_body(day: str, draft_id: int, db: Session = Depends(get_db)):
        draft = db.get(DiaryDraft, draft_id)
        if draft is None or draft.day_shanghai != day or draft.kind != "daily_log":
            raise HTTPException(status_code=404, detail="Log version not found")
        return DraftOut.model_validate(draft).model_dump(mode="json")

    @app.get("/api/artifacts/{day}", dependencies=[Depends(require_auth)])
    def artifacts(day: str, db: Session = Depends(get_db)) -> dict[str, object]:
        diary = selected_draft(db, day)
        log = latest_daily_log(db, day)
        return {
            "day": day,
            "diary": DraftOut.model_validate(diary).model_dump(mode="json") if diary else None,
            "log": DraftOut.model_validate(log).model_dump(mode="json") if log else None,
        }

    @app.post("/api/diary/{day}/generate-extractive", dependencies=[Depends(require_auth)])
    def create_extractive(day: str, db: Session = Depends(get_db)) -> dict[str, object]:
        try:
            draft = generate_extractive_draft(db, day)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail="Invalid day") from exc
        return DraftOut.model_validate(draft).model_dump(mode="json")

    @app.post("/api/diary/{day}/generate-ai", dependencies=[Depends(require_auth)])
    def create_ai_diary(
        day: str, dry_run: bool = False, db: Session = Depends(get_db)
    ) -> dict[str, object]:
        try:
            result = generate_ai_diary_draft(db, day, dry_run=dry_run)
        except ValueError as exc:
            raise HTTPException(status_code=422, detail="Invalid day") from exc
        return {
            "draft": DraftOut.model_validate(result.draft).model_dump(mode="json")
            if result.draft
            else None,
            "ledger": {
                "id": result.ledger.id,
                "status": result.ledger.status,
                "provider": result.ledger.provider,
                "bytes_sent": result.ledger.bytes_sent,
                "cost_usd": result.ledger.cost_usd,
            },
            "payload": json.loads(result.payload.as_json()) if dry_run and result.payload else None,
        }

    @app.put("/api/diary/{draft_id}/revision", dependencies=[Depends(require_auth)])
    def revise(draft_id: int, body: RevisionIn, db: Session = Depends(get_db)) -> dict[str, object]:
        try:
            draft = update_revision(
                db,
                draft_id,
                expected_version=body.expected_version,
                body_markdown=body.body_markdown,
                status=body.status,
            )
        except KeyError as exc:
            raise HTTPException(status_code=404, detail="Not found") from exc
        except RuntimeError as exc:
            raise HTTPException(status_code=409, detail="Revision conflict") from exc
        return DraftOut.model_validate(draft).model_dump(mode="json")

    return app


app = create_app()
