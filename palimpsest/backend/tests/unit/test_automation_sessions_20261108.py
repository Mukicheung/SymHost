from palimpsest.adapters.claude import parse_claude_record

AUTOMATION_DIR = "-private-var-folders-gv-4kmsb5sn6xqc5nzx25x2g0x80000gn-T-danmaku-claude-JvMDME"


def _user_record(text="你是B站资深用户。下面是一个科技数码UP主的视频脚本"):
    return {
        "type": "user",
        "message": {"role": "user", "content": text},
        "userType": "external",
        "isSidechain": False,
        "sessionId": "s1",
        "uuid": "u1",
        "timestamp": "2026-11-04T08:00:00Z",
    }


def _parse(path):
    return parse_claude_record(_user_record(), source_path=path, offset=0, line_number=1)


def test_local_automation_sessions_are_not_owner_evidence():
    for path in (
        f"/Users/alice/.claude/projects/{AUTOMATION_DIR}/4f809830.jsonl",
        "/Users/alice/.claude/projects/-private-var-folders-gv-x-T-comments-claude-wguVka/a.jsonl",
        "/Users/alice/.claude/projects/-private-var-folders-gv-x-T-qwen-claude-accept-qs9K0C/a.jsonl",
        f"/opt/palimpsest/data/sources/remote/workstation/claude/{AUTOMATION_DIR}/a.jsonl",
    ):
        event = _parse(path)
        assert event.authorship_kind == "agent_task_brief"
        assert event.excluded_from_diary is True
        assert event.uncertainty["automation_session"] is True


def test_ordinary_owner_sessions_are_unchanged():
    for path in (
        "/Users/alice/.claude/projects/-Users-alice-projects-comments-tool/a.jsonl",
        "/Users/alice/.claude/projects/-Users-alice/danmaku-claude-notes.jsonl",
        "/Users/alice/.claude/projects/-private-tmp/a.jsonl",
    ):
        event = _parse(path)
        assert event.authorship_kind == "primary_user"
        assert event.excluded_from_diary is False
