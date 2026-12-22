import pytest

from palimpsest.diary.daily_log import event_state


@pytest.mark.parametrize("text", [
    "我已经在考虑这个方案了。",
    "我还没决定用哪个。",
    "如果失败了，我们应该怎样重试？",
])
def test_tentative_statements_do_not_become_completed_decisions_or_failures(text):
    assert event_state(text, "primary_user") == "discussed"


def test_explicit_self_reported_decision_and_completion_stay_distinct():
    assert event_state("我决定用方案乙。", "primary_user") == "decided"
    assert event_state("我已经做完了。", "primary_user") == "reported_completed"
