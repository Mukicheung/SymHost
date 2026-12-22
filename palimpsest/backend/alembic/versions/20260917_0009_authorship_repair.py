import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects.postgresql import JSONB

revision = "20260917_0009"
down_revision = "20260917_0008"
branch_labels = None
depends_on = None


def upgrade():
    for table in ["evidence_items", "claims"]:
        op.add_column(table, sa.Column("invalidated_at", sa.DateTime(timezone=True)))
    op.create_table(
        "provenance_repairs",
        sa.Column("id", sa.BigInteger, primary_key=True),
        sa.Column("entity_type", sa.String(64), nullable=False),
        sa.Column("entity_id", sa.BigInteger, nullable=False),
        sa.Column("rule_version", sa.String(128), nullable=False),
        sa.Column("reason", sa.Text, nullable=False),
        sa.Column("before_json", JSONB, nullable=False),
        sa.Column("after_json", JSONB, nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.UniqueConstraint(
            "entity_type", "entity_id", "rule_version", name="uq_provenance_repair"
        ),
    )


def downgrade():
    raise RuntimeError("authorship repair history must not be dropped")
