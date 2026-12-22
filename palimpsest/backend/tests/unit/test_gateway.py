import json

import httpx
import pytest

from palimpsest.diary.gateway import GatewayWriter, request_bytes
from palimpsest.diary.writer import WriterProviderError


def test_wire_request_is_no_tools_and_ledger_size_is_exact():
    captured = []

    def handler(request):
        captured.append(request.content)
        return httpx.Response(
            200,
            json={
                "status": "completed",
                "model": "gpt-6",
                "id": "fixture",
                "output": [
                    {
                        "type": "message",
                        "content": [
                            {
                                "type": "output_text",
                                "text": json.dumps(
                                    {
                                        "body_markdown": "AI 初稿\n\n原话。",
                                        "paragraphs": [{"text": "原话。", "evidence_ids": [1]}],
                                    }
                                ),
                            }
                        ],
                    }
                ],
            },
        )

    provider = GatewayWriter(
        transport=httpx.MockTransport(handler),
        credentials=lambda: ("https://fixture.invalid/v1", "fixture"),
    )
    provider.generate("合成材料")
    sent = json.loads(captured[0])
    assert sent["tools"] == []
    assert sent["tool_choice"] == "none"
    assert sent["store"] is False
    assert captured[0] == request_bytes("合成材料")
    assert provider.sent_bytes == len(captured[0])
    with pytest.raises(WriterProviderError, match="hard byte budget"):
        GatewayWriter(max_bytes=100).generate("很长" * 100)
