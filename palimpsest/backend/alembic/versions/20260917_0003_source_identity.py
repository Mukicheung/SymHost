import sqlalchemy as sa

from alembic import op

revision = "20260917_0003"
down_revision = "20260917_0002"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column(
        "ingest_cursors",
        sa.Column("completed_line", sa.Integer(), server_default="0", nullable=False),
    )
    op.add_column(
        "raw_events",
        sa.Column("archive_offset", sa.BigInteger(), server_default="0", nullable=False),
    )
    op.add_column("messages", sa.Column("channel_id", sa.String(256)))
    op.add_column("messages", sa.Column("sender_id", sa.String(256)))
    op.execute("UPDATE raw_events SET archive_offset=source_offset")
    op.execute("""
        UPDATE ingest_cursors SET completed_line = COALESCE((
            SELECT max(source_line) FROM raw_events
            WHERE raw_events.source_file_id=ingest_cursors.source_file_id
        ),0)
    """)


def downgrade():
    op.drop_column("messages", "sender_id")
    op.drop_column("messages", "channel_id")
    op.drop_column("raw_events", "archive_offset")
    op.drop_column("ingest_cursors", "completed_line")
