#!/usr/bin/env bash
# ==========================================================
# Antigravity ZH (antigravity-zh) — macOS 一键编译安装与健康检查脚本
# 用法：
#   ./install.sh                    # 交互式编译安装（可选复制 /Applications 与开机自启）
#   ./install.sh --with-launchagent # 编译并自动注册开机自启
#   ./install.sh --no-launchagent   # 仅本地编译独立包并做健康检查
# ==========================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="${1:-interactive}"

echo "=========================================================="
echo "  Antigravity ZH · macOS 无损实时中文汉化套件安装向导"
echo "  项目目录: ${ROOT}"
echo "=========================================================="

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "[错误] antigravity-zh 依赖 macOS Cocoa 菜单栏与桌面端 Antigravity.app，仅支持 macOS。" >&2
  exit 1
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "[错误] 未检测到 Swift 编译器 (swiftc)。请先安装 Xcode Command Line Tools：" >&2
  echo "  xcode-select --install" >&2
  exit 1
fi
echo "[检查] Swift 编译器: $(swiftc -version 2>/dev/null | head -n 1)"

find_node20() {
  local candidates=()
  local c
  shopt -s nullglob
  for c in \
    /opt/homebrew/bin/node \
    /opt/homebrew/opt/node*/bin/node \
    /usr/local/bin/node \
    /usr/local/opt/node*/bin/node \
    "${HOME}/.nvm/versions/node"/*/bin/node \
    "${HOME}/.local/share/mise/installs/node"/*/bin/node \
    "${HOME}/.local/share/fnm/node-versions"/*/installation/bin/node \
    "${HOME}/Library/Application Support/fnm/node-versions"/*/installation/bin/node; do
    candidates+=("$c")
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
  )

  local best_bin=""
  local best_maj=0
  local bin maj
  for bin in "${candidates[@]}"; do
    if [[ -n "$bin" && -x "$bin" ]]; then
      maj="$("$bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
      if [[ "$maj" =~ ^[0-9]+$ ]] && [[ "$maj" -ge 20 ]] && [[ "$maj" -ge "$best_maj" ]]; then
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

NODE_BIN="$(find_node20 || true)"
if [[ -z "$NODE_BIN" ]]; then
  echo "[错误] 未检测到 Node.js 20+。请先升级或安装 Node.js：" >&2
  echo "  brew install node" >&2
  exit 1
fi
NPM_BIN="$(dirname "$NODE_BIN")/npm"
[[ ! -x "$NPM_BIN" ]] && NPM_BIN="$(command -v npm)"
export PATH="$(dirname "$NODE_BIN"):$PATH"
echo "[检查] Node.js: ${NODE_BIN} ($("$NODE_BIN" -v))"

cd "$ROOT"
echo ""
echo "── 执行 4 项核心引擎单元测试 ──"
"$NODE_BIN" --test "$ROOT/test/injector.test.mjs"

echo ""
echo "── 编译自包含原生菜单栏应用 AntigravityZH.app ──"
bash "$ROOT/menubar/build.sh"

INSTALL_LA=0
if [[ "$MODE" == "--with-launchagent" ]]; then
  INSTALL_LA=1
elif [[ "$MODE" == "--no-launchagent" ]]; then
  INSTALL_LA=0
elif [[ -t 0 ]]; then
  echo ""
  read -r -p "是否注册 macOS LaunchAgent 开机自启并立即拉起菜单栏？[y/N]: " ANS
  [[ "$ANS" =~ ^[Yy]$ ]] && INSTALL_LA=1
fi

if [[ "$INSTALL_LA" -eq 1 ]]; then
  bash "$ROOT/scripts/install-launchagent.sh" install "$ROOT/dist/AntigravityZH.app"
fi

echo ""
echo "── 安装后健康检查 ──"
APP_BUNDLE="$ROOT/dist/AntigravityZH.app"
APP_BIN="$APP_BUNDLE/Contents/MacOS/AntigravityZH"
BUNDLED_ENGINE="$APP_BUNDLE/Contents/Resources/engine/server.mjs"
BUNDLED_DICT="$APP_BUNDLE/Contents/Resources/dict/base.json"

if [[ ! -x "$APP_BIN" ]]; then
  echo "[失败] 未检测到可执行文件: $APP_BIN" >&2
  exit 1
fi
if [[ ! -f "$BUNDLED_ENGINE" || ! -f "$BUNDLED_DICT" ]]; then
  echo "[失败] App Bundle 内部 Resources 未包含完整 engine/dict 资源！" >&2
  exit 1
fi
echo "[通过] 自包含菜单栏应用就绪: $APP_BUNDLE (支持直接拖入 /Applications 独立运行)"

DICT_CHECK="$("$NODE_BIN" -e '
  const fs = require("fs");
  const base = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
  const pats = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
  console.log(Object.keys(base).length + " 词条 / " + pats.length + " 动态规则");
' "$BUNDLED_DICT" "$APP_BUNDLE/Contents/Resources/dict/patterns.json")"
echo "[通过] 内置词库完整性校验: ${DICT_CHECK}"

if [[ -d "/Applications/Antigravity.app" || -d "${HOME}/Applications/Antigravity.app" ]]; then
  echo "[通过] 已检测到本机 Antigravity 客户端"
else
  echo "[提示] 暂未在 /Applications 或 ~/Applications 检测到 Antigravity.app，安装官方客户端后点开菜单栏即可自动接管。"
fi

echo ""
echo "=========================================================="
echo "  Antigravity ZH 编译与校验全部通过！"
echo "  启动菜单栏: open \"$APP_BUNDLE\""
echo "  或拖入应用: cp -R \"$APP_BUNDLE\" /Applications/ && open /Applications/AntigravityZH.app"
echo "  一键卸载:   ./uninstall.sh"
echo "=========================================================="
