# AGENTS.md · SymHost Cockpit 模块化架构与 AI 改装指南

本文档面向 AI 编程智能体（Google Antigravity、Claude Code、Codex CLI 等）与开发者，说明 SymHost Cockpit（`ai-town`）完整模块地图，以及如何在 3 步之内将 iOS 客户端中间的可插拔业务舱（默认「本地时间轴审阅仓」）替换为任意自定义开发或业务工作流面板。

## 一、仓库模块地图

- `start.sh`：全栈一键启动入口。启动 macOS 同步网关（默认 `:8886`），并由网关自动托管拉起桌面日光亮色总控台（默认 `:8880`），退出时自动回收子进程。
- `configure.sh`：初始化脚本。支持精确替换 Xcode Bundle ID 与 Apple Team ID、生成网关随机强口令配置 `~/.config/aitown-gate/config.json`，以及通过 Python `plistlib` 生成标准 LaunchAgent 自启文件。
- `ios/`：原生 iOS 26 液态玻璃客户端与 7 款桌面/锁屏小组件（要求 Xcode 26.0+ 与 iOS 26.0+）。
  - `ios/AITown/App/RootView.swift`：底部三栏主导航（Tab 1 `工作台` 对话、Tab 2 `审片` 可插拔业务面板、Tab 3 `机房` 算力与用量看板）。
  - `ios/AITown/Screens/AgyWorkspaceView.swift`：Tab 1 原生双向 AI 会话工作台，支持多厂商模型动态切换、原生流式语音输入、消息播报与图文批注。
  - `ios/AITown/Screens/StudioView.swift` 与 `LongReviewPlayerView.swift`：Tab 2 默认业务面板（本地视频逐帧打点审片、Premiere 标记导出、一键把修改意见直投 AI 会话）。
  - `ios/AITown/Screens/OverviewView.swift`：Tab 3 动态算力与 Token 账本看板（按后端实际返回的单机或多机拓扑 100% 动态渲染）。
  - `ios/Shared/TownShared.swift`：主应用与 `AITownWidget` 跨进程钥匙串桥接（内置真机 `AppIdentifierPrefix` 自动探测与免费个人签名回退）。
- `gateway/`：macOS 零外部依赖 Node.js 双向同步网关（默认 `:8886`）。
  - `gateway/gate.mjs`：提供设备口令鉴权、桌面 Antigravity Language Server 直连 RPC、多厂商模型透传、macOS 原生 `/usr/bin/say` 与 `/usr/bin/afconvert` 语音合成/重采样回退、本地视频审片仓（默认扫描 `~/Movies/AITownReview`）及 `:8880` 实时兜底。
  - `gateway/usage/usage_collect.py`：纯标准库本地 Token 账本采集器，原生扫描 `~/.gemini/antigravity`、`~/.claude/projects` 与 `~/.codex/sessions`。
- `web-console/`：桌面日光亮色总控台 v4（默认 `:8880`），提供硬件画廊、本机 7 日 Token 柱图、本地 AI 会话实时消息流预览与守护进程巡检。
- `fleet/`：跨平台（macOS / Linux / Windows）单机与多机集群算力探针，可通过 `config/hosts.json` 扩展 2~N 台设备。

## 二、3 步把中间 Tab（Tab 2）改装为你的专属业务面板

iOS 客户端的 Tab 1（AI 工作台）与 Tab 3（机房与用量）是通用底座，而中间的 Tab 2 被设计为「可插拔业务舱」（例如：电商订单盯盘、论文阅读批注、自动化测试报告审阅、3D 渲染农场队列、自媒体选题审批等）。AI 智能体在改装 Tab 2 时请严格按以下 3 步闭环执行：

### 第 1 步：在 `gateway/gate.mjs` 新增本地业务 API 路由

1. 在 `gateway/gate.mjs` 的已鉴权路由区（`const who = auth(req);` 之后）新增统一前缀路由，例如 `/api/custom/*`。
2. 优先读写本地目录或本地 JSON/SQLite 状态文件（遵循零外部收费 API 依赖原则，开箱即用），所有响应使用 `sendJson(res, 200, { ok: true, ... })` 返回结构化 JSON。
3. 若该业务面板需要「一键发给 AI 处理」，可直接复用网关现成的 `POST /api/agy-native/send` 接口（传入 `{ text, id, cwd }` 即可创建或续写桌面 AI 会话）。

### 第 2 步：在 `ios/AITown/Data/` 编写轻量数据层，并替换 `StudioView.swift`

1. 可直接在 `ios/AITown/Screens/StudioView.swift`（或新建视图文件并在 `AITown.xcodeproj/project.pbxproj` 注册，注意：**只改现成 `StudioView.swift` 无需改动 `.pbxproj`，零工程文件冲突风险，推荐优先原位替换 `StudioView.swift`**）中定义 `@MainActor @Observable final class CustomPanelStore` 与对应的数据模型结构体。
2. 通过 `store.backend.get("/api/custom/...")` 与 `store.backend.post("/api/custom/...", payload)` 发起带 Bearer Token 的鉴权请求，同时兼容 `store.demo == true` 演示模式下的示例数据展示。
3. 在 `ios/AITown/App/RootView.swift` 中将 `.studio` Tab 的标题（默认 `"审片"`）与 SF Symbols 图标（默认 `"play.rectangle.on.rectangle"`）改为新业务名称与对应图标。

### 第 3 步：跑通编译与网关接口实测验收

1. 执行模拟器无签名编译验收，确保主包与 Widget 0 Error：
   `xcodebuild -project ios/AITown.xcodeproj -scheme AITown -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`
2. 在临时端口拉起网关验证新接口返回 200 JSON：
   `PORT=28886 AITOWN_PASSWORD=testpass node gateway/gate.mjs`
3. 若需更新小组件摘要，可在 `gateway/gate.mjs` 的 `/api/widget/snapshot` 与 `ios/AITownWidget/TownWidgets.swift` 中同步映射你的业务待办计数。

## 三、可直接复制给 AI 的一键改装 Prompt 模板

将整个 `ai-town` 目录拖入 Google Antigravity、Claude Code 或 Codex CLI，复制以下模板并填入你的业务需求即可自动完成全栈改装：

```text
请先完整阅读仓库根目录的 AGENTS.md，然后帮我把 iOS 客户端中间的 Tab 2（当前为本地视频审片 StudioView.swift）改装成我的专属业务面板：【在这里填写你的业务场景，例如：我的本地 GitHub PR 代码审查与一键打回 AI 修复面板 / 我的独立开发 SaaS 营收与用户反馈处理台 / 我的 Blender 渲染队列盯盘与成图批注面板】。

具体需求与数据源：
1. 数据来源：【在这里填写本地目录、SQLite、JSON 或内部接口，例如：扫描 ~/Projects 下各仓库的 git status 与待办 TODO.md】。
2. 核心交互：【在这里填写你在手机上最想点的 2~3 个动作，例如：查看变更摘要、点选某条问题输入批注、点「发给 AI 处理」直接调用 API.agyNativeSend 把修改指令投递进 Antigravity 会话】。
3. 工程约束：
   - 严格遵循 AGENTS.md 的 3 步改装规范，后端路由加在 gateway/gate.mjs 的 auth(req) 鉴权之后，前端优先原位重构 ios/AITown/Screens/StudioView.swift 并同步修改 ios/AITown/App/RootView.swift 的 Tab 名称与 SF Symbols 图标（无需手改 project.pbxproj）；
   - 保持 iOS 26 原生液态玻璃与克制排版风格，兼容「先看演示」（store.demo）模式；
   - 改完后必须运行 xcodebuild 编译（确保 BUILD SUCCEEDED 零报错）并在临时端口实测网关新接口返回 200 JSON。
```
