#!/usr/bin/env bash
# ==========================================================
# Antigravity ZH (antigravity-zh) — 一键卸载脚本
# 用法：
#   ./uninstall.sh                # 停止菜单栏与自启项、清理本地编译产物（保留用户自定义词库）
#   ./uninstall.sh --purge-config # 同时删除 ~/.config/antigravity-zh 用户配置目录
# ==========================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PURGE="${1:-}"
API_PORT="${AGY_ZH_API_PORT:-18923}"

echo "── 正在卸载 Antigravity ZH ──"

# 1. 移除 LaunchAgent 开机自启
bash "$ROOT/scripts/install-launchagent.sh" uninstall 2>/dev/null || true

# 2. 请求运行中的本地引擎优雅退出（仅当用户运行本卸载脚本时触发）
curl -fsS -X POST --max-time 1 "http://127.0.0.1:${API_PORT}/shutdown" >/dev/null 2>&1 || true
osascript -e 'tell application id "io.opensource.antigravity-zh" to quit' >/dev/null 2>&1 || true

# 3. 清理本地编译产物
if [[ -d "$ROOT/dist" ]]; then
  rm -rf "$ROOT/dist"
  echo "[完成] 已清理编译目录: $ROOT/dist"
fi

# 4. 可选清理用户配置
if [[ "$PURGE" == "--purge-config" ]]; then
  rm -rf "${HOME}/.config/antigravity-zh"
  echo "[完成] 已删除用户配置目录: ~/.config/antigravity-zh"
else
  echo "[保留] 用户自定义词库保留于 ~/.config/antigravity-zh（如需彻底清除可加 --purge-config）"
fi

echo "[完成] Antigravity ZH 卸载完毕（官方 /Applications/Antigravity.app 从未被修改，保持原厂完整状态）。"
