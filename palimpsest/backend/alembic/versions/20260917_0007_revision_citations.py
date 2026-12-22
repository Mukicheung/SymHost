import sqlalchemy as sa

from alembic import op

revision = "20260917_0007"
down_revision = "20260917_0006"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "paragraph_evidence",
        sa.Column("revision_id", sa.BigInteger(), sa.ForeignKey("diary_revisions.id")),
    )
    op.execute("""
        UPDATE paragraph_evidence mapping SET revision_id=revision.id
        FROM diary_revisions revision WHERE revision.draft_id=mapping.draft_id
        AND revision.version=1
    """)
    op.alter_column("paragraph_evidence", "revision_id", nullable=False)
    op.drop_constraint("uq_para_evidence", "paragraph_evidence")
    op.create_unique_constraint(
        "uq_para_evidence", "paragraph_evidence", ["revision_id", "paragraph_index", "evidence_id"]
    )


def downgrade():
    op.drop_constraint("uq_para_evidence", "paragraph_evidence")
    op.drop_column("paragraph_evidence", "revision_id")
    op.create_unique_constraint(
        "uq_para_evidence", "paragraph_evidence", ["draft_id", "paragraph_index", "evidence_id"]
    )
