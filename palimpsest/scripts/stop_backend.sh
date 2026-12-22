#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

BACKEND_PORT="${PALIMPSEST_BACKEND_PORT:-8765}"
PID_FILE="$PROJECT_ROOT/data/run/backend.pid"
pid=""
if [[ -f "$PID_FILE" ]]; then
  pid="$(<"$PID_FILE")"
fi
if [[ -z "$pid" ]] || ! ps -p "$pid" -o command= 2>/dev/null | grep -Eq "uvicorn|palimpsest.api.app"; then
  pid="$(pgrep -f "uvicorn.*palimpsest.api.app.*${BACKEND_PORT}" 2>/dev/null | head -n 1 || true)"
fi
if [[ -n "$pid" ]] && ps -p "$pid" -o command= 2>/dev/null | grep -Eq "uvicorn|palimpsest.api.app"; then
  kill -TERM "-$pid" 2>/dev/null || kill "$pid"
  rm -f "$PID_FILE"
  echo "backend_stopped"
else
  echo "backend_not_running"
fi
