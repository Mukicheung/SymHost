"""Gemini (Antigravity CLI) no-tools diary writer.

Supports three clean deployment modes without hardcoded host paths:
1. Local CLI mode (default): invokes local `agy` in an isolated temporary directory
   with slash commands disabled, then runs `agy conversations clean -y <cid>`.
2. Local HTTP loopback bridge (`PALIMPSEST_AGY_BRIDGE_URL`, e.g. `http://127.0.0.1:8769/generate`).
3. Optional remote SSH loopback bridge (`PALIMPSEST_GEMINI_SSH_HOST`, format `user@host[:port]`).
"""

from __future__ import annotations

import hashlib
import json
import os
import shlex
import shutil
import subprocess
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

from palimpsest.diary.claude_cli import (
    CLI_REQUEST_OVERHEAD_RESERVE,
    SYSTEM_PROMPT,
    parse_document,
)
from palimpsest.diary.writer import (
    WriterProviderError,
    WriterProviderUnavailable,
    WriterResult,
    sanitize_provider_diagnostics,
)
from palimpsest.ingest.remote import connect_remote, parse_remote_hosts

DEFAULT_GEMINI_MODEL = "gemini-4-carbon-medium"
DEFAULT_GEMINI_TIMEOUT_SECONDS = 300

VERIFIED_FLAGS = [
    "--model gemini-4-carbon-medium",
    "--disable-slash-commands",
    "--output-format json",
    "-p",
    "conversations clean -y",
]


def resolve_agy_bin(env_override: str | None = None) -> str:
    if env_override:
        return env_override
    found = shutil.which("agy")
    if found:
        return found
    candidate = Path.home() / ".local" / "bin" / "agy"
    if candidate.exists():
        return str(candidate)
    return "agy"


def request_bytes(prompt: str, model: str = DEFAULT_GEMINI_MODEL) -> bytes:
    return json.dumps(
        {
            "model": model,
            "system": SYSTEM_PROMPT,
            "messages": [{"role": "user", "content": prompt}],
            "tools": [],
        },
        ensure_ascii=False,
        separators=(",", ":"),
    ).encode()


def _remote_bridge_runner(bridge_url: str, timeout: int) -> str:
    return (
        "import sys, urllib.request\n"
        "data = sys.stdin.buffer.read()\n"
        f"req = urllib.request.Request({bridge_url!r}, data=data, "
        "headers={'Content-Type': 'application/json'}, method='POST')\n"
        f"with urllib.request.urlopen(req, timeout={timeout}) as resp:\n"
        "    sys.stdout.buffer.write(resp.read())\n"
    )


class GeminiCliWriter:
    name = "gemini-cli-no-tools"
    byte_scope = "upper_bound_http_request_body"
    verified_flags = VERIFIED_FLAGS
    request_overhead_bytes = CLI_REQUEST_OVERHEAD_RESERVE + 1024

    def __init__(
        self,
        *,
        max_bytes: int = 48000,
        model: str | None = None,
        agy_bin: str | None = None,
        bridge_url: str | None = None,
        ssh_host: str | None = None,
        timeout_seconds: int = DEFAULT_GEMINI_TIMEOUT_SECONDS,
        runner=None,
    ) -> None:
        self.max_bytes = max_bytes
        self.model = model or os.getenv("PALIMPSEST_GEMINI_MODEL") or DEFAULT_GEMINI_MODEL
        if "claude" in self.model.lower() or "gpt" in self.model.lower():
            raise WriterProviderUnavailable("non-Gemini model pool is forbidden for GeminiCliWriter")
        self.agy_bin = agy_bin or resolve_agy_bin(os.getenv("PALIMPSEST_AGY_BIN"))
        self.bridge_url = (
            bridge_url if bridge_url is not None else os.getenv("PALIMPSEST_AGY_BRIDGE_URL", "").strip()
        )
        self.ssh_host = (
            ssh_host if ssh_host is not None else os.getenv("PALIMPSEST_GEMINI_SSH_HOST", "").strip()
        )
        self.timeout_seconds = timeout_seconds
        self.runner = runner or subprocess.run
        self.sent_bytes = 0
        self.request_sha256 = ""

    def request_bytes(self, prompt: str) -> bytes:
        return request_bytes(prompt, model=self.model)

    def _invoke_local_cli(self, full_prompt: str) -> dict:
        if not Path(self.agy_bin).exists() and not shutil.which(self.agy_bin):
            raise WriterProviderUnavailable("agy executable not found")
        env = os.environ.copy()
        env.setdefault(
            "PATH",
            f"{Path.home() / '.local/bin'}:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
        )
        with tempfile.TemporaryDirectory(prefix="palimpsest-agy-") as td:
            try:
                proc = self.runner(
                    [
                        self.agy_bin,
                        "--model",
                        self.model,
                        "--disable-slash-commands",
                        "--output-format",
                        "json",
                        "-p",
                        full_prompt,
                    ],
                    cwd=td,
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=self.timeout_seconds,
                    check=False,
                )
            except FileNotFoundError as exc:
                raise WriterProviderUnavailable("agy executable not found") from exc
            except subprocess.TimeoutExpired as exc:
                raise WriterProviderUnavailable("agy writer timed out") from exc

            cid = None
            try:
                parsed = json.loads(proc.stdout or "{}")
                cid = parsed.get("conversation_id") or parsed.get("session_id")
            except ValueError:
                cid = None
            if cid:
                try:
                    self.runner(
                        [self.agy_bin, "conversations", "clean", "-y", str(cid)],
                        cwd=td,
                        env=env,
                        capture_output=True,
                        text=True,
                        timeout=20,
                        check=False,
                    )
                except Exception:
                    pass
            return {
                "returncode": proc.returncode,
                "stdout": proc.stdout or "",
                "stderr": (proc.stderr or "")[:2000],
            }

    def _invoke_http_bridge(self, url: str, payload: dict) -> dict:
        req = urllib.request.Request(
            url,
            data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=self.timeout_seconds + 30) as resp:  # noqa: S310
                return json.loads(resp.read().decode("utf-8", errors="replace"))
        except (urllib.error.URLError, ValueError, TimeoutError) as exc:
            raise WriterProviderUnavailable(
                f"agy loopback bridge unavailable: {sanitize_provider_diagnostics(str(exc))}"
            ) from exc

    def _invoke_ssh_bridge(self, payload: dict) -> dict:
        specs = parse_remote_hosts(self.ssh_host)
        if not specs:
            raise WriterProviderUnavailable("invalid PALIMPSEST_GEMINI_SSH_HOST")
        target_url = self.bridge_url or "http://127.0.0.1:8769/generate"
        try:
            client = connect_remote(specs[0])
        except Exception as exc:
            raise WriterProviderUnavailable(
                f"cannot reach remote host for agy writer: {sanitize_provider_diagnostics(str(exc))}"
            ) from exc
        try:
            runner_code = _remote_bridge_runner(target_url, self.timeout_seconds + 30)
            stdin, stdout, stderr = client.exec_command(
                "python3 -c " + shlex.quote(runner_code),
                timeout=self.timeout_seconds + 35,
            )
            stdin.write(json.dumps(payload, ensure_ascii=False))
            stdin.channel.shutdown_write()
            raw_out = stdout.read().decode("utf-8", errors="replace")
            raw_err = stderr.read().decode("utf-8", errors="replace")
        except Exception as exc:
            raise WriterProviderUnavailable(
                f"remote agy execution failed: {sanitize_provider_diagnostics(str(exc))}"
            ) from exc
        finally:
            client.close()
        try:
            return json.loads(raw_out)
        except ValueError as exc:
            raise WriterProviderUnavailable(
                f"invalid bridge response: {sanitize_provider_diagnostics(raw_err or raw_out)}"
            ) from exc

    def generate(self, prompt: str) -> WriterResult:
        if os.getenv("PALIMPSEST_MODEL_PROVIDER_ENABLED", "").lower() != "true":
            raise WriterProviderUnavailable("model provider disabled")
        full_prompt = (
            f"{SYSTEM_PROMPT}\n\n"
            "Do NOT call any tools, do NOT read or edit any files, do NOT run any commands. "
            "Respond directly with ONLY the single valid JSON object matching the schema below.\n\n"
            f"{prompt}"
        )
        body = request_bytes(prompt, model=self.model)
        self.sent_bytes = len(body) + self.request_overhead_bytes
        self.request_sha256 = hashlib.sha256(body).hexdigest()
        if self.sent_bytes > self.max_bytes:
            raise WriterProviderError(
                f"request exceeds max_bytes ({self.sent_bytes} > {self.max_bytes})"
            )

        started = time.monotonic()
        bridge_payload = {
            "agy_bin": self.agy_bin,
            "model": self.model,
            "prompt": full_prompt,
            "timeout": self.timeout_seconds,
        }
        if self.ssh_host:
            wrapper = self._invoke_ssh_bridge(bridge_payload)
        elif self.bridge_url:
            wrapper = self._invoke_http_bridge(self.bridge_url, bridge_payload)
        else:
            wrapper = self._invoke_local_cli(full_prompt)

        duration_ms = int((time.monotonic() - started) * 1000)
        rc = int(wrapper.get("returncode", 1))
        agy_out = str(wrapper.get("stdout") or "")
        agy_err = str(wrapper.get("stderr") or "")
        combined_err = (agy_err + "\n" + agy_out).lower()
        if rc != 0:
            if "quota reached" in combined_err or "rate limit" in combined_err or "429" in combined_err:
                raise WriterProviderUnavailable("gemini quota reached on agy writer")
            raise WriterProviderUnavailable(
                f"agy exited {rc}: {sanitize_provider_diagnostics(agy_err or agy_out)}"
            )

        try:
            envelope = json.loads(agy_out)
        except ValueError as exc:
            raise WriterProviderError("agy returned non-JSON envelope") from exc

        response_text = envelope.get("response") or envelope.get("result") or ""
        if not isinstance(response_text, str) or not response_text.strip():
            raise WriterProviderError("agy returned empty response")

        body_markdown, paragraphs = parse_document(response_text)
        usage = envelope.get("usage") if isinstance(envelope.get("usage"), dict) else {}
        return WriterResult(
            body_markdown=body_markdown,
            paragraphs=paragraphs,
            model=self.model,
            duration_ms=duration_ms,
            cost_usd=None,
            request_id=str(envelope.get("conversation_id") or ""),
            usage={
                "input_tokens": int(usage.get("input_tokens") or 0),
                "output_tokens": int(usage.get("output_tokens") or 0),
                "cache_read_tokens": int(usage.get("cache_read_tokens") or 0),
            },
        )
