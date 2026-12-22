#!/usr/bin/env python3
"""
Local loopback bridge (default 127.0.0.1:8769) running inside a desktop GUI session
so Palimpsest's diary writer can invoke the logged-in Antigravity (`agy`) CLI
without exposing any LAN port or polluting desktop conversation history.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HOST = os.environ.get("PALIMPSEST_AGY_BRIDGE_HOST", "127.0.0.1")
PORT = int(os.environ.get("PALIMPSEST_AGY_BRIDGE_PORT", "8769"))
AGY_BIN = (
    os.environ.get("PALIMPSEST_AGY_BIN")
    or shutil.which("agy")
    or str(Path.home() / ".local" / "bin" / "agy")
)
DEFAULT_MODEL = os.environ.get("PALIMPSEST_GEMINI_MODEL", "gemini-4-carbon-medium")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send(self, code: int, payload: dict):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/health":
            self._send(200, {"ok": True, "service": "palimpsest-agy-bridge"})
            return
        self._send(404, {"error": "not_found"})

    def do_POST(self):
        if self.path != "/generate":
            self._send(404, {"error": "not_found"})
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length)
            req = json.loads(raw.decode("utf-8"))
        except Exception as exc:
            self._send(400, {"error": f"bad_json: {exc}"})
            return

        model = str(req.get("model") or DEFAULT_MODEL).strip()
        prompt = str(req.get("prompt") or "")
        timeout = min(max(int(req.get("timeout") or 300), 30), 600)
        agy_bin = str(req.get("agy_bin") or AGY_BIN).strip()

        # Hard safety rail: only allow Gemini models on this bridge
        if not model.lower().startswith("gemini-") or "claude" in model.lower() or "gpt" in model.lower():
            self._send(403, {"error": f"forbidden_model: {model}"})
            return
        if not prompt.strip():
            self._send(400, {"error": "empty_prompt"})
            return

        env = os.environ.copy()
        default_path = f"{Path.home() / '.local/bin'}:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env.setdefault("PATH", default_path)

        with tempfile.TemporaryDirectory(prefix="palimpsest-diary-") as td:
            try:
                proc = subprocess.run(
                    [
                        agy_bin,
                        "--model",
                        model,
                        "--disable-slash-commands",
                        "--output-format",
                        "json",
                        "-p",
                        prompt,
                    ],
                    cwd=td,
                    env=env,
                    capture_output=True,
                    text=True,
                    timeout=timeout,
                    check=False,
                )
            except subprocess.TimeoutExpired:
                self._send(
                    504,
                    {"returncode": 124, "stdout": "", "stderr": "timeout", "cleaned_cid": None},
                )
                return

            cid = None
            try:
                parsed = json.loads(proc.stdout or "{}")
                cid = parsed.get("conversation_id") or parsed.get("session_id")
            except Exception:
                cid = None

            if cid:
                try:
                    subprocess.run(
                        [agy_bin, "conversations", "clean", "-y", str(cid)],
                        cwd=td,
                        env=env,
                        capture_output=True,
                        text=True,
                        timeout=20,
                        check=False,
                    )
                except Exception:
                    pass

            self._send(
                200,
                {
                    "returncode": proc.returncode,
                    "stdout": proc.stdout,
                    "stderr": proc.stderr[:2000],
                    "cleaned_cid": cid,
                },
            )


def main():
    server = ThreadingHTTPServer((HOST, PORT), Handler)
    server.serve_forever()


if __name__ == "__main__":
    main()
