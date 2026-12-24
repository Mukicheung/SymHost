from __future__ import annotations

import os
import re
from collections import Counter
from functools import lru_cache
from pathlib import Path

import jieba.analyse
from sqlalchemy import delete, or_, select, text
from sqlalchemy.orm import Load

from palimpsest.adapters.authorship import (
    NON_OWNER_AUTHORSHIP_KINDS,
    PRIMARY_AUTHORSHIP_KIND,
)
from palimpsest.core.config import PROJECT_ROOT
from palimpsest.db.models import Claim, EvidenceItem, Message, Project, Relationship, Topic
from palimpsest.diary.daily_log import event_state
from palimpsest.diary.service import evidence_for_day
from palimpsest.search.segment import segment_for_search

MODEL_NAME = "intfloat/multilingual-e5-small"
MODEL_REVISION = "614241f622f53c4eeff9890bdc4f31cfecc418b3"
_SNAPSHOT_REL = (
    Path("models--intfloat--multilingual-e5-small")
    / "snapshots"
    / MODEL_REVISION
    / "model.safetensors"
)


def _resolve_model_cache() -> tuple[Path, bool]:
    """Check project cache, HF_HOME, and global ~/.cache/huggingface{/hub} for cached weights."""
    project_cache = PROJECT_ROOT / ".cache" / "huggingface"
    candidates = [project_cache]
    if env_hf := os.getenv("HF_HOME", "").strip():
        env_path = Path(env_hf).expanduser()
        candidates.extend([env_path, env_path / "hub"])
    global_hf = Path.home() / ".cache" / "huggingface"
    candidates.extend([global_hf / "hub", global_hf])

    for cand in candidates:
        try:
            if (cand / _SNAPSHOT_REL).is_file():
                return cand, True
        except OSError:
            continue
    return project_cache, False


class LocalEncoder:
    def __init__(self):
        cache, has_local_weights = _resolve_model_cache()
        os.environ.setdefault("HF_HOME", str(PROJECT_ROOT / ".cache" / "huggingface"))
        os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")
        if proxy := os.getenv("PALIMPSEST_MODEL_DOWNLOAD_PROXY", "").strip():
            os.environ.setdefault("HTTPS_PROXY", proxy)
            os.environ.setdefault("HTTP_PROXY", proxy)
        import torch
        from sentence_transformers import SentenceTransformer

        torch.set_num_threads(4)
        self.model = SentenceTransformer(
            MODEL_NAME,
            revision=MODEL_REVISION,
            cache_folder=str(cache),
            device="cpu",
            trust_remote_code=False,
            local_files_only=has_local_weights,
        )

    def encode(self, texts, *, query=False):
        prefix = "query: " if query else "passage: "
        return self.model.encode(
            [prefix + value for value in texts],
            batch_size=16,
            normalize_embeddings=True,
            show_progress_bar=False,
            convert_to_numpy=True,
        ).tolist()


@lru_cache(maxsize=1)
def local_encoder():
    return LocalEncoder()


def _path_tail_parts(raw: str | None) -> list[str]:
    return [part for part in re.split(r"[\\/]+", raw or "") if part and not re.fullmatch(r"[A-Za-z]:", part)]


def project_name(message: Message) -> str:
    identity = (message.uncertainty or {}).get("source_identity", {})
    cwd = identity.get("cwd")
    if cwd:
        parts = _path_tail_parts(str(cwd))
        return parts[-1] if parts else "个人记录"
    src_parts = _path_tail_parts(message.source_path)
    directory = src_parts[-2] if len(src_parts) >= 2 else ""
    if "-Projects-" in directory or "-projects-" in directory:
        return re.split(r"-[Pp]rojects-", directory)[-1]
    if message.channel_id:
        return "飞书对话"
    return directory if directory and not directory.isdigit() else "个人记录"


def _node(session, model, name):
    existing = session.scalar(select(model).where(model.name == name))
    if existing:
        return existing
    node = model(name=name, provenance_kind="inferred", confidence=0.7)
    session.add(node)
    session.flush()
    return node


def _relate(session, subject_type, subject_id, predicate, object_type, object_id):
    exists = session.scalar(
        select(Relationship.id).where(
            Relationship.subject_type == subject_type,
            Relationship.subject_id == subject_id,
            Relationship.predicate == predicate,
            Relationship.object_type == object_type,
            Relationship.object_id == object_id,
        )
    )
    if exists is None:
        session.add(
            Relationship(
                subject_type=subject_type,
                subject_id=subject_id,
                predicate=predicate,
                object_type=object_type,
                object_id=object_id,
                provenance_kind="inferred",
                confidence=0.7,
            )
        )


def build_knowledge(session, *, encoder=None, skip_embeddings: bool = False) -> dict:
    days = list(
        session.scalars(
            select(Message.day_shanghai)
            .where(
                Message.authorship_kind.is_not(None),
                Message.authorship_kind.not_in(NON_OWNER_AUTHORSHIP_KINDS),
                Message.excluded_from_diary.is_(False),
                Message.day_shanghai.is_not(None),
            )
            .distinct()
            .order_by(Message.day_shanghai)
        )
    )
    created = 0
    embedded = 0
    all_pending: list[EvidenceItem] = []

    # Step 1: Pure local jieba Claim / Project / Topic extraction (never blocked by network or PyTorch)
    for day in days:
        evidence = evidence_for_day(session, day)
        for item in evidence:
            message = session.get(Message, item.message_id)
            claim = session.scalar(select(Claim).where(Claim.source_evidence_id == item.id))
            if claim is not None and claim.invalidated_at is not None:
                continue
            stored = session.execute(
                text("SELECT content_sha256 FROM evidence_vectors WHERE evidence_id=:id"),
                {"id": item.id},
            ).scalar()
            expected_state = event_state(item.excerpt, PRIMARY_AUTHORSHIP_KIND)
            if (
                claim is not None
                and claim.statement == item.excerpt
                and stored == item.content_sha256
                and claim.state == expected_state
            ):
                continue
            if claim is None:
                claim = Claim(
                    statement=item.excerpt,
                    state=expected_state,
                    provenance_kind="observed",
                    confidence=1.0,
                    evidence_ids=[item.id],
                    source_evidence_id=item.id,
                )
                session.add(claim)
                session.flush()
                created += 1
            else:
                claim.statement = item.excerpt
                claim.state = expected_state
                session.execute(
                    delete(Relationship).where(
                        Relationship.object_type == "claim",
                        Relationship.object_id == claim.id,
                        Relationship.provenance_kind == "inferred",
                    )
                )
            project = _node(session, Project, project_name(message))
            _relate(session, "project", project.id, "contains_observation", "claim", claim.id)
            keywords = jieba.analyse.extract_tags(
                item.excerpt[:2048] + item.excerpt[-2048:]
                if len(item.excerpt) > 4096
                else item.excerpt,
                topK=4,
            ) or ["个人记录"]
            for keyword in keywords:
                topic = _node(session, Topic, keyword)
                _relate(session, "topic", topic.id, "contains_observation", "claim", claim.id)
                _relate(session, "project", project.id, "mentions_topic", "topic", topic.id)
            if stored != item.content_sha256:
                all_pending.append(item)
        session.commit()

    # Step 2: Optional local vector embedding with graceful offline/optional-dependency fallback
    embedding_status = "ready"
    embedding_note = None
    if skip_embeddings:
        embedding_status = "deferred"
    elif all_pending:
        active_encoder = encoder
        if active_encoder is None:
            try:
                active_encoder = local_encoder()
            except Exception as exc:
                embedding_status = "skipped_unavailable"
                embedding_note = (
                    f"本地语义向量已跳过（{type(exc).__name__}）；项目与话题词法图谱已构建完成。"
                    "如需本地语义向量，可安装 pip install -e 'backend[semantic]'，"
                    "中国大陆无代理环境可设置 HF_ENDPOINT=https://hf-mirror.com。"
                )
        if active_encoder is not None:
            try:
                for start in range(0, len(all_pending), 16):
                    batch = all_pending[start : start + 16]
                    vectors = active_encoder.encode([item.excerpt for item in batch])
                    for item, vector in zip(batch, vectors, strict=True):
                        session.execute(
                            text("""
                            INSERT INTO evidence_vectors (evidence_id, content_sha256, model, embedding)
                            VALUES (:id, :sha, :model, CAST(:vector AS vector))
                            ON CONFLICT (evidence_id) DO UPDATE SET content_sha256=excluded.content_sha256,
                                model=excluded.model, embedding=excluded.embedding
                        """),
                            {
                                "id": item.id,
                                "sha": item.content_sha256,
                                "model": MODEL_NAME,
                                "vector": str(vector),
                            },
                        )
                        embedded += 1
                    session.commit()
            except Exception as exc:
                session.rollback()
                embedding_status = "skipped_unavailable"
                embedding_note = (
                    f"向量写入已跳过（{type(exc).__name__}）；词法知识图谱不受影响。"
                    "中国大陆网络可设置 HF_ENDPOINT=https://hf-mirror.com。"
                )

    result = {
        "claims": created,
        "embedded": embedded,
        "days": len(days),
        "model": MODEL_NAME,
        "embedding_status": embedding_status,
    }
    if embedding_note:
        result["embedding_note"] = embedding_note
    return result


def _claim_rows(session, period: str | None = None, identifiers: set[int] | None = None):
    query = (
        select(Claim, EvidenceItem, Message)
        .join(EvidenceItem, EvidenceItem.id == Claim.source_evidence_id)
        .join(Message, Message.id == EvidenceItem.message_id)
        .options(
            Load(Message).load_only(
                Message.id,
                Message.source_host,
                Message.session_id,
                Message.source_path,
                Message.channel_id,
                Message.uncertainty,
            )
        )
    )
    query = query.where(
        Message.authorship_kind.in_(OWNER_AUTHORSHIP_KINDS),
        Message.excluded_from_diary.is_(False),
        EvidenceItem.invalidated_at.is_(None),
        Claim.invalidated_at.is_(None),
    )
    if period:
        query = query.where(EvidenceItem.day_shanghai.like(period + "%"))
    if identifiers is not None:
        query = query.where(Claim.id.in_(identifiers))
    return session.execute(query.order_by(Message.timestamp_utc.asc(), Message.id.asc())).all()


def claim_view(claim, evidence, message):
    return {
        "id": claim.id,
        "day": evidence.day_shanghai,
        "statement": claim.statement,
        "state": claim.state,
        "evidence_ids": claim.evidence_ids,
        "message_id": message.id,
        "source_host": message.source_host,
        "session_id": message.session_id,
        "project": project_name(message),
    }


def knowledge_graph(session, *, include_relationships: bool = True):
    valid_claims = set(
        session.scalars(
            select(Claim.id)
            .join(EvidenceItem, EvidenceItem.id == Claim.source_evidence_id)
            .join(Message, Message.id == EvidenceItem.message_id)
            .where(
                Claim.invalidated_at.is_(None),
                EvidenceItem.invalidated_at.is_(None),
                Message.authorship_kind.in_(OWNER_AUTHORSHIP_KINDS),
                Message.excluded_from_diary.is_(False),
            )
        )
    )
    active = [
        item
        for item in session.scalars(select(Relationship))
        if (item.object_type != "claim" or item.object_id in valid_claims)
        and (item.subject_type != "claim" or item.subject_id in valid_claims)
    ]
    project_claims = {}
    topic_claims = {}
    for item in active:
        if item.object_type == "claim" and item.subject_type in {"project", "topic"}:
            groups = project_claims if item.subject_type == "project" else topic_claims
            groups.setdefault(item.subject_id, set()).add(item.object_id)
    active = [
        item
        for item in active
        if not (item.subject_type == "project" and item.object_type == "topic")
        or project_claims.get(item.subject_id, set()).intersection(
            topic_claims.get(item.object_id, set())
        )
    ]
    projects = [
        {"id": item.id, "name": item.name, "provenance": item.provenance_kind}
        for item in session.scalars(
            select(Project).where(Project.id.in_(project_claims)).order_by(Project.name)
        )
    ]
    topics = [
        {"id": item.id, "name": item.name, "provenance": item.provenance_kind}
        for item in session.scalars(
            select(Topic).where(Topic.id.in_(topic_claims)).order_by(Topic.name)
        )
    ]
    relationships = [
        {
            "subject_type": item.subject_type,
            "subject_id": item.subject_id,
            "predicate": item.predicate,
            "object_type": item.object_type,
            "object_id": item.object_id,
        }
        for item in (active if include_relationships else [])
    ]
    return {
        "projects": projects,
        "topics": topics,
        **({"relationships": relationships} if include_relationships else {}),
        "relationship_count": len(active),
        "claim_count": len(valid_claims),
        "vectors": session.execute(
            text(
                "SELECT count(*) FROM evidence_vectors vectors "
                "JOIN evidence_items evidence ON evidence.id=vectors.evidence_id "
                "JOIN messages message ON message.id=evidence.message_id "
                "WHERE evidence.invalidated_at IS NULL "
                "AND message.authorship_kind IS NOT NULL "
                "AND NOT (message.authorship_kind = ANY(:non_owner_kinds)) "
                "AND NOT message.excluded_from_diary"
            ),
            {"non_owner_kinds": sorted(NON_OWNER_AUTHORSHIP_KINDS)},
        ).scalar(),
        "grouping_note": "项目和话题分组是可追溯推断；状态只描述原话，不替用户宣布完成。",
    }


def entity_timeline(session, kind: str, entity_id: int):
    if kind not in {"project", "topic"}:
        raise ValueError("unknown entity kind")
    identifiers = set(
        session.scalars(
            select(Relationship.object_id).where(
                Relationship.subject_type == kind,
                Relationship.subject_id == entity_id,
                Relationship.object_type == "claim",
            )
        )
    )
    claims = [claim_view(*row) for row in _claim_rows(session, identifiers=identifiers)]
    return {
        "kind": kind,
        "id": entity_id,
        "claims": claims,
        "windows": len({(item["source_host"], item["session_id"]) for item in claims}),
    }


def period_review(session, period: str):
    if not re.fullmatch(r"\d{4}(?:-(?:0[1-9]|1[0-2]))?", period):
        raise ValueError("period must be YYYY or YYYY-MM")
    claims = [claim_view(*row) for row in _claim_rows(session, period)]
    days = sorted({item["day"] for item in claims})
    return {
        "period": period,
        "kind": "year" if len(period) == 4 else "month",
        "days": days,
        "state_counts": dict(Counter(item["state"] for item in claims)),
        "project_counts": dict(Counter(item["project"] for item in claims)),
        "claims": claims,
        "coverage_note": "只回顾有档案的日期；没有记录不等于没有发生。所有条目均为用户原话。",
    }


def _lexical_answer_question(session, question: str) -> dict:
    raw_q = question.strip()
    terms = [t for t in segment_for_search(raw_q) if len(t.strip()) >= 2]
    if not terms:
        terms = [raw_q]
    filters = [EvidenceItem.excerpt.ilike(f"%{raw_q}%")]
    filters.extend(EvidenceItem.excerpt.ilike(f"%{term}%") for term in terms[:12])
    rows = session.execute(
        select(EvidenceItem.id, EvidenceItem.excerpt, Message.id, EvidenceItem.day_shanghai)
        .join(Message, Message.id == EvidenceItem.message_id)
        .where(
            Message.authorship_kind.is_not(None),
            Message.authorship_kind.not_in(NON_OWNER_AUTHORSHIP_KINDS),
            Message.excluded_from_diary.is_(False),
            EvidenceItem.invalidated_at.is_(None),
            or_(*filters),
        )
        .order_by(EvidenceItem.day_shanghai.desc(), EvidenceItem.id.desc())
        .limit(48)
    ).all()

    scored = []
    q_low = raw_q.lower()
    for ev_id, excerpt, msg_id, day in rows:
        ex_low = (excerpt or "").lower()
        hits = sum(1 for t in terms if t.lower() in ex_low)
        if q_low in ex_low:
            hits += len(terms) + 1
        score = round(min(0.99, hits / max(1, len(terms))), 3)
        scored.append((score, day or "", ev_id, excerpt, msg_id))

    scored.sort(key=lambda item: (item[0], item[1], item[2]), reverse=True)
    citations = [
        {
            "evidence_id": ev_id,
            "text": excerpt,
            "message_id": msg_id,
            "day": day,
            "score": score,
        }
        for score, day, ev_id, excerpt, msg_id in scored[:8]
    ]
    paragraphs = [
        f"{item['day']} 的原话"
        + ("节选" if len(item["text"]) > 300 else "")
        + f"：“{item['text'][:300]}”[^{item['evidence_id']}]"
        for item in citations
    ]
    return {
        "question": question,
        "answer": "\n\n".join(paragraphs) if citations else "现有档案不足以回答这个问题。",
        "citations": citations,
        "retrieval": "lexical_fallback",
        "model": "postgresql_jieba_lexical",
        "answer_kind": "有出处的原话回答（本地词法检索模式）；不把检索相关性当作事实推断",
    }


def answer_question(session, question: str, *, encoder=None):
    if not question.strip() or len(question) > 2000:
        raise ValueError("question must contain 1–2000 characters")
    try:
        has_vectors = bool(
            session.execute(text("SELECT EXISTS (SELECT 1 FROM evidence_vectors LIMIT 1)")).scalar()
        )
        if not has_vectors and encoder is None:
            return _lexical_answer_question(session, question)
        active_encoder = encoder or local_encoder()
        vector = active_encoder.encode([question], query=True)[0]
        rows = session.execute(
            text("""
            SELECT evidence.id, evidence.excerpt, message.id, evidence.day_shanghai,
                   1 - (vectors.embedding <=> CAST(:vector AS vector)) AS score
            FROM evidence_vectors vectors
            JOIN evidence_items evidence ON evidence.id=vectors.evidence_id
            JOIN messages message ON message.id=evidence.message_id
            WHERE message.authorship_kind IS NOT NULL
              AND NOT (message.authorship_kind = ANY(:non_owner_kinds))
              AND NOT message.excluded_from_diary
              AND evidence.invalidated_at IS NULL
            ORDER BY vectors.embedding <=> CAST(:vector AS vector) LIMIT 8
        """),
            {"vector": str(vector), "non_owner_kinds": sorted(NON_OWNER_AUTHORSHIP_KINDS)},
        ).all()
    except Exception:
        session.rollback()
        return _lexical_answer_question(session, question)

    citations = [
        {
            "evidence_id": row[0],
            "text": row[1],
            "message_id": row[2],
            "day": row[3],
            "score": row[4],
        }
        for row in rows
        if row[4] >= 0.78
    ]
    paragraphs = [
        f"{item['day']} 的原话"
        + ("节选" if len(item["text"]) > 300 else "")
        + f"：“{item['text'][:300]}”[^{item['evidence_id']}]"
        for item in citations
    ]
    return {
        "question": question,
        "answer": "\n\n".join(paragraphs) if citations else "现有档案不足以回答这个问题。",
        "citations": citations,
        "retrieval": "local_embedding_pgvector",
        "model": MODEL_NAME,
        "answer_kind": "有出处的原话回答；不把检索相关性当作事实推断",
    }
