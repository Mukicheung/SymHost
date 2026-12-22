import os
from datetime import datetime

from sqlalchemy import text

from palimpsest.core.time import SHANGHAI
from palimpsest.db.models import WorkerState, utcnow


class BudgetExceeded(RuntimeError):
    pass


def reserve_writer_budget(
    session, amount, *, today=None, max_calls=None, max_daily_bytes=None, max_monthly_bytes=None
):
    today = today or datetime.now(SHANGHAI).date().isoformat()
    max_calls = (
        max_calls
        if max_calls is not None
        else int(os.getenv("PALIMPSEST_WRITER_DAILY_CALLS", "12"))
    )
    max_daily_bytes = (
        max_daily_bytes
        if max_daily_bytes is not None
        else int(os.getenv("PALIMPSEST_WRITER_DAILY_BYTES", "576000"))
    )
    max_monthly_bytes = (
        max_monthly_bytes
        if max_monthly_bytes is not None
        else int(os.getenv("PALIMPSEST_WRITER_MONTHLY_BYTES", "8000000"))
    )
    session.execute(text("SELECT pg_advisory_xact_lock(1709202601)"))
    daily = session.get(WorkerState, "writer-budget-day:" + today, populate_existing=True)
    monthly = session.get(WorkerState, "writer-budget-month:" + today[:7], populate_existing=True)
    day_value = daily.value if daily else {"calls": 0, "bytes": 0}
    month_value = monthly.value if monthly else {"calls": 0, "bytes": 0}
    if (
        amount < 0
        or day_value["calls"] >= max_calls
        or day_value["bytes"] + amount > max_daily_bytes
        or month_value["bytes"] + amount > max_monthly_bytes
    ):
        session.rollback()
        raise BudgetExceeded("persistent writer reservation limit reached; backlog retained")
    for row, name, value in [
        (daily, "writer-budget-day:" + today, day_value),
        (monthly, "writer-budget-month:" + today[:7], month_value),
    ]:
        if row is None:
            row = WorkerState(name=name)
            session.add(row)
        row.value = {
            "calls": value["calls"] + 1,
            "bytes": value["bytes"] + amount,
            "scope": "reserved HTTP body bytes; includes uncertain/crashed attempts",
        }
        row.updated_at = utcnow()
    session.commit()
