import pytest

from palimpsest.diary.daily_log import event_state


@pytest.mark.parametrize(
    "text",
    [
        "我决定用这个方案只是举例",
        "我决定采用方案乙，仅作为示例",
        "我决定用这个方案，这只是个例子",
        "我决定用这个方案，这句话是转述",
        "我决定用这个方案，这是一句台词",
        "我决定用这个方案——举个例子而已",
        "我已经完成了这项工作，仅供演示",
        "比如说我决定用这个方案……",
        "举例：我决定用这个方案",
        "例如我已经完成了任务",
        "比方说，我决定用这个方案",
        "我决定用这个方案（假定的情形）",
        "我决定用这个方案，前提是审核通过",
        "我决定用这个方案！等等，先别执行",
        "我决定用这个方案...这只是例句",
        "我决定用这个方案\n这句话是引用",
        "我决定用这个方案，但并非真的决定",
        "我决定用这个方案。准确说还未决定",
        "我已经做完了；其实只是计划",
        "'我决定用这个方案'",
        "‘我决定用这个方案’",
        "「我决定用这个方案」",
        "我决定用这个方案。这是别人的原话",
        "我决定用甲！我决定用乙",
    ],
)
def test_context_scope_blocks_asserted_facts(text):
    assert event_state(text, "primary_user") == "discussed"


@pytest.mark.parametrize(
    "text,expected",
    [
        ("我决定用这个方案", "decided"),
        ("我决定用方案乙。", "decided"),
        ("就这么定，按甲方案推进。", "decided"),
        ("确定采用方案甲", "decided"),
        ("我已经做完了。", "reported_completed"),
        ("我修好了日志页面", "reported_completed"),
    ],
)
def test_direct_assertions_stay_distinct(text, expected):
    assert event_state(text, "primary_user") == expected
