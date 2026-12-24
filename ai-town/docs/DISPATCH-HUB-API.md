# SymHost Pluggable Dispatch Hub Protocol (`:8805` / `HUB_PORT`)
# SymHost 可插拔跨机任务调度协议规范（`:8805` / `HUB_PORT`）

## 1. Architecture Overview / 架构概览

SymHost uses a pluggable HTTP JSON dispatch contract on port `8805` (configurable via `HUB_PORT` or `config/hosts.json` -> `hub_url`). Both the mobile sync gateway (`gateway/gate.mjs` on `:8886`) and the desktop web console (`web-console/server.py` on `:8880`) automatically negotiate between two execution modes without requiring frontend changes or service restarts:

SymHost 采用可插拔的 `:8805`（可通过环境变量 `HUB_PORT` 或 `config/hosts.json` 中的 `hub_url` 配置）HTTP JSON 跨机调度契约。双向同步网关（`gateway/gate.mjs`，默认 `:8886`）与桌面总控台（`web-console/server.py`，默认 `:8880`）支持双模无缝热切换，无需改动客户端或重启进程：

- **Mode A — Built-in Zero-Dependency Persistent Queue (Default / 默认内置持久化队列)**
  When no external process is listening on `127.0.0.1:8805` (and no external `hub_url` is reachable), `gate.mjs` and `server.py` automatically share local state files under `~/.config/aitown-gate/dispatch-queue.json` and `~/.config/aitown-gate/accounts.json` (`0600` atomic writes).
  - Out-of-the-box queue state transitions (`queued`, `awaiting_approval`, `running`, `done`, `stopped`, `rejected`) return `200 OK` with zero external dependencies.
  - Multi-host definitions in `config/hosts.json` are automatically merged into `machines[]`.
  - High-risk job categories (`risk: "approval"`, such as `publish`, `live_service`, `delete`, `spend`) strictly enforce human approval: `approve` records the authorization state without blindly executing destructive shell commands.
  - Optional local runner hook: if `DISPATCH_RUNNER_CMD` (or `dispatch_runner_cmd` in `~/.config/aitown-gate/config.json`) is explicitly configured by the operator, low-risk (`risk: "auto"`) dispatched jobs invoke the runner subprocess with structured job metadata passed via `stdin` JSON and `SYMHOST_*` environment variables (zero shell string interpolation) and redact sensitive tokens in captured reports.

- **Mode B — External `:8805` Multi-Host Scheduler Takeover (外部 `:8805` 跨机调度引擎接管)**
  As soon as a custom scheduler listens on `127.0.0.1:8805` (or the configured `hub_url`), both `gate.mjs` and `server.py` detect the active listener within 2.5 seconds and proxy all `/api/dispatch/*` and `/api/hub/*` operations directly to the external scheduler.
  - Typical external integrations include real-time network and compute topology schedulers powered by **Skydive** probes, SSH worker pools, container/Kubernetes job routers, or custom multi-agent orchestrators.
  - Because `gate.mjs` handles Bearer token authentication, cookie session protection, and `redact.mjs` output sanitization at the `:8886` edge, an external scheduler bound exclusively to `127.0.0.1:8805` requires no public exposure.

---

## 2. Transport & Conventions / 传输与通用约定

- **Base URL**: `http://127.0.0.1:8805` (override via `HUB_PORT` in `gate.mjs` / `server.py`, or `hub_url` / `AITOWN_HUB_URL` in `server.py`).
- **Content-Type**: `application/json; charset=utf-8` for all responses and `POST` request bodies.
- **Timestamps**: ISO 8601 UTC strings (for example `"2026-12-24T08:00:00Z"`) or Unix epoch seconds/milliseconds; the iOS Swift client and web console parse both natively.
- **Hub State Enum (`hub_state`)**:
  - `"running"`: Scheduler is active and ready to dispatch jobs.
  - `"paused"`: Automatic dispatch is paused; running jobs continue unless explicitly stopped.
  - `"waiting_switch"`: Quota threshold reached on the active subscription account, waiting for account rotation or window reset.
- **Error Payload**: Non-2xx responses MUST return a JSON object containing an `"error"` string:

```json
{
  "ok": false,
  "error": "Human-readable reason for failure"
}
```

---

## 3. Endpoint Specification / 端点契约详解

### 3.1 `GET /api/public/status`

Lightweight read-only summary polled by overview dashboards. Contains no raw prompts, report bodies, or credentials.

供概览看板轮询的轻量只读状态摘要，不包含任务 Prompt 原文、报告正文或任何敏感凭据。

- **Response `200 OK`**:

```json
{
  "version": 1,
  "updated_at": "2026-12-24T08:00:00Z",
  "paused": false,
  "hub_state": "running",
  "hub_mode": "external",
  "headline": "2 active runs across 3 cluster nodes",
  "machines": [
    {
      "id": "node-local",
      "name": "Primary Workstation",
      "note": "Apple Silicon · 64 GB",
      "connected": true,
      "online": true,
      "enabled": true
    },
    {
      "id": "linux-builder-01",
      "name": "Linux Build Node",
      "note": "x86_64 · 32 GB · Skydive Agent Online",
      "connected": true,
      "online": true,
      "enabled": true
    }
  ],
  "accounts": [
    {
      "id": "primary-sub",
      "label": "Primary Subscription",
      "plan": "Pro",
      "enabled": true,
      "current": true,
      "five_hour_pct": 18.5,
      "weekly_pct": 31.0
    }
  ],
  "running": [
    {
      "id": "run-101-m51a9c",
      "run_id": "run-101-m51a9c",
      "title": "Regression test suite on linux-builder-01",
      "kind": "bug_hunt",
      "kind_name": "Code Inspection",
      "machine": "linux-builder-01",
      "machine_name": "Linux Build Node",
      "account": "Primary Subscription",
      "started_at": "2026-12-24T07:58:10Z"
    }
  ],
  "queue": {
    "queued": 2,
    "awaiting_approval": 1
  },
  "today": {
    "date": "2026-12-24",
    "dispatched": 5,
    "done": 3,
    "cost": 1.42
  }
}
```

---

### 3.2 `GET /api/state`

Full scheduler state consumed by the iOS Dispatch screen (`GET /api/dispatch/state` on `:8886`) and the desktop Hub drawer (`GET /api/hub/state` on `:8880`).

完整调度器状态接口，供 iOS 客户端「派活中枢」页面（经 `:8886` `/api/dispatch/state`）与桌面总控台调度抽屉（经 `:8880` `/api/hub/state`）消费。

- **Compatibility Note / 字段兼容要点**:
  - Each item in `running[]` SHOULD include both `"run_id"` and `"id"` set to the same run identifier string so both iOS (`run_id`) and Web Console (`id`) stop buttons bind cleanly.
  - `reports[]` returns recent report metadata sorted newest-first (typically top 20), with `"status": "done"` indicating a succeeded run (`"failed"` or `"stopped"` otherwise). Full Markdown text is fetched lazily via `GET /api/reports/:run_id`.
  - Each item in `kinds[]` specifies `"risk": "auto"` (dispatchable immediately) or `"risk": "approval"` (held in `awaiting_approval` until approved).

- **Response `200 OK`**:

```json
{
  "paused": false,
  "hub_state": "running",
  "hub_mode": "external",
  "headline": "Cluster idle · 1 job awaiting approval",
  "alert": null,
  "limits": {
    "near": 85,
    "bad": 97
  },
  "today": {
    "date": "2026-12-24",
    "dispatched": 5,
    "done": 5,
    "cost": 1.85
  },
  "pacing": {
    "target": 90,
    "text": "Quota pacing within target window"
  },
  "account": {
    "label": "Primary Subscription",
    "plan": "Pro",
    "five": {
      "pct": 18.5,
      "remaining_pct": 81.5,
      "resets_at": "2026-12-24T11:00:00Z"
    },
    "weekly": {
      "pct": 31.0,
      "remaining_pct": 69.0,
      "resets_at": "2026-12-29T00:00:00Z"
    },
    "fetched_at": "2026-12-24T08:00:00Z",
    "stale": false
  },
  "jobs": [
    {
      "id": 12,
      "title": "Roll out production edge worker config",
      "kind": "live_service",
      "kind_name": "Live Service Change",
      "risk": "approval",
      "prompt": "Prepare diff and rollback plan for edge router.",
      "target": "linux-builder-01",
      "status": "awaiting_approval",
      "approved": false,
      "run_id": null,
      "created_at": "2026-12-24T07:50:00Z"
    }
  ],
  "running": [],
  "reports": [
    {
      "run_id": "run-11-m519ab",
      "title": "API pagination benchmark",
      "kind": "research",
      "kind_name": "Research & Report",
      "machine": "linux-builder-01",
      "machine_name": "Linux Build Node",
      "status": "done",
      "finished_at": "2026-12-24T07:45:00Z",
      "duration_s": 38.4,
      "cost_usd": 0.36,
      "error": null
    }
  ],
  "accounts": [
    {
      "id": "primary-sub",
      "label": "Primary Subscription",
      "plan": "Pro",
      "enabled": true,
      "current": true,
      "five_hour_pct": 18.5,
      "weekly_pct": 31.0
    }
  ],
  "machines": [
    {
      "id": "node-local",
      "name": "Primary Workstation",
      "note": "Apple Silicon · 64 GB",
      "enabled": true,
      "connected": true,
      "online": true
    },
    {
      "id": "gpu-worker-01",
      "name": "GPU Compute Node",
      "note": "RTX GPU · 32 GB VRAM",
      "enabled": true,
      "connected": true,
      "online": true
    }
  ],
  "kinds": [
    {
      "id": "research",
      "name": "Research & Report",
      "risk": "auto",
      "resource": "local",
      "note": "Codebase analysis and technical summaries",
      "available": true,
      "enabled": true
    },
    {
      "id": "live_service",
      "name": "Live Service Change",
      "risk": "approval",
      "resource": "local",
      "note": "Drafts rollout and rollback plan; requires human approval",
      "available": true,
      "enabled": true
    }
  ],
  "usage": {
    "target": 90,
    "accounts": [],
    "tokens": {
      "generated_at": "2026-12-24T08:00:00Z",
      "days": []
    }
  }
}
```

---

### 3.3 `GET /api/usage`

Returns subscription window pacing and 7-day token accounting breakdown (also embeddable under `state.usage`).

返回订阅配额窗口使用率与近 7 日按来源拆分的 Token 统计（也可同时内嵌在 `GET /api/state` 的 `usage` 字段中）。

- **Response `200 OK`**:

```json
{
  "target": 90,
  "accounts": [
    {
      "id": "primary-sub",
      "label": "Primary Subscription",
      "plan": "Pro",
      "readable": true,
      "fetched_at": "2026-12-24T08:00:00Z",
      "five": {
        "pct": 18.5,
        "resets_at": "2026-12-24T11:00:00Z",
        "started": true
      },
      "weekly": {
        "pct": 31.0,
        "resets_at": "2026-12-29T00:00:00Z",
        "started": true
      }
    }
  ],
  "tokens": {
    "generated_at": "2026-12-24T08:00:00Z",
    "days": [
      {
        "day": "2026-12-24",
        "total": {
          "input": 125000,
          "output": 24000,
          "cache_write": 18000,
          "cache_read": 640000,
          "cost": 1.85
        }
      }
    ]
  }
}
```

---

### 3.4 `POST /api/jobs`

Enqueues a new job. Low-risk jobs (`risk: "auto"`) enter `"queued"`; high-risk jobs (`risk: "approval"`) enter `"awaiting_approval"`.

新建任务入队。低风险类型（`risk: "auto"`）初始状态为 `"queued"`；高风险类型（`risk: "approval"`）初始状态必须为 `"awaiting_approval"`。

- **Request Body**:

```json
{
  "title": "Verify Skydive topology link latency",
  "kind": "research",
  "prompt": "Collect RTT metrics across active worker nodes and summarize anomalies.",
  "target": "linux-builder-01"
}
```

- **Response `200 OK`**:

```json
{
  "ok": true,
  "id": 13,
  "status": "queued",
  "message": "Job added to dispatch queue"
}
```

---

### 3.5 `POST /api/jobs/:id/dispatch`

Immediately dispatches a queued job onto its target node (or an automatically selected node when `target` is `"auto"` / `"local"`). MUST reject unapproved `"approval"` jobs with `400`.

立即派发指定排队任务并返回生成的 `run_id`。若任务属于未批准的高风险任务（`status == "awaiting_approval"`），必须拒绝派发并返回 HTTP `400`。

- **Request Body**: `{}`
- **Response `200 OK`**:

```json
{
  "ok": true,
  "id": 13,
  "run_id": "run-13-m51b2f",
  "status": "running",
  "message": "Dispatched to linux-builder-01"
}
```

---

### 3.6 `POST /api/jobs/:id/approve`

Records human approval for a job currently in `"awaiting_approval"`. By security convention, `approve` transitions the job state (for example to `"queued"` with `approved: true`) or authorizes a prepared plan, and MUST NOT execute arbitrary unvalidated destructive shell commands.

记录人工批准决定。按安全铁律，`approve` 仅更新审批状态（将任务转为已批准待派发或放行预审方案），严禁未经隔离直接盲跑破坏性高危 Shell 命令。

- **Request Body**: `{}`
- **Response `200 OK`**:

```json
{
  "ok": true,
  "id": 12,
  "status": "queued",
  "approved": true,
  "message": "Approval recorded"
}
```

---

### 3.7 `POST /api/jobs/:id/reject` & `POST /api/jobs/:id/remove`

- `POST /api/jobs/:id/reject`: Rejects a pending approval job and removes it from the active queue.
- `POST /api/jobs/:id/remove`: Removes a queued job before execution.

驳回待审批任务（`reject`）或将排队中的任务移出队列（`remove`）。

- **Request Body**: `{}`
- **Response `200 OK`**:

```json
{
  "ok": true,
  "id": 12,
  "status": "rejected",
  "message": "Job removed from queue"
}
```

---

### 3.8 `POST /api/runs/:run_id/stop`

Terminates an active run (`SIGTERM` to worker subprocess or remote cancellation RPC) and records a `"stopped"` report entry.

终止正在执行的任务实例，并将对应报告状态记为 `"stopped"`。

- **Request Body**: `{}`
- **Response `200 OK`**:

```json
{
  "ok": true,
  "run_id": "run-13-m51b2f",
  "status": "stopped",
  "message": "Run terminated"
}
```

---

### 3.9 `GET /api/reports/:run_id`

Fetches the full Markdown report body (and optional image asset paths) for a completed, failed, or stopped run.

获取单次运行的完整 Markdown 报告正文及可选的产物图片相对路径列表。

- **Response `200 OK`**:

```json
{
  "ok": true,
  "run_id": "run-11-m519ab",
  "title": "API pagination benchmark",
  "status": "done",
  "finished_at": "2026-12-24T07:45:00Z",
  "text": "# Benchmark Summary\n\n- P95 latency: 14.2 ms\n- Zero regression detected.",
  "images": []
}
```

---

### 3.10 `POST /api/pause`, `POST /api/resume`, `POST /api/toggle` (and optional `POST /api/drain`)

Global scheduler controls and per-resource switches:

全局暂停/恢复开关与单节点、单账号、单任务类型启停控制：

- **`POST /api/pause`** — Body `{}` -> `200 { "ok": true, "paused": true, "message": "Scheduler paused" }`
- **`POST /api/resume`** — Body `{}` -> `200 { "ok": true, "paused": false, "message": "Scheduler resumed" }`
- **`POST /api/drain`** (Optional, used by Web Console drawer "Drain Queue") — Body `{}` -> `200 { "ok": true, "cleared": 2, "message": "Cleared 2 queued jobs" }`
- **`POST /api/toggle`** — Enables or disables a specific `account`, `machine`, or `kind`:

```json
{
  "type": "machine",
  "id": "gpu-worker-01",
  "enabled": false
}
```

- **Response `200 OK`**:

```json
{
  "ok": true,
  "message": "Switch updated"
}
```

---

## 4. Integrating Skydive or Custom Multi-Host Schedulers / 接入 Skydive 或自定义跨机调度器指南

1. **Topology Discovery / 拓扑发现**:
   If you run **Skydive** (`skydive analyzer` + `skydive agent`) or SymHost `fleet/fleet_agent.py` across workstation, Linux build server, and GPU nodes, translate discovered active host nodes into the `machines[]` array returned by `GET /api/state` and `GET /api/public/status` (`connected: true`, `online: true/false`, `note` populated with CPU/RAM/VRAM or link load).
2. **Routing & Isolation / 路由与执行隔离**:
   Bind your scheduler HTTP server to `127.0.0.1:8805` (or set `"hub_url": "http://127.0.0.1:8805"` in `ai-town/config/hosts.json`). When `POST /api/jobs/:id/dispatch` fires, route execution to the matching `target` host (or select the lowest-load online node when `target` is `"auto"`), run the agent in a restricted workspace directory, and expose the resulting Markdown summary at `GET /api/reports/:run_id`.
3. **Zero-Config Fallback / 零停机回退**:
   Stopping your external `:8805` daemon automatically returns `gate.mjs` and `server.py` to the built-in `~/.config/aitown-gate/dispatch-queue.json` queue with zero `502` / `503` errors on iOS or desktop clients.
