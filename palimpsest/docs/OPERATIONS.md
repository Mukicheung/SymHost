# Operations Guide

## 1. Local Lifecycle Scripts

All scripts resolve `PROJECT_ROOT` dynamically from `PALIMPSEST_HOME` or the repository root and automatically load `.env` if present:

```bash
# Initialize dedicated PostgreSQL 17 cluster under data/postgres (port 55432)
./scripts/init_pg.sh

# Start / stop PostgreSQL, FastAPI backend (127.0.0.1:8765), and Next.js frontend (127.0.0.1:3000)
./scripts/start_pg.sh
./scripts/start_backend.sh
./scripts/start_frontend.sh

./scripts/stop_frontend.sh
./scripts/stop_backend.sh
./scripts/stop_pg.sh
```

Keep `data/` and `logs/` at mode `0700` and secret files (`data/secrets/session_token`) at mode `0600`.

## 2. macOS LaunchAgents Supervision

Four dedicated `io.palimpsest.*` plist templates live in `ops/launchd/`:
- `io.palimpsest.postgres` (explicit `LC_ALL=C`)
- `io.palimpsest.backend`
- `io.palimpsest.frontend`
- `io.palimpsest.daily-worker`

`scripts/install_launchd.sh` renders `__PALIMPSEST_HOME__` to the active repository path when installing into `~/Library/LaunchAgents/`:

```bash
./scripts/install_launchd.sh postgres backend frontend daily-worker

# Unload and remove all io.palimpsest.* LaunchAgents
./scripts/uninstall_launchd.sh
```

When stopping PostgreSQL manually, unload `io.palimpsest.postgres` first so `KeepAlive` does not immediately respawn `postgres`.

## 3. Background Worker & Diary Writer Providers

```bash
.venv/bin/palimpsest schedule-daily
.venv/bin/palimpsest worker-loop --run-once
```

The periodic worker loop runs every `PALIMPSEST_WORKER_INTERVAL_SECONDS` (default `900` seconds):
1. `collect_all`: snapshots and ingests local transcripts (plus optional `PALIMPSEST_REMOTE_HOSTS` SSH mirrors and optional Feishu chats).
2. `reconcile_days`: builds deterministic daily logs first, then runs the configured diary writer for eligible days.
3. `build_knowledge`: updates local `pgvector` embeddings and entity claims.

Writer selection (`PALIMPSEST_WRITER_PROVIDER`):
- `gemini-cli` (default): invokes `agy` in an isolated temporary directory (or via `chat-recall/agy_diary_bridge.py` when `PALIMPSEST_AGY_BRIDGE_URL` is configured) and cleans up the temporary conversation immediately.
- `claude-cli`: invokes `claude` with `--tools "" --safe-mode --strict-mcp-config --setting-sources "" --disable-slash-commands --no-session-persistence`.
- Hard budgets default to `12` calls/day, `576,000` reserved bytes/day, `8,000,000` bytes/month, and `48,000` bytes/request.

## 4. Backup, Restore Verification & Portable Exports

```bash
# Create a snapshot-consistent backup bundle (excludes runtime credentials)
bundle="$PWD/data/backups/manual-$(date -u +%Y%m%dT%H%M%SZ)"
.venv/bin/palimpsest backup-bundle "$bundle"

# Verify full restore into a new isolated palimpsest_restore_* database
.venv/bin/palimpsest restore-check "$bundle" --database-name palimpsest_restore_verify
```

`restore-check` refuses production database names, never drops existing databases, verifies every file SHA-256 in `manifest.json`, runs transactional `pg_restore`, and compares every table's content hash plus archived raw event bytes.

Browser exports (`POST /api/exports`) prepare standalone UTF-8 Markdown/JSON + raw JSONL + attachment ZIP archives asynchronously and stream downloads with HTTP `Range` support.

## 5. Verification Suite

```bash
# Backend unit & integration tests
cd backend
../.venv/bin/pytest tests/unit -q

# Frontend TypeScript check
cd ../frontend
npm run typecheck
```
