import pytest

from palimpsest.adapters.claude import parse_claude_record


def parse_record(**overrides):
    record = {
        "type": "user",
        "sessionId": "owner-session",
        "uuid": "message-uuid",
        "isSidechain": False,
        "userType": "external",
        "timestamp": "2026-09-15T01:00:00Z",
        "message": {"role": "user", "content": "好，再看看"},
        **overrides,
    }
    return parse_claude_record(
        record, source_path="/archive/session.jsonl", offset=0, line_number=1
    )


@pytest.mark.parametrize(
    "content",
    [
        "你是执行代理，请完成分配的任务",
        "好，再看看",
        "[当前时间：2026-09-15 09:00] 好，再看看",
    ],
)
def test_meta_is_never_owner_even_with_natural_text_or_timestamp(content):
    event = parse_record(isMeta=True, message={"role": "user", "content": content})
    assert event.authorship_kind == "system"
    assert event.excluded_from_diary
    assert event.uncertainty["source_identity"]["isMeta"] is True
    assert event.uncertainty["authorship_rule_version"]


def test_sidechain_and_cross_session_never_become_owner():
    event = parse_record(isSidechain=True, sessionId="other-session", agentId="worker")
    assert event.authorship_kind == "agent_task_brief"
    assert event.excluded_from_diary
    assert event.uncertainty["source_identity"]["sessionId"] == "other-session"


@pytest.mark.parametrize(
    "content",
    [
        "好",
        [
            {"type": "text", "text": "看看这张图"},
            {"type": "image", "source": {"type": "base64", "data": "fixture"}},
        ],
    ],
)
def test_explicit_external_primary_user_stays_owner(content):
    event = parse_record(message={"role": "user", "content": content})
    assert event.authorship_kind == "primary_user"
    assert not event.excluded_from_diary


@pytest.mark.parametrize(
    "overrides",
    [
        {"userType": None, "isSidechain": None},
        {"isMeta": "false"},
        {"userType": "internal"},
        {"isSidechain": None},
    ],
)
def test_unverifiable_identity_is_uncertain_with_reason(overrides):
    event = parse_record(**overrides)
    assert event.authorship_kind == "uncertain"
    assert event.excluded_from_diary
    assert event.uncertainty["reason"]
