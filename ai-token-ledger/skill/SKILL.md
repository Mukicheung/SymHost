---
name: ai-token-ledger
description: 统计全平台 AI Token 消耗与官方 API 等额账单（自动采集 Google Antigravity、Claude Code、OpenAI Codex CLI 与可选 Sub2API 网关，支持终端报表、标准化 JSON、苹果日光风交互看板与超清分享长图 PNG，内置 --demo 多厂商示例预览）。当用户询问今日/本周/本月/年度消耗了多少 Token、换算 API 账单多少钱、各家模型占比或生成算力账单长图时触发。
---

# AI Token Ledger 技能说明

`ai-token-ledger` 纯只读扫描本机（及可选跨机 SSH / Sub2API 网关）的四大 AI 编程与 Agent 日志来源，精确执行去重与四桶平账校验（输入 + 输出 + 缓存写入 + 缓存读取恒等于总 Token，差额为 0），并按各模型官方 API 标价折算等效美元与人民币账单。

## 快速命令

假设仓库位于 `<REPO_DIR>`（Windows 环境下将 `python3` 替换为 `python`）：

1. 查看今日或全周期终端账单摘要（新机器无数据时可加 `--demo` 预览多厂商合成示例账单）：
```bash
python3 "<REPO_DIR>/token_ledger.py" summary --period today
python3 "<REPO_DIR>/token_ledger.py" summary --period 7d
python3 "<REPO_DIR>/token_ledger.py" summary --period 30d
python3 "<REPO_DIR>/token_ledger.py" summary --period all
python3 "<REPO_DIR>/token_ledger.py" summary --demo
```

2. 输出标准化 JSON（供其他面板或自动化脚本读取，支持 `--privacy` 脱敏）：
```bash
python3 "<REPO_DIR>/token_ledger.py" json --period today --privacy
```

3. 启动本地交互式 Web 看板（默认端口 `8795`）：
```bash
python3 "<REPO_DIR>/token_ledger.py" web --port 8795
```

4. 渲染 2x / 4x 超清分享长图 PNG（默认自动开启隐私脱敏隐藏本地目录）：
```bash
python3 "<REPO_DIR>/token_ledger.py" card --period all --scale 2 --out /tmp/ai-token-card.png
```

## 汇报规范

- 明确告知总消耗 Token（含中文亿/万读数与精确千分位数字）、等效官方 API 人民币与美元金额、缓存命中率。
- 列出 Anthropic (Claude)、Google (Gemini)、OpenAI (GPT / Codex) 三大厂商的分账比例与主力消耗模型。
- 确认 `reconciliation.passed == true`（四桶与跨网关去重差额均为 0）。
- 分享图片或截图给外部时保持 `--privacy` 开启，不暴露本机工作区路径。
