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

FRONTEND_PORT="${PALIMPSEST_FRONTEND_PORT:-3000}"
BACKEND_PORT="${PALIMPSEST_BACKEND_PORT:-8765}"
NEXT_DIST="${PALIMPSEST_NEXT_DIST:-.next}"
NODE_BIN="$(command -v node)"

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
export NEXT_TELEMETRY_DISABLED=1
export npm_config_cache="$PROJECT_ROOT/.cache/npm"

cd "$PROJECT_ROOT/frontend"
if [[ ! -f "$NEXT_DIST/BUILD_ID" ]]; then
  npm run build
fi
exec "$NODE_BIN" node_modules/next/dist/bin/next start --hostname 127.0.0.1 --port "$FRONTEND_PORT"
