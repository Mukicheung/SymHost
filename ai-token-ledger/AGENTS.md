# AGENTS.md — AI 代理协作与定制开发指南

本文档面向所有在此仓库协助用户定制或扩展功能的 AI 编程代理（Google Antigravity、Claude Code、OpenAI Codex CLI、Cursor、Windsurf 等）。修改任何代码前，请先阅读并严守以下架构契约与硬核平账红线。

## 一、目录与模块职责

- `token_ledger.py`：命令行唯一总入口，提供 `summary`、`json`、`web`、`card` 四个子命令及 `--demo`、`--privacy` 等全局参数。
- `config/pricing.json`：官方 API 单价表（单位：USD / 1M Tokens，含 `input`、`output`、`cache_write`、`cache_write_1h`、`cache_read`）与 `prefix_fallbacks` 前缀匹配规则。
- `config/hosts.example.json`：可选跨机 SSH 汇总模板（用户复制为 `config/hosts.json` 后生效，`.gitignore` 已默认排除 `config/hosts.json` 防止泄露主机信息）。
- `collectors/__init__.py`：定义标准化事件结构 `UsageEvent`、采集器返回结构 `CollectorResult`，以及防畸形日志崩溃的安全解析工具（`as_dict`、`safe_int`、`safe_nonneg_int`、`safe_str`、`safe_parse_timestamp`）。
- `collectors/antigravity.py`：扫描 `~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl`，按 `(conversation_id, step_index)` 去重并自动继承检查点模型。
- `collectors/claude_code.py`：扫描 `~/.claude/projects/**/*.jsonl`，按 `message.id` 去重，拆分 5m / 1h 缓存写入。
- `collectors/codex_cli.py`：扫描 `~/.codex/sessions/**/*.jsonl` 与可选 `state_5.sqlite`，将 `cached_input_tokens` 从 `input_tokens` 拆分进 `cache_read_tokens`，区分云端与本地开源模型。
- `collectors/sub2api_pg.py`：可选 Sub2API PostgreSQL 采集器，提取 `gateway_sessions` 供本地 CLI 零交集排他去重。
- `collectors/ssh_fleet.py`：通过 SSH 标准输入投递纯标准库采集脚本的多机汇总器。
- `ledger/pricing.py`：模型价格解析引擎（精确匹配 -> 后缀剥离 -> 前缀回退 -> LiteLLM 单价表兼容）。
- `ledger/reconcile.py`：多源聚合器与 `verify_reconciliation()` 零差额平账强校验器。
- `ledger/demo_data.py`：90 天跨三大厂商多厂商 纯合成演示数据生成器（供 `--demo` 与空机一键预览使用）。
- `ledger/web_server.py`：零外部依赖本地交互看板（苹果日光简洁风 `#f5f5f7` + `#ffffff` + 思源黑体 + 单调三次样条生长曲线）。
- `ledger/card_renderer.py`：独立可打印 HTML 与 Chrome / Chromium / Edge `--headless` 2x/4x 长图渲染器。
- `tests/test_ledger.py`：全链路单元测试与畸形日志 Fuzz 防崩溃测试套件。

## 二、不可违背的三条工程铁律

1. **零差额平账守恒定律**：
   任何新增采集器或修改分桶逻辑后，每一条 `UsageEvent` 与最终聚合报文都必须严格满足：
   `input_tokens + output_tokens + cache_write_5m_tokens + cache_write_1h_tokens + cache_read_tokens == total_tokens`
   且各来源之和、各厂商之和、各模型之和、日度/月度时间轴累计终点必须与全局 `total_tokens` 完全相等（差额严格为 `0`），否则 `verify_reconciliation()` 会立即抛出 `ReconciliationError`。
2. **Python 3.9+ 纯标准库零依赖兼容**：
   所有核心模块顶部必须保留 `from __future__ import annotations`，禁止使用 `@dataclass(slots=True)`（Python 3.10+ 专属语法会导致 macOS 原生 `/usr/bin/python3` 3.9.6 及跨机非登录 SSH 执行崩溃），禁止在运行时 `isinstance(x, A | B)` 中使用 `|`，禁止引入第三方必装包。
3. **Fuzz 容错与只读隐私安全**：
   所有文件读取必须捕获 `OSError`（应对 `chmod 000` 或损坏软链），所有 JSON 行必须校验 `isinstance(obj, dict)`，嵌套字典一律走 `as_dict()`，数值与时间戳一律走 `safe_nonneg_int()` 与 `safe_parse_timestamp()`。绝不上传、不持久化保存任何用户的对话原文或真实工作区路径。

## 三、常见定制场景与可直接复用的 Prompt 模板

### 场景 1：新增或修改自定义模型单价与汇率

优先引导用户创建独立的 `config/pricing.local.json`（已被 `.gitignore` 忽略）并通过 `--pricing-override config/pricing.local.json` 加载，或直接按 `config/pricing.json` 结构补充新模型。

用户可直接发给 AI 代理的 Prompt 模板：
```text
请帮我在 ai-token-ledger 中新建 config/pricing.local.json，将汇率设为 1 USD = 7.20 CNY，并新增模型 my-company-sonnet（归属 Anthropic，每百万 Token 单价：输入 $3.0、输出 $15.0、缓存写 $3.75、1h 缓存写 $6.0、缓存读 $0.3），最后跑一遍单测验证单价解析正确。
```

### 场景 2：接入新的本地 AI 编程工具日志（如 Cursor / Cline / Aider / Continue）

扩展步骤：
1. 在 `collectors/` 下新建 `<tool_name>.py`，读取对应工具的本地日志目录，使用 `as_dict` / `safe_nonneg_int` / `safe_parse_timestamp` 输出 `CollectorResult(source="<tool_name>", events=[UsageEvent(...)])`。
2. 若该工具日志中的 `input_tokens` 已包含缓存命中部分（类似 OpenAI API），务必先减去 `cached_tokens` 再写入 `UsageEvent.input_tokens`，将缓存部分放入 `cache_read_tokens`。
3. 在 `ledger/reconcile.py` 的 `SOURCE_LABELS` 与 `collect_and_reconcile()` 中注册该采集器（若需要跨机汇总，同步加入 `collectors/ssh_fleet.py`）。
4. 在 `tests/test_ledger.py` 中补充正常日志与畸形日志单测。

用户可直接发给 AI 代理的 Prompt 模板：
```text
请阅读 AGENTS.md 的工程铁律，在 collectors/ 下新增一个采集器解析我本机 ~/.cline/tasks/**/*.json 的 Token 用量日志，注册到 ledger/reconcile.py，并补齐单元测试与 Fuzz 畸形输入测试，确保平账差额为 0 且兼容 Python 3.9+。
```

### 场景 3：定制分享长图或 Web 看板视觉版式

视觉规范：
- 保持苹果官网日光简洁风（`#f5f5f7` 背景、`#ffffff` 卡片、`"Source Han Sans SC"` 思源黑体、`tabular-nums` 等宽数字），不使用荧光绿主色，不使用 Emoji。
- Web 看板的 SVG 堆叠生长曲线必须仅在对应厂商峰值 `> 0` 时绘制顶边描边路径，`0 Token` 空状态下分桶进度条统一渲染 `#e5e5ea` 空槽条。

用户可直接发给 AI 代理的 Prompt 模板：
```text
请阅读 AGENTS.md，在 ledger/card_renderer.py 的分享长图底部增加一栏「工作区 Top 5 排行」（开启 --privacy 时显示脱敏别名 Workspace-01..05），并用 --demo 生成测试长图验证排版无溢出。
```

## 四、提交修改前的必跑验收命令

每次完成修改后，AI 代理必须执行以下命令并确认全部通过：

```bash
# 1. 运行全套单元测试（含 Fuzz 畸形日志测试与平账校验）
python3 -m unittest discover -s tests -v

# 2. 若在 macOS 上开发，额外用系统自带 /usr/bin/python3 (3.9) 验证向下兼容性
/usr/bin/python3 -m unittest discover -s tests -v

# 3. 用内置多厂商合成样本验证 CLI 终端摘要输出正常
python3 token_ledger.py summary --demo
```
