from __future__ import annotations

import getpass
import os
import secrets
from pathlib import Path

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


def _default_project_root() -> Path:
    if env_home := os.getenv("PALIMPSEST_HOME", "").strip():
        return Path(env_home).expanduser().resolve()
    return Path(__file__).resolve().parents[3]


def _default_db_user() -> str:
    return (
        os.getenv("PALIMPSEST_DB_USER")
        or os.getenv("PGUSER")
        or os.getenv("USER")
        or getpass.getuser()
        or "palimpsest"
    )


def _default_author_name() -> str:
    return os.getenv("PALIMPSEST_AUTHOR_NAME", "").strip() or "我"


PROJECT_ROOT = _default_project_root()
DATA_ROOT = PROJECT_ROOT / "data"


def _read_or_create_token(path: Path) -> str:
    if env_token := os.getenv("PALIMPSEST_SESSION_TOKEN"):
        return env_token
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        return path.read_text(encoding="utf-8").strip()
    token = secrets.token_urlsafe(32)
    path.write_text(f"{token}\n", encoding="utf-8")
    path.chmod(0o600)
    return token


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_prefix="PALIMPSEST_", env_file=".env", extra="ignore")

    project_root: Path = PROJECT_ROOT
    data_root: Path = DATA_ROOT
    database_url: str = Field(
        default_factory=lambda: f"postgresql+psycopg://{_default_db_user()}@127.0.0.1:55432/palimpsest"
    )
    session_token: str = Field(
        default_factory=lambda: _read_or_create_token(DATA_ROOT / "secrets/session_token")
    )
    author_name: str = Field(default_factory=_default_author_name)
    archive_root: Path = DATA_ROOT / "raw_archive"
    quarantine_root: Path = DATA_ROOT / "quarantine"
    export_root: Path = DATA_ROOT / "exports"
    model_provider_enabled: bool = False
    host: str = "127.0.0.1"
    backend_port: int = 8765
    login_max_attempts: int = 10
    allowed_origins: str = "http://127.0.0.1:3000,http://localhost:3000,http://127.0.0.1:3001"
    remote_hosts: str = ""
    feishu_owner_open_id: str = ""
    feishu_chat_ids: str = ""

    @model_validator(mode="after")
    def align_data_paths(self):
        if not self.author_name or not self.author_name.strip():
            self.author_name = "我"
        for field, directory in [
            ("archive_root", "raw_archive"),
            ("quarantine_root", "quarantine"),
            ("export_root", "exports"),
        ]:
            if field not in self.model_fields_set:
                setattr(self, field, self.data_root / directory)
        return self


def resolve_raw_path(value: str) -> Path:
    path = Path(value)
    root = os.getenv("PALIMPSEST_RESTORED_DATA_ROOT")
    if not root:
        return path
    if "raw_archive" not in path.parts:
        raise ValueError("restored raw path has no archive namespace")
    archive_root = (Path(root) / "raw_archive").resolve()
    candidate = archive_root.joinpath(*path.parts[path.parts.index("raw_archive") + 1 :]).resolve()
    if archive_root not in candidate.parents:
        raise ValueError("restored raw path escapes archive")
    return candidate


def get_settings() -> Settings:
    return Settings()
