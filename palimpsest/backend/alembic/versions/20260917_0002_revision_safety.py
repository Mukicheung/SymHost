from alembic import op
from palimpsest.db.models import BrowserSession, DiaryRevision, DiarySelection

revision = "20260917_0002"
down_revision = "20260916_0003"
branch_labels = None
depends_on = None


def upgrade():
    BrowserSession.__table__.create(op.get_bind())
    op.execute(
        "CREATE TABLE diary_selections (day_shanghai varchar(10) PRIMARY KEY, "
        "draft_id bigint NOT NULL REFERENCES diary_drafts(id))"
    )
    DiaryRevision.__table__.create(op.get_bind())
    op.execute("""
        INSERT INTO diary_revisions (draft_id, version, body_markdown, kind, status,
                                     evidence_ids, created_at)
        SELECT id, version, body_markdown, kind, status, evidence_ids, updated_at
        FROM diary_drafts
    """)
    op.execute("""
        INSERT INTO diary_selections (day_shanghai, draft_id)
        SELECT DISTINCT ON (day_shanghai) day_shanghai, id FROM diary_drafts
        WHERE kind <> 'daily_log'
        ORDER BY day_shanghai, (status IN ('edited','approved') OR kind='user_edit') DESC,
                 updated_at DESC, id DESC
    """)
    op.execute("""
        CREATE FUNCTION prevent_revision_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
        BEGIN RAISE EXCEPTION 'diary revisions are immutable'; END; $$
    """)
    op.execute("""
        CREATE TRIGGER immutable_diary_revisions BEFORE UPDATE OR DELETE ON diary_revisions
        FOR EACH ROW EXECUTE FUNCTION prevent_revision_mutation()
    """)


def downgrade():
    BrowserSession.__table__.drop(op.get_bind())
    op.execute("DROP TRIGGER immutable_diary_revisions ON diary_revisions")
    op.execute("DROP FUNCTION prevent_revision_mutation()")
    DiaryRevision.__table__.drop(op.get_bind())
    DiarySelection.__table__.drop(op.get_bind())
