# SymHost Cockpit 服务端网关（`gateway`）

零第三方 npm 依赖的 Node.js（ESM，需 Node.js 20+）单文件网关，桥接本机运行的 Google Antigravity 语言服务、本地多平台 AI 会话轨迹、实时 Token 用量统计与 SymHost Cockpit 桌面总控台接口，供桌面浏览器（`127.0.0.1` 免密直进）与 iOS 客户端（局域网/公网口令鉴权）安全连接。

## 快速启动

```bash
cd gateway
node gate.mjs
```

- 默认监听 `0.0.0.0:8886`（可通过 `PORT=8886` 或 `GATE_PORT=8886` 覆盖）。
- **口令机制**：优先读取环境变量 `AITOWN_PASSWORD` 或 `~/.config/aitown-gate/config.json` 中的 `password`；若均未设置，首次启动将自动生成随机访问口令打印在终端，并保存至 `~/.config/aitown-gate/password.txt`（权限 `600`）。
- **内置独立 Token 用量采集**：`usage/usage_collect.py` 使用纯 Python 标准库直接扫描本机 `~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl`、`~/.claude/projects/**/*.jsonl`（按 `message.id` 去重）与 `~/.codex/sessions/**/*.jsonl`，按官方模型单价表输出实时 Token 与折算费用 JSON，无需任何外部脚本或数据库。

## 配置文件示例（`~/.config/aitown-gate/config.json`）

```json
{
  "password": "your-strong-password",
  "projects_dir": "/Users/yourname/Projects",
  "review_url": "",
  "review_admin_key": ""
}
```

## 安全说明

- 所有业务接口均强制校验 `Bearer` 设备令牌（客户端通过 `/api/app/login` 校验口令后签发，服务端仅落盘令牌 SHA-256 摘要）。
- 内置登录试错频率限制与输出凭据自动脱敏（`redact.mjs`）。
- 本地源码与图片/视频流预览接口严格限制在受控工作目录与会话产物目录内，拒绝越权路径读取。
