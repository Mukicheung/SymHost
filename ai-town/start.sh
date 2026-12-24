#!/usr/bin/env bash
# SymHost Cockpit 全栈一键启动脚本
# 启动本地同步网关（默认 :8886，本机 127.0.0.1 免密直进），网关自动托管拉起桌面总控台（默认 :8880）并在退出时统一回收。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PORT="${PORT:-8886}"
export TOWN_PORT="${TOWN_PORT:-8880}"

AUTO_OPEN=1
for arg in "$@"; do
  case "$arg" in
    --no-open) AUTO_OPEN=0 ;;
  esac
done
if [[ "${AITOWN_NO_OPEN:-0}" == "1" || "${SYMHOST_NO_OPEN:-0}" == "1" ]]; then
  AUTO_OPEN=0
fi

CONF_DIR="${GATE_CONF_DIR:-${HOME}/.config/aitown-gate}"
if [[ ! -f "${CONF_DIR}/config.json" && ! -f "${CONF_DIR}/password.txt" && -z "${AITOWN_PASSWORD:-}" ]]; then
  "${ROOT_DIR}/configure.sh" --non-interactive --skip-xcode --port "${PORT}"
fi

if ! command -v node >/dev/null 2>&1; then
  for cand in /opt/homebrew/bin/node /usr/local/bin/node; do
    if [[ -x "$cand" ]]; then
      export PATH="$(dirname "$cand"):${PATH}"
      break
    fi
  done
fi

open_browser_when_ready() {
  local url="http://127.0.0.1:${PORT}"
  local i=0
  while [[ $i -lt 30 ]]; do
    if (echo >/dev/tcp/127.0.0.1/"${PORT}") >/dev/null 2>&1; then
      if [[ "$(uname -s)" == "Darwin" ]] && command -v open >/dev/null 2>&1; then
        open "$url" >/dev/null 2>&1 || true
      elif command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$url" >/dev/null 2>&1 || true
      fi
      return 0
    fi
    sleep 0.2
    i=$((i + 1))
  done
}

echo "[SymHost Cockpit] 正在启动全栈网关 :${PORT}（自动托管桌面总控台 :${TOWN_PORT}，本机回环免密直进）..."
echo "[SymHost Cockpit] 浏览器访问: http://127.0.0.1:${PORT}"
echo "[SymHost Cockpit] 本地审阅仓: ${AITOWN_REVIEW_DIR:-${HOME}/Movies/AITownReview}"

if [[ "$AUTO_OPEN" -eq 1 ]]; then
  open_browser_when_ready &
fi

exec node "${ROOT_DIR}/gateway/gate.mjs"
