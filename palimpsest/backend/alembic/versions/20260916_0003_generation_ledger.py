from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision = "20260916_0003"
down_revision: str | None = "20260915_0002"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "generation_ledger",
        sa.Column("id", sa.BigInteger(), autoincrement=True, nullable=False),
        sa.Column("day_shanghai", sa.String(length=10), nullable=False),
        sa.Column("provider", sa.String(length=128), nullable=False),
        sa.Column("status", sa.String(length=64), nullable=False),
        sa.Column("bytes_sent", sa.BigInteger(), nullable=False, server_default="0"),
        sa.Column("payload_sha256", sa.String(length=64), nullable=True),
        sa.Column("duration_ms", sa.Integer(), nullable=True),
        sa.Column("cost_usd", sa.Float(), nullable=True),
        sa.Column("draft_id", sa.BigInteger(), nullable=True),
        sa.Column("error", sa.Text(), nullable=True),
        sa.Column("metadata_json", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["draft_id"], ["diary_drafts.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_generation_ledger_day_shanghai", "generation_ledger", ["day_shanghai"])
    op.create_index("ix_generation_ledger_payload_sha256", "generation_ledger", ["payload_sha256"])
    op.create_index("ix_generation_ledger_provider", "generation_ledger", ["provider"])
    op.create_index("ix_generation_ledger_status", "generation_ledger", ["status"])


def downgrade() -> None:
    op.drop_index("ix_generation_ledger_status", table_name="generation_ledger")
    op.drop_index("ix_generation_ledger_provider", table_name="generation_ledger")
    op.drop_index("ix_generation_ledger_payload_sha256", table_name="generation_ledger")
    op.drop_index("ix_generation_ledger_day_shanghai", table_name="generation_ledger")
    op.drop_table("generation_ledger")
