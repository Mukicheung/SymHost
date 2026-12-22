import sqlalchemy as sa

from alembic import op

revision = "20260917_0006"
down_revision = "20260917_0005"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "diary_selections",
        sa.Column("revision_id", sa.BigInteger(), sa.ForeignKey("diary_revisions.id")),
    )
    op.execute("""
        UPDATE diary_selections selection SET revision_id=revision.id FROM diary_revisions revision,
            diary_drafts draft WHERE revision.draft_id=selection.draft_id
            AND draft.id=selection.draft_id AND revision.version=draft.version
    """)


def downgrade():
    op.drop_column("diary_selections", "revision_id")
