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

PGDATA="${PALIMPSEST_PGDATA:-$PROJECT_ROOT/data/postgres}"
LOG_FILE="$PROJECT_ROOT/logs/postgres.log"
PORT="${PALIMPSEST_PG_PORT:-55432}"

"$PROJECT_ROOT/scripts/init_pg.sh"

SOCKET_DIR="$("$PY_BIN" - "$PROJECT_ROOT/data/run" "$PORT" <<'PY'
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

if "$PG_BIN/pg_ctl" -D "$PGDATA" status >/dev/null 2>&1; then
  echo "postgres_running=$PGDATA"
  exit 0
fi

if "$PY_BIN" - "$PORT" <<'PY'
import socket
import sys

port = int(sys.argv[1])
sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
sock.settimeout(0.5)
rc = sock.connect_ex(("127.0.0.1", port))
sock.close()
raise SystemExit(0 if rc == 0 else 1)
PY
then
  echo "port_${PORT}_already_in_use" >&2
  exit 1
fi

"$PG_BIN/pg_ctl" -D "$PGDATA" -l "$LOG_FILE" -o "-h 127.0.0.1 -p $PORT -k $SOCKET_DIR" start
"$PG_BIN/pg_isready" -h 127.0.0.1 -p "$PORT"
echo "postgres_started=$PGDATA"
