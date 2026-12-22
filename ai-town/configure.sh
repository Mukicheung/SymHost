#!/usr/bin/env bash
# AI 小镇（AI Town）一键初始化配置脚本
# 支持交互式引导与命令行参数模式：
#   1. 精确替换 iOS 客户端、小组件与服务目录的 Bundle Identifier 及 Apple Team ID
#   2. 生成 macOS 网关配置文件 ~/.config/aitown-gate/config.json（自动生成随机强口令）
#   3. 使用 Python plistlib 安全生成含完整 PATH 且日志指向 ~/Library/Logs/ 的 LaunchAgent plist（兼容含空格/& 路径）
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

BUNDLE_ID=""
TEAM_ID=""
GATE_PORT="8886"
PROJECTS_DIR="${HOME}/Projects"
GATE_PASSWORD=""
NON_INTERACTIVE=0
INSTALL_LAUNCHD=0
SKIP_XCODE=0

usage() {
  cat <<'EOF'
用法: ./configure.sh [选项]

选项:
  --bundle-id <id>       设置 iOS 主应用 Bundle ID（默认: com.example.aitown，Widget 自动设为 <id>.widget）
  --team-id <team>       设置 Apple Developer Team ID（免费个人账号或暂不设置可留空 ""）
  --port <port>          设置 macOS 网关监听端口（默认: 8886）
  --projects-dir <dir>   设置默认本地项目根目录（默认: ~/Projects）
  --password <pw>        设置网关访问密码（默认自动生成随机口令）
  --skip-xcode           跳过 Xcode 工程包名与签名团队替换
  --install-launchd      将生成的网关 LaunchAgent 写入 ~/Library/LaunchAgents 并提示加载方式
  -y, --non-interactive  非交互模式，未传参数直接使用默认值
  -h, --help             查看帮助说明
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle-id) BUNDLE_ID="${2:-}"; shift 2 ;;
    --team-id) TEAM_ID="${2:-}"; shift 2 ;;
    --port) GATE_PORT="${2:-8886}"; shift 2 ;;
    --projects-dir) PROJECTS_DIR="${2:-}"; shift 2 ;;
    --password) GATE_PASSWORD="${2:-}"; shift 2 ;;
    --skip-xcode) SKIP_XCODE=1; shift ;;
    --install-launchd) INSTALL_LAUNCHD=1; shift ;;
    -y|--non-interactive) NON_INTERACTIVE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "未知参数: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ "$NON_INTERACTIVE" -eq 0 ]]; then
  echo "=== AI 小镇（AI Town）初始化配置向导 ==="
  if [[ "$SKIP_XCODE" -eq 0 ]]; then
    read -r -p "1. iOS Bundle Identifier [com.example.aitown]: " input_bid
    BUNDLE_ID="${BUNDLE_ID:-${input_bid:-com.example.aitown}}"
    read -r -p "2. Apple Team ID（免费账号或稍后在 Xcode 选择可直接回车留空）[${TEAM_ID}]: " input_tid
    TEAM_ID="${TEAM_ID:-${input_tid:-}}"
  fi
  read -r -p "3. macOS 网关监听端口 [${GATE_PORT}]: " input_port
  GATE_PORT="${input_port:-${GATE_PORT}}"
  read -r -p "4. 本机项目工作区根目录 [${PROJECTS_DIR}]: " input_proj
  PROJECTS_DIR="${input_proj:-${PROJECTS_DIR}}"
  read -r -p "5. 网关访问密码（直接回车自动生成随机强口令）: " input_pw
  GATE_PASSWORD="${GATE_PASSWORD:-${input_pw:-}}"
fi

BUNDLE_ID="${BUNDLE_ID:-com.example.aitown}"
PROJECTS_DIR="${PROJECTS_DIR/#\~/$HOME}"

if [[ "$SKIP_XCODE" -eq 0 ]]; then
  python3 - "$ROOT_DIR" "$BUNDLE_ID" "$TEAM_ID" <<'PY'
import pathlib, re, sys

root = pathlib.Path(sys.argv[1])
new_bid = sys.argv[2].strip()
new_team = sys.argv[3].strip()

if not re.match(r"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$", new_bid):
    raise SystemExit(f"Bundle ID 格式不合法: {new_bid}")

pbx = root / "ios/AITown.xcodeproj/project.pbxproj"
txt = pbx.read_text(encoding="utf-8")

# 提取当前主工程 Bundle ID 前缀以支持重复运行 configure.sh
all_bids = re.findall(r"PRODUCT_BUNDLE_IDENTIFIER = ([A-Za-z0-9.-]+);", txt)
old_bid = "com.example.aitown"
for cand in all_bids:
    if cand.endswith(".widget"):
        old_bid = cand[:-7]
        break
    if cand.endswith(".uitests"):
        old_bid = cand[:-8]
        break
    old_bid = cand

# 边界精确匹配：仅匹配完整 old_bid 或其已知项目后缀，绝不误伤 com.apple.product-type 等系统标识
KNOWN_SUFFIXES = r"(?:\.(?:widget|uitests|shared|widget-bridge|widget-snapshot|widget-auth|widget-ui|refresh|login|cache|gate|console|fleet))?"
BID_PATTERN = re.compile(
    rf"(?<![A-Za-z0-9_.-]){re.escape(old_bid)}({KNOWN_SUFFIXES})(?=\.json\b|(?![A-Za-z0-9_.-]))"
)

targets = [
    pbx,
    root / "ios/Shared/TownShared.swift",
    root / "ios/Support/AITown.entitlements",
    root / "ios/Support/AITownWidget.entitlements",
    root / "ios/Support/Info.plist",
    root / "ios/AITown/App/AITownApp.swift",
    root / "ios/AITown/App/OrientationManager.swift",
    root / "ios/AITown/Data/Keychain.swift",
    root / "ios/AITown/Data/LocalCache.swift",
    root / "web-console/catalog.example.json",
    root / "web-console/catalog.json",
]

for fp in targets:
    if not fp.is_file():
        continue
    content = fp.read_text(encoding="utf-8")
    if old_bid != new_bid:
        content = BID_PATTERN.sub(lambda m: new_bid + (m.group(1) or ""), content)
    if fp == pbx:
        team_val = f'"{new_team}"' if not new_team else new_team
        content = re.sub(r"DEVELOPMENT_TEAM = [^;]*;", f"DEVELOPMENT_TEAM = {team_val};", content)
    fp.write_text(content, encoding="utf-8")

print(f"[Xcode] 已精确更新 Bundle ID 为 {new_bid}（Widget: {new_bid}.widget），Team ID: {new_team or '空（Xcode 自动管理）'}")
PY
fi

CONF_DIR="${GATE_CONF_DIR:-${HOME}/.config/aitown-gate}"
mkdir -p "$CONF_DIR"
chmod 700 "$CONF_DIR"

if [[ -z "$GATE_PASSWORD" ]]; then
  if [[ -f "${CONF_DIR}/config.json" ]]; then
    EXISTING_PW="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("password",""))' "${CONF_DIR}/config.json" 2>/dev/null || true)"
    GATE_PASSWORD="${EXISTING_PW}"
  fi
  if [[ -z "$GATE_PASSWORD" ]]; then
    GATE_PASSWORD="$(python3 -c 'import secrets; print(secrets.token_urlsafe(12))')"
  fi
fi

python3 - "${CONF_DIR}/config.json" "$GATE_PASSWORD" "$PROJECTS_DIR" <<'PY'
import json, os, pathlib, sys

cfg_path = pathlib.Path(sys.argv[1])
pw, proj_dir = sys.argv[2], sys.argv[3]
data = {}
if cfg_path.is_file():
    try:
        loaded = json.loads(cfg_path.read_text(encoding="utf-8"))
        if isinstance(loaded, dict):
            data = loaded
    except Exception:
        data = {}
data["password"] = pw
data["projects_dir"] = proj_dir
tmp = cfg_path.with_suffix(".json.tmp")
fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w", encoding="utf-8") as fh:
    json.dump(data, fh, ensure_ascii=False, indent=2)
    fh.write("\n")
tmp.replace(cfg_path)
PY
echo "[Gateway] 已写入网关配置: ${CONF_DIR}/config.json（访问口令: ${GATE_PASSWORD}）"

NODE_BIN="$(command -v node || true)"
if [[ -z "$NODE_BIN" ]]; then
  for cand in /opt/homebrew/bin/node /usr/local/bin/node; do
    if [[ -x "$cand" ]]; then NODE_BIN="$cand"; break; fi
  done
  NODE_BIN="${NODE_BIN:-/opt/homebrew/bin/node}"
fi

LOG_DIR="${HOME}/Library/Logs"
mkdir -p "$LOG_DIR"
PLIST_LABEL="${BUNDLE_ID}.gate"
GEN_PLIST="${ROOT_DIR}/gateway/launchd/${PLIST_LABEL}.local.plist"

python3 - "$GEN_PLIST" "$PLIST_LABEL" "$NODE_BIN" "${ROOT_DIR}/gateway/gate.mjs" "$HOME" "$GATE_PORT" "$PROJECTS_DIR" "$LOG_DIR" <<'PY'
import pathlib, plistlib, sys

out_fp = pathlib.Path(sys.argv[1])
label, node_bin, gate_js, home_dir, port_str, proj_dir, log_dir = sys.argv[2:9]

out_fp.parent.mkdir(parents=True, exist_ok=True)
full_path = f"{home_dir}/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

plist_obj = {
    "Label": label,
    "ProgramArguments": [node_bin, gate_js],
    "WorkingDirectory": str(pathlib.Path(gate_js).parent),
    "EnvironmentVariables": {
        "HOME": home_dir,
        "PATH": full_path,
        "PORT": str(port_str),
        "AITOWN_PROJECTS_DIR": proj_dir,
    },
    "RunAtLoad": True,
    "KeepAlive": True,
    "StandardOutPath": str(pathlib.Path(log_dir) / "aitown-gate.out.log"),
    "StandardErrorPath": str(pathlib.Path(log_dir) / "aitown-gate.err.log"),
}

out_fp.write_bytes(plistlib.dumps(plist_obj, fmt=plistlib.FMT_XML, sort_keys=False))
PY

echo "[LaunchAgent] 已生成本地自启模板: ${GEN_PLIST}"

if [[ "$INSTALL_LAUNCHD" -eq 1 ]]; then
  DEST_PLIST="${HOME}/Library/LaunchAgents/${PLIST_LABEL}.plist"
  mkdir -p "${HOME}/Library/LaunchAgents"
  cp "$GEN_PLIST" "$DEST_PLIST"
  echo "[LaunchAgent] 已写入 ${DEST_PLIST}，如需启用常驻可执行: launchctl bootstrap gui/\$(id -u) \"${DEST_PLIST}\""
fi

echo "=== 配置完成 ==="
echo "下一步:"
echo "  1. 一键启动全栈（网关 + 桌面总控台）: \"${ROOT_DIR}/start.sh\""
echo "  2. 打开 iOS 工程（需 Xcode 26.0+）: open \"${ROOT_DIR}/ios/AITown.xcodeproj\""
