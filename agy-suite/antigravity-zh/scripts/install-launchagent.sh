#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-install}"
CUSTOM_APP="${2:-}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LABEL="io.opensource.antigravity-zh"
PLIST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
LOG_FILE="${HOME}/Library/Logs/antigravity-zh-menubar.log"

mkdir -p "${HOME}/Library/LaunchAgents" "${HOME}/Library/Logs"

if [[ "$ACTION" == "disable-only" ]]; then
  rm -f "$PLIST"
  echo "[完成] 已移除开机自启动配置（保持当前运行进程不中断）: $LABEL"
  exit 0
fi

if [[ "$ACTION" == "uninstall" ]]; then
  rm -f "$PLIST"
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  echo "[完成] 已卸载开机自启动: $LABEL"
  exit 0
fi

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
  )

  local bin maj
  for bin in "${candidates[@]}"; do
    if [[ -n "$bin" && -x "$bin" ]]; then
      maj="$("$bin" -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
      if [[ "$maj" =~ ^[0-9]+$ ]] && [[ "$maj" -ge 20 ]]; then
        printf '%s\n' "$bin"
        return 0
      fi
    fi
  done
  return 1
}

NODE_BIN="$(find_node20 || true)"
if [[ -z "$NODE_BIN" ]]; then
  echo "[错误] 未检测到 Node.js 20+，无法生成 LaunchAgent。" >&2
  exit 1
fi
NODE_DIR="$(dirname "$NODE_BIN")"

APP_BUNDLE="$CUSTOM_APP"
if [[ -z "$APP_BUNDLE" ]]; then
  if [[ -d "/Applications/AntigravityZH.app" ]]; then
    APP_BUNDLE="/Applications/AntigravityZH.app"
  else
    APP_BUNDLE="$ROOT/dist/AntigravityZH.app"
  fi
fi

APP_BIN="$APP_BUNDLE/Contents/MacOS/AntigravityZH"
APP_RES="$APP_BUNDLE/Contents/Resources"
[[ ! -d "$APP_RES/engine" ]] && APP_RES="$ROOT"

if [[ ! -x "$APP_BIN" ]]; then
  echo "[错误] 未找到已编译菜单栏可执行文件: $APP_BIN" >&2
  echo "       请先运行 ./install.sh 或 npm run build:app" >&2
  exit 1
fi

# 使用 Node 对所有路径参数执行严格 XML 转义，兼容含空格、&、引号等特殊路径
"$NODE_BIN" - "$PLIST" "$LABEL" "$APP_BIN" "$APP_RES" "$HOME" "$NODE_DIR" "$LOG_FILE" << 'JSPLIST'
const fs = require('fs');
const [plistPath, label, appBin, appRes, homeDir, nodeDir, logFile] = process.argv.slice(2);
const esc = (s) => String(s)
  .replace(/&/g, '&amp;')
  .replace(/</g, '&lt;')
  .replace(/>/g, '&gt;')
  .replace(/"/g, '&quot;')
  .replace(/'/g, '&apos;');
const pathEnv = `${nodeDir}:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`;
const xml = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>${esc(label)}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${esc(appBin)}</string>
  </array>
  <key>WorkingDirectory</key>
  <string>${esc(appRes)}</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>HOME</key>
    <string>${esc(homeDir)}</string>
    <key>AGY_ZH_ROOT</key>
    <string>${esc(appRes)}</string>
    <key>PATH</key>
    <string>${esc(pathEnv)}</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
  <key>StandardOutPath</key>
  <string>${esc(logFile)}</string>
  <key>StandardErrorPath</key>
  <string>${esc(logFile)}</string>
</dict>
</plist>
`;
fs.writeFileSync(plistPath, xml, 'utf8');
JSPLIST

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
sleep 0.5
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "[完成] 已启用开机自启动: $LABEL ($APP_BIN)"
