from __future__ import annotations

from palimpsest.adapters.claude import parse_claude_record
from palimpsest.adapters.codex import parse_codex_record


def _codex(content: object, *, role: str = "user", event_type: str = "event_msg"):
    return parse_codex_record(
        {
            "type": event_type,
            "timestamp": "2026-09-15T02:00:00.000Z",
            "payload": {"role": role, "content": content, "session_id": "s1"},
            "ordinal": 1,
        },
        source_path="/Users/alice/.codex/sessions/2026/09/15/rollout.jsonl",
        offset=0,
        line_number=1,
    )


def test_codex_task_prompt_is_not_owner_even_when_transport_role_is_user() -> None:
    event = _codex("Read FIX-ROUND-2.md and fix the findings with TDD.")

    assert event is not None
    assert event.actor_role == "user"
    assert event.speaker_type == "human"
    assert event.authorship_kind == "uncertain"
    assert event.excluded_from_diary is True
    assert event.uncertainty["authorship_uncertain"] is True


def test_bridge_timestamped_owner_text_is_kept_without_wrapper() -> None:
    event = _codex("[当前时间：2026-09-15 18:07 周二（Asia/Shanghai）]\n\n为什么还会给我发图啊？")

    assert event is not None
    assert event.authorship_kind == "primary_user"
    assert event.speaker_type == "human"
    assert event.excluded_from_diary is False
    assert event.content_text == "为什么还会给我发图啊？"


def test_plan_template_and_instruction_echoes_are_excluded() -> None:
    template = _codex(
        "【本轮需求】（忽略之前对话里的旧任务，只针对这一条规划）\n"
        "<<<\n[当前时间：2026-09-15 18:07 周二（Asia/Shanghai）]\n\n"
        "在 /tmp 建一个健康检查脚本\n>>>\n\n"
        "按下面的格式输出计划，全文控制在 500 字以内：\n## 目标\n一句话说清。"
    )
    agents = _codex(
        "# AGENTS.md instructions for /Users/alice\n\n<INSTRUCTIONS>\nDo things.\n</INSTRUCTIONS>"
    )

    assert template is not None
    assert template.authorship_kind == "agent_task_brief"
    assert template.excluded_from_diary is True
    assert agents is not None
    assert agents.authorship_kind == "instruction_echo"
    assert agents.excluded_from_diary is True


def test_context_restore_hook_constraints_and_tool_results_are_excluded() -> None:
    continued = _codex(
        "This session is being continued from a previous conversation that ran out of context.\n\n"
        "Summary:\nPlease continue the conversation from where we left it off."
    )
    hook = _codex(
        '{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit",'
        '"additionalContext":"执行约束：先判断用户是在聊天还是执行请求。"}}'
    )
    tool = _codex([{"type": "tool_result", "content": "tool output"}], role="user")

    assert continued is not None
    assert continued.authorship_kind == "context_restore"
    assert continued.excluded_from_diary is True
    assert hook is not None
    assert hook.authorship_kind == "hook_constraint"
    assert hook.excluded_from_diary is True
    assert tool is not None
    assert tool.authorship_kind == "tool"
    assert tool.excluded_from_diary is True


def test_no_visible_output_replay_notice_is_excluded() -> None:
    event = _codex(
        "[Your previous response had no visible output. "
        "Please continue and produce a user-visible response.]"
    )

    assert event is not None
    assert event.authorship_kind == "context_restore"
    assert event.excluded_from_diary is True


def test_claude_agent_file_user_message_is_not_owner() -> None:
    event = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:20:00.000Z",
            "sessionId": "s1",
            "message": {"role": "user", "content": [{"type": "text", "text": "修复这个模块。"}]},
        },
        source_path="/Users/alice/.claude/projects/foo/agent-a0b606b200e4c87e9.jsonl",
        offset=0,
        line_number=1,
    )

    assert event is not None
    assert event.authorship_kind == "agent_task_brief"
    assert event.excluded_from_diary is True


def test_scheduled_task_books_and_interruptions_are_not_owner() -> None:
    scheduled = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:20:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            "跑 /opt/homebrew/bin/python3 ~/.claude/skills/finance-daily/"
                            "scripts/day_card.py --mode morning -o /tmp/fin-morning.png，"
                            "把 /tmp/fin-morning.png 复制到当前 outputs 目录发给老板。"
                            "只发图，不要写任何文字总结。"
                        ),
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=0,
        line_number=1,
    )
    interrupted = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:21:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [{"type": "text", "text": "[Request interrupted by user]"}],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=100,
        line_number=2,
    )

    assert scheduled is not None
    assert scheduled.authorship_kind == "agent_task_brief"
    assert scheduled.excluded_from_diary is True
    assert interrupted is not None
    assert interrupted.authorship_kind == "context_restore"
    assert interrupted.excluded_from_diary is True


def test_cookie_ledger_task_and_skill_instruction_dump_are_not_owner() -> None:
    cookie_task = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:20:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            "Cookie 账本夜间整理（老板 2026-09-06 主动要的）。"
                            "全程用 ~/bin/cookie。步骤：(1) 先 ~/bin/cookie backup 冷备份。"
                            "App 开着 → 今晚只做只读体检，任何写入都不做，汇报里注明。"
                        ),
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=0,
        line_number=1,
    )
    skill_dump = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:21:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [{"type": "text", "text": "Base directory for this skill: /tmp/skill"}],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=100,
        line_number=2,
    )

    assert cookie_task is not None
    assert cookie_task.authorship_kind == "agent_task_brief"
    assert cookie_task.excluded_from_diary is True
    assert skill_dump is not None
    assert skill_dump.authorship_kind == "instruction_echo"
    assert skill_dump.excluded_from_diary is True


def test_task_notifications_and_command_tags_are_not_owner() -> None:
    task_notification = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:20:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            "<task-notification>\n"
                            "<task-id>abc</task-id>\n"
                            "<status>completed</status>\n"
                            "<summary>Agent finished</summary>\n"
                            "</task-notification>"
                        ),
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=0,
        line_number=1,
    )
    command_tag = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:21:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            "<command-name>/compact</command-name>\n"
                            "<command-message>compact</command-message>"
                        ),
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=100,
        line_number=2,
    )

    assert task_notification is not None
    assert task_notification.authorship_kind == "system"
    assert task_notification.excluded_from_diary is True
    assert command_tag is not None
    assert command_tag.authorship_kind == "system"
    assert command_tag.excluded_from_diary is True


def test_local_command_outputs_and_scheduled_reminders_are_not_owner() -> None:
    local_stdout = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:20:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": "<local-command-stdout>Compacted </local-command-stdout>",
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=0,
        line_number=1,
    )
    scheduled_reminder = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:21:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            "电台跟进提醒：读取 ~/.claude/skills/walkie-digest/state.json，"
                            "如果 reminder_active=true 且 skip_today=false，发飞书消息问老板。"
                        ),
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=100,
        line_number=2,
    )
    image_read_wrapper = parse_claude_record(
        {
            "type": "user",
            "userType": "external",
            "isSidechain": False,
            "timestamp": "2026-09-15T01:22:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            "<p>如何评价</p>\n"
                            "[Image saved at: /tmp/image.png]\n"
                            "Please use the Read tool to analyze all the above files."
                        ),
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=200,
        line_number=3,
    )

    assert local_stdout is not None
    assert local_stdout.authorship_kind == "system"
    assert local_stdout.excluded_from_diary is True
    assert scheduled_reminder is not None
    assert scheduled_reminder.authorship_kind == "agent_task_brief"
    assert scheduled_reminder.excluded_from_diary is True
    assert image_read_wrapper is not None
    assert image_read_wrapper.authorship_kind == "primary_user"
    assert "如何评价" in image_read_wrapper.content_text
    assert image_read_wrapper.excluded_from_diary is False


def test_file_attachment_tool_prompt_is_stripped_but_user_request_remains_owner() -> None:
    event = parse_claude_record(
        {
            "type": "user",
            "userType": "external",
            "isSidechain": False,
            "timestamp": "2026-09-15T01:22:00.000Z",
            "sessionId": "s1",
            "message": {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": (
                            "请分析这个文件\n\n"
                            "[File saved at: /tmp/brief.pdf]\n"
                            "Please use the Read tool (for text/code files, images, PDFs) "
                            "or Bash tool (for other formats) to read and analyze it."
                        ),
                    }
                ],
            },
        },
        source_path="/Users/alice/.claude/projects/-Users-alice/session.jsonl",
        offset=300,
        line_number=4,
    )

    assert event is not None
    assert event.authorship_kind == "primary_user"
    assert event.excluded_from_diary is False
    assert event.content_text == "请分析这个文件"
