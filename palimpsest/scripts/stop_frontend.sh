#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
PID_FILE="$PROJECT_ROOT/data/run/frontend.pid"

if [[ -f "$PID_FILE" ]] && ps -p "$(<"$PID_FILE")" -o command= | grep -Eq "npm run dev|next dev|npm run start|next start|next-server"; then
  kill -TERM "-$(<"$PID_FILE")" 2>/dev/null || kill "$(<"$PID_FILE")"
  rm -f "$PID_FILE"
  echo "frontend_stopped"
else
  echo "frontend_not_running"
fi
