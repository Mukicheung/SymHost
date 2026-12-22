# AGENTS.md · AI 辅助二次开发与个性化定制指南

本文档面向使用 Google Antigravity 或任意代码智能体对 `agy-suite` 进行个性化魔改的开发者与创作者。把本仓库拖入 AI 工作区后，AI 会自动读取本规范，按零侵入、保签名、零第三方依赖的工程标准为你定制专属工作台。

---

## 一、核心工程约束（AI 修改代码前必读）

1. **零第三方 npm 依赖铁律**
   - `agy-web/`（Node.js 18+）与 `antigravity-zh/`（Node.js 20+）均只允许使用 Node.js 原生内置模块（`http`、`https`、`net`、`tls`、`crypto`、`zlib`、`fs` 等），禁止引入任何需要 `npm install` 的外部包。
2. **无损零侵入原则**
   - 严禁修改官方桌面客户端安装包文件（如 `/Applications/Antigravity.app` 或 `app.asar`）。
   - 网页端主题覆盖只通过 CSS 语义变量与顶层 `data-agy-preset` 属性生效，禁止篡改官方三栏 React 组件树结构，禁止对 `html` 或 `img`、`video`、`canvas` 施加全局 `filter: sepia(...)` / `hue-rotate(...)` 导致聊天区内图片与审片画面偏色。
3. **审美与排版规范**
   - 统一优先使用思源黑体字体栈：`"Source Han Sans SC", "思源黑体", -apple-system, BlinkMacSystemFont, "PingFang SC", system-ui, sans-serif`。
   - 保持苹果官网式克制留白与清晰层级；主强调色避免使用刺眼荧光薄荷绿（表达成功或在线状态时可正常使用克制语义绿）。
4. **路径与环境变量安全**
   - 所有 Shell 脚本严禁对 `.env` 执行 `source`，必须通过 `agy-web/ops.mjs` 的纯 Node 解析器读写配置，确保含空格、`&`、`$` 的目录路径和机器名称在 macOS、Linux、WSL2 与 Windows 下均稳定运行。

---

## 二、定制场景 1：新增自定义网页主题色板

### 涉及文件

1. `agy-web/public/themes/<theme-id>.css`：新建主题样式文件，覆盖以下两组语义令牌：
   - **官方三栏工作台令牌**：`--shell`、`--shell-canvas`、`--sidebar`、`--sidebar-secondary`、`--sidebar-muted`、`--background`、`--foreground`、`--card`、`--card-border`、`--border`、`--muted`、`--muted-foreground`、`--secondary`、`--secondary-foreground`、`--placeholder`、`--primary`、`--primary-foreground`、`--cta`、`--link`、`--glass`、`--glass-border`、`--onyx-frame`、`--onyx-selected`、`--onyx-raised`（深色主题需同时声明 `color-scheme: dark`）。
   - **登录页与待机预览页令牌**：`--bg`、`--bg-page`、`--bg-subtle`、`--input-bg`、`--text`、`--text-secondary`、`--sub`、`--line`、`--input-border`、`--accent`、`--accent-hover`、`--accent-ring`。
2. `agy-web/server.js`：将新 `<theme-id>` 加入 `VALID_THEMES` 数组。
3. `agy-web/ops.mjs`：将新 `<theme-id>` 加入 `VALID_THEMES` 数组。
4. `agy-web/public/themes/theme-loader.js`：在 `PRESETS` 数组中登记 `{ id, label, shortLabel, dark, themeColor }`；若 `dark: true`，同步在 `server.js` 的 SSR 首屏类名判断中开启 `.dark` 类名防闪烁。
5. `agy-web/public/standby.html`（可选）：在顶部预览切换栏新增对应预览按钮。

### 直接发给 AI 的提示词模板

```text
请阅读仓库根目录的 AGENTS.md，为 agy-web 新增一套名为 `<填写英文ID，如 nordic-slate>`（中文名：`<填写中文名，如 北欧岩灰版>`）的主题预设：
1. 主背景色偏向 `<描述你的理想色调，如冷调深岩灰 #12161F + 冰川蓝强调色 #3B82F6>`，遵循思源黑体排版，不对图片/视频加任何全局滤镜；
2. 同步注册到 agy-web/public/themes/、server.js、ops.mjs 与 theme-loader.js；
3. 在临时端口启动 server.js 实测 `/?demo=1&theme=<英文ID>` 与 `/__agy_theme.css?theme=<英文ID>` 返回 HTTP 200 后关闭测试进程。
```

---

## 三、定制场景 2：调整移动端抽屉断点、边缘手势与划词操作

### 涉及文件

1. `agy-web/public/mobile-adapt.css`：
   - 第 6 节 `@media (max-width: 960px)` 控制左侧会话栏转为滑出式抽屉（Slide-Over Drawer）的宽度与阴影；
   - 第 7 节 `@media (max-width: 1024px)` 控制右侧辅助栏（子智能体 / 产物 / 代码变更）抽屉宽度；
   - 第 8 节 `@media (max-width: 680px)` 控制手机竖屏紧凑标题栏与气泡最大宽度。
2. `agy-web/public/mobile-adapt.js`：
   - 顶部常量 `BP_LEFT_DRAWER = 960`、`BP_RIGHT_DRAWER = 1024`、`BP_PHONE = 680`（修改 CSS 媒体查询断点时必须同步修改这 3 个 JS 常量）；
   - `touchstart` / `touchend` 监听块控制左边缘右滑呼出抽屉（默认触发区 `touchStartX <= 30`、水平位移 `dx > 54`、垂直容差 `Math.abs(dy) <= 48`）；
   - `window.__agyTriggerSelectionAction` 控制触屏划词引用（`quote`）、行内批注（`annotate`）与旁路追问（`btw`）。
3. `agy-web/public/themes/theme-loader.js`：
   - `@media (max-width: 720px)` 控制移动端顶部紧凑「主题 / 退出登录」胶囊按钮的位置。

### 直接发给 AI 的提示词模板

```text
请阅读 AGENTS.md，帮我调整 agy-web 的移动端手势与抽屉交互：
1. 将左侧抽屉呼出边缘热区从 30px 放宽到 `<如 44px>`，滑动触发阈值调整为 `<如 42px>`；
2. 将 iPad 横屏保持常驻双栏的断点调整为 `<如 880px>`（确保 mobile-adapt.css 与 mobile-adapt.js 断点完全一致）；
3. 检查修改后在窄屏下不遮挡顶部工具栏按钮与底部发送按钮。
```

---

## 四、定制场景 3：扩展桌面端与网页端中文汉化词库

### 涉及文件与隔离红线

1. **macOS 桌面端汉化（`antigravity-zh/`）**：
   - 用户个人增量词库：`~/.config/antigravity-zh/custom.json`（升级仓库不会被覆盖，点击菜单栏「重载词库」即时生效）；
   - 自动采集的未命中短词清单：`~/.config/antigravity-zh/untranslated.json`；
   - 仓库内置精确词典：`antigravity-zh/dict/base.json`（按字母序排列的精确英文 -> 中文键值映射）；
   - 仓库内置动态正则：`antigravity-zh/dict/patterns.json`（处理带数字、时间、步骤计数的动态短语；凡可能误伤正文的极短时间如 `3d`、`5m`，必须声明 `"scope": "status-time"`）；
   - **隔离红线**：严禁移除 `antigravity-zh/engine/injector.mjs` 中的 `SKIP_ANCESTOR_SELECTOR` 与 `SIDEBAR_TITLE_SELECTOR`，确保代码块、编辑器、终端、AI 回复正文、用户消息气泡与用户自定义会话标题永远不被误翻。
2. **远程网页端汉化（`agy-web/public/zh-cn.js`）**：
   - 网页端独立运行时翻译词表与上下文规则，新增高频官方界面词条时可同步补入，使桌面端与手机/网页端术语保持一致。

### 修改后必跑回归验证

```bash
cd antigravity-zh
npm test
npm run build:app
```
确保 4 项核心单测（耗时解析、注入目标过滤、DOM 隔离与防 React 节点复用串台、高频变更熔断器）100% 通过，且自包含 `AntigravityZH.app` 编译成功。

### 直接发给 AI 的提示词模板

```text
请阅读 AGENTS.md，读取 ~/.config/antigravity-zh/untranslated.json 中最新采集到的未翻译界面短词：
1. 筛除任何代码标识符、路径或专有模型名，只将纯正的 UI 按钮、菜单与状态提示翻译为简洁自然的简体中文；
2. 按字母序合入 antigravity-zh/dict/base.json（动态计数句式合入 dict/patterns.json），并同步补充到 agy-web/public/zh-cn.js；
3. 运行 `cd antigravity-zh && npm test` 确保 4 项核心隔离与防串台单测全部通过。
```
