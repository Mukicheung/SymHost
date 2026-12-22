import json
import subprocess

import pytest

from palimpsest.diary.claude_cli import (
    CLI_REQUEST_OVERHEAD_RESERVE,
    ClaudeCliWriter,
    request_bytes,
)
from palimpsest.diary.writer import (
    WriterProviderError,
    WriterProviderUnavailable,
    default_writer_provider,
)

DOCUMENT = {
    "body_markdown": "AI 初稿\n\n原话。",
    "paragraphs": [{"text": "原话。", "evidence_ids": [1]}],
}


def _envelope(result_text, **overrides):
    envelope = {
        "type": "result",
        "subtype": "success",
        "is_error": False,
        "num_turns": 1,
        "result": result_text,
        "session_id": "fixture-session",
        "permission_denials": [],
        "usage": {"input_tokens": 10, "output_tokens": 5, "service_tier": "standard"},
        "modelUsage": {"claude-opus-5-5": {"inputTokens": 10}},
    }
    envelope.update(overrides)
    return json.dumps(envelope, ensure_ascii=False)


class _Runner:
    def __init__(self, stdout, returncode=0, stderr=""):
        self.stdout, self.returncode, self.stderr = stdout, returncode, stderr
        self.calls = []

    def __call__(self, command, **kwargs):
        self.calls.append((command, kwargs))
        return subprocess.CompletedProcess(command, self.returncode, self.stdout, self.stderr)


def _writer(tmp_path, runner, **kwargs):
    fake_bin = tmp_path / "claude.exe"
    fake_bin.write_text("#!/bin/sh\n")
    return ClaudeCliWriter(
        claude_bin=str(fake_bin), temp_root=tmp_path / "writer", runner=runner, **kwargs
    )


def test_command_disables_every_tool_and_customization(tmp_path, monkeypatch):
    monkeypatch.setenv("ANTHROPIC_BASE_URL", "http://127.0.0.1:8080")
    monkeypatch.setenv("ANTHROPIC_AUTH_TOKEN", "relay-token-must-not-pass")
    writer = _writer(tmp_path, _Runner(_envelope(json.dumps(DOCUMENT))))
    command = writer.build_command()
    assert command[command.index("--tools") + 1] == ""
    assert command[command.index("--setting-sources") + 1] == ""
    assert command[command.index("--model") + 1] == "claude-opus-5-5"
    for flag in (
        "-p",
        "--safe-mode",
        "--strict-mcp-config",
        "--disable-slash-commands",
        "--no-session-persistence",
        "--system-prompt",
    ):
        assert flag in command
    assert "--mcp-config" not in command
    assert "--dangerously-skip-permissions" not in command
    env = writer.subprocess_env()
    assert not any(key.startswith("ANTHROPIC_") for key in env)
    assert env["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] == "1"


def test_generate_sends_prompt_on_stdin_and_records_upper_bound_bytes(tmp_path):
    runner = _Runner(_envelope(json.dumps(DOCUMENT, ensure_ascii=False)))
    writer = _writer(tmp_path, runner)
    result = writer.generate("合成材料")
    command, kwargs = runner.calls[0]
    assert kwargs["input"] == "合成材料"
    assert kwargs["cwd"].startswith(str(tmp_path / "writer"))
    assert kwargs["cwd"].endswith("/empty")
    assert not any(key.startswith("ANTHROPIC_") for key in kwargs["env"])
    assert writer.sent_bytes == len(request_bytes("合成材料")) + CLI_REQUEST_OVERHEAD_RESERVE
    assert writer.sent_bytes == writer.request_size("合成材料")
    assert result.body_markdown == DOCUMENT["body_markdown"]
    assert result.paragraphs == DOCUMENT["paragraphs"]
    assert result.model == "claude-opus-5-5"
    assert result.cost_usd is None
    assert "service_tier" not in result.usage


def test_hard_byte_budget_blocks_before_process_start(tmp_path):
    runner = _Runner(_envelope(json.dumps(DOCUMENT)))
    writer = _writer(tmp_path, runner, max_bytes=CLI_REQUEST_OVERHEAD_RESERVE + 100)
    with pytest.raises(WriterProviderError, match="hard byte budget"):
        writer.generate("很长" * 100)
    assert runner.calls == []
    assert writer.sent_bytes == 0


def test_fenced_json_is_accepted(tmp_path):
    fenced = "```json\n" + json.dumps(DOCUMENT, ensure_ascii=False) + "\n```"
    result = _writer(tmp_path, _Runner(_envelope(fenced))).generate("x")
    assert result.paragraphs == DOCUMENT["paragraphs"]


def test_cli_error_is_unavailable_and_sanitized(tmp_path):
    runner = _Runner(
        _envelope(
            "Not logged in token=sk-live-secret /Users/alice/.claude/x",
            is_error=True,
            api_error_status=401,
        ),
        returncode=1,
    )
    with pytest.raises(WriterProviderUnavailable) as caught:
        _writer(tmp_path, runner).generate("x")
    assert "sk-live-secret" not in str(caught.value)


def test_missing_envelope_is_unavailable(tmp_path):
    runner = _Runner("", returncode=1, stderr="boom")
    with pytest.raises(WriterProviderUnavailable, match="without a result envelope"):
        _writer(tmp_path, runner).generate("x")


def test_tool_activity_is_rejected(tmp_path):
    runner = _Runner(_envelope(json.dumps(DOCUMENT), num_turns=2))
    with pytest.raises(WriterProviderError, match="tool activity"):
        _writer(tmp_path, runner).generate("x")


def test_invalid_document_is_rejected(tmp_path):
    runner = _Runner(_envelope("我不想用 JSON"))
    with pytest.raises(WriterProviderError, match="invalid JSON"):
        _writer(tmp_path, runner).generate("x")


def test_default_provider_is_gemini_with_claude_and_gateway_opt_in(monkeypatch):
    monkeypatch.delenv("PALIMPSEST_WRITER_PROVIDER", raising=False)
    assert default_writer_provider().name == "gemini-cli-no-tools"
    monkeypatch.setenv("PALIMPSEST_WRITER_PROVIDER", "claude-cli")
    assert default_writer_provider().name == "claude-cli-no-tools"
    monkeypatch.setenv("PALIMPSEST_WRITER_PROVIDER", "openai-gateway-legacy")
    assert default_writer_provider().name == "openai-gateway-responses-no-tools"


def test_gemini_writer_rejects_non_gemini_models_and_runs_isolated_cleanup(tmp_path, monkeypatch):
    from palimpsest.diary.gemini_cli import GeminiCliWriter

    with pytest.raises(WriterProviderUnavailable, match="non-Gemini"):
        GeminiCliWriter(model="claude-opus-5-5")

    fake_agy = tmp_path / "agy"
    fake_agy.write_text("#!/bin/sh\n")
    calls = []

    def fake_runner(cmd, **kwargs):
        calls.append((cmd, kwargs))
        if "conversations" in cmd:
            return subprocess.CompletedProcess(cmd, 0, "", "")
        out = json.dumps(
            {
                "conversation_id": "temp-cid-01",
                "response": json.dumps(DOCUMENT, ensure_ascii=False),
                "usage": {"input_tokens": 12, "output_tokens": 6},
            },
            ensure_ascii=False,
        )
        return subprocess.CompletedProcess(cmd, 0, out, "")

    monkeypatch.setenv("PALIMPSEST_MODEL_PROVIDER_ENABLED", "true")
    writer = GeminiCliWriter(agy_bin=str(fake_agy), runner=fake_runner)
    res = writer.generate("合成材料")
    assert res.body_markdown == DOCUMENT["body_markdown"]
    assert len(calls) == 2
    assert "--disable-slash-commands" in calls[0][0]
    assert calls[1][0][-4:] == ["conversations", "clean", "-y", "temp-cid-01"]
