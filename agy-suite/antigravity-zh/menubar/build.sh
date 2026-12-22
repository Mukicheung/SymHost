#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT/dist/AntigravityZH.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RES_DIR="$APP_DIR/Contents/Resources"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "[错误] AntigravityZH 菜单栏应用仅支持 macOS 编译运行。" >&2
  exit 1
fi

if ! command -v swiftc >/dev/null 2>&1; then
  echo "[错误] 未找到 swiftc 编译器，请先执行: xcode-select --install" >&2
  exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "[build] 编译 macOS 原生菜单栏应用 AntigravityZH.app ..."
swiftc \
  -O \
  -framework Cocoa \
  "$ROOT/menubar/AntigravityZH.swift" \
  -o "$MACOS_DIR/AntigravityZH"

# 将 engine / dict / scripts 完整内置进 App Bundle 的 Contents/Resources，
# 确保用户将 AntigravityZH.app 拖入 /Applications 或任意目录均可 100% 独立运行！
cp -R "$ROOT/engine" "$RES_DIR/engine"
cp -R "$ROOT/dict" "$RES_DIR/dict"
cp -R "$ROOT/scripts" "$RES_DIR/scripts"

cat > "$APP_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleDisplayName</key>
  <string>反重力汉化</string>
  <key>CFBundleExecutable</key>
  <string>AntigravityZH</string>
  <key>CFBundleIdentifier</key>
  <string>io.opensource.antigravity-zh</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>AntigravityZH</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.1.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>用于优雅通知 Antigravity 保存当前状态并退出，以便附加无损中文界面调试端口重新启动。</string>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
echo "[build] 独立完整包编译完成: $APP_DIR (可直接拖入 /Applications 独立运行)"
