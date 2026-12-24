# AI Token Ledger

零私有依赖、开箱即用的全平台 AI Token 消耗与官方 API 等额账单开源工具。

无论日常使用的是月付重度订阅（Google AI Ultra / Antigravity、Claude Max / Claude Code、ChatGPT Pro / Codex CLI），还是自建多上游聚合网关（Sub2API PostgreSQL），`ai-token-ledger` 都能一键在本地只读扫描全平台真实会话转录日志，精确去重、硬核平账，并按各模型官方 API 标价折算等效美元与人民币账单，同时生成苹果日光简洁风交互式时间曲线看板与超清分享长图。

## 10 秒零数据尝鲜预览（`--demo` 旗舰演示模式 + 2026 算力回本炫耀卡）

即使在刚刚克隆仓库、没有任何本地 AI 历史日志的全新电脑上，也可以直接附加 `--demo` 参数，立即体验内置的 90 天 `1.48B Tokens`（等效官方 API `$6,190 / ¥44,877`）跨厂商旗舰合成账单、中英双语交互式看板，以及一键生成**黑金百夫长算力卡（Obsidian Centurion）**与**赛博热敏超市长小票（Cyber Thermal Receipt）**：

```bash
# macOS / Linux
python3 token_ledger.py summary --demo
python3 token_ledger.py web --demo --port 8795
python3 token_ledger.py card --demo --style blackgold --lang en --out ./centurion-2026.png
python3 token_ledger.py card --demo --style receipt --lang zh --out ./thermal-receipt-2026.png

# 导入 ChatGPT / Claude 网页版 / DeepSeek 官方导出的 conversations.json
python3 token_ledger.py summary --import-json ~/Downloads/conversations.json
python3 token_ledger.py card --import-json ~/Downloads/conversations.json --style blackgold --out ./my-web-ai-card.png

# Windows (PowerShell / CMD)
python token_ledger.py summary --demo
python token_ledger.py web --demo --port 8795
python token_ledger.py card --demo --style blackgold --lang en --out .\centurion-2026.png
```

同时，直接运行 `python3 token_ledger.py web --port 8795` 打开网页端：
- 支持 **`EN / 中文` 双语自适应与顶栏一键切换**（英文主显 `$USD` 与 `B/M/K`，中文主显 `¥/$` 与 `亿/万`）；
- 支持直接**将 ChatGPT / Claude / DeepSeek 导出的 `conversations.json` 拖入浏览器窗口**即时解析并入总账；
- 顶栏点击 **`Generate 2026 Wrapped Card / 生成 2026 算力炫耀卡`** 即可打开纯前端 Canvas 2x 超清制卡工坊，切换「黑金百夫长 / 赛博热敏小票」×「`16:9` / `3:4` 画幅」×「月度订阅回本倍率计算器（或硅谷显卡慈善股东印章）」，一键下载 PNG 并复制 X / 小红书晒单文案。

## 核心特性

1. **四大来源全自动只读采集与精确去重（纯 Python 标准库零必装依赖即可跑通本地三源）**
   - **Google Antigravity（`collectors/antigravity.py`）**：自动扫描 `~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl`，解析每条 `PLANNER_RESPONSE` 与 `CHECKPOINT` 等含 Token 步骤的 `created_at`、`model`、`input_tokens`、`cache_read_tokens`、`output_tokens`，严格按 `(conversation_id, step_index)` 去重，支持同会话检查点模型自动继承与模型家族归类（Gemini 4 Carbon / Neon / Hydrogen / Helium、Gemini 2.5 Pro / Flash 及内置 Claude 模型池）。
   - **Claude Code（`collectors/claude_code.py`）**：自动扫描 `~/.claude/projects/**/*.jsonl`，严格按 `message.id` 聚合最终快照（彻底杜绝流式续写与转录重放导致的翻倍虚高），细分 5 分钟与 1 小时缓存写入（`ephemeral_1h_input_tokens`）差异化计价。
   - **OpenAI Codex CLI（`collectors/codex_cli.py`）**：自动扫描 `~/.codex/sessions/**/*.jsonl` 与可选已归档 `state_5.sqlite`，精确将嵌在 `input_tokens` 内的 `cached_input_tokens` 拆分进 `cache_read` 桶，防止未命中输入费用虚高，并自动按模型前缀区分 OpenAI 云端模型（`gpt*` / `o1*` / `o3*` / `o4*` / `codex*`）与本地开源推理模型（`qwen*` / `llama*` / `deepseek*` / `glm*`）。
   - **Sub2API PostgreSQL 网关（`collectors/sub2api_pg.py`，可选插件）**：配置 `SUB2API_PG_DSN` 或 `config.yaml` 时读取 `usage_logs`，并按 `session_id` 与本地 `claude_code` / `codex_cli` 会话执行零交集排他去重——凡已在网关记账的会话，本地订阅侧自动跳过，绝不双计；未配置网关时终端与网页自动隐藏网关行，保持界面清爽。
   - **可选跨机 SSH 汇总（`collectors/ssh_fleet.py`）**：通过 `config/hosts.json`（参考 `config/hosts.example.json`）配置多台开发机（台式工作站 + 笔记本 + 远程主机），通过 SSH 标准输入动态投递纯标准库采集逻辑（完整兼容 macOS 原生 `/usr/bin/python3` 3.9.6 非登录 SSH 环境），远端无需预装；未配置时默认零配置秒扫本机。

2. **官方 API 单价折算与硬核平账校验（`config/pricing.json` + `ledger/reconcile.py`）**
   - 内置完整清晰的 `config/pricing.json`，涵盖 Anthropic、Google、OpenAI 与主流开源模型官方 API 标价（USD / 1M Tokens：Input、Output、Cache Write 5m/1h、Cache Read），支持后缀归一化、模糊前缀匹配、LiteLLM 单价表兼容与用户自定义覆盖，默认汇率 `1 USD = 7.25 CNY`（可通过 `--usd-to-cny` 或 `LEDGER_USD_TO_CNY` 自定义）。
   - **零差额硬核平账自检**：每次聚合强制断言 `input + output + cache_write + cache_read == total_tokens`、各采集源之和等于总计、各厂商与各模型之和等于总计、日度与月度时间轴累计终点等于总计、本地会话与网关会话交集恒为 `0`。任何一项出现 1 Token 偏差立即抛出 `ReconciliationError`。

3. **三大交付形态**
   - **命令行终端报表（`summary` / `json`）**：秒级打印总 Token、等效美元与人民币账单、提示词缓存命中率、三大厂商分账与 Top 模型排行，或输出标准 JSON 供外部面板调用。
   - **苹果日光风本地交互式看板（`web`）**：零外部依赖启动本地 HTTP 看板（`#f5f5f7` 日光画布 + `#ffffff` 纯白卡片 + 思源黑体 `"Source Han Sans SC"` + 等宽数字 `tabular-nums`），内置五大核心指标、Anthropic / Google / OpenAI 堆叠单调三次样条生长曲线（支持按月/按日切换、悬停游标检视与生长动画重播）及**一键隐私脱敏截图模式**（接口与界面双重匿名化本机目录）。
   - **2x / 4x 超清分享长图（`card`）**：自动发现 macOS / Linux / Windows 已安装的 Google Chrome、Chromium 或 Microsoft Edge，通过隔离临时配置目录 `--headless` 直出视网膜级高清长图 PNG；无浏览器环境自动回退输出独立可打印单文件 HTML。

## 环境要求

- Python `3.9+`（完整兼容 macOS 系统自带 `/usr/bin/python3` 3.9.6 至 Python 3.13+；本地三大来源采集、平账引擎、JSON 输出、Web 交互看板与独立 HTML 卡片均 **100% 仅依赖 Python 标准库**，无需 `pip install` 任何第三方包）。
- 可选扩展：
  - 连接 Sub2API PostgreSQL 网关时可选安装：`pip install "psycopg[binary]"`
  - 渲染 PNG 长图时自动探测系统已安装的 Google Chrome / Chromium / Microsoft Edge（含 Windows `Program Files` 与 `LocalAppData` 标准路径）。

## 快速上手

注：在 Windows PowerShell 或 CMD 中，请将下方命令中的 `python3` 替换为 `python`。

### 1. 终端查看本机真实算力账单

```bash
# 查看今日 Token 消耗与等效 API 账单
python3 token_ledger.py summary --period today

# 查看近 7 天 / 近 30 天 / 全周期累计总账单
python3 token_ledger.py summary --period 7d
python3 token_ledger.py summary --period 30d
python3 token_ledger.py summary --period all

# 自定义时间区间与自定义汇率
python3 token_ledger.py summary --period 2026-01-01..2026-12-31 --usd-to-cny 7.25
```

### 2. 启动苹果日光风交互式 Web 看板

```bash
python3 token_ledger.py web --port 8795
```

浏览器打开 `http://127.0.0.1:8795` 即可交互切换 `今日 / 近 7 天 / 近 30 天 / 全周期`、`按月 / 按日` 累计生长曲线与单期柱状分布，点击右上角「隐私脱敏模式」即可从接口层匿名化所有本机目录与节点名称后直接公开截图。

### 3. 生成超清分享长图 PNG

```bash
# 生成全周期 2x 超清长图（默认自动开启路径隐私脱敏）
python3 token_ledger.py card --period all --out ./my-annual-ledger.card.png

# 生成今日 4x 超高清日报长图
python3 token_ledger.py card --period today --scale 4 --out ./today-usage.card.png
```

### 4. 导出标准化 JSON 供个人面板或自动化调用

```bash
python3 token_ledger.py json --period all --privacy --out ./ledger.report.json
```

### 5. 一键安装为 AI Agent 技能（Antigravity / Claude Code / Codex）

运行内置安装脚本即可自动将当前仓库路径写入 `~/.agents/skills/ai-token-ledger/SKILL.md` 与 `~/.claude/skills/ai-token-ledger/SKILL.md`，此后对 AI 助手说一句「查一下我今年烧了多少 Token」即可自动调用：

```bash
# macOS / Linux
./install.sh

# Windows PowerShell
.\install.ps1
```

需要让 AI 帮你定制私有模型单价、接入其他本地编程助手日志或修改长图版式时，可直接让 AI 阅读仓库根目录的 [AGENTS.md](AGENTS.md)。

## 可选进阶配置

### 接入 Sub2API PostgreSQL 网关并自动跨源去重

```bash
export SUB2API_PG_DSN="postgresql://readonly_user:password@127.0.0.1:5432/sub2api"
python3 token_ledger.py summary --period all
```

或者直接指定 Sub2API 的 `config.yaml`：

```bash
python3 token_ledger.py summary --period today --sub2api-config /path/to/sub2api/config.yaml
```

### 多台开发机跨机 SSH 汇总

将 `config/hosts.example.json` 复制为 `config/hosts.json`（已被 `.gitignore` 忽略），填入各台开发机的 `ssh_target` 并将 `enabled` 设为 `true`，运行任意命令时即会自动汇总多机账单。

### 自定义模型单价覆盖

新建 `config/pricing.local.json`（仅需填写要覆盖或新增的模型，单位为 USD / 1M Tokens），通过 `--pricing-override config/pricing.local.json` 传入：

```json
{
  "usd_to_cny": 7.25,
  "models": {
    "my-custom-model": {
      "vendor": "OpenAI",
      "family": "Custom Finetune",
      "input": 2.0,
      "output": 8.0,
      "cache_write": 2.0,
      "cache_read": 0.2
    }
  }
}
```

## 目录结构

```text
ai-token-ledger/
├── LICENSE                     # MIT 开源许可证
├── README.md                   # 简体中文说明文档
├── AGENTS.md                   # AI 代理二次开发、扩展新日志源与定制指南
├── install.sh                  # macOS / Linux 一键安装 Agent Skill 脚本
├── install.ps1                 # Windows PowerShell 一键安装 Agent Skill 脚本
├── token_ledger.py             # CLI 命令行总入口 (summary / json / web / card / --demo)
├── config/
│   ├── pricing.json            # 官方 API 标价表与模糊前缀映射规则
│   └── hosts.example.json      # 可选多机 SSH 汇总配置模板
├── collectors/
│   ├── __init__.py             # UsageEvent、CollectorResult 与 Fuzz 安全解析函数
│   ├── antigravity.py          # Google Antigravity 本地转录采集与去重
│   ├── claude_code.py          # Claude Code 转录采集、message.id 去重与 1h 缓存细分
│   ├── codex_cli.py            # Codex CLI 会话与 SQLite 采集、缓存输入拆分与本地模型分流
│   ├── sub2api_pg.py           # 可选 Sub2API PostgreSQL 采集与网关 session_id 提取
│   └── ssh_fleet.py            # 可选免安装跨机 SSH 汇总器 (兼容 Python 3.9+)
├── ledger/
│   ├── __init__.py
│   ├── demo_data.py            # 90 天多厂商跨三厂纯合成演示账单生成器
│   ├── pricing.py              # 多级归一化与前缀匹配折算引擎
│   ├── reconcile.py            # 多源聚合、零交集校验与四桶守恒平账断言
│   ├── web_server.py           # 零外部依赖苹果日光风交互式 Web 看板服务
│   └── card_renderer.py        # 独立 HTML 与跨平台 Chrome/Edge Headless 长图渲染器
├── skill/
│   └── SKILL.md                # AI Agent 一句话查账单技能模板
└── tests/
    └── test_ledger.py          # 全链路单元测试与畸形输入 Fuzz 测试套件
```

## 运行单元测试

```bash
python3 -m unittest discover -s tests -v
```

## 开源许可

本项目采用 [MIT License](LICENSE) 开源许可。所有日志解析均在本地只读完成，不收集、不上传任何对话正文、提示词或密钥。
