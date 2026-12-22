# Antigravity Suite (`agy-suite`) · 开源三栏网页工作台与无损中文汉化套件

一套面向 **Google Antigravity 桌面客户端** 的零第三方依赖开源增强套件。无需修改官方安装包任何字节，即可在 Mac、Windows PC、Linux、iPhone、iPad 与 Android 设备上获得「全屏独立 PWA 三栏远程工作台（含三套克制主题预设与待机自动重连）」以及「macOS 桌面端无损实时中文汉化菜单栏应用」。

本仓库包含两个可独立使用、也可协同工作的子模块，并附带面向 AI 二次魔改的工程规范 [AGENTS.md](./AGENTS.md)：

- **`agy-web/`（三栏网页工作台网关）**：100% 纯 Node.js 18+ 标准库实现（零 npm 第三方依赖，无需 `npm install`），支持 macOS、Windows PC、WSL2 与 Linux。自动发现本机 Antigravity 桌面服务并映射为桌面与移动端通用的三栏 Web / 全屏 PWA 工作台，内置中文汉化、移动端抽屉手势、三套零侵入主题预设、桌面未启动时的三栏待机预览页、大陆无代理 10 分钟字体断路器以及外网随机强口令鉴权。
- **`antigravity-zh/`（macOS 桌面端无损实时中文汉化套件）**：零 npm 第三方依赖 Node.js 20+ 守护引擎 + Swift 原生自包含菜单栏应用 `AntigravityZH.app`（支持直接拖入 `/Applications` 独立运行）。通过本机回环 CDP 调试通道实时汉化界面，100% 保留官方代码签名与自动更新，支持 0 秒中英热切与代码/对话正文严格隔离。

---

## 一、全平台快速上手指南

### 1. macOS（网页端网关 + 桌面原生菜单栏汉化）

**启动三栏网页工作台（`agy-web`）**：
```bash
cd agy-web
chmod +x setup.sh ops.sh
./setup.sh
./ops.sh start
./ops.sh health
```
向导会自动生成高强度随机外网登录口令并在终端醒目打印，同时完成端口真探活。本机或局域网打开 `http://127.0.0.1:8889`（或 `http://<本机局域网IP>:8889`）即可免密直连；若桌面客户端尚未打开，浏览器会呈现套用当前主题的三栏待机引导页，并在桌面端启动后 2.5 秒内自动进入真实工作台（也可随时访问 `http://127.0.0.1:8889/?demo=1` 预览三栏主题）。

**编译并启用桌面原生汉化菜单栏（`antigravity-zh`）**：
```bash
cd antigravity-zh
chmod +x install.sh uninstall.sh menubar/build.sh scripts/install-launchagent.sh
./install.sh
cp -R dist/AntigravityZH.app /Applications/
open /Applications/AntigravityZH.app
```
编译产出的 `AntigravityZH.app` 已将 `engine/`、`dict/`、`scripts/` 完整内置于 `Contents/Resources/`，拖入 `/Applications` 或任意目录均可独立运行。点击屏幕右上角菜单栏「译」图标即可一键优雅重启接管或 0 秒中英热切。

### 2. Windows PC 与 WSL2（原生 PowerShell / 跨内核自动发现）

**原生 Windows PowerShell（Node.js 18+）**：
```powershell
cd agy-web
.\setup.ps1
.\ops.ps1 start
.\ops.ps1 health
```
脚本自动定位 Windows 上的 `Antigravity` 守护目录（`%USERPROFILE%\.gemini\antigravity\daemon`），生成随机强口令与无黑框开机启动项，并自动校验端口就绪。

**WSL2 子系统（Ubuntu / Debian 等）**：
```bash
cd agy-web
./setup.sh
./ops.sh start
```
`server.js` 内置跨内核探测，自动扫描 `/mnt/c/Users/<用户名>/.gemini/antigravity/daemon/hub_*.json` 并通过 300ms 本地端口探活直连宿主机 Windows 上运行的 Antigravity 桌面客户端（在 Git Bash / MSYS2 下运行 `./setup.sh` 亦会自动路由至 `node ops.mjs` 原生 Windows 逻辑）。

### 3. Linux 桌面工作站（systemd 自启守护）

```bash
cd agy-web
chmod +x setup.sh ops.sh
./setup.sh
./ops.sh start
./ops.sh status
```
自动生成全路径安全双引号转义的 `~/.config/systemd/user/agy-web.service` 用户级服务（系统级部署模板见 `agy-web/templates/agy-web.service.example`）。

### 4. iPhone / iPad 与 Android / 鸿蒙真全屏独立 PWA 体验

`agy-web` 内置标准 `manifest.webmanifest`（`display: standalone`）、高清多尺寸图标与极简直通 `sw.js`，手机与平板安装后无浏览器地址栏与底栏遮挡：

- **iPhone / iPad（Safari）**：打开局域网或外网工作台地址 -> 点击浏览器「分享」按钮 -> 选择 **「添加到主屏幕」** -> 从主屏幕图标启动即享全屏刘海/灵动岛安全区适配、左边缘右滑呼出抽屉、触屏划词引用与批注。
- **Android / 鸿蒙（Chrome / 系统浏览器）**：打开工作台地址 -> 点击浏览器菜单 **「安装应用」**（或「添加到主屏幕」）-> 作为独立全屏桌面级应用运行。
- **移动端切换主题与安全退出**：窄屏模式下点击顶部工具栏右侧的 **「主题」** 紧凑胶囊，即可一键切换三套主题预设，外网口令登录状态下同一菜单内可直接点击 **「退出登录」** 安全注销会话。

---

## 二、外网隧道安全接入（`agy-web`）

`agy-web` 自动区分流量来源：本机回环与局域网私网直连免密；凡携带 `CF-Ray`（Cloudflare Tunnel）或 `X-Forwarded-For`（Caddy / Nginx 反代）的公网请求强制跳转口令登录页（配备 10 分钟 12 次防爆破锁定与 90 天 HMAC-SHA256 `HttpOnly` Cookie）。

- **方式一：Cloudflare Tunnel（免公网 IP）**
  1. 本机安装并登录 `cloudflared`：`cloudflared tunnel login && cloudflared tunnel create my-agy-web`
  2. 将你的域名路由转发至 `http://127.0.0.1:8889`，公网访问域名即自动启用强口令保护。
- **方式二：云服务器 + Caddy + SSH 反向隧道**
  1. 本机建立反向隧道：`ssh -N -T -o ServerAliveInterval=15 -R 127.0.0.1:18889:127.0.0.1:8889 root@<你的云服务器IP>`
  2. 云服务器参考 `agy-web/templates/Caddyfile.example` 配置域名与 `reverse_proxy 127.0.0.1:18889` 即可自动签发 HTTPS 证书并支持流式实时输出。

---

## 三、三套网页主题预设与 AI 个性化魔改

`agy-web/public/themes/` 内置三套遵循苹果极简审美与思源黑体（`"Source Han Sans SC"`）排版的主题预设，全程不破坏三栏 DOM 结构，且对对话中的图片与视频保持 100% 原始色彩无滤镜偏色：

- **`default-light`（原装极简浅色，默认）**：纯净留白浅色画布，保留官方原生浅色层级。
- **`obsidian-dark`（曜石深色算力版）**：深海曜石底色（`#0B0F17` / `#0F1521`）配克制深色系统蓝强调色，自动联动 `.dark` 暗色模式。
- **`warm-studio`（暖砂创作者版）**：低眩光纸质暖砂底色（`#EAE0CE` / `#F6EFE2`）配琥珀铜强调色，适合长文写作与导演审片。

**切换方式**：
- 服务端全局修改：`./ops.sh theme obsidian-dark && ./ops.sh restart`（Windows：`.\ops.ps1 theme obsidian-dark`）
- 浏览器 URL 参数：`/?theme=obsidian-dark`、`/?theme=warm-studio`、`/?theme=default-light`（`/?theme=reset` 恢复服务端默认；`/?demo=1` 打开三栏主题预览台）
- 快捷键与胶囊菜单：按 `Alt+Shift+T` 快速循环切换，或点击桌面右下角 / 手机顶部「主题」胶囊菜单选择。
- **让 AI 帮你继续改主题、改手势、扩词库**：直接把本仓库拖进工作区，参照 [AGENTS.md](./AGENTS.md) 中的现成提示词模板交代任务即可。

---

## 四、仓库目录结构

```text
agy-suite/
├── LICENSE                         # MIT 开源许可证
├── .gitignore                      # 全局忽略规则（自动排除编译产物与本机密钥）
├── README.md                       # 全平台上手总说明文档
├── AGENTS.md                       # AI 辅助新增主题、调整手势与扩展词库规范
├── agy-web/                        # 三栏网页工作台网关（零第三方依赖，Node 18+）
│   ├── server.js                   # 跨平台守护发现、断路器、PWA、待机页与反代网关
│   ├── ops.mjs                     # 纯 Node 跨平台安全配置与服务管理核心（防空格/&/$注入）
│   ├── setup.sh / ops.sh           # macOS / Linux / WSL2 / Git Bash 入口脚本
│   ├── setup.ps1 / ops.ps1         # Windows PowerShell 原生入口脚本
│   ├── sync-cookies.js             # macOS 可选浏览器会话辅助同步工具
│   ├── .env.example                # 环境变量配置模板（默认自动生成随机强口令）
│   ├── MAINTENANCE.md              # 运维与跨平台排障手册
│   ├── templates/                  # Caddy 反代与全引号转义 Linux systemd 模板
│   └── public/
│       ├── standby.html            # 桌面端未启动时的三栏主题预览与 2.5s 自动接管待机页
│       ├── login.html              # 外网强口令登录保护页
│       ├── manifest.webmanifest    # 独立全屏 PWA 应用清单
│       ├── sw.js / icon.svg        # 极简直通 Service Worker 与矢量应用图标
│       ├── zh-cn.js                # 网页端实时中文汉化层
│       ├── mobile-adapt.css / .js  # 手机与平板滑出式抽屉、手势与触屏选区适配
│       └── themes/                 # 三套内置 CSS 主题预设与桌面/移动端统一菜单控制器
└── antigravity-zh/                 # macOS 桌面端无损实时中文汉化套件（Node 20+ / Swift）
    ├── install.sh / uninstall.sh   # 环境自检、单测、自包含 .app 编译与卸载脚本
    ├── dict/                       # 1524 精确词条、97 条动态正则与自定义词库模板
    ├── engine/                     # 零依赖 CDP 客户端、DOM 隔离翻译器与多位置优雅接管器
    ├── menubar/                    # Swift 原生菜单栏源码与自包含 Resources 打包脚本
    ├── scripts/                    # CLI 命令行控制工具与 XML 安全转义 LaunchAgent 脚本
    └── test/                       # 4 项核心隔离、防节点复用串台与高频熔断单元测试
```

---

## 五、开源许可

本项目基于 [MIT License](./LICENSE) 开源发布。
