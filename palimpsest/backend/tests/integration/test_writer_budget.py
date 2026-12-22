import pytest

from palimpsest.diary.budget import BudgetExceeded, reserve_writer_budget


def test_budget_is_persistent_and_reserves_crashed_requests(db_session):
    limits = {"max_calls": 2, "max_daily_bytes": 500, "max_monthly_bytes": 600}
    reserve_writer_budget(db_session, 250, today="2026-09-17", **limits)
    db_session.expire_all()
    reserve_writer_budget(db_session, 250, today="2026-09-17", **limits)
    with pytest.raises(BudgetExceeded):
        reserve_writer_budget(db_session, 1, today="2026-09-17", **limits)
    with pytest.raises(BudgetExceeded):
        reserve_writer_budget(db_session, 101, today="2026-09-18", **limits)
    reserve_writer_budget(db_session, 100, today="2026-09-18", **limits)
