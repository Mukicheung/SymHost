from alembic import op
from palimpsest.db.models import JobDependency, WorkerState

revision = "20260917_0004"
down_revision = "20260917_0003"
branch_labels = None
depends_on = None


def upgrade():
    JobDependency.__table__.create(op.get_bind())
    WorkerState.__table__.create(op.get_bind())


def downgrade():
    WorkerState.__table__.drop(op.get_bind())
    JobDependency.__table__.drop(op.get_bind())
