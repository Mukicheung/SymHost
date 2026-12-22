# Antigravity Web (`agy-web`) · 维护与排障手册

## 一、运行原理与安全机制

1. **跨平台自动发现本机 Antigravity 桌面端**
   - 网关支持通过 `AGY_DAEMON_DIR` 显式指定目录，或自动扫描 `~/.gemini/antigravity/daemon/hub_*.json`、Windows `%USERPROFILE%\.gemini\antigravity\daemon\hub_*.json` 及 WSL2 `/mnt/c/Users/*/.gemini/antigravity/daemon/hub_*.json`；
   - 采用 300ms 本地 TCP 端口存活探测兼容 Windows 与 WSL2 跨内核场景；桌面端重启换端口后，HTTP 反代、WebSocket Upgrade 与前端守护脚本自动刷新会话令牌无缝重连。
2. **局域网免密与外网随机强口令隔离**
   - 本机 `127.0.0.1` 与局域网私网段（`192.168.*`、`10.*`、`172.16-31.*`）且不携带反向代理转发头时免密直连；
   - 经 Cloudflare Tunnel（`CF-Ray`）或 Caddy / Nginx（`X-Forwarded-For`）进入的公网请求强制走 `/__agy_login` 强口令验证（10 分钟输错 12 次自动锁 5 分钟，登录后签发 90 天 HMAC-SHA256 `HttpOnly` Cookie，移动端与桌面端均可在「主题」胶囊菜单内点击「退出登录」注销）。
3. **大陆无代理 10 分钟断路器保护**
   - 未配置 `PROXY_SERVER` 时自动探测本地常见代理端口，无代理开放时不硬连默认端口；
   - 若直连海外字体静态域名在 2.2 秒内超时，自动开启 10 分钟负缓存断路器，期间 `/__gf/*` 均在 `<1ms` 内返回空样式表，浏览器直接采用本地思源黑体与系统字体渲染，彻底消除每次刷新卡顿 6 秒的问题。
4. **macOS 部署目录与 TCC 权限提示**
   - 若启用 macOS `LaunchAgent` 后台自启，建议将目录放在 `~/srv/agy-web` 等普通用户目录，避免放在 `~/Downloads`、`~/Desktop`、`~/Documents` 等受 macOS TCC 严格保护的位置；日志固定写入 `~/Library/Logs/agy-web/`。
5. **本机凭据隔离**
   - `.env`、`auth-state.json`、`browser-cookies.json` 等运行期私密文件已由 `.gitignore` 排除，切勿提交到公开仓库。

---

## 二、常见故障排查

1. **打开网页看到「正在等待本机 Google Antigravity 桌面客户端启动」待机页**
   - 说明 `agy-web` 网关本身已正常运行，只需在宿主机打开 Google Antigravity 桌面客户端，待机页每 2.5 秒自动轮询 `/health`，检测到客户端上线后会自动跳转进入真实三栏工作台；
   - 若客户端已打开仍停留在待机页，运行 `./ops.sh status`（Windows 运行 `.\ops.ps1 status`）核查守护目录；若自定义了数据目录，可在 `.env` 中设置 `AGY_DAEMON_DIR` 后执行 `restart`。

2. **忘记外网登录口令或需要强制使所有已登录设备下线**
   - 执行 `./ops.sh reset-password`（直接回车会自动生成新的高强度随机口令）并执行 `./ops.sh restart`，签名密钥会同步轮换，旧 Cookie 立即全部失效。

3. **包含空格、`&` 或 `$` 的安装路径或机器名称**
   - `setup.sh`、`ops.sh` 与 `ops.mjs` 全程不执行 Bash `source`，并对 macOS `plist` 做严格 XML 转义、对 Linux `systemd` 服务文件做双引号转义，支持任意合法路径与带空格的 `AGY_HOST_LABEL`。

4. **iPhone 或 Android 添加到主屏幕后仍显示浏览器地址栏**
   - iOS 请使用系统自带 Safari 点击底部分享按钮选择「添加到主屏幕」；Android 请使用 Chrome 或系统浏览器菜单点击「安装应用」（外网访问需通过 HTTPS 域名或 Cloudflare Tunnel / Caddy 反代以启用 Service Worker）。
