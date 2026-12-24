# Antigravity Web (`agy-web`) · 零依赖三栏网页与全屏 PWA 工作台网关

100% 基于 **Node.js 18+ 原生标准库**（零 npm 第三方依赖，无需 `npm install`），将宿主机运行的 Google Antigravity 桌面客户端无损映射为支持桌面浏览器、iPhone、iPad 与 Android 全屏独立 PWA 访问的三栏工作台。

## 核心特性

- **零依赖开箱直跑**：无需安装任何第三方 npm 包，兼容 macOS、Windows PC、WSL2 与 Linux。
- **交互式三栏沙盒与桌面重启无缝重连**：桌面客户端尚未启动时呈现支持三套主题与中英切换的待机引导页（每 2.5 秒自动探活并在桌面端启动后立即无缝进入工作台）；访问 `/?demo=1`（或点击待机页沙盒按钮）无需安装桌面客户端即可交互切换 3 条示例会话、查看真实 Unified 代码 Diff 与工具执行流、检视并发子代理简报。
- **全平台独立全屏 PWA**：内置 `manifest.webmanifest`（`display: standalone`）、高清多尺寸图标与极简直通 `sw.js`，iOS / Android / 鸿蒙添加至主屏幕后可获得无地址栏原生级全屏体验。
- **三套主题预设与移动端统一菜单**：内置 `default-light`（原装极简浅色）、`obsidian-dark`（曜石深色算力版）、`warm-studio`（暖砂创作者版），桌面右下角与手机顶部均提供「主题」胶囊菜单（外网登录态下同时集成「退出登录」按钮）。
- **默认高强度随机口令与路径防注入**：`setup` 自动使用 `crypto.randomBytes(12).toString('base64url')` 生成随机强口令；纯 Node `ops.mjs` 安全读写 `.env` 与系统服务文件，完美兼容带空格、`&`、`$` 的目录路径和机器名称。
- **大陆无代理防卡死 10 分钟断路器**：未配置代理时绝不盲连固定端口；一旦海外字体域名连接超时，立即触发 10 分钟负缓存断路器，后续请求 `<1ms` 返回空 CSS 秒退回本地思源黑体与系统字体栈。

## 快速启动

### macOS / Linux / WSL2
```bash
chmod +x setup.sh ops.sh
./setup.sh
./ops.sh start
./ops.sh health
```

### Windows PowerShell
```powershell
.\setup.ps1
.\ops.ps1 start
.\ops.ps1 health
```

### 纯 Node 跨平台直调（任意系统通用 / 支持 npm link 全局命令 `agy-web`）
```bash
node ops.mjs setup
node ops.mjs start
node ops.mjs health
# 或直接作为 CLI 二进制前台启动：
./server.js --port 8889
```

## 常用命令

- 查看实时状态：`./ops.sh status`（Windows：`.\ops.ps1 status`）
- 完整端点体检：`./ops.sh health`
- 查看或切换默认主题：`./ops.sh theme obsidian-dark && ./ops.sh restart`
- 重置外网访问强口令：`./ops.sh reset-password`（留空自动生成随机强口令）
- 查看运行日志：`./ops.sh logs`
- 阅读完整运维与排障指南：`./ops.sh guide`
