#!/usr/bin/env bash
# ==========================================================
# Antigravity Web (agy-web) — 跨平台一键安装引导脚本 (setup.sh)
# 兼容：macOS / Linux / WSL2 / Git Bash on Windows (Node.js 18+)
# 安全保证：不执行任何 Bash source，完美兼容含空格、&、$ 的目录路径与配置值
# ==========================================================
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

find_node() {
  local candidates=()
  # 优先扫描真实版本化二进制（避免 launchd / 空 HOME 下 mise/asdf shim 失效），再回退 PATH 与常见目录
  local candidate_
  shopt -s nullglob
  for candidate_ in \
    /opt/homebrew/bin/node \
    /opt/homebrew/opt/node*/bin/node \
    /usr/local/bin/node \
    /usr/local/opt/node*/bin/node \
    "${HOME}/.nvm/versions/node"/*/bin/node \
    "${HOME}/.local/share/mise/installs/node"/*/bin/node \
    "${HOME}/.local/share/fnm/node-versions"/*/installation/bin/node \
    "${HOME}/Library/Application Support/fnm/node-versions"/*/installation/bin/node; do
    candidates+=("$candidate_")
  done
  shopt -u nullglob

  local cmd_node
  cmd_node="$(command -v node 2>/dev/null || true)"
  [[ -n "$cmd_node" ]] && candidates+=("$cmd_node")

  candidates+=(
    "${HOME}/.local/share/mise/shims/node"
    "${HOME}/.nvm/current/bin/node"
    "${HOME}/.fnm/current/bin/node"
    "${HOME}/.volta/bin/node"
    "${HOME}/.asdf/shims/node"
    "/c/Program Files/nodejs/node.exe"
  )

  local best_bin=""
  local best_maj=0
  local bin maj
  for bin in "${candidates[@]}"; do
    if [[ -n "$bin" && -x "$bin" ]]; then
      maj="$("$bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
      if [[ "$maj" =~ ^[0-9]+$ ]] && [[ "$maj" -ge 18 ]] && [[ "$maj" -ge "$best_maj" ]]; then
        best_maj="$maj"
        best_bin="$bin"
      fi
    fi
  done

  if [[ -n "$best_bin" ]]; then
    printf '%s\n' "$best_bin"
    return 0
  fi
  return 1
}

NODE_BIN="$(find_node || true)"
if [[ -z "$NODE_BIN" ]]; then
  OS_NAME="$(uname -s)"
  echo "[错误] 未检测到 Node.js 18+。请先安装 Node.js：" >&2
  if [[ "$OS_NAME" == "Darwin" ]]; then
    echo "  brew install node" >&2
  elif [[ "$OS_NAME" =~ ^(MINGW|MSYS|CYGWIN) ]]; then
    echo "  winget install OpenJS.NodeJS.LTS" >&2
  else
    echo "  curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash - && sudo apt install -y nodejs" >&2
  fi
  exit 1
fi

exec "$NODE_BIN" "$APP_DIR/ops.mjs" setup "$@"
