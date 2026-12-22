#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
if [[ -f "$PROJECT_ROOT/.env" ]]; then
  set -a
  source "$PROJECT_ROOT/.env"
  set +a
fi

MODE="${1:---check}"

find_python311() {
  local cand
  for cand in \
    "${PALIMPSEST_PYTHON_BIN:-}" \
    "$PROJECT_ROOT/.venv/bin/python" \
    "$(command -v python3.13 2>/dev/null || true)" \
    "$(command -v python3.12 2>/dev/null || true)" \
    "$(command -v python3.11 2>/dev/null || true)" \
    "/opt/homebrew/bin/python3.13" \
    "/opt/homebrew/bin/python3.12" \
    "/opt/homebrew/bin/python3.11" \
    "/opt/homebrew/bin/python3" \
    "/usr/local/bin/python3.12" \
    "/usr/local/bin/python3.11" \
    "/usr/local/bin/python3" \
    "$(command -v python3 2>/dev/null || true)"
  do
    [[ -n "$cand" && -x "$cand" ]] || continue
    if "$cand" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 11) else 1)' >/dev/null 2>&1; then
      echo "$cand"
      return 0
    fi
  done
  return 1
}

find_pg_bin() {
  local cand
  for cand in \
    "${PALIMPSEST_PG_BIN:-}" \
    "/opt/homebrew/opt/postgresql@17/bin" \
    "/usr/local/opt/postgresql@17/bin" \
    "/usr/lib/postgresql/17/bin" \
    "$(dirname "$(command -v initdb 2>/dev/null || echo "")" 2>/dev/null || true)"
  do
    [[ -n "$cand" && "$cand" != "." ]] || continue
    if [[ -x "$cand/initdb" && -x "$cand/pg_ctl" && -x "$cand/postgres" ]]; then
      echo "$cand"
      return 0
    fi
  done
  return 1
}

check_pgvector() {
  local pg_bin="$1"
  local sharedir=""
  if [[ -x "$pg_bin/pg_config" ]]; then
    sharedir="$("$pg_bin/pg_config" --sharedir 2>/dev/null || true)"
  fi
  local cand
  for cand in \
    "${sharedir:+$sharedir/extension/vector.control}" \
    "/opt/homebrew/share/postgresql@17/extension/vector.control" \
    "/opt/homebrew/opt/pgvector/share/postgresql@17/extension/vector.control" \
    "/usr/local/share/postgresql@17/extension/vector.control" \
    "/usr/share/postgresql/17/extension/vector.control"
  do
    [[ -n "$cand" && -f "$cand" ]] && return 0
  done
  return 1
}

print_install_guide() {
  if [[ "$(uname -s)" == "Darwin" ]]; then
    echo "请先安装必选依赖：brew install python@3.12 postgresql@17 pgvector" >&2
  else
    echo "请先安装必选依赖：Python 3.11+、PostgreSQL 17（postgresql-17）与 pgvector（postgresql-17-pgvector）" >&2
  fi
}

PY_BIN="$(find_python311 || true)"
if [[ -z "$PY_BIN" ]]; then
  echo "[doctor] 未检测到 Python 3.11+（macOS 系统自带 /usr/bin/python3 3.9 版本过低）。" >&2
  print_install_guide
  exit 1
fi

if [[ "$MODE" == "--print-python" ]]; then
  echo "$PY_BIN"
  exit 0
fi

PG_BIN="$(find_pg_bin || true)"
if [[ -z "$PG_BIN" ]]; then
  echo "[doctor] 未检测到 PostgreSQL 17（缺少 initdb / pg_ctl / postgres）。" >&2
  print_install_guide
  exit 1
fi

if ! check_pgvector "$PG_BIN"; then
  echo "[doctor] 已检测到 PostgreSQL (${PG_BIN})，但缺少 pgvector 扩展（未找到 vector.control）。" >&2
  print_install_guide
  exit 1
fi

if [[ "$MODE" == "--print-pg-bin" ]]; then
  echo "$PG_BIN"
  exit 0
fi

if [[ "$MODE" != "--quiet" ]]; then
  PY_VER="$("$PY_BIN" -c 'import platform; print(platform.python_version())')"
  PG_VER="$("$PG_BIN/postgres" --version)"
  echo "doctor_ok=true"
  echo "python_bin=$PY_BIN ($PY_VER)"
  echo "pg_bin=$PG_BIN ($PG_VER)"
  echo "pgvector=installed"
fi
