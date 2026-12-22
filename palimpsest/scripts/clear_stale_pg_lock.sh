#!/usr/bin/env bash
# Archive stale PostgreSQL locks only when their PID is not this cluster and the port is free.
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
PY_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-python)"

PGDATA="$1"
RUN_DIR="$2"
PGPORT="$3"
PID_FILE="$PGDATA/postmaster.pid"
[[ -f "$PID_FILE" ]] || exit 0
PID="$(head -n 1 "$PID_FILE")"
[[ "$PID" =~ ^[0-9]+$ ]] || { echo "invalid postmaster.pid PID" >&2; exit 1; }
CMD="$(ps -p "$PID" -o command= 2>/dev/null || true)"
if [[ "$CMD" == *"$PGDATA"* && "$CMD" == *postgres* ]]; then
  echo "PostgreSQL already running for $PGDATA (PID $PID)" >&2
  exit 1
fi
if "$PY_BIN" - "$PGPORT" <<'PY'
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
  echo "port $PGPORT already listening; refusing to move PostgreSQL lock" >&2
  exit 1
fi
ARCHIVE="$PROJECT_ROOT/logs/stale-pg-locks-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$ARCHIVE"
mv "$PID_FILE" "$ARCHIVE/"
for name in ".s.PGSQL.$PGPORT" ".s.PGSQL.$PGPORT.lock"; do
  [[ -e "$RUN_DIR/$name" ]] && mv "$RUN_DIR/$name" "$ARCHIVE/"
done
printf "archived_stale_pg_lock=%s old_pid=%s\n" "$ARCHIVE" "$PID"
