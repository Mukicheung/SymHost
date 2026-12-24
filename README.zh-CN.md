# SymHost

**运行在你自己单机或多机硬件上的全终端同步个人 AI 算力系统 —— 桌面三栏并发工作台、Web 多机总控、iPhone 原生 iOS 26 液态玻璃/灵动岛与移动全屏 PWA 实时接力同一个 Agent 工作现场，共享本地毫秒级 SQLite 记忆。**

[English](./README.md) · [简体中文](./README.zh-CN.md)

![SymHost 全终端同步实机画面 — 桌面三栏并发工作台、多机总控台与 iOS 26 原生客户端](./docs/assets/hero-symhost-live.webp)

## 快速启动

核心模块仅依赖 Python 3.9+ 标准库与 Node.js 20+ 内置模块（零 `pip install`、零 `npm install` 第三方运行时依赖，全部会话与索引 100% 落盘本机）。

```bash
# macOS / Linux / WSL2
git clone https://github.com/Mukicheung/SymHost.git && cd SymHost && ./quickstart.sh
```

```powershell
# Windows PowerShell
git clone https://github.com/Mukicheung/SymHost.git; cd SymHost; powershell -ExecutionPolicy Bypass -File .\quickstart.ps1
```

## 四层核心框架

### 1. [`ai-town/`](./ai-town/) · 多机算力总控与 iOS 26 随身同步端（`SymHost Cockpit`）

- **桌面多机算力与服务总控台（`:8880`）**：纯 Python 标准库硬件、端口与服务状态面板，开箱零配置自动探活当前主机，通过 `ai-town/config/hosts.json` 即可扩展监控多台主机与 NAS 节点。
- **双向会话同步与本地逐帧审片网关（`:8886`）**：零 `npm` 依赖 Node.js 同步网关，直连本机 Agent 实时会话与本地视频逐帧打点审片仓，内置本地任务队列并支持 `:8805` 可插拔跨机派活协议（[`ai-town/docs/DISPATCH-HUB-API.md`](./ai-town/docs/DISPATCH-HUB-API.md)）。
- **原生 SwiftUI iOS 26 随身客户端（`ai-town/ios/`）**：采用 iOS 26 原生液态玻璃（Liquid Glass）操控组件、实时活动与灵动岛（Dynamic Island）远程交互审批，支持 Xcode 26+ 个人免费 Apple ID 免付费签名装机并内置离线演示模式。

```bash
cd ai-town
./configure.sh --bundle-id com.yourname.symhost -y && ./start.sh
```

![SymHost Cockpit 桌面多机算力总控台](./docs/assets/preview-ai-town-console-clean.png)

![SymHost Cockpit 原生 iOS 26 液态玻璃客户端](./docs/assets/preview-ios-clean.png)

### 2. [`agy-suite/`](./agy-suite/) · 桌面与移动 PWA 三栏并发工作台（`AGY Web`）

- **三栏同屏并发（`:8889`）**：零 `npm` 依赖 Node.js 18+ 反向网关，在任意浏览器同屏呈现左栏多空间会话、中栏主控任务流与代码 Diff、右栏 20+ 并发子代理状态。
- **三套实时主题、独立 PWA 与 macOS 无损汉化**：支持 `Alt+Shift+T` 在原装极简浅色、曜石深色与暖砂创作三套语义 CSS 主题间零闪烁切换；局域网免密直连、外网随机强口令防爆破；支持手机安装无地址栏全屏独立 PWA；另附 macOS 菜单栏 CDP 实时汉化组件（`agy-suite/antigravity-zh/`，不改动官方 `.app` 签名与自动更新）。

```bash
cd agy-suite/agy-web
./setup.sh && node server.js   # Windows: node .\ops.mjs setup --non-interactive && node .\server.js
```

![AGY Web 桌面三栏并发工作台与三套主题](./docs/assets/preview-agy-themes-clean.png)

### 3. [`palimpsest/`](./palimpsest/) · 本地跨工具毫秒共享记忆（`chat-recall`）

- **去噪提纯 SQLite FTS5 + CJK Bigram 检索引擎**：单文件 Python 标准库引擎（`palimpsest/chat-recall/recall.py`），自动剥离大体积工具调用 JSON 与系统包装噪音，跨 Claude Code、OpenAI Codex CLI 与 Google Antigravity 毫秒级互通历史原话与架构决策。
- **跨会话主动记忆挂载**：可一键注册为本地 Agent 检索技能，让新会话跨客户端直接调取既有方案。

```bash
cd palimpsest/chat-recall
python3 recall.py sync && python3 recall.py search "关键词"
./install.sh --schedule --install-skill
```

<details>
<summary>可选部署：基于 PostgreSQL 17 的每日引文溯源 AI 工程日记站</summary>

`palimpsest/` 根目录同时提供可选的 FastAPI + Next.js + PostgreSQL 17（`pgvector`）完整归档阅读平台，支持按日汇总工程日记、逐段原文引文溯源与词法检索离线降级，部署说明见 [`palimpsest/README.md`](./palimpsest/README.md)。
</details>

### 4. [`ai-token-ledger/`](./ai-token-ledger/) · 本地算力吞吐计量配件

纯 Python 3.9+ 标准库本地多源会话去重计量工具，按输入、输出、缓存写入、缓存读取四桶与官方模型单价（`config/pricing.json`）做零差额核算，提供终端统计与 `:8795` 本地趋势面板：

```bash
python3 ai-token-ledger/token_ledger.py summary --period all
python3 ai-token-ledger/token_ledger.py web --port 8795
```

## 全终端同步拓扑

```mermaid
flowchart TD
    subgraph SURFACES["全终端同步交互层"]
        S1["桌面浏览器 (macOS / Windows / Linux)"]
        S2["iPhone 原生 iOS 26 客户端 (液态玻璃与灵动岛)"]
        S3["移动全屏独立 PWA (iOS / Android)"]
    end

    subgraph GATEWAYS["零 npm 本地同步网关与总控层"]
        G1["ai-town/gateway (:8886) · 双向会话同步、本地任务队列与逐帧审片"]
        G2["ai-town/web-console (:8880) · 多机算力总控与 :8805 跨机派活协议"]
        G3["agy-suite/agy-web (:8889) · 三栏并发工作台与三套实时主题"]
    end

    subgraph RUNTIMES["本机与多机 Agent 运行时"]
        R1["Google Antigravity"]
        R2["Claude Code CLI"]
        R3["OpenAI Codex CLI"]
    end

    subgraph STORAGE["零 pip 本地共享记忆与计量层 (Python 3.9+ 标准库)"]
        D1["palimpsest/chat-recall · SQLite FTS5 + CJK Bigram 毫秒共享记忆"]
        D2["ai-token-ledger (:8795) · 多源去重与四桶吞吐计量"]
    end

    S1 <--> G3
    S3 <--> G3
    S1 <--> G1
    S1 <--> G2
    S2 <--> G1
    G1 <--> G2
    G3 <--> R1
    G1 <--> R1
    G2 <--> R2
    G2 <--> R3
    R1 --> D1
    R2 --> D1
    R3 --> D1
    D1 -.->|"跨工具毫秒调取历史上下文"| RUNTIMES
    RUNTIMES --> D2
```

## 交给你的 AI 自由改装（`AGENTS.md`）

总仓与各子模块均内置面向 AI 编程工具的 [`AGENTS.md`](./AGENTS.md) 架构契约，明确规定了模块耦合边界、iOS 免改 `.pbxproj` 替换业务 Tab、三栏工作台 CSS 语义主题扩展与新客户端日志接入规范。直接将整仓拖给你自己的 AI 即可按自家多机环境定制改装；亦可运行 `npx degit Mukicheung/SymHost/<模块名>` 单独拉取任一子目录。

## 开源协议

基于 [MIT License](./LICENSE) 开源，贡献规范见 [`CONTRIBUTING.md`](./CONTRIBUTING.md)。
