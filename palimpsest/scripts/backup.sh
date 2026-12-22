#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

BACKUP_DIR="${PALIMPSEST_BACKUP_DIR:-$PROJECT_ROOT/data/backups}"
mkdir -p "$BACKUP_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT="$BACKUP_DIR/palimpsest-$STAMP"
"$PROJECT_ROOT/.venv/bin/palimpsest" backup-bundle "$OUT"
echo "$OUT"
