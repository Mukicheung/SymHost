#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

PY_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-python)"

BACKEND_PORT="${PALIMPSEST_BACKEND_PORT:-8765}"
FRONTEND_PORT="${PALIMPSEST_FRONTEND_PORT:-3000}"
RAW_DB_USER="${PALIMPSEST_DB_USER:-${PGUSER:-${USER:-palimpsest}}}"
ENCODED_DB_USER="$("$PY_BIN" -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$RAW_DB_USER")"
PG_PORT="${PALIMPSEST_PG_PORT:-55432}"
TOKEN_FILE="$PROJECT_ROOT/data/secrets/session_token"
PID_FILE="$PROJECT_ROOT/data/run/backend.pid"
LOG_FILE="$PROJECT_ROOT/logs/backend.log"

mkdir -p "$PROJECT_ROOT/data/secrets" "$PROJECT_ROOT/data/run" "$PROJECT_ROOT/logs"
chmod 700 "$PROJECT_ROOT/data/secrets"
if [[ ! -f "$TOKEN_FILE" ]]; then
  openssl rand -base64 32 > "$TOKEN_FILE"
  chmod 600 "$TOKEN_FILE"
fi

if [[ -f "$PID_FILE" ]] && ps -p "$(<"$PID_FILE")" -o command= 2>/dev/null | grep -Eq "uvicorn|palimpsest.api.app"; then
  if curl -fsS "http://127.0.0.1:${BACKEND_PORT}/health" >/dev/null 2>&1; then
    echo "backend_running_pid=$(<"$PID_FILE")"
    echo "backend_url=http://127.0.0.1:${BACKEND_PORT}"
    exit 0
  fi
fi

if curl -fsS "http://127.0.0.1:${BACKEND_PORT}/health" >/dev/null 2>&1; then
  existing_pid="$(pgrep -f "uvicorn.*palimpsest.api.app.*${BACKEND_PORT}" 2>/dev/null | head -n 1 || true)"
  if [[ -n "$existing_pid" ]]; then
    echo "$existing_pid" > "$PID_FILE"
  fi
  echo "backend_running_pid=${existing_pid:-external}"
  echo "backend_url=http://127.0.0.1:${BACKEND_PORT}"
  exit 0
fi

"$PROJECT_ROOT/scripts/migrate_backend.sh"

export PALIMPSEST_SESSION_TOKEN="${PALIMPSEST_SESSION_TOKEN:-$(<"$TOKEN_FILE")}"
export PALIMPSEST_DATABASE_URL="${PALIMPSEST_DATABASE_URL:-postgresql+psycopg://${ENCODED_DB_USER}@127.0.0.1:${PG_PORT}/palimpsest}"
export PALIMPSEST_ALLOWED_ORIGINS="$("$PY_BIN" - "${PALIMPSEST_ALLOWED_ORIGINS:-}" "$FRONTEND_PORT" <<'PY'
import sys

raw, port = sys.argv[1], sys.argv[2]
base = raw or "http://127.0.0.1:3000,http://localhost:3000,http://127.0.0.1:3001"
items = [x.strip() for x in base.split(",") if x.strip()]
for extra in (f"http://127.0.0.1:{port}", f"http://localhost:{port}"):
    if extra not in items:
        items.append(extra)
print(",".join(items))
PY
)"

"$PY_BIN" - "$PROJECT_ROOT" "$PID_FILE" "$LOG_FILE" "$BACKEND_PORT" <<'PY'
import os
import subprocess
import sys
from pathlib import Path

project_root, pid_file, log_file, port = sys.argv[1:]
log = open(log_file, "ab", buffering=0)
stdin = open(os.devnull, "rb")
process = subprocess.Popen(
    [
        f"{project_root}/.venv/bin/uvicorn",
        "palimpsest.api.app:app",
        "--host",
        "127.0.0.1",
        "--port",
        port,
    ],
    cwd=f"{project_root}/backend",
    env=os.environ.copy(),
    stdin=stdin,
    stdout=log,
    stderr=subprocess.STDOUT,
    start_new_session=True,
    close_fds=True,
)
Path(pid_file).write_text(f"{process.pid}\n", encoding="utf-8")
PY

for _ in {1..30}; do
  if curl -fsS "http://127.0.0.1:${BACKEND_PORT}/health" >/dev/null 2>&1; then
    echo "backend_started_pid=$(<"$PID_FILE")"
    echo "backend_url=http://127.0.0.1:${BACKEND_PORT}"
    exit 0
  fi
  if ! ps -p "$(<"$PID_FILE")" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
echo "backend_failed_to_start"
tail -n 80 "$LOG_FILE"
exit 1
