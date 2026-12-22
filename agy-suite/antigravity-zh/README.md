# Antigravity ZH (`antigravity-zh`) · macOS 无损实时中文汉化套件

专为 macOS Google Antigravity 桌面客户端打造的无损实时中文汉化工具（零第三方 npm 依赖 Node.js 20+ 守护引擎 + Swift 原生自包含菜单栏应用）。

## 核心特性

- **100% 无损保留官方签名**：基于本机回环 CDP 调试通道实时注入界面译文，绝不修改 `/Applications/Antigravity.app`（或 `~/Applications/Antigravity.app`）任何字节，完整保留 Google 官方签名与自动更新能力。
- **自包含 `.app` 随处拖放独立运行**：编译时自动将 `engine/`、`dict/`、`scripts/` 完整打包进 `AntigravityZH.app/Contents/Resources/`，把 `AntigravityZH.app` 拖入 `/Applications` 或任意文件夹均可 100% 独立拉起守护引擎。
- **原生优雅接管与智能联动交互**：内置 `NSAppleEventsUsageDescription` 与原生 Cocoa 优雅退出通知，绝不无提示强杀运行中的会话；未开启调试端口时点击菜单第一项「启用中文界面」会自动弹窗引导一键优雅重启并接管，取消「开机自动启动」仅移除登录项而不中断当前菜单栏进程。
- **严格隔离代码与对话正文**：精准跳过用户消息气泡、AI 回复正文、代码块、编辑器、终端与侧边栏用户对话标题，流式输出零卡顿，并配备单节点高频变更熔断器。

## 一键编译安装（3 步）

1. **确认前置环境**：macOS 13.0+、Xcode Command Line Tools（`xcode-select --install`）、Node.js 20+（自动兼容 Homebrew、`mise`、`nvm`、`fnm`、`volta`）。
2. **运行编译与自检**：
   ```bash
   chmod +x install.sh uninstall.sh menubar/build.sh scripts/install-launchagent.sh
   ./install.sh
   ```
3. **拖入应用程序或直接启动**：
   ```bash
   cp -R dist/AntigravityZH.app /Applications/
   open /Applications/AntigravityZH.app
   ```
   屏幕右上角菜单栏出现「译 / 中」图标，点击即可一键接管汉化或 `Cmd+T` 0 秒切回英文原版。

## 常用命令

```bash
# 运行 4 项核心隔离与防串台单元测试
npm test

# 单独编译自包含原生菜单栏 App
npm run build:app

# 命令行查询状态 / 0 秒中英切换 / 热重载词库 / 接管客户端
node scripts/cli.mjs status
node scripts/cli.mjs toggle
node scripts/cli.mjs reload
node scripts/cli.mjs takeover

# 一键卸载（默认保留 ~/.config/antigravity-zh 用户自定义词库）
./uninstall.sh
```
