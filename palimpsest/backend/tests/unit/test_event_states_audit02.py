import pytest

from palimpsest.diary.daily_log import event_state


@pytest.mark.parametrize(
    "text",
    [
        "我不决定用这个方案",
        "我不同意就这么定",
        "他说我决定采用这个方案。",
        "假设我决定采用这个方案呢？",
        "暂时未定，我决定用哪个还要想想。",
        "我决定用甲。等等，还没定，先不要执行。",
        "我已经完成了。其实还没有做完。",
        "如果我已经完成了，就可以休息。",
        "我不觉得已经完成了。",
        "我决定用甲，但也许还会改变。",
        "他问：我已经完成了吗？",
        "我决定用甲。我决定用乙。",
        "项目组提到我决定用甲",
        "我已经完成了一部分",
    ],
)
def test_negation_reported_hypothetical_uncertain_and_conflicting_are_discussed(text):
    assert event_state(text, "primary_user") == "discussed"


@pytest.mark.parametrize("text", ["Process exited with code 0", "Exit code: 1"])
def test_tool_text_cannot_attest_its_own_execution(text):
    assert event_state(text, "tool") == "observed"
