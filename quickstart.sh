#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=========================================================="
echo "  SymHost · 个人 AI 系统一键体验与快速启动向导"
echo "=========================================================="

# 检测 macOS TCC 受保护目录提醒
if [[ "$(uname -s)" == "Darwin" ]]; then
  case "$ROOT_DIR" in
    "$HOME/Downloads"*|"$HOME/Desktop"*|"$HOME/Documents"*)
      echo ""
      echo "[提示] 检测到当前仓库位于 macOS 受保护目录 ($ROOT_DIR)。"
      echo "       前台直接体验完全正常；若后续需要注册开机后台自启 (launchd)，"
      echo "       建议先将文件夹移动到 ~/SymHost 或 ~/Projects/SymHost 以避免系统权限拦截。"
      ;;
  esac
fi

# 查找可用 Python 3.9+
PYTHON_BIN=""
for cand in python3.13 python3.12 python3.11 python3.10 python3 python; do
  if command -v "$cand" >/dev/null 2>&1; then
    if "$cand" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 9) else 1)' 2>/dev/null; then
      PYTHON_BIN="$(command -v "$cand")"
      break
    fi
  fi
done

# 查找可用 Node.js 18+
NODE_BIN=""
for cand in \
  "$(command -v node 2>/dev/null || true)" \
  "$HOME"/.local/share/mise/installs/node/*/bin/node \
  "$HOME"/.nvm/versions/node/*/bin/node \
  "$HOME/.fnm/aliases/default/bin/node" \
  /opt/homebrew/bin/node \
  /opt/homebrew/opt/node*/bin/node \
  /usr/local/bin/node; do
  if [[ -n "$cand" && -x "$cand" ]]; then
    ver="$("$cand" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
    if [[ "$ver" -ge 18 ]] 2>/dev/null; then
      NODE_BIN="$cand"
      break
    fi
  fi
done

echo ""
echo "环境检测："
echo "  - Python : ${PYTHON_BIN:-未检测到 Python 3.9+}"
echo "  - Node.js: ${NODE_BIN:-未检测到 Node.js 18+}"
echo ""
echo "请选择要立即体验或启动的模块："
echo "  [1] Token 账单与算力曲线看板 (零依赖 · 若本机尚无对话记录自动支持示例演示)"
echo "  [2] 留白记忆检索库 chat-recall (零依赖 · 一键建立本地索引并挂载 Agent 记忆技能)"
echo "  [3] 我们的 AGY 三栏网页工作台 (:8889 · 支持 Mac/PC/Linux/手机全屏 PWA 与三套主题)"
echo "  [4] AI 小镇桌面日光总控台 + 手机同步网关 (:8880 + :8886 一键双起)"
echo "  [5] 命令行打印本机全平台 AI Token 累计账单摘要 (无历史记录则展示示例账单)"
echo "  [0] 退出"
echo ""

CHOICE="${1:-}"
if [[ -z "$CHOICE" ]]; then
  read -r -p "请输入数字 [1-5, 默认 1]: " CHOICE || true
  CHOICE="${CHOICE:-1}"
fi

open_url() {
  local url="$1"
  if [[ "$(uname -s)" == "Darwin" ]] && command -v open >/dev/null 2>&1; then
    open "$url" >/dev/null 2>&1 || true
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$url" >/dev/null 2>&1 || true
  fi
}

case "$CHOICE" in
  1)
    [[ -z "$PYTHON_BIN" ]] && { echo "[错误] 需要 Python 3.9+"; exit 1; }
    PORT="${TOKEN_LEDGER_PORT:-8795}"
    echo "正在启动 AI Token 账单看板 -> http://127.0.0.1:${PORT} (按 Ctrl+C 停止)"
    (sleep 1.2 && open_url "http://127.0.0.1:${PORT}") &
    exec "$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" web --port "$PORT"
    ;;
  2)
    [[ -z "$PYTHON_BIN" ]] && { echo "[错误] 需要 Python 3.9+"; exit 1; }
    echo "正在安装 chat-recall 记忆检索命令与 Agent 技能，并执行首次增量同步..."
    bash "$ROOT_DIR/palimpsest/chat-recall/install.sh" --install-skill --enable-proactive
    "$PYTHON_BIN" "$ROOT_DIR/palimpsest/chat-recall/recall.py" sync
    "$PYTHON_BIN" "$ROOT_DIR/palimpsest/chat-recall/recall.py" stats
    echo ""
    echo "已完成！你现在可以直接运行："
    echo "  \"$PYTHON_BIN\" \"$ROOT_DIR/palimpsest/chat-recall/recall.py\" search \"关键词\""
    ;;
  3)
    [[ -z "$NODE_BIN" ]] && { echo "[错误] 需要 Node.js 18+ (macOS 可执行 brew install node)"; exit 1; }
    cd "$ROOT_DIR/agy-suite/agy-web"
    if [[ ! -f ".env" ]]; then
      bash ./setup.sh --non-interactive
    fi
    PORT="${AGY_PORT:-8889}"
    echo "正在启动我们的 AGY 三栏网页工作台 -> http://127.0.0.1:${PORT} (按 Ctrl+C 停止)"
    (sleep 1.2 && open_url "http://127.0.0.1:${PORT}") &
    exec "$NODE_BIN" "$ROOT_DIR/agy-suite/agy-web/server.js"
    ;;
  4)
    [[ -z "$PYTHON_BIN" ]] && { echo "[错误] 需要 Python 3.9+"; exit 1; }
    [[ -z "$NODE_BIN" ]] && { echo "[错误] 需要 Node.js 18+"; exit 1; }
    if [[ -x "$ROOT_DIR/ai-town/start.sh" ]]; then
      exec bash "$ROOT_DIR/ai-town/start.sh"
    else
      echo "正在启动 AI 小镇桌面总控台 (:8880) 与同步网关 (:8886)..."
      "$PYTHON_BIN" "$ROOT_DIR/ai-town/web-console/server.py" 8880 &
      WEB_PID=$!
      trap 'kill "$WEB_PID" 2>/dev/null || true' EXIT INT TERM
      (sleep 1.5 && open_url "http://127.0.0.1:8880") &
      cd "$ROOT_DIR/ai-town/gateway"
      exec "$NODE_BIN" gate.mjs
    fi
    ;;
  5)
    [[ -z "$PYTHON_BIN" ]] && { echo "[错误] 需要 Python 3.9+"; exit 1; }
    OUT="$("$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" json --period all 2>/dev/null || echo '{}')"
    if echo "$OUT" | grep -q '"total_tokens": 0'; then
      echo "[提示] 本机尚未检出历史 AI 会话日志，以下为您展示内置示例账单 (--demo)："
      exec "$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" summary --period all --demo
    else
      exec "$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" summary --period all
    fi
    ;;
  0)
    exit 0
    ;;
  *)
    echo "无效选项: $CHOICE"
    exit 1
    ;;
esac
