from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision = "20260915_0002"
down_revision: str | None = "20260915_0001"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "messages",
        sa.Column(
            "authorship_kind",
            sa.String(length=64),
            nullable=False,
            server_default="unknown",
        ),
    )
    op.create_index("ix_messages_authorship_kind", "messages", ["authorship_kind"])


def downgrade() -> None:
    op.drop_index("ix_messages_authorship_kind", table_name="messages")
    op.drop_column("messages", "authorship_kind")
