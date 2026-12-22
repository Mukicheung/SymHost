#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

"$PROJECT_ROOT/scripts/doctor.sh" --quiet
PY_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-python)"
PG_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-pg-bin)"

PGDATA="${PALIMPSEST_PGDATA:-$PROJECT_ROOT/data/postgres}"
DEFAULT_RUN_DIR="$PROJECT_ROOT/data/run"
LOG_DIR="$PROJECT_ROOT/logs"
PG_PORT="${PALIMPSEST_PG_PORT:-55432}"

# Guard against macOS/BSD 103-byte Unix domain socket path limit on deep or CJK paths
SOCKET_DIR="$("$PY_BIN" - "$DEFAULT_RUN_DIR" "$PG_PORT" <<'PY'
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

mkdir -p "$PGDATA" "$DEFAULT_RUN_DIR" "$SOCKET_DIR" "$LOG_DIR"
chmod 700 "$PGDATA" "$SOCKET_DIR"

if [[ -f "$PGDATA/PG_VERSION" ]]; then
  echo "postgres_already_initialized=$PGDATA"
  exit 0
fi

LC_ALL=C "$PG_BIN/initdb" -D "$PGDATA" --encoding=UTF8 --locale=C
cat >> "$PGDATA/postgresql.conf" <<CONF
listen_addresses = '127.0.0.1'
port = ${PG_PORT}
unix_socket_directories = '${SOCKET_DIR}'
logging_collector = off
log_min_messages = warning
CONF
cat >> "$PGDATA/pg_hba.conf" <<'CONF'
host all all 127.0.0.1/32 trust
local all all trust
CONF
chmod 700 "$PGDATA"
echo "postgres_initialized=$PGDATA"
