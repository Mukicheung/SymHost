#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
export PATH="/opt/homebrew/opt/postgresql@17/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

PY_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-python)"
PG_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-pg-bin)"

PGDATA="${PALIMPSEST_PGDATA:-$PROJECT_ROOT/data/postgres}"
PG_PORT="${PALIMPSEST_PG_PORT:-55432}"

"$PROJECT_ROOT/scripts/init_pg.sh"

SOCKET_DIR="$("$PY_BIN" - "$PROJECT_ROOT/data/run" "$PG_PORT" <<'PY'
import os
import sys

run_dir, port = sys.argv[1], sys.argv[2]
probe = f"{run_dir}/.s.PGSQL.{port}".encode("utf-8")
if len(probe) > 92 or "'" in run_dir or "\n" in run_dir:
    print(f"/tmp/palimpsest-pg-{os.getuid()}")
else:
    print(run_dir)
PY
)"
mkdir -p "$SOCKET_DIR"
chmod 700 "$SOCKET_DIR"

"$PROJECT_ROOT/scripts/clear_stale_pg_lock.sh" "$PGDATA" "$SOCKET_DIR" "$PG_PORT"
exec "$PG_BIN/postgres" -D "$PGDATA" -h 127.0.0.1 -p "$PG_PORT" -k "$SOCKET_DIR"
