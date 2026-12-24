# SymHost Cockpit · AI 小镇随身总控

一套面向个人开发者、独立团队与多机算力环境的全栈原生 AI 会话与节点随身总控台，包含 iOS 26 原生液态玻璃客户端、零第三方依赖本地双向同步网关、苹果日光亮色桌面总控台 v4（支持双语切换与合成演示模式）以及跨平台实时硬件探针。

> **重要编译与系统要求**：**iOS 客户端需 Xcode 26.0+ 与 iOS 26.0+ 真机/模拟器（使用原生液态玻璃 API）**；macOS 同步网关与桌面总控台可在任意 macOS 15+、Node.js 20+ 与 Python 3.9+ 环境零依赖直接运行。

## 核心特性与组件架构

- `ios/`：100% 纯原生 SwiftUI 客户端（v3.25+），内置离线「先看演示」模式、桌面端 Google Antigravity 实时双向会话同步、多厂商模型（Gemini / Claude / GPT 等）动态切换、多图独立 1x-6x 缩放查看器、双模划词引用与逐条审稿批注、本地流式语音播报、本地视频时间轴逐帧打点审片播放器、灵动岛实时步骤追踪与 7 款桌面/锁屏自适应小组件。共享钥匙串内置真机 `AppIdentifierPrefix` 自动探测与免费个人 Apple ID 自动降级，免付费开发者账号也可直接编译体验。
- `gateway/`（同时软链为 `ios/server`）：零外部 npm 依赖的 Node.js（ESM）单文件网关 `gate.mjs`。提供 Bearer 设备令牌签发、输出凭据自动脱敏（`redact.mjs`）、自动托管拉起桌面总控台、macOS 原生 `/usr/bin/say` 与 `/usr/bin/afconvert` 语音合成/重采样回退、内置零依赖本地视频审片仓（默认扫描 `~/Movies/AITownReview` 并支持导出 Premiere Pro `.csv` 时间轴标记），以及独立的三源本地 Token 账本采集器 `usage/usage_collect.py`。
- `web-console/`：桌面日光亮色总控台 v4。默认零配置自动探测并展示当前本机的处理器、内存、图形核心、磁盘挂载卷、用户级 LaunchAgents 守护进程、本机 7 日真实 Token 柱图与本地 AI 会话实时消息流预览；通过 `config/hosts.json` 可扩展 2 至 N 台 Mac、Windows GPU、Linux 或 NAS 节点。
- `fleet/`：轻量级跨平台算力画廊与单机只读采样探针（`fleet_server.py` + `fleet_agent.py`），支持 macOS、Linux（`/proc` 端口与进程采样）及 Windows（标准库回退与可选 `psutil`）。
- `AGENTS.md`：专为 AI 编程助手编写的模块地图与 **3 步将中间「审片」Tab 改装为任意专属业务面板** 的规范文档及可复制 Prompt 模板。

## 环境要求

- **iOS 客户端编译与运行**：**Xcode 26.0+ 与 iOS 26.0+ 真机/模拟器（使用原生液态玻璃 API）**
- **macOS 服务端与总控台**：macOS 15.0+
- **Node.js**：20.0+（运行 `gateway/gate.mjs`，零 `npm install` 依赖）
- **Python**：3.9+（仅使用标准库，运行 Token 用量统计、桌面总控台与算力探针）
- **可选多媒体工具**：`ffmpeg` / `ffprobe`（未安装时网关自动回退使用 macOS 系统原生 `/usr/bin/say`、`/usr/bin/afconvert`、`/usr/bin/afinfo` 与内置 MP4 `mvhd` 解析器）

## 快速上手

### 1. 一键全栈启动（网关 + 桌面总控台）

首次克隆后可直接运行顶层 `start.sh`，自动完成随机访问口令初始化、启动 `:8886` 双向同步网关并托管拉起 `:8880` 桌面日光亮色总控台：

```bash
./start.sh
```

- 终端会打印首次自动生成的网关访问口令（同时保存在 `~/.config/aitown-gate/config.json` 或 `password.txt`，权限 `600`）。
- 浏览器打开 `http://127.0.0.1:8886`（带登录保护）或 `http://127.0.0.1:8880`（本机总控台）即可查看本机算力、7 日 Token 用量与本地 AI 会话实时预览。

如需自定义 Xcode 包名（Bundle ID）、Apple Team ID、网关端口或生成 `launchd` 常驻自启配置，可运行 `configure.sh`：

```bash
./configure.sh
# 或非交互模式：
./configure.sh --bundle-id com.yourname.aitown --team-id "" --port 8886 --projects-dir "$HOME/Projects" -y
```

### 2. 编译与运行 iOS 客户端（需 Xcode 26.0+ / iOS 26.0+）

1. 使用 Xcode 26.0+ 打开 `ios/AITown.xcodeproj`（或命令行直接执行免签模拟器编译验收）：

```bash
xcodebuild -project ios/AITown.xcodeproj -scheme AITown -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

2. 真机安装时，在 Xcode 的 **Signing & Capabilities** 中为 `AITown` 与 `AITownWidgetExtension` 选择你自己的 Apple Team 并设置唯一 Bundle Identifier（共享钥匙串会自动探测真机 Team ID 前缀实现主应用与小组件实时互通）。
3. 启动 App 后：
   - **离线体验**：点击登录页 **「先看演示」**，无需部署任何后端即可体验完整工作台、批注流转、审片与机房看板。
   - **连接本机**：在登录页填入 `Mac局域网IP:8886`（模拟器可填 `127.0.0.1:8886`）与网关访问口令即可直连。
   - **语音朗读**：点击任意 AI 回复气泡的「朗读」按钮，若未部署外部 TTS 网关，系统将自动调用 macOS 原生 `/usr/bin/say` 输出高质量 `.m4a` 语音。

### 3. 开箱即用的本地视频时间轴审片与 AI 改装

- **本地视频逐帧审片**：将 `.mp4` 或 `.mov` 视频文件（或包含多个版本的子文件夹）放入 Mac 的 `~/Movies/AITownReview` 目录（也可通过环境变量 `AITOWN_REVIEW_DIR` 指定），打开 iOS 客户端中间的「审片」页即可直接在手机上流式拖动播放、逐帧添加时间码批注、一键导出标准 Premiere Pro `.csv` 时间轴标记文件，或一键将整份时间码修改单投递进 Antigravity 会话让 AI 执行修改。
- **3 步改装为专属业务面板**：如果你不做视频创作者，可将整个仓库拖给 AI 编程助手，参考根目录 [AGENTS.md](./AGENTS.md) 中的 3 步规范与现成 Prompt 模板，几分钟内即可把中间 Tab 替换为你自己的业务工作台。

### 4. 本机 Token 账本与多机集群扩展（2 至 N 台节点）

- **零外部依赖 Token 统计**：`gateway/usage/usage_collect.py` 原生扫描本机 `~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl`、`~/.claude/projects/**/*.jsonl` 与 `~/.codex/sessions/**/*.jsonl`，按官方 API 参考单价折算（本地开源模型 `qwen / deepseek / llama` 等自动按 `$0` 计费）。
- **多机集群扩展**：默认单机模式下，iOS「机房」页与桌面总控台仅动态展示当前这台真机；如需接入多台 Mac、Windows RTX GPU 工作站或 Linux / NAS：
  1. 将 `config/hosts.example.json` 复制为 `config/hosts.json`，按实际局域网主机名或 IP 编辑 `hosts` 数组。
  2. 在远端计算节点运行只读单机探针：`python3 fleet/fleet_agent.py node2 --port 18801`。
  3. 按需启动独立算力画廊 `python3 fleet/fleet_server.py 8800` 并重启网关，iOS 与网页端将自动按配置的节点列表渲染多机矩阵。
- **可插拔跨机任务调度协议（`:8805`）**：未部署外部 `:8805` 服务时网关与总控台默认使用内置零依赖持久化队列（`~/.config/aitown-gate/dispatch-queue.json`）；如需接入 Skydive 拓扑探针或自定义多机调度器，详见标准 HTTP JSON 契约文档 [docs/DISPATCH-HUB-API.md](./docs/DISPATCH-HUB-API.md)。

## 目录结构

```text
ai-town/
├── LICENSE                     # MIT 开源许可证
├── README.md                   # 项目架构与使用文档
├── AGENTS.md                   # AI 智能体模块地图与 3 步改装专属业务 Tab 指南
├── start.sh                    # 一键启动全栈服务（网关 + 托管桌面总控台）
├── configure.sh                # 精确包名替换、口令初始化与 plistlib 自启生成脚本
├── config/
│   └── hosts.example.json      # 多机集群拓扑扩展配置模板
├── docs/
│   └── DISPATCH-HUB-API.md     # :8805 可插拔跨机调度标准 HTTP JSON 协议契约（内置队列与外部调度器规范）
├── ios/                        # 原生 iOS 26 客户端工程（需 Xcode 26.0+ / iOS 26.0+）
│   ├── AITown/                 # 主应用 Swift 源码与纯净合成演示数据
│   ├── AITownWidget/           # 桌面/锁屏小组件与灵动岛 Live Activity 扩展
│   ├── Shared/                 # 主应用与小组件共享模型及真机钥匙串前缀自动探测桥
│   ├── AITownUITests/          # XCUITest 自动化测试集
│   ├── Support/                # Info.plist 与 Entitlements
│   ├── server -> ../gateway    # 兼容相对路径的网关软链接
│   └── AITown.xcodeproj/       # Xcode 工程配置
├── gateway/                    # macOS 零外部依赖双向同步网关
│   ├── gate.mjs                # 网关核心服务（含本地视频审片仓、macOS say 回退与零 502 兜底）
│   ├── redact.mjs              # 敏感凭据输出脱敏器
│   ├── usage/usage_collect.py  # 零外部依赖抗畸形三源本地 Token 用量采集器
│   ├── web/login.html          # 网页端鉴权登录页
│   └── launchd/                # macOS LaunchAgent 常驻自启模板
├── web-console/                # 桌面日光亮色总控台 v4
│   ├── server.py               # 总控台聚合后端（跨平台硬件识别 + 会话预览 + 7 日用量）
│   ├── inventory.py            # macOS 用户级 LaunchAgents 只读巡检器
│   ├── zones.py                # 技能矩阵、项目盘面与 cron 排班组装
│   ├── crew.py                 # 跨平台守护任务状态标准化
│   ├── nas_live.py             # Linux/NAS 磁盘阵列实时吞吐只读采样脚本
│   └── static/                 # v4 苹果日光亮色系前端与硬件透明渲染资源
└── fleet/                      # 跨平台多机算力探针与单机画廊
    ├── fleet_server.py         # 算力画廊聚合端
    ├── fleet_agent.py          # macOS / Linux / Windows 单机只读硬件采样端
    └── static/                 # 算力画廊前端资源
```

## 开源许可

本项目基于 [MIT License](./LICENSE) 开源。
