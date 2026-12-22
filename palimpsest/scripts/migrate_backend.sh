#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

PY_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-python)"
PG_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-pg-bin)"

RAW_DB_USER="${PALIMPSEST_DB_USER:-${PGUSER:-${USER:-palimpsest}}}"
ENCODED_DB_USER="$("$PY_BIN" -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$RAW_DB_USER")"
PG_PORT="${PALIMPSEST_PG_PORT:-55432}"
export PALIMPSEST_DATABASE_URL="${PALIMPSEST_DATABASE_URL:-postgresql+psycopg://${ENCODED_DB_USER}@127.0.0.1:${PG_PORT}/palimpsest}"

"$PROJECT_ROOT/scripts/start_pg.sh"
"$PG_BIN/createdb" -h 127.0.0.1 -p "$PG_PORT" -U "$RAW_DB_USER" palimpsest 2>/dev/null || true
"$PG_BIN/psql" -h 127.0.0.1 -p "$PG_PORT" -U "$RAW_DB_USER" -d palimpsest -c "CREATE EXTENSION IF NOT EXISTS vector;" >/dev/null 2>&1 || true
"$PROJECT_ROOT/.venv/bin/palimpsest" migrate
