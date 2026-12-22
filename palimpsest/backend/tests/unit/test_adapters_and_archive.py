from __future__ import annotations

import json
from pathlib import Path

from palimpsest.adapters.claude import parse_claude_record
from palimpsest.adapters.codex import parse_codex_record
from palimpsest.ingest.archive import JsonlSafeReader, RawArchive
from palimpsest.ingest.inventory import default_sources

FIXTURES = Path(__file__).resolve().parents[1] / "fixtures"


def test_claude_adapter_classifies_human_and_tool_result() -> None:
    rows = [
        json.loads(line) for line in (FIXTURES / "claude_sample.jsonl").read_text().splitlines()
    ]

    human = parse_claude_record(rows[0], source_path="/tmp/claude.jsonl", offset=0, line_number=1)
    toolish = parse_claude_record(
        rows[2], source_path="/tmp/claude.jsonl", offset=200, line_number=3
    )

    assert human is not None
    assert human.actor_role == "user"
    assert human.speaker_type == "human"
    assert human.authorship_kind == "primary_user"
    assert human.excluded_from_diary is False
    assert "留白" in human.content_text
    assert toolish is not None
    assert toolish.speaker_type == "tool"
    assert toolish.authorship_kind == "tool"
    assert toolish.excluded_from_diary is True


def test_claude_adapter_removes_nul_from_normalized_text() -> None:
    event = parse_claude_record(
        {
            "type": "user",
            "timestamp": "2026-09-15T01:20:00.000Z",
            "sessionId": "s1",
            "message": {"role": "user", "content": [{"type": "text", "text": "abc\x00def"}]},
        },
        source_path="/tmp/claude.jsonl",
        offset=0,
        line_number=1,
    )

    assert event is not None
    assert event.content_text == "abcdef"
    assert "\x00" not in event.content_blocks[0]["text"]


def test_codex_adapter_keeps_meta_out_of_diary_and_parses_user_event() -> None:
    rows = [json.loads(line) for line in (FIXTURES / "codex_sample.jsonl").read_text().splitlines()]

    meta = parse_codex_record(rows[0], source_path="/tmp/codex.jsonl", offset=0, line_number=1)
    user = parse_codex_record(rows[1], source_path="/tmp/codex.jsonl", offset=100, line_number=2)

    assert meta is not None
    assert meta.speaker_type == "system"
    assert meta.authorship_kind == "system"
    assert meta.excluded_from_diary is True
    assert user is not None
    assert user.speaker_type == "human"
    assert user.authorship_kind == "uncertain"
    assert user.excluded_from_diary is True
    assert user.event_kind == "event_msg"


def test_codex_adapter_excludes_metabot_instruction_wrappers() -> None:
    event = parse_codex_record(
        {
            "type": "event_msg",
            "timestamp": "2026-09-15T01:20:00.000Z",
            "payload": {
                "role": "user",
                "content": (
                    "按下面的计划把事情真正做完。你有完整的执行权限。\n\n"
                    "【老板的原始需求】\n<<<\n今天看一下留白。\n>>>\n\n"
                    "---\n\n"
                    "## Output Files\n"
                    "When producing output files for the user, copy them to: /tmp/out\n\n"
                    "## MetaBot API\n"
                    'You are running as bot "native" in chat "oc_x".'
                ),
            },
        },
        source_path="/tmp/codex.jsonl",
        offset=0,
        line_number=1,
    )

    assert event is not None
    assert event.speaker_type == "system"
    assert event.authorship_kind == "system"
    assert event.excluded_from_diary is True
    assert "Output Files" not in event.content_text
    assert "MetaBot API" not in event.content_text


def test_jsonl_reader_ignores_partial_trailing_line_and_reports_invalid(tmp_path: Path) -> None:
    path = tmp_path / "stream.jsonl"
    path.write_text('{"ok": 1}\n{"bad": \n{"partial": true', encoding="utf-8")
    reader = JsonlSafeReader(path)

    rows = list(reader.iter_complete_json())

    assert len(rows) == 1
    assert rows[0].line_number == 1
    assert rows[0].next_offset == len(b'{"ok": 1}\n')
    assert len(reader.invalid_rows) == 1


def test_jsonl_reader_quarantines_invalid_utf8_without_crashing(tmp_path: Path) -> None:
    path = tmp_path / "stream.jsonl"
    path.write_bytes(b'{"ok": 1}\n\x98not-json\n{"ok": 2}\n')
    reader = JsonlSafeReader(path)

    rows = list(reader.iter_complete_json())

    assert [row.record for row in rows] == [{"ok": 1}, {"ok": 2}]
    assert len(reader.invalid_rows) == 1


def test_raw_archive_writes_atomic_snapshot_with_restrictive_permissions(tmp_path: Path) -> None:
    archive = RawArchive(root=tmp_path / "archive")
    source = tmp_path / "source.jsonl"
    source.write_text('{"safe": true}\n', encoding="utf-8")

    snapshot = archive.snapshot_file(source, source_name="codex")

    assert snapshot.sha256
    assert snapshot.path.exists()
    assert snapshot.path.stat().st_mode & 0o777 == 0o600
    assert (tmp_path / "archive" / "manifest.json").exists()


def test_default_inventory_uses_real_metabot_metadata_path_not_legacy_logs() -> None:
    specs = {item.name: item for item in default_sources()}

    assert specs["metabot_metadata"].root == Path.home() / ".metabot"
    assert specs["metabot_metadata"].glob == "sessions-*.json"
    assert specs["metabot_metadata"].ingestable is False
    assert specs["metabot_metadata"].coverage_gap == "metadata_only_not_transcript"
    assert all(str(item.root) != str(Path.home() / "metabot/logs") for item in specs.values())
