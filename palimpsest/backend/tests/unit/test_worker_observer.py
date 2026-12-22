from datetime import datetime

from palimpsest.workers.observer import cross_day_eligible


def test_natural_cross_day_requires_real_later_midnight_and_generated_prior_day():
    started = datetime.fromisoformat("2026-09-17T03:00:00+08:00")
    same_day = datetime.fromisoformat("2026-09-17T04:00:00+08:00")
    next_day = datetime.fromisoformat("2026-09-18T00:04:00+08:00")
    assert not cross_day_eligible(started, same_day, "2026-09-16", same_day)
    assert not cross_day_eligible(started, next_day, "2026-09-16", next_day)
    assert not cross_day_eligible(started, next_day, "2026-09-17", same_day)
    assert cross_day_eligible(started, next_day, "2026-09-17", next_day)
