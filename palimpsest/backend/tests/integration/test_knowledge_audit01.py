from sqlalchemy import func, select
from test_api_db import seed_messages

from palimpsest.db.models import Claim, Message, Project, Relationship, Topic
from palimpsest.services.knowledge import answer_question, build_knowledge, period_review


class FixtureEncoder:
    def encode(self, texts, *, query=False):
        return [[1.0, 0.0] + [0.0] * 382 for _ in texts]


def test_graph_review_and_semantic_qa_have_real_citations(db_session):
    seed_messages(db_session)
    result = build_knowledge(db_session, encoder=FixtureEncoder())
    assert result["claims"] >= 1
    for model in [Claim, Project, Topic, Relationship]:
        assert db_session.scalar(select(func.count()).select_from(model)) > 0
    review = period_review(db_session, "2026-09")
    assert review["claims"] and review["claims"][0]["evidence_ids"]
    answer = answer_question(db_session, "留白做了什么？", encoder=FixtureEncoder())
    assert answer["citations"]
    assert answer["retrieval"] == "local_embedding_pgvector"
    repeated = build_knowledge(db_session, encoder=FixtureEncoder())
    assert repeated["claims"] == 0


def test_knowledge_reuses_unchanged_nodes_and_refreshes_changed_observation(
    db_session, monkeypatch
):
    seed_messages(db_session)
    build_knowledge(db_session, encoder=FixtureEncoder())
    original = __import__("jieba.analyse", fromlist=["extract_tags"]).extract_tags

    def forbidden(*args, **kwargs):
        raise AssertionError("unchanged knowledge must not retokenize old history")

    monkeypatch.setattr("jieba.analyse.extract_tags", forbidden)
    assert build_knowledge(db_session, encoder=FixtureEncoder())["embedded"] == 0
    monkeypatch.setattr("jieba.analyse.extract_tags", original)
    message = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    message.content_text = "我决定采用新的记录方案。"
    db_session.commit()
    assert build_knowledge(db_session, encoder=FixtureEncoder())["embedded"] == 1
    claim = db_session.scalar(select(Claim).where(Claim.statement == message.content_text))
    assert claim.state == "decided"


def test_reader_graph_summary_retains_explicit_full_graph_access(db_session, database_url):
    from fastapi.testclient import TestClient

    from palimpsest.api.app import create_app
    from palimpsest.core.config import Settings

    seed_messages(db_session)
    build_knowledge(db_session, encoder=FixtureEncoder())
    client = TestClient(create_app(Settings(database_url=database_url, session_token="fixture")))
    client.headers["X-Palimpsest-Token"] = "fixture"
    summary = client.get("/api/knowledge").json()
    assert summary["relationship_count"] > 0 and "relationships" not in summary
    full = client.get("/api/knowledge?include_relationships=true").json()
    assert len(full["relationships"]) == summary["relationship_count"]


def test_period_review_does_not_load_unused_image_and_search_blobs(db_session):
    from sqlalchemy import event

    seed_messages(db_session)
    build_knowledge(db_session, encoder=FixtureEncoder())
    queries = []

    def record(connection, cursor, statement, parameters, context, executemany):
        queries.append(statement)

    event.listen(db_session.bind, "before_cursor_execute", record)
    try:
        assert period_review(db_session, "2026")["claims"]
    finally:
        event.remove(db_session.bind, "before_cursor_execute", record)
    assert all("messages.content_blocks" not in query for query in queries)
