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

TOKEN_FILE="$PROJECT_ROOT/data/secrets/session_token"
BACKEND_PORT="${PALIMPSEST_BACKEND_PORT:-8765}"
FRONTEND_PORT="${PALIMPSEST_FRONTEND_PORT:-3000}"
RAW_DB_USER="${PALIMPSEST_DB_USER:-${PGUSER:-${USER:-palimpsest}}}"
ENCODED_DB_USER="$("$PY_BIN" -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$RAW_DB_USER")"
PG_PORT="${PALIMPSEST_PG_PORT:-55432}"

mkdir -p "$PROJECT_ROOT/data/secrets" "$PROJECT_ROOT/logs"
chmod 700 "$PROJECT_ROOT/data/secrets"
if [[ ! -f "$TOKEN_FILE" ]]; then
  openssl rand -base64 32 > "$TOKEN_FILE"
  chmod 600 "$TOKEN_FILE"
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

cd "$PROJECT_ROOT/backend"
exec "$PROJECT_ROOT/.venv/bin/uvicorn" palimpsest.api.app:app --host 127.0.0.1 --port "$BACKEND_PORT"
