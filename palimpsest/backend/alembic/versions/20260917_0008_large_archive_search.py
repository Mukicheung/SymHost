from alembic import op

revision = "20260917_0008"
down_revision = "20260917_0007"
branch_labels = None
depends_on = None


def upgrade():
    op.execute("CREATE EXTENSION IF NOT EXISTS pg_trgm")
    op.drop_index("ix_messages_search_document_fts", table_name="messages")
    op.execute(
        "CREATE INDEX ix_messages_search_document_trgm ON messages "
        "USING gin (search_document gin_trgm_ops)"
    )


def downgrade():
    raise RuntimeError("refuse to restore a tsvector index that rejects archived large messages")
