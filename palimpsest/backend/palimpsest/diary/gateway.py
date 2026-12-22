from __future__ import annotations

import hashlib
import json
import os
import time
from pathlib import Path

import httpx
import psycopg
import yaml

from palimpsest.diary.writer import WriterProviderError, WriterProviderUnavailable, WriterResult


def request_bytes(prompt: str, model: str = "gpt-6") -> bytes:
    return json.dumps(
        {
            "model": model,
            "input": prompt,
            "tools": [],
            "tool_choice": "none",
            "store": False,
            "max_output_tokens": 8000,
        },
        ensure_ascii=False,
        separators=(",", ":"),
    ).encode()


def gateway_credentials() -> tuple[str, str]:
    default_cfg = str(Path.home() / ".config" / "palimpsest" / "gateway.yaml")
    config_path = Path(os.environ.get("PALIMPSEST_GATEWAY_DB_CONFIG", default_cfg)).expanduser()
    key_name = os.environ.get("PALIMPSEST_GATEWAY_KEY_NAME", "palimpsest-writer")
    gateway_base = os.environ.get("PALIMPSEST_GATEWAY_BASE_URL", "http://127.0.0.1:8080/v1")
    config = yaml.safe_load(config_path.read_text(encoding="utf-8"))["database"]
    with psycopg.connect(
        host=config.get("host", "127.0.0.1"),
        port=config.get("port", 5432),
        user=config["user"],
        password=config["password"],
        dbname=config["dbname"],
        connect_timeout=10,
    ) as connection:
        connection.execute("SET TRANSACTION READ ONLY")
        record = connection.execute(
            """
            SELECT api_keys.key FROM api_keys JOIN groups ON groups.id=api_keys.group_id
            WHERE api_keys.name=%s AND api_keys.status='active'
              AND api_keys.deleted_at IS NULL AND groups.name='openai-default'
              AND groups.platform='openai' AND groups.deleted_at IS NULL
              AND groups.status='active'
              AND (api_keys.expires_at IS NULL OR api_keys.expires_at > now())
            """,
            (key_name,),
        ).fetchone()
    if not record:
        raise WriterProviderUnavailable("dedicated OpenAI gateway credential unavailable")
    return gateway_base, record[0]


class GatewayWriter:
    name = "openai-gateway-responses-no-tools"

    def __init__(self, *, max_bytes: int = 48000, transport=None, credentials=None):
        self.max_bytes = max_bytes
        self.transport = transport
        self.credentials = credentials or gateway_credentials
        self.sent_bytes = 0
        self.request_sha256 = None

    def generate(self, prompt: str) -> WriterResult:
        body = request_bytes(prompt)
        if len(body) > self.max_bytes:
            raise WriterProviderError("final HTTP request exceeds hard byte budget")
        try:
            base, key = self.credentials()
        except Exception as exc:
            raise WriterProviderUnavailable(
                f"credential resolution failed: {type(exc).__name__}"
            ) from exc
        started = time.monotonic()
        try:
            with httpx.Client(transport=self.transport, timeout=300, trust_env=False) as client:
                self.sent_bytes = len(body)
                self.request_sha256 = hashlib.sha256(body).hexdigest()
                response = client.post(
                    base + "/responses",
                    content=body,
                    headers={"Authorization": "Bearer " + key, "Content-Type": "application/json"},
                )
        except httpx.HTTPError as exc:
            raise WriterProviderUnavailable(f"gateway transport {type(exc).__name__}") from exc
        if response.status_code != 200:
            raise WriterProviderUnavailable(f"gateway HTTP {response.status_code}")
        payload = response.json()
        if payload.get("status") != "completed":
            raise WriterProviderError("gateway response not completed")
        output = payload.get("output", [])
        if any(item.get("type") not in {"message", "reasoning"} for item in output):
            raise WriterProviderError("unexpected tool output from no-tools writer")
        value = "".join(
            content.get("text", "")
            for item in output
            for content in item.get("content", [])
            if content.get("type") == "output_text"
        )
        value = value.strip()
        if value.startswith("```json") and value.endswith("```"):
            value = value[7:-3].strip()
        try:
            document = json.loads(value)
            body_markdown = document["body_markdown"]
            paragraphs = document["paragraphs"]
        except (ValueError, KeyError, TypeError) as exc:
            raise WriterProviderError("writer returned invalid JSON document") from exc
        return WriterResult(
            body_markdown,
            paragraphs,
            int((time.monotonic() - started) * 1000),
            None,
            usage=payload.get("usage", {}),
            model=payload.get("model"),
            request_id=payload.get("id"),
        )
