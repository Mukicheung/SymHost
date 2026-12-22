from __future__ import annotations

import hashlib
import json
import os
import re
import tempfile
from collections.abc import Iterator
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any


@dataclass(slots=True)
class JsonlRow:
    line_number: int
    offset: int
    next_offset: int
    raw_bytes: bytes
    record: dict[str, Any]


class JsonlSafeReader:
    def __init__(
        self, path: Path, *, start_offset: int = 0, start_line: int = 0, base_offset: int = 0
    ) -> None:
        self.path = path
        self.start_offset = start_offset
        self.start_line = start_line
        self.base_offset = base_offset
        self.end_offset = start_offset + base_offset
        self.end_line = start_line
        self.invalid_rows: list[tuple[int, int, bytes, str]] = []
        self.partial_trailing_bytes = b""

    def iter_complete_json(self) -> Iterator[JsonlRow]:
        offset = self.start_offset + self.base_offset
        line_number = self.start_line
        with self.path.open("rb") as handle:
            if self.start_offset:
                handle.seek(self.start_offset)
            while True:
                raw_line = handle.readline()
                if raw_line == b"":
                    break
                line_number += 1
                line_offset = offset
                offset += len(raw_line)
                if not raw_line.endswith(b"\n"):
                    self.partial_trailing_bytes = raw_line
                    break
                self.end_offset = offset
                self.end_line = line_number
                stripped = raw_line.strip()
                if not stripped:
                    continue
                try:
                    record = json.loads(stripped)
                except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                    self.invalid_rows.append((line_number, line_offset, raw_line, str(exc)))
                    continue
                if isinstance(record, dict):
                    yield JsonlRow(
                        line_number=line_number,
                        offset=line_offset,
                        next_offset=offset,
                        raw_bytes=raw_line,
                        record=record,
                    )


@dataclass(slots=True)
class Snapshot:
    path: Path
    sha256: str
    size_bytes: int
    mtime_ns: int
    created_at: str


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def sanitize_path_part(value: str) -> str:
    return re.sub(r"[^A-Za-z0-9._-]+", "_", value).strip("_") or "source"


class RawArchive:
    def __init__(self, root: Path) -> None:
        self.root = root
        self.root.mkdir(parents=True, exist_ok=True)

    def snapshot_file(self, path: Path, *, source_name: str) -> Snapshot:
        path = path.resolve()
        data = path.read_bytes()
        digest = sha256_bytes(data)
        stat = path.stat()
        now = datetime.now(UTC).isoformat()
        day = datetime.now(UTC).strftime("%Y/%m/%d")
        directory = self.root / sanitize_path_part(source_name) / day
        directory.mkdir(parents=True, exist_ok=True)
        dest = directory / f"{sanitize_path_part(path.name)}.{digest[:16]}.jsonl"
        if not dest.exists():
            fd, tmp_name = tempfile.mkstemp(prefix=".snapshot-", dir=directory)
            try:
                with os.fdopen(fd, "wb") as handle:
                    handle.write(data)
                    handle.flush()
                    os.fsync(handle.fileno())
                os.chmod(tmp_name, 0o600)
                os.replace(tmp_name, dest)
            finally:
                if os.path.exists(tmp_name):
                    os.unlink(tmp_name)
        manifest_entry = {
            "source_name": source_name,
            "source_path": str(path),
            "snapshot_path": str(dest),
            "sha256": digest,
            "size_bytes": stat.st_size,
            "mtime_ns": stat.st_mtime_ns,
            "created_at": now,
        }
        self._append_manifest(manifest_entry)
        return Snapshot(dest, digest, stat.st_size, stat.st_mtime_ns, now)

    def snapshot_range(self, path: Path, *, source_name: str, offset: int, end: int) -> Snapshot:
        directory = self.root / sanitize_path_part(source_name) / "chunks"
        directory.mkdir(parents=True, exist_ok=True)
        directory.chmod(0o700)
        digest = hashlib.sha256()
        descriptor, temporary = tempfile.mkstemp(prefix=".chunk-", dir=directory)
        remaining = end - offset
        with os.fdopen(descriptor, "wb") as output, path.open("rb") as source:
            source.seek(offset)
            while remaining:
                chunk = source.read(min(remaining, 1024 * 1024))
                if not chunk:
                    raise ValueError("source changed while archiving")
                output.write(chunk)
                digest.update(chunk)
                remaining -= len(chunk)
            output.flush()
            os.fsync(output.fileno())
        value = digest.hexdigest()
        destination = directory / f"{value}.jsonl"
        os.chmod(temporary, 0o600)
        os.replace(temporary, destination)
        stamp = datetime.now(UTC).isoformat()
        with (self.root / "chunks.jsonl").open("a", encoding="utf-8") as manifest:
            manifest.write(
                json.dumps(
                    {
                        "source_name": source_name,
                        "source_path": str(path),
                        "archive_path": str(destination),
                        "source_start": offset,
                        "source_end": end,
                        "sha256": value,
                        "created_at": stamp,
                    }
                )
                + "\n"
            )
        return Snapshot(destination, value, end - offset, path.stat().st_mtime_ns, stamp)

    def _append_manifest(self, entry: dict[str, Any]) -> None:
        manifest = self.root / "manifest.json"
        entries: list[dict[str, Any]]
        if manifest.exists():
            try:
                entries = json.loads(manifest.read_text(encoding="utf-8"))
            except json.JSONDecodeError:
                entries = []
        else:
            entries = []
        entries.append(entry)
        fd, tmp_name = tempfile.mkstemp(prefix=".manifest-", dir=self.root)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                json.dump(entries, handle, ensure_ascii=False, indent=2)
                handle.write("\n")
                handle.flush()
                os.fsync(handle.fileno())
            os.chmod(tmp_name, 0o600)
            os.replace(tmp_name, manifest)
        finally:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)


class QuarantineWriter:
    def __init__(self, root: Path) -> None:
        self.root = root
        self.root.mkdir(parents=True, exist_ok=True)
        self.root.chmod(0o700)

    def write_invalid_rows(
        self,
        *,
        source_name: str,
        source_path: str,
        rows: list[tuple[int, int, bytes, str]],
    ) -> Path | None:
        if not rows:
            return None
        digest = hashlib.sha256(
            "\n".join(f"{offset}:{error}" for _, offset, _, error in rows).encode("utf-8")
        ).hexdigest()
        directory = self.root / sanitize_path_part(source_name)
        directory.mkdir(parents=True, exist_ok=True)
        directory.chmod(0o700)
        dest = directory / f"{sanitize_path_part(Path(source_path).name)}.{digest[:16]}.json"
        payload = {
            "source_name": source_name,
            "source_path": source_path,
            "created_at": datetime.now(UTC).isoformat(),
            "rows": [
                {
                    "line_number": line_number,
                    "offset": offset,
                    "raw_sha256": sha256_bytes(raw),
                    "raw_hex": raw.hex(),
                    "error": error,
                }
                for line_number, offset, raw, error in rows
            ],
        }
        fd, tmp_name = tempfile.mkstemp(prefix=".quarantine-", dir=directory)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as handle:
                json.dump(payload, handle, ensure_ascii=False, indent=2)
                handle.write("\n")
                handle.flush()
                os.fsync(handle.fileno())
            os.chmod(tmp_name, 0o600)
            os.replace(tmp_name, dest)
        finally:
            if os.path.exists(tmp_name):
                os.unlink(tmp_name)
        return dest
