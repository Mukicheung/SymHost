import json
import subprocess

import pytest
from sqlalchemy import select
from test_api_db import seed_messages

from palimpsest.db.models import GenerationLedger, Message, WorkerState
from palimpsest.diary.budget import BudgetExceeded
from palimpsest.diary.claude_cli import ClaudeCliWriter, request_bytes
from palimpsest.diary.service import selected_draft, update_revision
from palimpsest.diary.writer import build_writer_prompt, generate_ai_diary_draft


class _FakeClaude:
    """Stands in for claude.exe: answers with a valid document citing sent evidence."""

    def __init__(self):
        self.prompts = []

    def __call__(self, command, **kwargs):
        prompt = kwargs["input"]
        self.prompts.append(prompt)
        payload = json.loads(prompt.rstrip("\n").splitlines()[-1])
        evidence_id = payload["owner_evidence"][0]["id"]
        document = {
            "body_markdown": "AI 初稿\n\n我想把留白入口打通。",
            "paragraphs": [{"text": "我想把留白入口打通。", "evidence_ids": [evidence_id]}],
        }
        envelope = {
            "type": "result",
            "subtype": "success",
            "is_error": False,
            "num_turns": 1,
            "result": json.dumps(document, ensure_ascii=False),
            "session_id": "fixture",
            "permission_denials": [],
            "usage": {"input_tokens": 1, "output_tokens": 1},
            "modelUsage": {"claude-opus-5-5": {}},
        }
        return subprocess.CompletedProcess(command, 0, json.dumps(envelope), "")


def _writer(tmp_path, runner):
    fake_bin = tmp_path / "claude.exe"
    fake_bin.write_text("#!/bin/sh\n")
    return ClaudeCliWriter(claude_bin=str(fake_bin), temp_root=tmp_path / "writer", runner=runner)


def test_claude_writer_is_budgeted_bounded_and_owner_only(db_session, tmp_path):
    seed_messages(db_session)
    owner = db_session.scalar(select(Message).where(Message.authorship_kind == "primary_user"))
    owner.content_text = owner.content_text + " api_key=sk-test-placeholder-000000"
    tool = db_session.scalar(select(Message).where(Message.speaker_type == "tool"))
    if tool:
        tool.content_text = "TOOL_RAW_MUST_NEVER_LEAVE Process exited with code 0"
    db_session.commit()
    runner = _FakeClaude()
    result = generate_ai_diary_draft(db_session, "2026-09-15", provider=_writer(tmp_path, runner))

    assert result.ledger.status == "generated"
    assert result.ledger.provider == "claude-cli-no-tools"
    assert result.draft.kind == "ai_import"
    assert selected_draft(db_session, "2026-09-15").id == result.draft.id
    prompt = runner.prompts[0]
    assert prompt == build_writer_prompt(result.payload)
    assert "TOOL_RAW_MUST_NEVER_LEAVE" not in prompt
    assert "sk-test-placeholder-000000" not in prompt
    expected = ClaudeCliWriter(claude_bin="unused").request_size(prompt)
    assert result.ledger.bytes_sent == expected <= 48000
    assert result.ledger.payload_sha256 is not None
    assert len(request_bytes(prompt)) < expected
    assert result.ledger.metadata_json["byte_scope"] == "upper_bound_http_request_body"
    assert result.ledger.metadata_json["model"] == "claude-opus-5-5"
    budget = [
        row.value
        for row in db_session.scalars(
            select(WorkerState).where(WorkerState.name.like("writer-budget-day:%"))
        )
    ]
    assert budget and budget[0]["calls"] == 1 and budget[0]["bytes"] == expected


def test_claude_writer_never_overwrites_user_selected_edit(db_session, tmp_path):
    seed_messages(db_session)
    runner = _FakeClaude()
    first = generate_ai_diary_draft(db_session, "2026-09-15", provider=_writer(tmp_path, runner))
    edited = update_revision(
        db_session,
        first.draft.id,
        expected_version=first.draft.version,
        body_markdown="我手动改过的版本。",
        status="edited",
    )
    again = generate_ai_diary_draft(db_session, "2026-09-15", provider=_writer(tmp_path, runner))
    assert len(runner.prompts) == 1
    assert again.ledger.status == "protected_existing_edit"
    assert again.draft.id == edited.id
    assert selected_draft(db_session, "2026-09-15").body_markdown == "我手动改过的版本。"


def test_claude_writer_respects_persistent_budget(db_session, tmp_path, monkeypatch):
    seed_messages(db_session)
    monkeypatch.setenv("PALIMPSEST_WRITER_DAILY_CALLS", "0")
    runner = _FakeClaude()
    with pytest.raises(BudgetExceeded):
        generate_ai_diary_draft(db_session, "2026-09-15", provider=_writer(tmp_path, runner))
    assert runner.prompts == []
    assert db_session.scalar(select(GenerationLedger).where(
        GenerationLedger.provider == "claude-cli-no-tools"
    )) is None
