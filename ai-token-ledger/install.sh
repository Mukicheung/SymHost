#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_SKILL="${REPO_DIR}/skill/SKILL.md"

if [[ ! -f "${SRC_SKILL}" ]]; then
  echo "错误: 未找到技能源文件 ${SRC_SKILL}" >&2
  exit 1
fi

TARGETS=(
  "${HOME}/.agents/skills/ai-token-ledger"
  "${HOME}/.claude/skills/ai-token-ledger"
)

RENDERED="$(python3 - "${SRC_SKILL}" "${REPO_DIR}" <<'PY'
import pathlib, sys
src = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
repo = sys.argv[2]
sys.stdout.write(src.replace("<REPO_DIR>", repo))
PY
)"

for dir in "${TARGETS[@]}"; do
  mkdir -p "${dir}"
  printf '%s\n' "${RENDERED}" > "${dir}/SKILL.md"
  echo "已安装技能至: ${dir}/SKILL.md"
done

echo "安装完成。现在可在 Antigravity / Claude Code / Codex 中直接询问今日或全周期 Token 账单。"
