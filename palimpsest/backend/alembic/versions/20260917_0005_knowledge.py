import sqlalchemy as sa

from alembic import op

revision = "20260917_0005"
down_revision = "20260917_0004"
branch_labels = None
depends_on = None


def upgrade():
    op.execute("CREATE EXTENSION IF NOT EXISTS vector")
    op.add_column(
        "claims",
        sa.Column("source_evidence_id", sa.BigInteger(), sa.ForeignKey("evidence_items.id")),
    )
    op.create_unique_constraint("uq_claim_source_evidence", "claims", ["source_evidence_id"])
    op.execute("""
        CREATE TABLE evidence_vectors (
            evidence_id bigint PRIMARY KEY REFERENCES evidence_items(id),
            content_sha256 varchar(64) NOT NULL,
            model varchar(256) NOT NULL,
            embedding vector(384) NOT NULL
        )
    """)
    op.execute(
        "CREATE INDEX evidence_vectors_cosine ON evidence_vectors "
        "USING hnsw (embedding vector_cosine_ops)"
    )


def downgrade():
    op.drop_table("evidence_vectors")
    op.drop_constraint("uq_claim_source_evidence", "claims")
    op.drop_column("claims", "source_evidence_id")
