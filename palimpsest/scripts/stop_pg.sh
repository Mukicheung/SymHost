#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

PGDATA="${PALIMPSEST_PGDATA:-$PROJECT_ROOT/data/postgres}"
PG_BIN="${PALIMPSEST_PG_BIN:-}"
if [[ -z "$PG_BIN" ]]; then
  if [[ -x "/opt/homebrew/opt/postgresql@17/bin/pg_ctl" ]]; then
    PG_BIN="/opt/homebrew/opt/postgresql@17/bin"
  elif command -v pg_ctl >/dev/null 2>&1; then
    PG_BIN="$(dirname "$(command -v pg_ctl)")"
  else
    echo "postgres_not_running=$PGDATA"
    exit 0
  fi
fi

if "$PG_BIN/pg_ctl" -D "$PGDATA" status >/dev/null 2>&1; then
  "$PG_BIN/pg_ctl" -D "$PGDATA" stop -m fast
  echo "postgres_stopped=$PGDATA"
else
  echo "postgres_not_running=$PGDATA"
fi
