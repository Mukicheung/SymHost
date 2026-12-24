<div align="center">

# SymHost

**算清每一枚 Token 的真实账单，打通 Claude Code / Codex / Antigravity 毫秒级跨端共享记忆，随时随地掌舵你本机的 AI 智能体集群 —— 100% 本地运行，零第三方依赖。**

[**English**](./README.md) · [**简体中文**](./README.zh-CN.md) · [**在线游乐场 & 2026 年度算力炫耀卡工坊**](https://mukicheung.github.io/SymHost/)

[![Python Stdlib](https://img.shields.io/badge/Python_3.9+-Zero_pip_/_纯标准库-0B0D12?style=flat-square&labelColor=161B26&color=3B82F6)](./ai-token-ledger/)
[![Node Stdlib](https://img.shields.io/badge/Node_18+-Zero_npm_/_纯内置库-0B0D12?style=flat-square&labelColor=161B26&color=10B981)](./agy-suite/)
[![iOS 26 Liquid Glass](https://img.shields.io/badge/SwiftUI-iOS_26_原生液态玻璃-0B0D12?style=flat-square&labelColor=161B26&color=6366F1)](./ai-town/)
[![Cross Platform](https://img.shields.io/badge/跨平台-macOS_·_Windows_·_Linux-0B0D12?style=flat-square&labelColor=161B26&color=64748B)](#3-秒免克隆极速体验)
[![MIT License](https://img.shields.io/badge/开源协议-MIT-0B0D12?style=flat-square&labelColor=161B26&color=94A3B8)](./LICENSE)

<br />

<img src="./docs/assets/hero-symhost-live.webp" alt="SymHost 实机跨端联动 — 桌面三栏 24 子代理并发工作台与 iOS 26 深色液态玻璃灵动岛远程交互审批" width="100%" />

</div>

---

## 3 秒免克隆极速体验

无需克隆仓库、无需 `pip install`、无需任何 API Key，所有数据 100% 留在你本机——直接运行下面这一行命令，立刻盘点你电脑上所有 AI 工具的真实等效账单并生成 **2026 年度算力黑金卡 / 赛博热敏小票**：

```bash
curl -fsSL https://raw.githubusercontent.com/Mukicheung/SymHost/main/run.py | python3 -
```

- **正在用手机浏览，或想免安装直接试玩？** 点开 **[SymHost 在线游乐场 & 2026 算力卡片工坊](https://mukicheung.github.io/SymHost/)**——15 秒测出你的年度算力段位、支持浏览器纯本地拖入 ChatGPT / Claude 导出 JSON 生成炫耀卡，还能直接在线交互体验 **1:1 iOS 26 液态玻璃与灵动岛审批仿真舱**。
- **想要一键部署全套本地驾驶舱？** 克隆仓库并运行交互式引导脚本（哪怕是刚拆封的空电脑，也内置了 `--demo` 千亿 Token 演示数据集秒开预览）：

```bash
# macOS / Linux / WSL2
git clone https://github.com/Mukicheung/SymHost.git && cd SymHost
./quickstart.sh
```

```powershell
# Windows PowerShell
git clone https://github.com/Mukicheung/SymHost.git; cd SymHost
powershell -ExecutionPolicy Bypass -File .\quickstart.ps1
```

---

## 四大核心产品支柱（松耦合设计，按需单独取用）

SymHost 不把你的工作流寄生在第三方聊天软件里，也不强迫你拉起笨重的 Docker 与向量数据库。四大支柱均围绕「纯标准库、开箱即跑、100% 本地主权」构建：

### 1. 全平台算力账单与 2026 年度卡片工坊 (`ai-token-ledger/`)

**9 维零差额对账看板、包月订阅回本倍率计算器、黑金年度卡与赛博热敏小票生成器。**

<img src="./docs/assets/module-ledger-receipt.webp" alt="千亿 Token 算力账单生长曲线与赛博热敏小票订阅回本 ROI 对比" width="100%" />

- **全源自动扫描与精确去重**：开箱自动扫描并去重本机 **Claude Code**、**OpenAI Codex CLI**、**Google Antigravity**、**Cursor** 会话日志，同时支持导入 **ChatGPT / Claude 网页端导出的 JSON 数据包**及跨多机 SSH 汇总。
- **9 维零差额平账引擎**：按官方 API 标价对输入、输出、缓存写入、缓存读取四桶进行严密核算，分厂商、分模型、分日等 9 个维度交叉校验零分差。
- **订阅回本倍率与出图分享**：直观算出你的 $200 / $20 包月订阅跑出了多少倍官方 API 等效价值，一键导出自动隐私脱敏的 **2026 黑金算力卡** 与 **赛博热敏小票**。
- **零 `pip` 依赖**：仅需 Python 3.9+ 标准库，通吃 macOS / Windows / Linux。

```bash
cd ai-token-ledger
python3 token_ledger.py summary --period all          # 终端打印全周期账单（空机可加 --demo 预览）
python3 token_ledger.py web --port 8795               # 启动交互式生长曲线网页看板
python3 token_ledger.py card --period ytd --out wrapped-2026.png
```

---

### 2. 毫秒级跨 Agent 共享记忆与灵魂镜像 (`palimpsest/chat-recall/`)

**单文件零依赖 SQLite FTS5 检索引擎：把 15.8 万条原始对话浓缩进 218 MB 本地 NVMe 固态硬盘。**

<img src="./docs/assets/module-memory-nvme.webp" alt="留白记忆引擎 chat-recall — 98.5% 噪音剥离直存本地 Samsung 990 NVMe SSD" width="100%" />

- **98.5% 上下文噪音剥离**：自动剔除动辄数十 MB 的工具调用 JSON、文件转储与系统标签，只提纯「你的原始提问」与「AI 核心结论」。
- **中日英混合毫秒级零误报检索**：基于 Python 内置 SQLite FTS5 (`unicode61`) + CJK 双字 Bigram 倒排索引 + 原文子串精校，无需安装 PostgreSQL 即可跨 Claude Code / Codex / Antigravity 毫秒级翻出几个月前的原话与方案。
- **0-Token 年度灵魂镜像 (`wrapped`)**：运行 `python3 recall.py wrapped`，不花一枚大模型 Token，纯本地秒出你的年度深夜灵感曲线、高频口头禅与人机协作人格报告。
- **一键挂载主动联想技能**：一行脚本注册为 Claude Code 与 Antigravity 技能，让新会话自动跨工具检索你的历史决策。

```bash
cd palimpsest/chat-recall
python3 recall.py sync                                # 增量同步全端本地对话与 Markdown 记忆
python3 recall.py search "游标分页 缓存失效"           # 毫秒级跨工具检索历史原话
python3 recall.py wrapped                             # 0-Token 生成年度熬夜与协作人格报告
./install.sh --schedule --install-skill --enable-proactive
```

<details>
<summary><strong>进阶可选部署：带逐段引文溯源的完整 AI 日记阅读网站（需 PostgreSQL 17）</strong></summary>

<br />

95% 的个人开发者只需运行上方单文件零依赖的 `palimpsest/chat-recall/` 即可获得完整的跨端记忆检索能力。如果你还希望拥有每日自动整理的第一人称 AI 工程日记阅读网站（支持逐段原文引文溯源与跨月度知识回顾），可按 [`palimpsest/README.md`](./palimpsest/README.md) 部署完整的 **FastAPI + Next.js + PostgreSQL 17 (`pgvector`)** 归档平台（已内置词法检索离线降级）。

</details>

---

### 3. AGY Web 桌面三栏并发工作台 (`agy-suite/`)

**零 npm 依赖的跨平台三栏网页工作台、三套大师级实时切换主题与手机全屏独立 PWA。**

<img src="./docs/assets/preview-agy-themes-clean.png" alt="AGY Web 三栏并发工作台 — 原装极简浅色、曜石深色与暖砂创作三套主题（24 子代理满载实录）" width="100%" />

- **任意浏览器直享完整三栏并发**：仅需 Node.js 18+ 原生内置模块（零 `npm install`），在 `:8889` 提供左栏多空间会话切换、中栏主控任务流、右栏并发子代理集群与代码评审/终端同屏视野。
- **三套高定主题秒切**：支持通过 `Alt+Shift+T` 或右下角胶囊在「原装极简浅色」「曜石深色」「暖砂创作」间零闪烁热切，纯语义 CSS 变量驱动，绝不对图片或代码块乱套反色滤镜。
- **局域网零感直连 + 外网强鉴权隔离**：本机与局域网免密顺滑访问；经反向代理或内网穿透暴露外网时自动启用高强度随机口令与防爆破限流保护。
- **移动端独立全屏 PWA 与 macOS 无损汉化**：Android / iOS 浏览器添加到主屏幕即可获得无地址栏全屏体验与边缘手势抽屉；另附 `antigravity-zh/` 原生 Swift 菜单栏实时汉化组件（不改动官方 `.app` 任何字节，保留签名与自动更新）。

```bash
cd agy-suite/agy-web
./setup.sh            # Windows 请运行: node ops.mjs init
node server.js        # 默认监听 http://127.0.0.1:8889
```

---

### 4. SymHost Cockpit 随身原生驾驶舱与多机总控 (`ai-town/`)

**原生 SwiftUI iOS 26 液态玻璃客户端、灵动岛实时远程审批与跨主机算力/审片总控台。**

*（注：代码位于 `ai-town/` 目录以保持脚本向后兼容，全球统一命名为 **SymHost Cockpit**，专注本地 AI 基础设施与远程智能体操控。）*

- **100% 原生 iOS 26 液态玻璃与灵动岛交互**：采用 SwiftUI 原生液态玻璃（Liquid Glass）材质打造悬浮模型与思考深度滑块舱，深度集成实时活动与**灵动岛横向弹出交互审批**——出门在外单手即可批准或暂缓家里工作站的高危部署与构建请求。
- **多机算力探针与逐帧审片网关 (`:8880` / `:8886`)**：纯 Python 标准库桌面总控台 + 零 npm 依赖 Node.js 双向同步网关，开箱自动监控当前主机 CPU/GPU/内存与 Token 吞吐，配置 `config/hosts.json` 即可扩展监控全屋多台主机与 NAS，并内置本地视频逐帧打点审片仓。
- **没有 Mac 或 Xcode？浏览器点开即玩**：Windows / Linux 用户或想先尝鲜的朋友，可直接打开 **[SymHost 在线游乐场](https://mukicheung.github.io/SymHost/)** 零安装体验 iOS 26 液态玻璃与灵动岛交互仿真器；macOS + Xcode 26+ 用户支持个人免费 Apple ID 免付费签名一键装机：

```bash
cd ai-town
./configure.sh --bundle-id com.yourname.symhost -y    # 一键替换主包与小组件签名标识并生成强口令
./start.sh                                            # 拉起桌面总控台 (:8880) 与手机同步网关 (:8886)
```

---

## AI 原生自由魔改 (`AGENTS.md`)

**把代码包直接拖给你常用的 AI，三步改成贴合你自己业务的专属客户端。**

<img src="./docs/assets/agents-drag-remix.webp" alt="拖拽 SymHost 代码包给 AI 智能体，三步魔改为专属主题与行业工作台" width="100%" />

本总仓及四个子模块均内置了专门写给 AI 编程工具阅读的架构契约说明书 **[`AGENTS.md`](./AGENTS.md)**（明确了模块耦合边界、iOS `PBXFileSystemSynchronizedRootGroup` 免改工程文件加页面规范、主题色板规范与 9 维平账单测红线）。克隆后把文件夹拖进 **Antigravity**、**Claude Code** 或 **Cursor**，直接复制下方指令即可完成定制：

- **替换 iOS 中间业务板块**：把默认的视频审片 Tab 换成「自选股异动盯盘」「每日 ArXiv 论文精读台」或「独立开发营收看板」，一键把条目投递给第 1 个 Tab 的本机 AI 深度拆解。
- **定制专属护眼主题**：复制一套 CSS 语义色板注册进 `VALID_THEMES`，网页工作台与手机 PWA 同步生效。
- **接入新客户端日志**：按标准 `UsageEvent` 接口扩展 40 行采集代码，立刻把 Windsurf / Cline 等工具纳入 9 维账单与 FTS5 记忆库。

> **即拷即用魔改 Prompt 示例：**
> *「请先阅读仓库根目录的 `AGENTS.md`。帮我把 `ai-town/ios` 客户端底部中间的第二个 Tab 改成『我的 GitHub Star 与每日 ArXiv 论文精选看板』，在 `gateway/gate.mjs` 加一个轻量聚合接口，点某篇论文可一键发送给第 1 个 Tab 的本机 AI 会话深度拆解，改完跑通 `xcodebuild` 模拟器无签名编译自检。」*

---

## 独立拆包与按需拉取

四个子模块完全解耦，无需全装。你可以通过 `npx degit` 单独拉取任意一个模块，或在 [GitHub Releases](https://github.com/Mukicheung/SymHost/releases/latest) 下载独立压缩包：

```bash
npx degit Mukicheung/SymHost/ai-token-ledger my-token-ledger
npx degit Mukicheung/SymHost/palimpsest/chat-recall my-agent-memory
```

- [`ai-token-ledger/`](./ai-token-ledger/) — 跨平台 9 维零差额 Token 账单、订阅 ROI 计算器与 2026 年度炫耀卡工坊
- [`palimpsest/chat-recall/`](./palimpsest/chat-recall/) — 零依赖 SQLite FTS5 跨端毫秒记忆检索库与 0-Token 灵魂镜像
- [`agy-suite/`](./agy-suite/) — 零 npm 依赖桌面三栏网页工作台、三套主题、移动端全屏 PWA 与 macOS 无损汉化
- [`ai-town/`](./ai-town/) — SymHost Cockpit：iOS 26 原生液态玻璃客户端、灵动岛审批网关与多机算力总控台

<details>
<summary><strong>全系统架构与本地端口拓扑图（点击展开）</strong></summary>

<br />

```mermaid
flowchart TD
    subgraph CLI["本机底层 AI 引擎（支持多工具并存与热切）"]
        A1["Claude Code CLI"]
        A2["OpenAI Codex CLI / Cursor"]
        A3["Google Antigravity"]
    end

    subgraph DATA["本地零依赖记忆与算力账单层（纯 Python 3.9+ 标准库）"]
        M1["palimpsest/chat-recall · 去噪提纯 SQLite FTS5 毫秒检索 + 灵魂镜像"]
        T1["ai-token-ledger (:8795) · 9 维零差额账单看板 & 年度卡片工坊"]
    end

    subgraph GATE["本地零 npm 依赖交互网关层（Node.js 原生内置库）"]
        G1["agy-suite/agy-web (:8889) · 桌面三栏并发工作台与三套主题"]
        G2["SymHost Cockpit 同步网关 (:8886) + 多机总控台 (:8880)"]
    end

    subgraph CLIENT["全场景终端交互层"]
        C1["macOS / Windows / Linux 桌面浏览器 (+ macOS 菜单栏无损实时汉化)"]
        C2["iPhone / iPad 原生 SwiftUI 客户端 (iOS 26 液态玻璃 + 灵动岛审批)"]
        C3["Android / iOS 独立全屏 PWA 客户端 (边缘手势抽屉)"]
    end

    CLI --> M1
    CLI --> T1
    M1 -.->|"新会话主动跨端联想历史决策"| CLI
    CLI <--> G1
    CLI <--> G2
    T1 --> G2
    G1 <--> C1
    G1 <--> C3
    G2 <--> C2
    G2 <--> C1
```

</details>

---

## 社区规范、隐私承诺与开源协议

- **100% 本地数据主权**：所有对话原始记录、SQLite 索引库与账单明细均只存储在你的本地硬盘，无任何云端遥测或暗中上传；导出分享长图与小票时默认自动脱敏本机路径。
- **参与贡献**：欢迎查阅 [`CONTRIBUTING.md`](./CONTRIBUTING.md) 与 [`CODE_OF_CONDUCT.md`](./CODE_OF_CONDUCT.md)，提交新客户端采集器、新卡片主题或跨平台改进。
- **开源协议**：基于 [MIT License](./LICENSE) 免费开源。

---

## Star History

<div align="center">

[![Star History Chart](https://api.star-history.com/svg?repos=Mukicheung/SymHost&type=Date)](https://star-history.com/#Mukicheung/SymHost&Date)

<br />

如果 **SymHost** 帮你算清了一年的 AI 真实算力回本账、找回过某次关键架构灵感，或让你在出门路上从容用灵动岛批过一次构建，欢迎点亮一颗 **Star** 支持这套纯粹的本地优先开源工具。

</div>
