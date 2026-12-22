#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="${PALIMPSEST_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
AGENT_DIR="$HOME/Library/LaunchAgents"
LOG_DIR="$HOME/Library/Logs/palimpsest"
DRY_RUN_LAUNCHD="${PALIMPSEST_SKIP_LAUNCHCTL:-0}"

case "$PROJECT_ROOT" in
  "$HOME/Downloads"*|"$HOME/Desktop"*|"$HOME/Documents"*)
    echo "注意: 当前仓库位于 macOS TCC 受保护目录 ($PROJECT_ROOT)，后台 launchd 可能被系统权限拦截。" >&2
    echo "      建议将仓库移至 ~/Projects/ 等普通目录后再安装常驻服务。" >&2
    ;;
esac

PY_BIN="$(command -v python3)"
NODE_DIR="$(dirname "$(command -v node 2>/dev/null || echo "/opt/homebrew/bin/node")")"
PG_DIR="/opt/homebrew/opt/postgresql@17/bin"
if [[ -x "$PROJECT_ROOT/scripts/doctor.sh" ]]; then
  PG_DIR="$("$PROJECT_ROOT/scripts/doctor.sh" --print-pg-bin 2>/dev/null || echo "$PG_DIR")"
  PY_BIN="$("$PROJECT_ROOT/scripts/doctor.sh" --print-python 2>/dev/null || echo "$PY_BIN")"
fi
PY_DIR="$(dirname "$PY_BIN")"

mkdir -p "$AGENT_DIR" "$LOG_DIR"
failed=0
for plist in "$PROJECT_ROOT"/ops/launchd/io.palimpsest.*.plist; do
  label="$(plutil -extract Label raw -o - "$plist")"
  if [[ "$#" -gt 0 && " $* " != *" ${label##*.} "* ]]; then
    continue
  fi
  target="$AGENT_DIR/$(basename "$plist")"
  "$PY_BIN" - "$plist" "$target" "$PROJECT_ROOT" "$LOG_DIR" "$PY_DIR" "$NODE_DIR" "$PG_DIR" <<'PY'
import plistlib
import sys
from pathlib import Path

src_path, dst_path, project_root, log_dir, py_dir, node_dir, pg_dir = sys.argv[1:]
with Path(src_path).open("rb") as fp:
    data = plistlib.load(fp)

def replace_tokens(val: str) -> str:
    return val.replace("__PALIMPSEST_HOME__", project_root).replace("__HOME_LOGS__", log_dir)

data["ProgramArguments"] = [replace_tokens(str(item)) for item in data.get("ProgramArguments", [])]
data["WorkingDirectory"] = replace_tokens(str(data.get("WorkingDirectory", project_root)))
data["StandardOutPath"] = replace_tokens(str(data.get("StandardOutPath", f"{log_dir}/launchd.log")))
data["StandardErrorPath"] = replace_tokens(str(data.get("StandardErrorPath", f"{log_dir}/launchd.err.log")))

path_entries = []
for entry in (
    f"{project_root}/.venv/bin",
    pg_dir,
    node_dir,
    py_dir,
    "/opt/homebrew/opt/postgresql@17/bin",
    "/opt/homebrew/bin",
    "/usr/local/bin",
    "/usr/bin",
    "/bin",
    "/usr/sbin",
    "/sbin",
):
    if entry and entry not in path_entries:
        path_entries.append(entry)

env_vars = dict(data.get("EnvironmentVariables") or {})
env_vars["PATH"] = ":".join(path_entries)
env_vars["PALIMPSEST_HOME"] = project_root
data["EnvironmentVariables"] = env_vars

with Path(dst_path).open("wb") as fp:
    plistlib.dump(data, fp, sort_keys=False)
PY
  chmod 644 "$target"
  plutil -lint "$target" >/dev/null
  if [[ "$DRY_RUN_LAUNCHD" == "1" ]]; then
    echo "rendered=$(basename "$target")"
    continue
  fi
  launchctl bootout "gui/$UID/$label" >/dev/null 2>&1 || true
  for _ in {1..20}; do
    if ! launchctl print "gui/$UID/$label" >/dev/null 2>&1; then break; fi
    sleep 1
  done
  launchctl enable "gui/$UID/$label"
  if launchctl bootstrap "gui/$UID" "$target"; then
    echo "loaded=$(basename "$target")"
  else
    echo "launchd_load_failed=$(basename "$target")"
    failed=1
  fi
done
if [[ "$failed" == "1" ]]; then
  echo "palimpsest_launchd_install_incomplete"
  exit 1
fi
echo "palimpsest_launchd_installed"
