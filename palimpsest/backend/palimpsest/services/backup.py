from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
from pathlib import Path

from sqlalchemy import MetaData, Table, Text, cast, create_engine, func, inspect, select, text
from sqlalchemy.engine import make_url

from palimpsest.ingest.archive import sha256_file

def _resolve_pg_bin() -> Path:
    if env_dir := os.getenv("PALIMPSEST_PG_BIN", "").strip():
        return Path(env_dir).expanduser()
    for candidate in (
        Path("/opt/homebrew/opt/postgresql@17/bin"),
        Path("/opt/homebrew/bin"),
        Path("/usr/local/bin"),
    ):
        if (candidate / "pg_dump").exists():
            return candidate
    if found := shutil.which("pg_dump"):
        return Path(found).parent
    return Path("/opt/homebrew/opt/postgresql@17/bin")


PG_BIN = _resolve_pg_bin()


def database_fingerprints(connection) -> dict:
    inspector = inspect(connection)
    result = {}
    for table in sorted(inspector.get_table_names()):
        reflected = Table(table, MetaData(), autoload_with=connection).alias("record")
        primary = inspector.get_pk_constraint(table)["constrained_columns"]
        document = cast(func.to_jsonb(reflected.table_valued()), Text)
        order = [reflected.c[name] for name in primary] or [document]
        digest = hashlib.sha256()
        count = 0
        rows = connection.execution_options(stream_results=True).execute(
            select(document).select_from(reflected).order_by(*order)
        )
        for row in rows:
            digest.update(row[0].encode() + b"\n")
            count += 1
        result[table] = {"count": count, "sha256": digest.hexdigest()}
    return result


def pg_arguments(database_url: str) -> tuple[list[str], dict]:
    url = make_url(database_url)
    arguments = [
        "-h",
        url.host or "127.0.0.1",
        "-p",
        str(url.port or 5432),
        "-U",
        url.username or os.getenv("PGUSER") or os.getenv("USER") or "postgres",
    ]
    environment = {**os.environ, "PGTZ": "UTC"}
    if url.password:
        environment["PGPASSWORD"] = url.password
    return arguments, environment


def create_backup(
    database_url: str, data_root: Path, destination: Path, project_root: Path | None = None
) -> dict:
    if destination.exists():
        raise ValueError("backup destination must be new")
    destination.mkdir(parents=True, mode=0o700)
    arguments, environment = pg_arguments(database_url)
    engine = create_engine(database_url, isolation_level="REPEATABLE READ")
    try:
        with engine.begin() as connection:
            connection.execute(text("SET LOCAL TIME ZONE 'UTC'"))
            snapshot = connection.execute(text("SELECT pg_export_snapshot()")).scalar_one()
            subprocess.run(
                [
                    str(PG_BIN / "pg_dump"),
                    *arguments,
                    "-d",
                    make_url(database_url).database,
                    "-Fc",
                    "--no-owner",
                    "--no-privileges",
                    "--snapshot",
                    snapshot,
                    "-f",
                    str(destination / "database.dump"),
                ],
                env=environment,
                check=True,
                capture_output=True,
            )  # noqa: S603
            tables = database_fingerprints(connection)
        for name in ["raw_archive", "attachments", "exports", "quarantine"]:
            source = data_root / name
            if source.exists():
                shutil.copytree(
                    source, destination / "data" / name,
                    ignore=shutil.ignore_patterns("portable-*", "*.tmp")
                    if name == "exports" else None,
                )
        if project_root:
            model_path = Path(".cache/huggingface/models--intfloat--multilingual-e5-small")
            if (project_root / model_path).is_dir():
                shutil.copytree(project_root / model_path, destination / "project" / model_path)
            for name in ["backend", "frontend", "scripts", "ops", "docs"]:
                source = project_root / name
                if source.exists():
                    shutil.copytree(
                        source,
                        destination / "project" / name,
                        ignore=shutil.ignore_patterns(
                            "node_modules",
                            ".next*",
                            "__pycache__",
                            ".ruff_cache",
                            "test-results",
                            "*.tsbuildinfo",
                            ".env*",
                            ".DS_Store",
                            ".pytest_cache",
                        ),
                    )
            for source in project_root.glob("*.md"):
                shutil.copy2(source, destination / "project" / source.name)
        files = {}
        for path in sorted(destination.rglob("*")):
            if path.is_symlink():
                raise ValueError("backup symlink not permitted")
            path.chmod(0o700 if path.is_dir() else 0o600)
            if path.is_file():
                files[str(path.relative_to(destination))] = {
                    "bytes": path.stat().st_size,
                    "sha256": sha256_file(path),
                }
        manifest = {
            "format": 1,
            "data_root": str(data_root.resolve()),
            "tables": tables,
            "files": files,
            "secrets": "runtime credentials excluded; provision new token on restore",
        }
        (destination / "manifest.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2)
        )
        (destination / "manifest.json").chmod(0o600)
        return {"directory": str(destination), "files": len(files), "tables": tables}
    finally:
        engine.dispose()


def validate_bundle(bundle: Path) -> dict:
    manifest = json.loads((bundle / "manifest.json").read_text())
    if manifest.get("format") != 1 or "database.dump" not in manifest.get("files", {}):
        raise ValueError("invalid backup manifest")
    for name, expected in manifest["files"].items():
        path = (bundle / name).resolve()
        if (
            bundle.resolve() not in path.parents
            or not path.is_file()
            or (bundle / name).is_symlink()
        ):
            raise ValueError("unsafe or missing backup member")
        if sha256_file(path) != expected["sha256"] or path.stat().st_size != expected["bytes"]:
            raise ValueError(f"backup integrity mismatch: {name}")
    return manifest


def verify_raw_archive(connection, bundle: Path, source_root: str) -> int:
    count = 0
    handles = {}
    offset_column = (
        "archive_offset"
        if "archive_offset"
        in {item["name"] for item in inspect(connection).get_columns("raw_events")}
        else "source_offset"
    )
    try:
        raw_table = Table("raw_events", MetaData(), autoload_with=connection)
        for archive_path, offset, expected in connection.execution_options(
            stream_results=True
        ).execute(
            select(
                raw_table.c.raw_archive_path, raw_table.c[offset_column], raw_table.c.raw_sha256
            ).order_by(raw_table.c.raw_archive_path, raw_table.c[offset_column])
        ):
            relative = Path(archive_path).relative_to(source_root)
            path = (bundle / "data" / relative).resolve()
            if (bundle / "data").resolve() not in path.parents:
                raise ValueError("raw archive escapes backup")
            if path not in handles:
                for handle in handles.values():
                    handle.close()
                handles = {path: path.open("rb")}
            handle = handles[path]
            handle.seek(offset)
            if hashlib.sha256(handle.readline()).hexdigest() != expected:
                raise ValueError("raw event hash mismatch")
            count += 1
    finally:
        for handle in handles.values():
            handle.close()
    return count


def restore_bundle(database_url: str, bundle: Path, database_name: str) -> dict:
    url = make_url(database_url)
    if (
        not re.fullmatch(r"palimpsest_restore_[a-zA-Z0-9_]{1,40}", database_name)
        or database_name == url.database
    ):
        raise ValueError(
            "restore target must be a dedicated non-production palimpsest_restore_ database"
        )
    manifest = validate_bundle(bundle)
    arguments, environment = pg_arguments(database_url)
    subprocess.run(
        [str(PG_BIN / "createdb"), *arguments, database_name],
        env=environment,
        check=True,
        capture_output=True,
    )  # noqa: S603
    subprocess.run(
        [
            str(PG_BIN / "pg_restore"),
            *arguments,
            "-d",
            database_name,
            "--exit-on-error",
            "--single-transaction",
            "--no-owner",
            "--no-privileges",
            str(bundle / "database.dump"),
        ],
        env=environment,
        check=True,
        capture_output=True,
    )  # noqa: S603
    engine = create_engine(url.set(database=database_name))
    try:
        with engine.begin() as connection:
            connection.execute(text("SET LOCAL TIME ZONE 'UTC'"))
            actual = database_fingerprints(connection)
            if actual != manifest["tables"]:
                raise ValueError("restored content hashes differ")
            verified = verify_raw_archive(connection, bundle, manifest["data_root"])
        return {
            "database": database_name,
            "tables": actual,
            "raw_events_verified": verified,
            "files_verified": len(manifest["files"]),
            "passed": True,
        }
    finally:
        engine.dispose()
