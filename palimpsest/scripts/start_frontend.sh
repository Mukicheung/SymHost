#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

PY_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-python)"

FRONTEND_PORT="${PALIMPSEST_FRONTEND_PORT:-3000}"
BACKEND_PORT="${PALIMPSEST_BACKEND_PORT:-8765}"
NEXT_DIST="${PALIMPSEST_NEXT_DIST:-.next}"
PID_FILE="$PROJECT_ROOT/data/run/frontend.pid"
LOG_FILE="$PROJECT_ROOT/logs/frontend.log"
NPM_BIN="$(command -v npm)"

export PALIMPSEST_FRONTEND_PORT="$FRONTEND_PORT"
export PALIMPSEST_BACKEND_PORT="$BACKEND_PORT"
export PALIMPSEST_BACKEND_URL="${PALIMPSEST_BACKEND_URL:-http://127.0.0.1:${BACKEND_PORT}}"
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

mkdir -p "$PROJECT_ROOT/data/run" "$PROJECT_ROOT/logs"
"$PROJECT_ROOT/scripts/start_backend.sh"

if [[ -f "$PID_FILE" ]] && ps -p "$(<"$PID_FILE")" -o command= 2>/dev/null | grep -Eq "npm run dev|next dev|npm run start|next start|next-server"; then
  echo "frontend_running_pid=$(<"$PID_FILE")"
  echo "frontend_url=http://127.0.0.1:${FRONTEND_PORT}"
  exit 0
fi

"$PY_BIN" - "$PROJECT_ROOT" "$PID_FILE" "$LOG_FILE" "$NPM_BIN" "$FRONTEND_PORT" "$NEXT_DIST" <<'PY'
import os
import subprocess
import sys
from pathlib import Path

project_root, pid_file, log_file, npm_bin, frontend_port, next_dist = sys.argv[1:]
env = os.environ.copy()
env.setdefault("NEXT_TELEMETRY_DISABLED", "1")
env.setdefault("npm_config_cache", f"{project_root}/.cache/npm")
frontend_dir = Path(project_root) / "frontend"
build_id = frontend_dir / next_dist / "BUILD_ID"
should_build = (
    env.get("PALIMPSEST_SKIP_FRONTEND_BUILD") != "1"
    and (env.get("PALIMPSEST_FORCE_FRONTEND_BUILD") == "1" or not build_id.is_file())
)
if should_build:
    subprocess.run([npm_bin, "run", "build"], cwd=str(frontend_dir), env=env, check=True)

log = open(log_file, "ab", buffering=0)
stdin = open(os.devnull, "rb")
process = subprocess.Popen(
    [npm_bin, "run", "start", "--", "--port", frontend_port],
    cwd=str(frontend_dir),
    env=env,
    stdin=stdin,
    stdout=log,
    stderr=subprocess.STDOUT,
    start_new_session=True,
    close_fds=True,
)
Path(pid_file).write_text(f"{process.pid}\n", encoding="utf-8")
PY

for _ in {1..45}; do
  if curl -fsS "http://127.0.0.1:${FRONTEND_PORT}" >/dev/null 2>&1; then
    echo "frontend_started_pid=$(<"$PID_FILE")"
    echo "frontend_url=http://127.0.0.1:${FRONTEND_PORT}"
    exit 0
  fi
  if ! ps -p "$(<"$PID_FILE")" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

echo "frontend_failed_to_start"
tail -n 80 "$LOG_FILE"
exit 1
