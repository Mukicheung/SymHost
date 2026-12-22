#!/usr/bin/env bash
# AI 小镇（AI Town）全栈一键启动脚本
# 启动 macOS 同步网关（默认 :8886），网关将自动托管拉起桌面总控台（默认 :8880）并在退出时统一回收。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PORT="${PORT:-8886}"
export TOWN_PORT="${TOWN_PORT:-8880}"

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

echo "[AI Town] 正在启动全栈网关 :${PORT}（自动托管桌面总控台 :${TOWN_PORT}）..."
echo "[AI Town] 浏览器访问: http://127.0.0.1:${PORT}"
echo "[AI Town] 本地审片仓: ${AITOWN_REVIEW_DIR:-${HOME}/Movies/AITownReview}"
exec node "${ROOT_DIR}/gateway/gate.mjs"
