from __future__ import annotations

from typing import Any

from pydantic import BaseModel, ConfigDict, Field, field_validator

from palimpsest.adapters.authorship import normalize_authorship_kind


class MessageOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    day_shanghai: str | None
    timestamp_utc: Any
    speaker_type: str
    actor_role: str
    authorship_kind: str
    content_text: str
    source_path: str
    source_host: str
    channel_id: str | None
    sender_id: str | None
    session_id: str | None
    provenance_kind: str
    excluded_from_diary: bool

    @field_validator("authorship_kind", mode="before")
    @classmethod
    def _normalize_kind(cls, value: Any) -> str:
        return normalize_authorship_kind(str(value) if value is not None else None)


class DraftOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    day_shanghai: str
    kind: str
    status: str
    body_markdown: str
    evidence_ids: list[int]
    version: int


class RevisionIn(BaseModel):
    body_markdown: str = Field(min_length=1, max_length=200_000)
    expected_version: int = Field(ge=1)
    status: str = Field(pattern="^(draft|edited|approved)$")
