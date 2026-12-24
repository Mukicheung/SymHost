# chat-recall · 零依赖全端 AI 记忆毫秒级检索引擎与年度灵魂镜像

`chat-recall` 是留白（Palimpsest）体系中的**轻量单文件记忆检索引擎**，仅依赖 Python 3.10+ 标准库内置的 `sqlite3`（FTS5），无需安装任何第三方包、无需启动数据库服务、零大模型 Token 消耗，即可把散落在本机各处的 AI 编程助手、Cursor/Windsurf IDE 与网页版导出对话实时去噪并存入本地全文索引库。

## 核心特性

1. **全平台本地与网页版对话一键覆盖**：
   - `antigravity`：`~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl` + `conversation_summaries.db`
   - `claude_code`：`~/.claude/projects/**/*.jsonl`（自动剥离 `tool_use` / `tool_result`、`thinking` 与 `isMeta` 系统注入）
   - `codex`：`~/.codex/sessions/**/*.jsonl`（自动剥离函数调用、`reasoning` 与 `<INSTRUCTIONS>` 环境包装）
   - `cursor` / `windsurf`：自动只读探测本地 `User/globalStorage/state.vscdb` 与 `User/workspaceStorage/*/state.vscdb` 中的 AI 对话与 Composer/Cascade 记录
   - **网页版 `conversations.json` 官方导出直导（`--import-json`）**：原生兼容 **ChatGPT 官方导出**、**Claude 网页版导出**与 **DeepSeek 官方导出 JSON**
   - `memory_md`：`~/.claude/projects/*/memory/*.md`、`~/.agents/memory/*.md` 及 `CHAT_RECALL_MEMORY_DIRS`
2. **`recall wrapped` 年度 AI 灵魂镜像报告（0 Token 纯本地 0.3 秒直出）**：
   - 自动鉴定 AI 协作人格（`暴躁硅基监工 Strict Supervisor`、`架构导演 System Architect`、`智械危机幸存者 Polite Survivor`、`惜字如金甲方 Minimalist Boss`）；
   - 挖掘年度最晚深夜死磕时刻、24h 熬夜光谱、多模型月度移情轨迹、年度高频灵魂关键词与总字数名著换算；
   - 本机 0 记录时自动回退内置 44 条生动开发者语料（绝不报错空退），交互报告页支持 `EN / 中文` 切换与一键导出带真实可扫仓库二维码的 `3:4` / `16:9` 高清 PNG 海报。
3. **跨会话主动联想与双目录 Skill 挂载**：
   - `--install-skill` 同时安装技能至 `~/.agents/skills/chat-recall/` 与 `~/.claude/skills/chat-recall/`；
   - `--enable-proactive` 幂等为 Gemini / Claude Code / Codex 挂载跨会话灵感主动检索准则。
4. **SQLite FTS5 + CJK Bigram + 二次原文精校**：
   - 连续汉字展开为双字 Bigram（4 字以内兼顾单字）并采用相邻短语 `MATCH`，最后做原文子串二次精校——十几万条跨端对话检索耗时通常在 2~15 ms 且零误报。

## 10 秒快速上手

### macOS / Linux

```bash
cd chat-recall

# 1. 零数据也可直接生成 2026 年度 AI 灵魂镜像报告（内置 3:4 与 16:9 海报一键导出）
python3 recall.py wrapped --demo --lang zh --out ./wrapped-2026.html

# 2. 导入 ChatGPT / Claude / DeepSeek 网页版导出的 conversations.json 并生成专属灵魂报告
python3 recall.py sync --import-json ~/Downloads/conversations.json
python3 recall.py wrapped --lang zh --out ./my-soul-mirror.html

# 3. 一键安装 recall 到 ~/.local/bin、双目录挂载 Skill、开启跨会话主动联想并注册每 10 分钟零 Token 自动同步
./install.sh --install-skill --enable-proactive --schedule

# 4. 建立全端索引并毫秒级中日英混合检索
~/.local/bin/recall sync
~/.local/bin/recall stats
~/.local/bin/recall search "FTS5 分词" --chat-only
~/.local/bin/recall context <conv_id> --step <step_index> -w 4
```

> 提示：若使用 macOS `--schedule` 后台定时同步，请勿将仓库放在 `~/Downloads`、`~/Desktop` 或 `~/Documents` 等受 macOS TCC 权限保护的目录，推荐放在 `~/Projects/` 或 `~/.local/share/`。

### Windows (PowerShell)

```powershell
cd chat-recall

# 生成年度 AI 灵魂镜像报告
python .\recall.py wrapped --demo --out .\wrapped-2026.html

# 生成 recall.cmd、双目录挂载 Skill、开启主动联想并注册每 10 分钟计划任务
powershell -ExecutionPolicy Bypass -File .\install.ps1 -InstallSkill -EnableProactive -Schedule

# 首次同步与统计
& "$HOME\.local\bin\recall.cmd" sync
& "$HOME\.local\bin\recall.cmd" stats
```

## 环境变量参考

- `CHAT_RECALL_DB`：自定义 SQLite 数据库路径（默认 `~/.local/share/chat-recall/recall.db`）
- `CHAT_RECALL_ANTIGRAVITY_HOME`：自定义 Antigravity 数据根目录（默认 `~/.gemini/antigravity`）
- `CHAT_RECALL_CLAUDE_PROJECTS_DIR`：自定义 Claude Code 项目日志目录（默认 `~/.claude/projects`）
- `CHAT_RECALL_CODEX_SESSIONS_DIR`：自定义 Codex 会话日志目录（默认 `~/.codex/sessions`）
- `CHAT_RECALL_CURSOR_DIR` / `CHAT_RECALL_WINDSURF_DIR`：可选自定义 Cursor / Windsurf User 存储目录
- `CHAT_RECALL_EXPORT_JSON`：可选导入一个或多个 ChatGPT / Claude / DeepSeek 导出的 `conversations.json`（macOS / Linux 以 `:` 分隔；Windows 以 `;` 分隔）
- `CHAT_RECALL_MEMORY_DIRS`：额外 Markdown 记忆目录列表（macOS / Linux 下以英文冒号 `:` 分隔；Windows 下以英文分号 `;` 分隔）
- `CHAT_RECALL_METABOT_JSONL`：额外 Bot JSONL 日志路径列表
- `CHAT_RECALL_CLAUDE_EXPORT_JSON`：兼容旧版指定单个导出 `conversations.json`
- `CHAT_RECALL_PALIMPSEST_DSN`：可选增量同步留白 PostgreSQL（例如 `postgresql://127.0.0.1:55432/palimpsest`）
- `CHAT_RECALL_PALIMPSEST_JSONL`：可选导入留白清洗导出的 JSONL 文件
