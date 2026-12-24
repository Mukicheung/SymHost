#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

UI_LANG=""
CHOICE=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --lang)
      UI_LANG="${2:-}"
      shift 2
      ;;
    --lang=*)
      UI_LANG="${1#*=}"
      shift
      ;;
    -h|--help)
      echo "Usage: ./quickstart.sh [0-5] [--lang en|zh]"
      exit 0
      ;;
    *)
      if [[ -z "$CHOICE" ]]; then
        CHOICE="$1"
      fi
      shift
      ;;
  esac
done

if [[ -z "$UI_LANG" ]]; then
  RAW_LOCALE="${SYMHOST_LANG:-${LC_ALL:-${LANG:-}}}"
  case "$RAW_LOCALE" in
    [zZ][hH]*) UI_LANG="zh" ;;
    *)         UI_LANG="en" ;;
  esac
else
  case "$UI_LANG" in
    [zZ][hH]*) UI_LANG="zh" ;;
    *)         UI_LANG="en" ;;
  esac
fi

is_zh() { [[ "$UI_LANG" == "zh" ]]; }

echo "=========================================================="
if is_zh; then
  echo "  SymHost · 个人 AI 系统快速体验与启动向导"
else
  echo "  SymHost · Personal AI Stack Quickstart Wizard"
fi
echo "=========================================================="

# macOS TCC 受保护目录提醒
if [[ "$(uname -s)" == "Darwin" ]]; then
  case "$ROOT_DIR" in
    "$HOME/Downloads"*|"$HOME/Desktop"*|"$HOME/Documents"*)
      echo ""
      if is_zh; then
        echo "[提示] 检测到当前仓库位于 macOS 受保护目录 ($ROOT_DIR)。"
        echo "       前台直接体验完全正常；若后续需要注册开机后台自启 (launchd)，"
        echo "       建议先将文件夹移动到 ~/SymHost 或 ~/Projects/SymHost 以避免系统权限拦截。"
      else
        echo "[Note] Repository is inside a macOS TCC-protected folder ($ROOT_DIR)."
        echo "       Interactive runs work normally; before registering background launchd agents,"
        echo "       move this folder to ~/SymHost or ~/Projects/SymHost to avoid permission blocks."
      fi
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
if is_zh; then
  echo "环境检测："
  echo "  - Python : ${PYTHON_BIN:-未检测到 Python 3.9+}"
  echo "  - Node.js: ${NODE_BIN:-未检测到 Node.js 18+}"
  echo ""
  echo "请选择要立即体验或启动的模块："
  echo "  [1] Token 账单与算力曲线看板 (零依赖 · 空机自动启用示例演示数据)"
  echo "  [2] 留白记忆检索库 chat-recall (零依赖 · 无侵入本地会话索引与统计)"
  echo "  [3] AGY Web 三栏网页工作台 (:8889 · 支持桌面/手机全屏 PWA 与三套主题)"
  echo "  [4] SymHost Cockpit 桌面总控台 + 同步网关 (:8880 + :8886 本机免密直进)"
  echo "  [5] 命令行打印本机全平台 AI Token 累计账单摘要 (空机自动展示示例账单)"
  echo "  [0] 退出"
else
  echo "Environment Check:"
  echo "  - Python : ${PYTHON_BIN:-Python 3.9+ not found}"
  echo "  - Node.js: ${NODE_BIN:-Node.js 18+ not found}"
  echo ""
  echo "Select a module to launch:"
  echo "  [1] AI Token Ledger Web Dashboard (Zero-dep · Auto-loads demo data on clean machines)"
  echo "  [2] Palimpsest chat-recall Memory Index (Zero-dep · Non-intrusive local index & stats)"
  echo "  [3] AGY Web 3-Column Workspace (:8889 · Desktop/Mobile PWA & 3 Theme Presets)"
  echo "  [4] SymHost Cockpit Console + Sync Gateway (:8880 + :8886 · Passwordless on localhost)"
  echo "  [5] Print CLI Token Usage Summary (Auto-loads demo summary on clean machines)"
  echo "  [0] Exit"
fi
echo ""

if [[ -z "$CHOICE" ]]; then
  if is_zh; then
    read -r -p "请输入数字 [1-5, 默认 1]: " CHOICE || true
  else
    read -r -p "Enter choice [1-5, default 1]: " CHOICE || true
  fi
  CHOICE="${CHOICE:-1}"
fi

open_url() {
  local url="$1"
  if [[ "${SYMHOST_NO_OPEN:-0}" == "1" ]]; then
    return 0
  fi
  if [[ "$(uname -s)" == "Darwin" ]] && command -v open >/dev/null 2>&1; then
    open "$url" >/dev/null 2>&1 || true
  elif command -v xdg-open >/dev/null 2>&1; then
    xdg-open "$url" >/dev/null 2>&1 || true
  fi
}

has_local_tokens() {
  local out
  out="$("$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" json --period all 2>/dev/null || echo '{}')"
  "$PYTHON_BIN" -c '
import json, sys
try:
    d = json.loads(sys.stdin.read() or "{}")
except Exception:
    d = {}
tot = d.get("total_tokens")
if tot is None and isinstance(d.get("totals"), dict):
    tot = d["totals"].get("total_tokens")
raise SystemExit(0 if int(tot or 0) > 0 else 1)
' <<<"$out" 2>/dev/null
}

require_python() {
  if [[ -z "$PYTHON_BIN" ]]; then
    if is_zh; then echo "[错误] 需要 Python 3.9+"; else echo "[Error] Python 3.9+ is required."; fi
    exit 1
  fi
}

require_node() {
  if [[ -z "$NODE_BIN" ]]; then
    if is_zh; then
      echo "[错误] 需要 Node.js 18+ (macOS 可执行 brew install node)"
    else
      echo "[Error] Node.js 18+ is required (e.g. brew install node)."
    fi
    exit 1
  fi
}

case "$CHOICE" in
  1)
    require_python
    PORT="${TOKEN_LEDGER_PORT:-8795}"
    DEMO_ARGS=()
    if ! has_local_tokens; then
      DEMO_ARGS=(--demo)
      if is_zh; then
        echo "[提示] 本机尚未检出历史 AI 会话日志，已自动启用 --demo 示例数据。"
      else
        echo "[Info] No local AI session logs detected yet — enabling --demo sample data."
      fi
    fi
    if is_zh; then
      echo "正在启动 AI Token 账单看板 -> http://127.0.0.1:${PORT} (按 Ctrl+C 停止)"
    else
      echo "Starting AI Token Ledger Web Dashboard -> http://127.0.0.1:${PORT} (Press Ctrl+C to stop)"
    fi
    (sleep 1.2 && open_url "http://127.0.0.1:${PORT}") &
    exec "$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" web --port "$PORT" ${DEMO_ARGS[@]+"${DEMO_ARGS[@]}"}
    ;;
  2)
    require_python
    if is_zh; then
      echo "正在执行无侵入本地会话索引与统计（不会修改任何全局 Agent 配置文件）..."
    else
      echo "Running non-intrusive local session index & stats (no global config files modified)..."
    fi
    "$PYTHON_BIN" "$ROOT_DIR/palimpsest/chat-recall/recall.py" sync
    "$PYTHON_BIN" "$ROOT_DIR/palimpsest/chat-recall/recall.py" stats
    echo ""
    if [[ -t 0 && "${SYMHOST_NONINTERACTIVE:-0}" != "1" ]]; then
      INSTALL_ANS=""
      if is_zh; then
        read -r -p "是否将 recall 命令软链到 ~/.local/bin 并安装 Agent 检索技能（不改写全局提示词文件）？[y/N]: " INSTALL_ANS || true
      else
        read -r -p "Install 'recall' CLI symlink to ~/.local/bin and Agent skill (without touching global prompt files)? [y/N]: " INSTALL_ANS || true
      fi
      case "$INSTALL_ANS" in
        [yY]|[yY][eE][sS])
          bash "$ROOT_DIR/palimpsest/chat-recall/install.sh" --install-skill
          ;;
      esac
    fi
    echo ""
    if is_zh; then
      echo "已完成！现在可直接检索本地历史会话："
      echo "  \"$PYTHON_BIN\" \"$ROOT_DIR/palimpsest/chat-recall/recall.py\" search \"关键词\""
    else
      echo "Done! Search your local AI session history anytime:"
      echo "  \"$PYTHON_BIN\" \"$ROOT_DIR/palimpsest/chat-recall/recall.py\" search \"keyword\""
    fi
    ;;
  3)
    require_node
    cd "$ROOT_DIR/agy-suite/agy-web"
    if [[ ! -f ".env" ]]; then
      bash ./setup.sh --non-interactive
    fi
    PORT="${AGY_PORT:-8889}"
    if is_zh; then
      echo "正在启动 AGY Web 三栏网页工作台 -> http://127.0.0.1:${PORT} (按 Ctrl+C 停止)"
    else
      echo "Starting AGY Web 3-Column Workspace -> http://127.0.0.1:${PORT} (Press Ctrl+C to stop)"
    fi
    (sleep 1.2 && open_url "http://127.0.0.1:${PORT}") &
    exec "$NODE_BIN" "$ROOT_DIR/agy-suite/agy-web/server.js"
    ;;
  4)
    require_python
    require_node
    if [[ -x "$ROOT_DIR/ai-town/start.sh" ]]; then
      exec bash "$ROOT_DIR/ai-town/start.sh"
    else
      if is_zh; then
        echo "正在启动 SymHost Cockpit 桌面总控台 (:8880) 与同步网关 (:8886)..."
      else
        echo "Starting SymHost Cockpit Console (:8880) & Sync Gateway (:8886)..."
      fi
      "$PYTHON_BIN" "$ROOT_DIR/ai-town/web-console/server.py" 8880 &
      WEB_PID=$!
      trap 'kill "$WEB_PID" 2>/dev/null || true' EXIT INT TERM
      (sleep 1.5 && open_url "http://127.0.0.1:8886") &
      cd "$ROOT_DIR/ai-town/gateway"
      exec "$NODE_BIN" gate.mjs
    fi
    ;;
  5)
    require_python
    if ! has_local_tokens; then
      if is_zh; then
        echo "[提示] 本机尚未检出历史 AI 会话日志，以下展示内置示例账单 (--demo)："
      else
        echo "[Info] No local AI session logs detected yet — displaying built-in sample ledger (--demo):"
      fi
      exec "$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" summary --period all --demo
    else
      exec "$PYTHON_BIN" "$ROOT_DIR/ai-token-ledger/token_ledger.py" summary --period all
    fi
    ;;
  0)
    exit 0
    ;;
  *)
    if is_zh; then echo "无效选项: $CHOICE"; else echo "Invalid choice: $CHOICE"; fi
    exit 1
    ;;
esac
