#!/usr/bin/env python3
"""SymHost Cockpit · AI 小镇桌面日光亮色总控台 v4 后端服务（默认监听 :8880）。

零私人拓扑硬编码 & 空机友好：
- 默认无需任何外部配置，启动即自动探测并展示当前本机的 CPU / 内存 / GPU / 磁盘分区、
  用户级 LaunchAgents 守护进程、本机 AI 实时会话与本地项目工作区（自动探测 ~/Projects、~/code、~/dev、~/workspace、~/github）；
- 支持 `--demo` 启动参数，且在本机尚无任何 AI 会话记录（0 会话）时自动加载 `ios/AITown/Resources/Demo/demo_*.json`
  合成演示数据，前端顶栏可一键切换「演示数据 / 本机实况」与「EN / 中文」双语界面；
- 多机用户复制 ../config/hosts.example.json 为 ../config/hosts.json 即可扩展 2~N 台 Mac / Windows GPU / Linux / NAS 集群。

用法：
  python3 server.py [端口，默认 8880] [--port 8880] [--demo]
"""
from __future__ import annotations

import datetime as dt
import glob
import json
import os
import platform
import re
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
STATIC = HERE / "static"
DEMO_DIR = HERE.parent / "ios" / "AITown" / "Resources" / "Demo"
FLEET_DIR = HERE.parent / "fleet"
if str(FLEET_DIR) not in sys.path:
    sys.path.insert(0, str(FLEET_DIR))

import crew as C  # noqa: E402
import zones as Z  # noqa: E402
try:
    import fleet_agent  # noqa: E402
except Exception:
    fleet_agent = None


def _parse_cli_args(argv: list[str]) -> tuple[int, bool]:
    port = int(os.environ.get("TOWN_PORT", os.environ.get("PORT", "8880")))
    force_demo = os.environ.get("AITOWN_DEMO", "").strip().lower() in ("1", "true", "yes")
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--demo":
            force_demo = True
        elif arg == "--port" and i + 1 < len(argv):
            port = int(argv[i + 1])
            i += 1
        elif arg.startswith("--port="):
            port = int(arg.split("=", 1)[1])
        elif arg in ("-h", "--help"):
            print("Usage: python3 server.py [PORT] [--port PORT] [--demo]")
            raise SystemExit(0)
        elif arg.isdigit():
            port = int(arg)
        i += 1
    return port, force_demo


PORT, FORCE_DEMO = _parse_cli_args(sys.argv[1:])
CACHE_DIR = Path(os.environ.get("AITOWN_CONSOLE_CACHE", str(Path.home() / ".cache" / "aitown-web-console")))
LAST_SEEN = CACHE_DIR / "last_seen.json"
CATALOG = HERE / "catalog.json" if (HERE / "catalog.json").is_file() else (HERE / "catalog.example.json")
NOPROXY = urllib.request.build_opener(urllib.request.ProxyHandler({}))

CONFIG_CANDIDATES = [
    Path(os.environ["AITOWN_HOSTS_CONFIG"]) if os.environ.get("AITOWN_HOSTS_CONFIG") else None,
    HERE.parent / "config" / "hosts.json",
    HERE / "hosts.json",
]

REMOTE_PY = 'for p in /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do [ -x "$p" ] && exec "$p" -; done'
SKILL_CALL_RE = re.compile(r'(?:Path"?:\s*"[^"]*?/skills/|python3?\s+[^\n"]*?/skills/)([a-zA-Z0-9_-]+)/')


def detect_default_projects_dir() -> str:
    """优先使用 AITOWN_PROJECTS_DIR；若 ~/Projects 不存在或为空，自动探测 ~/code、~/dev、~/workspace、~/github。"""
    explicit = os.environ.get("AITOWN_PROJECTS_DIR", "").strip()
    if explicit:
        return explicit
    home = Path.home()
    candidates = [
        home / "Projects",
        home / "projects",
        home / "code",
        home / "Code",
        home / "dev",
        home / "workspace",
        home / "github",
        home / "GitHub",
    ]
    first_existing: Path | None = None
    for cand in candidates:
        if cand.is_dir():
            if first_existing is None:
                first_existing = cand
            try:
                has_sub = any(
                    child.is_dir() and not child.name.startswith((".", "_"))
                    for child in cand.iterdir()
                )
                if has_sub:
                    return str(cand)
            except OSError:
                continue
    return str(first_existing or (home / "Projects"))


def detect_local_hardware() -> tuple[str, str, str]:
    """按 platform.system() 动态识别当前主机硬件规格，返回 (kind, spec_str, default_img)。"""
    sys_name = platform.system()
    if sys_name == "Darwin":
        if fleet_agent is not None:
            try:
                spec, img = fleet_agent.detect_mac_spec()
                return "mac", spec, img
            except Exception:
                pass
        return "mac", f"macOS ({platform.machine()})", "mac-studio.webp"

    if sys_name == "Linux":
        cpu_model = platform.processor() or platform.machine() or "Linux CPU"
        mem_gb = 0
        try:
            with open("/proc/cpuinfo", encoding="utf-8", errors="ignore") as fh:
                for line in fh:
                    if line.lower().startswith("model name") and ":" in line:
                        cpu_model = line.split(":", 1)[1].strip()
                        break
        except OSError:
            pass
        try:
            with open("/proc/meminfo", encoding="utf-8", errors="ignore") as fh:
                for line in fh:
                    if line.startswith("MemTotal:") and ":" in line:
                        kb = int(line.split(":", 1)[1].strip().split()[0])
                        mem_gb = round(kb / (1024 ** 2))
                        break
        except (OSError, ValueError):
            pass
        spec = f"{cpu_model} · {mem_gb} GB" if mem_gb else cpu_model
        has_nvidia = False
        if fleet_agent is not None:
            try:
                has_nvidia = fleet_agent.nvidia_sample() is not None
            except Exception:
                has_nvidia = False
        return ("gpu" if has_nvidia else "linux"), spec, ("rtx5090.webp" if has_nvidia else "mac-studio.webp")

    if sys_name == "Windows":
        cpu_model = platform.processor() or platform.machine() or "Windows PC"
        return "windows", cpu_model, "rtx5090.webp"

    return "local", f"{sys_name} ({platform.machine()})", "mac-studio.webp"


def load_topology_config() -> dict:
    for p in CONFIG_CANDIDATES:
        if p and p.is_file():
            try:
                cfg = json.loads(p.read_text(encoding="utf-8"))
                if isinstance(cfg, dict) and cfg.get("hosts"):
                    if not cfg.get("projects_dir"):
                        cfg["projects_dir"] = detect_default_projects_dir()
                    return cfg
            except Exception:
                pass

    hostname = socket.gethostname().split(".")[0] or "LocalHost"
    hw_kind, spec, default_img = detect_local_hardware()

    mounts = ["C:\\"] if platform.system() == "Windows" else ["/"]
    if platform.system() == "Darwin":
        vols_root = Path("/Volumes")
        if vols_root.is_dir():
            try:
                for child in sorted(vols_root.iterdir()):
                    if child.is_dir() and not child.is_symlink() and not child.name.startswith("."):
                        mounts.append(str(child))
            except OSError:
                pass

    return {
        "projects_dir": detect_default_projects_dir(),
        "fleet_url": os.environ.get("AITOWN_FLEET_URL", ""),
        "hub_url": os.environ.get("AITOWN_HUB_URL", ""),
        "launchd_prefixes": [],
        "hosts": [
            {
                "id": "local",
                "name": hostname,
                "code": "LC",
                "shortRole": f"本机工作站 · {spec}",
                "role": f"本机工作站（{spec}）· 本地会话、守护服务与存储监控",
                "spec": spec,
                "kind": "mac" if hw_kind in ("mac", "linux", "windows", "local") else hw_kind,
                "os_kind": hw_kind,
                "local": True,
                "host": "127.0.0.1",
                "agent_port": 18801,
                "image": default_img,
                "mounts": mounts[:4],
            }
        ],
        "projects": [],
    }


CFG = load_topology_config()
PROJECTS_DIR = Path(os.path.expanduser(str(CFG.get("projects_dir") or detect_default_projects_dir())))
HOSTS: list[dict] = CFG.get("hosts") or []
HUB_BASE = str(os.environ.get("AITOWN_HUB_URL") or CFG.get("hub_url") or "").rstrip("/")
HUB_PORT = int(os.environ.get("HUB_PORT", "8805"))
GATE_CONF_DIR = Path(os.environ.get("GATE_CONF_DIR") or str(Path.home() / ".config" / "aitown-gate"))
ACCOUNTS_FILE = GATE_CONF_DIR / "accounts.json"
DISPATCH_QUEUE_FILE = GATE_CONF_DIR / "dispatch-queue.json"
GATE_USAGE_FILE = GATE_CONF_DIR / "usage.json"

lock = threading.Lock()
hub_state_lock = threading.Lock()
_hub_probe_cache: dict = {"t": 0.0, "base": ""}
cache: dict = {"world": None, "t": 0}
live: dict = {"data": None}
skill_cache: dict = {"data": None}


def _read_demo_json(name: str) -> dict | list:
    fp = DEMO_DIR / f"demo_{name}.json"
    if not fp.is_file():
        return {}
    try:
        return json.loads(fp.read_text(encoding="utf-8"))
    except Exception:
        return {}


def _normalize_demo_img(raw_img: str) -> str:
    s = str(raw_img or "mac-studio").strip()
    if s.startswith("/"):
        return s
    if not s.endswith((".webp", ".png", ".jpg", ".svg")):
        s += ".webp"
    return f"/v3/assets/{s}"


def build_demo_bundle() -> dict:
    """加载 ios/AITown/Resources/Demo/demo_*.json 并适配为 Web Console v4 完整合成演示数据集。"""
    now = time.time()
    now_ms = int(now * 1000)

    raw_town = _read_demo_json("town")
    if not isinstance(raw_town, dict):
        raw_town = {}
    raw_live = _read_demo_json("live")
    if not isinstance(raw_live, dict):
        raw_live = {}
    raw_sess_list = _read_demo_json("sessions_list")
    if not isinstance(raw_sess_list, dict):
        raw_sess_list = {}
    raw_sess_detail = _read_demo_json("session_detail")
    if not isinstance(raw_sess_detail, dict):
        raw_sess_detail = {}
    raw_usage = _read_demo_json("usage")
    if not isinstance(raw_usage, dict):
        raw_usage = {}
    raw_caps = _read_demo_json("capabilities")
    if not isinstance(raw_caps, dict):
        raw_caps = {}
    raw_projs = _read_demo_json("projects")
    if not isinstance(raw_projs, dict):
        raw_projs = {}
    raw_sched = _read_demo_json("schedule")
    if not isinstance(raw_sched, dict):
        raw_sched = {}
    raw_tickets = _read_demo_json("tickets")
    if not isinstance(raw_tickets, dict):
        raw_tickets = {}

    nodes = []
    node_name_map: dict[str, str] = {}
    for idx, n in enumerate(raw_town.get("nodes") or []):
        nid = n.get("id") or f"node-{idx + 1}"
        n_kind = "mac" if n.get("kind") in ("mac", "linux") else (n.get("kind") or "mac")
        node_name_map[nid] = n.get("name") or nid
        nodes.append({
            **n,
            "id": nid,
            "code": n.get("code") or ("LC" if n.get("local") else f"N{idx + 1}"),
            "kind": n_kind,
            "img": _normalize_demo_img(n.get("img") or "mac-studio"),
            "fans": n.get("fans") or [],
            "nas": int(n.get("nas") or 0),
        })

    def _norm_fleet_map(fmap: dict) -> dict:
        out_f: dict = {}
        for fid, entry in (fmap or {}).items():
            if not isinstance(entry, dict):
                continue
            ov = entry.get("ov") or {}
            cpu_v = ov.get("cpu", 18)
            mem_pair = ov.get("mem") if isinstance(ov.get("mem"), list) and len(ov.get("mem")) == 2 else [11.2, 24.0]
            gpu_v = ov.get("gpu", 6)
            mem_pct = round((float(mem_pair[0]) / max(1.0, float(mem_pair[1]))) * 100, 1)
            out_f[fid] = {
                **entry,
                "kind": "mac" if entry.get("kind") in ("mac", "linux") else (entry.get("kind") or "mac"),
                "img": _normalize_demo_img(entry.get("img") or "mac-studio"),
                "stats": [
                    {"label": "CPU", "value": cpu_v, "unit": "%", "note": "实时负载", "meter": cpu_v},
                    {"label": "内存", "value": mem_pair[0], "unit": f"/ {int(mem_pair[1])} GB", "note": "系统内存", "meter": mem_pct},
                    {"label": "GPU", "value": gpu_v, "unit": "%", "note": "图形核心", "meter": gpu_v},
                    {"label": "磁盘可用", "value": 297 if fid == "local" else 620, "unit": "GB", "note": "系统卷", "meter": None},
                ],
            }
        return out_f

    fleet_map = _norm_fleet_map(raw_live.get("fleet") or raw_town.get("fleet") or {})

    age_offsets_ms = [45_000, 18 * 60_000, 2 * 3600_000]
    source_labels = {"antigravity": "Antigravity", "codex": "Codex CLI", "claude": "Claude Code"}
    demo_sessions = []
    for idx, s in enumerate(raw_sess_list.get("sessions") or []):
        sid = s.get("sid") or f"demo-session-{idx + 1}"
        cwd = str(s.get("cwd") or "")
        proj = cwd.rstrip("/").split("/")[-1] if cwd else ""
        src = str(s.get("source") or "antigravity").lower()
        mid = s.get("machine") or "local"
        offset = age_offsets_ms[idx] if idx < len(age_offsets_ms) else (idx + 1) * 3600_000
        demo_sessions.append({
            "sid": sid,
            "agent": source_labels.get(src, s.get("source") or "Antigravity"),
            "title": s.get("title") or "示例工程会话",
            "status": s.get("status") or ("busy" if idx == 0 else "idle"),
            "machine": mid,
            "machineName": node_name_map.get(mid, mid),
            "project": proj,
            "model": s.get("model") or "gemini-4-carbon-medium",
            "lastActivity": now_ms - offset,
        })

    busy_cnt = sum(1 for s in demo_sessions if s["status"] == "busy")
    sessions_payload = {
        "counts": {"busy": busy_cnt, "sessions24h": len(demo_sessions), "total": len(demo_sessions)},
        "updatedAt": now_ms,
        "sessions": demo_sessions,
    }

    base_detail_msgs = []
    for m in (raw_sess_detail.get("msgs") or []):
        if isinstance(m, dict) and m.get("text"):
            base_detail_msgs.append({
                "role": "user" if m.get("role") == "user" else "assistant",
                "text": str(m["text"]),
                "time": time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(now - 120)),
            })

    ts_fmt = lambda sec_ago: time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(now - sec_ago))
    previews_by_sid: dict[str, dict] = {}
    for idx, s in enumerate(demo_sessions):
        sid = s["sid"]
        if idx == 0:
            msgs = [
                {
                    "role": "user",
                    "text": "把列表查询接口从 OFFSET 分页重构为基于 (created_at, id) 复合索引的游标分页，补齐细粒度缓存失效钩子并跑通并发边界单测。",
                    "time": ts_fmt(420),
                },
                {
                    "role": "assistant",
                    "text": "已定位 `src/routes/pagination.ts` 与 `src/cache/cache_store.ts`。已完成双向游标编解码器与租户前缀分片缓存失效钩子，10 万行数据集深翻页 P99 延迟由 148 ms 降至 6.4 ms，正在运行并发翻页集成测试（4/5）。",
                    "time": ts_fmt(90),
                },
                *base_detail_msgs,
            ]
        elif idx == 1:
            msgs = [
                {
                    "role": "user",
                    "text": "核查深色主题下 18 个通用表单、抽屉与焦点环控件的 WCAG AA 对比度，消除硬编码浅色边框。",
                    "time": ts_fmt(1500),
                },
                {
                    "role": "assistant",
                    "text": "已完成全部 18 个通用控件的语义 Token 替换与键盘 `:focus-visible` 双层高对比焦点环校验，亮色与曜石深色双主题视觉回归测试全部通过。",
                    "time": ts_fmt(1120),
                },
            ]
        else:
            msgs = [
                {
                    "role": "user",
                    "text": "汇总 memory-index 仓库的接口契约与增量索引回归测试结果，输出耗时与覆盖率对比摘要。",
                    "time": ts_fmt(7600),
                },
                {
                    "role": "assistant",
                    "text": "142 项接口契约与 CJK Bigram + FTS5 混合检索用例全部通过（0 失败），增量同步游标吞吐提升 3.2 倍，单次检索中位耗时 2.8 ms。",
                    "time": ts_fmt(7240),
                },
            ]
        previews_by_sid[sid] = {
            "ok": True,
            "sid": sid,
            "title": s["title"],
            "agent": s["agent"],
            "project": s["project"],
            "totalTurns": len(msgs),
            "messages": msgs,
            "demoMode": True,
        }

    # 将 demo_usage.json 的日期动态对齐到最近 7 天（升序排列，最后一天为今日）
    raw_days = list(raw_usage.get("days") or [])
    raw_days_rev = list(reversed(raw_days[:7])) if raw_days else []
    today_date = dt.date.today()
    usage_days = []
    for i, d in enumerate(raw_days_rev):
        day_dt = today_date - dt.timedelta(days=(len(raw_days_rev) - 1 - i))
        usage_days.append({
            **d,
            "date": day_dt.isoformat(),
            "partial": (i == len(raw_days_rev) - 1),
        })
    usage_payload = {
        **raw_usage,
        "generated": now_ms,
        "days": usage_days,
        "demoMode": True,
    }

    # 标准化排班时间轴分钟偏移
    now_dt = dt.datetime.fromtimestamp(now)
    cur_min = now_dt.hour * 60 + now_dt.minute
    sched_items = []
    for it in (raw_sched.get("items") or []):
        mins: list[int] = []
        texts: list[str] = []
        for t_val in (it.get("times") or []):
            if isinstance(t_val, int):
                mins.append(t_val)
                texts.append(Z.hhmm(t_val))
            elif isinstance(t_val, str) and ":" in t_val:
                hh_s, mm_s = t_val.split(":", 1)
                if hh_s.isdigit() and mm_s.isdigit():
                    m_num = int(hh_s) * 60 + int(mm_s)
                    mins.append(m_num)
                    texts.append(Z.hhmm(m_num))
        if not mins:
            continue
        nxt = [m for m in mins if m > cur_min]
        last_raw = it.get("last")
        last_obj = {"ts": int(last_raw), "text": "正常完成"} if isinstance(last_raw, (int, float)) else (last_raw or {"ts": int(now - 3600), "text": "正常完成"})
        sched_items.append({
            "source": it.get("source", "launchd"),
            "unit": f"{it.get('machine', 'local')}:{it.get('unit', 'job')}",
            "name": it.get("name") or "定时任务",
            "job": it.get("job") or it.get("name") or "定时任务",
            "machine": it.get("machine") or "local",
            "times": mins,
            "times_text": texts,
            "next_text": f"今天 {Z.hhmm(nxt[0])}" if nxt else f"明天 {Z.hhmm(mins[0])}",
            "last": last_obj,
            "state": "on",
            "state_text": "在岗",
        })

    sched_patrols = [
        {
            "unit": "local:com.example.aitown.gate",
            "name": "移动同步网关健康探针",
            "job": "移动同步网关健康探针",
            "machine": "local",
            "schedule": "每 5 分钟",
            "today": {"n": max(1, cur_min // 5), "basis": "每 5 分钟"},
            "state": "on",
        },
        {
            "unit": "linux-box:ci-runner.service",
            "name": "远程构建队列轮询器",
            "job": "远程构建队列轮询器",
            "machine": "linux-box",
            "schedule": "每 10 分钟",
            "today": {"n": max(1, cur_min // 10), "basis": "每 10 分钟"},
            "state": "on",
        },
    ]
    schedule_payload = {
        "items": sched_items,
        "patrols": sched_patrols,
        "sleep": {"status": "演示模式排班数据"},
        "generated": int(now),
        "demoMode": True,
    }

    projs_out = []
    for p in (raw_projs.get("projects") or []):
        pid = p.get("id") or p.get("name") or "proj"
        matched_units = ["local:com.example.aitown.gate"] if pid == "api-gateway" else ["linux-box:ci-runner.service"]
        projs_out.append({
            **p,
            "id": pid,
            "status": "活跃开发" if p.get("status") == "active" else (p.get("status") or "活跃开发"),
            "last_change": int(now - 1800),
            "units": matched_units,
            "units_on": len(matched_units),
            "sick": [],
        })

    tickets_out = []
    for t in (raw_tickets.get("tickets") or []):
        raw_m = t.get("messages")
        msgs_arr = raw_m if isinstance(raw_m, list) else [
            {"ts": now_ms - 3600_000, "dir": "in", "text": t.get("title") or "客户端功能迭代"},
            {"ts": now_ms - 1200_000, "dir": "out", "text": "已完成实现并通过模拟器回归测试。"},
        ]
        tickets_out.append({
            **t,
            "created": now_ms - 3600_000,
            "started": now_ms - 3600_000,
            "updated": now_ms - 1200_000,
            "stage": "完成" if t.get("stage") == "已完成" else (t.get("stage") or "完成"),
            "messages": msgs_arr,
        })

    town_payload = {
        **raw_town,
        "nodes": nodes,
        "fleet": fleet_map,
        "sessions": sessions_payload,
        "collected": time.strftime("%Y-%m-%d %H:%M:%S"),
        "collect_seconds": 0.01,
    }
    live_payload = {
        "hw": raw_live.get("hw") or {},
        "fleet": fleet_map,
        "sessions": sessions_payload,
        "time": int(now),
    }

    return {
        "town": town_payload,
        "live": live_payload,
        "fleet": {"machines": list(fleet_map.values()), "t": now},
        "usage": usage_payload,
        "capabilities": {**raw_caps, "generated": int(now), "demoMode": True},
        "projects": {"projects": projs_out, "generated": int(now), "demoMode": True},
        "schedule": schedule_payload,
        "tickets": {**raw_tickets, "tickets": tickets_out, "generated": int(now), "demoMode": True},
        "previews": previews_by_sid,
    }


def sh(cmd: list[str], timeout: int = 20, stdin: str | None = None, env: dict | None = None) -> tuple[int, str]:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, input=stdin, env=env)
        return r.returncode, r.stdout
    except Exception:
        return 1, ""


def ssh(target: str, cmd: str, timeout: int = 20, stdin: str | None = None) -> tuple[int, str]:
    return sh(["ssh", "-o", "ConnectTimeout=4", "-o", "BatchMode=yes", target, cmd], timeout, stdin)


def port_open(host: str, port: int, timeout: float = 1.2) -> bool:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except OSError:
        return False


def resolve_host(h: dict) -> str:
    raw = str(h.get("host") or "127.0.0.1")
    try:
        return socket.gethostbyname(raw)
    except OSError:
        return str(h.get("fallback") or raw)


def host_reachable(h: dict) -> bool:
    if h.get("local"):
        return True
    ip = resolve_host(h)
    return port_open(ip, 22, 1.0) or port_open(ip, int(h.get("agent_port") or 18801), 1.0)


def build_nodes_meta() -> list[dict]:
    nodes = []
    for idx, h in enumerate(HOSTS):
        kind = h.get("kind") or "mac"
        img = h.get("image") or ("rtx5090.webp" if kind == "gpu" else "mac-studio.webp")
        if not img.startswith("/"):
            img = f"/v3/assets/{img}"
        fans = []
        for f in h.get("fans") or []:
            src = f.get("src") or ""
            if src and not src.startswith("/"):
                src = f"/v3/assets/{src}"
            fans.append({**f, "src": src})
        nodes.append({
            "id": h["id"],
            "name": h.get("name") or h["id"],
            "code": h.get("code") or f"N{idx + 1}",
            "shortRole": h.get("shortRole") or h.get("role") or "计算节点",
            "role": h.get("role") or h.get("shortRole") or "计算节点",
            "spec": h.get("spec") or "",
            "kind": kind,
            "local": bool(h.get("local")),
            "img": img,
            "nas": int(h["nas_slots"]) if h.get("nas_slots") else (4 if kind.startswith("nas") else 0),
            "fans": fans,
        })
    return nodes


def collect_inventory_for(h: dict) -> list[dict] | None:
    if h.get("kind") != "mac" or (h.get("local") and platform.system() != "Darwin"):
        return []
    prefixes = ",".join(CFG.get("launchd_prefixes") or [])
    if h.get("local"):
        env = dict(os.environ)
        if prefixes:
            env["AITOWN_LAUNCHD_PREFIXES"] = prefixes
        rc, out = sh([sys.executable, str(HERE / "inventory.py")], 20, env=env)
    else:
        if not host_reachable(h):
            return [] if h.get("standby_when_offline") else None
        script = (HERE / "inventory.py").read_text(encoding="utf-8")
        cmd = (f"AITOWN_LAUNCHD_PREFIXES='{prefixes}' " if prefixes else "") + REMOTE_PY
        rc, out = ssh(str(h.get("ssh") or h.get("host")), cmd, 25, script)
    try:
        return json.loads(out) if rc == 0 and out else []
    except ValueError:
        return None


def collect_windows_tasks(h: dict) -> dict | None:
    ip = resolve_host(h)
    if not port_open(ip, 22, 0.9):
        return None
    rc, out = ssh(str(h.get("ssh") or ip), (HERE / "win_inventory.ps1").read_text(encoding="utf-8").strip(), 30)
    try:
        return json.loads(out[out.find("{"):]) if rc == 0 and "{" in out else None
    except ValueError:
        return None


def collect_nas_tasks(h: dict) -> dict | None:
    target = str(h.get("ssh") or h.get("host") or "")
    if not target or not host_reachable(h):
        return None
    if h.get("kind") == "nas-synology":
        rc, out = ssh(
            target,
            'cd /usr/syno/etc/synoschedule.d/root && for f in *.task; do echo "@@ $f"; cat "$f"; echo; done; echo @@CRON; cat /etc/crontab',
            20,
        )
        return C.parse_synology(out) if rc == 0 else None
    cmd = (
        'for t in /etc/systemd/system/*.timer; do [ -e "$t" ] || continue; n=$(basename $t .timer); echo "@@T $n"; '
        'systemctl show $n.timer -p LastTriggerUSec -p TimersMonotonic -p ActiveState -p UnitFileState; '
        'systemctl show $n.service -p Result -p ExecStart; done; echo @@C; '
        'ps -eo pid,lstart,cgroup:120,args --no-headers | grep -E "docker-[0-9a-f]{12}" | grep -v grep'
    )
    rc, out = ssh(target, cmd, 20)
    return C.parse_fnos(out) if out else None


def collect_nas_live(h: dict) -> dict | None:
    target = str(h.get("ssh") or h.get("host") or "")
    if not target or not host_reachable(h):
        return None
    rc, out = ssh(target, "PY=$(command -v python3 || echo /bin/python3); $PY -", 15, (HERE / "nas_live.py").read_text(encoding="utf-8"))
    try:
        return json.loads(out) if rc == 0 and out else None
    except ValueError:
        return None


def collect_win_live(h: dict) -> dict | None:
    ip = resolve_host(h)
    if not port_open(ip, 22, 0.8):
        return None
    rc, out = ssh(str(h.get("ssh") or ip), (HERE / "win_live.ps1").read_text(encoding="utf-8").strip(), 12)
    try:
        d = json.loads(out[out.find("{"):])
    except Exception:
        return None
    g = [x.strip() for x in (d.get("gpu") or "").split(",")]
    if len(g) >= 6:
        d["gpu"] = {
            "name": g[0],
            "util": float(g[1]),
            "mem_used": float(g[2]) * (1024 ** 2),
            "mem_total": float(g[3]) * (1024 ** 2),
            "power": float(g[4]),
            "temp": float(g[5]),
        }
    d["mem_used"] = d.get("mem_total", 0) - d.pop("mem_free", 0)
    for v in d.get("vols") or []:
        v["used"] = v["total"] - v["avail"]
    d["time"] = int(time.time())
    return d


def local_host_fleet_entry(h: dict, sess_summary: dict | None = None) -> dict:
    if fleet_agent is None:
        return {"id": h["id"], "name": h.get("name", h["id"]), "online": True, "busy": False, "stats": []}
    snap = fleet_agent.collect_local_snapshot(h["id"], h.get("probe_ports") or [], use_macmon=False)
    mem_used_gb = round((snap.get("mem_used") or 0) / (1024 ** 3), 1)
    mem_tot_gb = max(1, round((snap.get("mem_total") or 1) / (1024 ** 3)))
    mem_pct = round(mem_used_gb / mem_tot_gb * 100, 1)
    cpu_val = snap.get("cpu") if snap.get("cpu") is not None else 0
    nv_gpu = snap.get("gpu") if isinstance(snap.get("gpu"), dict) else None
    gpu_val = nv_gpu.get("util") if nv_gpu else snap.get("gpu_util")
    is_mac = platform.system() == "Darwin"
    mem_note = "统一内存" if is_mac else "系统内存"
    busy_sess = int(((sess_summary or {}).get("counts") or {}).get("busy") or 0)
    sess_24h = int(((sess_summary or {}).get("counts") or {}).get("sessions24h") or 0)
    return {
        "id": h["id"],
        "name": h.get("name") or h["id"],
        "role": h.get("shortRole") or h.get("role") or "",
        "spec": h.get("spec") or "",
        "online": True,
        "busy": cpu_val >= 60 or busy_sess > 0,
        "assignment": f"{busy_sess} 个活跃会话" if busy_sess else "本机在线运行中",
        "stats": [
            {"label": "CPU", "value": cpu_val, "unit": "%", "note": "实时负载", "meter": cpu_val},
            {"label": "内存", "value": mem_used_gb, "unit": f"/ {mem_tot_gb} GB", "note": mem_note, "meter": mem_pct},
            {"label": "GPU", "value": gpu_val if gpu_val is not None else 0, "unit": "%", "note": nv_gpu.get("name", "图形核心") if nv_gpu else "图形核心", "meter": gpu_val or 0},
            {"label": "磁盘可用", "value": snap.get("disk_free_gb", "—"), "unit": "GB", "note": "系统卷", "meter": None},
            {"label": "活跃会话", "value": busy_sess, "unit": "", "note": f"24h 共 {sess_24h} 个会话", "meter": None},
        ],
        "ov": {
            "cpu": cpu_val,
            "mem": [mem_used_gb, mem_tot_gb],
            "gpu": gpu_val,
            "vram": [round(nv_gpu["mem_used"] / 1024, 1), round(nv_gpu["mem_total"] / 1024, 1)] if nv_gpu and nv_gpu.get("mem_total") else [mem_used_gb, mem_tot_gb],
            "vram_unified": is_mac and not nv_gpu,
        },
    }


def collect_fleet(sess_summary: dict | None = None) -> dict:
    out: dict = {}
    fleet_url = str(CFG.get("fleet_url") or "").strip()
    if fleet_url:
        try:
            with NOPROXY.open(fleet_url, timeout=2.0) as r:
                raw_ms = json.loads(r.read()).get("machines") or []
                out = {m["id"]: m for m in raw_ms if m.get("id")}
        except Exception:
            out = {}

    for h in HOSTS:
        hid = h["id"]
        if h.get("local") and (hid not in out or not out[hid].get("online")):
            out[hid] = local_host_fleet_entry(h, sess_summary)
        elif not h.get("local") and h.get("standby_when_offline") and hid in out and not host_reachable(h):
            out[hid]["online"] = False
    return out


WORKSPACE_STRIP_RE = re.compile(r"@\[[^\]\r\n]+\]\s*")
SESSION_PATH_INDEX: dict[str, tuple[str, str, str, str]] = {}
SECRET_REDACT_RE = re.compile(r"\b(?:AIza[0-9A-Za-z_-]{20,}|eyJ[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}|xox[baprs]-[0-9A-Za-z-]{15,})\b")


def scan_local_antigravity_sessions() -> dict:
    """零外部依赖扫描本机 Antigravity / Claude Code / Codex CLI 会话目录，支持点击实时预览消息流。"""
    home = Path.home()
    agy_roots = [
        home / ".gemini/antigravity/brain",
        home / ".gemini/antigravity-cli/brain",
    ]
    now = time.time()
    day_ago = now - 86400
    local_id = next((h["id"] for h in HOSTS if h.get("local")), "local")
    local_name = next((h.get("name") or h["id"] for h in HOSTS if h.get("local")), "LocalHost")
    candidates: list[tuple[float, str, str, Path]] = []

    for root in agy_roots:
        if not root.is_dir():
            continue
        for tf in root.glob("*/.system_generated/logs/transcript.jsonl"):
            try:
                candidates.append((tf.stat().st_mtime, "Antigravity", tf.parts[-4], tf))
            except OSError:
                continue

    cc_root = home / ".claude/projects"
    if cc_root.is_dir():
        for fp_s in glob.glob(str(cc_root / "**/*.jsonl"), recursive=True):
            try:
                p_obj = Path(fp_s)
                candidates.append((p_obj.stat().st_mtime, "Claude Code", p_obj.stem, p_obj))
            except OSError:
                continue

    cx_root = home / ".codex/sessions"
    if cx_root.is_dir():
        for fp_s in glob.glob(str(cx_root / "**/*.jsonl"), recursive=True):
            try:
                p_obj = Path(fp_s)
                candidates.append((p_obj.stat().st_mtime, "Codex CLI", p_obj.stem, p_obj))
            except OSError:
                continue

    candidates.sort(key=lambda x: -x[0])
    sessions_24h = sum(1 for mt, *_ in candidates if mt >= day_ago)
    busy_count = 0
    items = []
    seen_sids: set[str] = set()

    for mt, agent_label, sid, tf in candidates:
        if sid in seen_sids:
            continue
        seen_sids.add(sid)
        if len(items) >= 24:
            break
        is_busy = (now - mt) <= 75
        if is_busy:
            busy_count += 1
        title = f"{agent_label} · {sid[:8]}"
        project = ""
        try:
            with tf.open("r", encoding="utf-8", errors="ignore") as fh:
                for idx, line in enumerate(fh):
                    if idx > 120:
                        break
                    if not line.startswith("{"):
                        continue
                    try:
                        d = json.loads(line)
                    except Exception:
                        continue
                    if not isinstance(d, dict):
                        continue
                    if not project:
                        cwd_v = d.get("cwd") or (d.get("payload") if isinstance(d.get("payload"), dict) else {}).get("cwd")
                        if isinstance(cwd_v, str) and cwd_v.strip():
                            project = os.path.basename(cwd_v.replace("\\", "/").rstrip("/"))
                    raw_c = ""
                    if d.get("type") in ("USER_INPUT", "user"):
                        msg_obj = d.get("message") if isinstance(d.get("message"), dict) else {}
                        msg_cnt = msg_obj.get("content")
                        if isinstance(msg_cnt, list):
                            msg_cnt = " ".join(x.get("text", "") for x in msg_cnt if isinstance(x, dict))
                        raw_c = str(d.get("content") or d.get("user_response") or msg_cnt or "").strip()
                    if raw_c:
                        m_tag = re.search(r"@\[([^\]\r\n]+)\]", raw_c)
                        if m_tag:
                            project = os.path.basename(m_tag.group(1).replace("\\", "/").rstrip("/"))
                            raw_c = WORKSPACE_STRIP_RE.sub("", raw_c).strip()
                        raw_c = re.sub(r"<[^>]+>", " ", raw_c)
                        raw_c = re.sub(r"\s+", " ", raw_c).strip()
                        if raw_c:
                            title = raw_c[:42] + ("…" if len(raw_c) > 42 else "")
                            break
        except OSError:
            pass

        items.append({
            "sid": sid,
            "agent": agent_label,
            "title": title,
            "status": "busy" if is_busy else "idle",
            "machine": local_id,
            "machineName": local_name,
            "project": project,
            "lastActivity": int(mt * 1000),
            "_path": str(tf),
        })

    SESSION_PATH_INDEX.clear()
    for it in items:
        SESSION_PATH_INDEX[it["sid"]] = (it.pop("_path"), it["title"], it["agent"], it.get("project") or "")

    return {
        "counts": {"busy": busy_count, "sessions24h": sessions_24h, "total": len(seen_sids)},
        "updatedAt": int(now * 1000),
        "sessions": items,
    }


def read_session_preview(sid: str, limit: int = 16, use_demo: bool = False) -> dict:
    if not sid or not re.match(r"^[A-Za-z0-9._-]+$", sid):
        return {"ok": False, "sid": sid, "messages": []}
    if use_demo:
        demo_previews = build_demo_bundle().get("previews") or {}
        if sid in demo_previews:
            return demo_previews[sid]
    if sid not in SESSION_PATH_INDEX:
        scan_local_antigravity_sessions()
    entry = SESSION_PATH_INDEX.get(sid)
    if not entry:
        demo_previews = build_demo_bundle().get("previews") or {}
        if sid in demo_previews:
            return demo_previews[sid]
        for b_dir in (".gemini/antigravity/brain", ".gemini/antigravity-cli/brain"):
            cand = Path.home() / b_dir / sid / ".system_generated/logs/transcript.jsonl"
            if cand.is_file():
                entry = (str(cand), f"会话 {sid[:8]}", "Antigravity", "")
                break
    if not entry:
        return {"ok": False, "sid": sid, "messages": []}

    fp_str, title, agent, proj = entry
    msgs: list[dict] = []
    try:
        with open(fp_str, "r", encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                if not line.startswith("{"):
                    continue
                try:
                    rec = json.loads(line)
                except Exception:
                    continue
                if not isinstance(rec, dict):
                    continue
                rtype = rec.get("type")
                ts_raw = rec.get("created_at") or rec.get("timestamp") or ""
                role = ""
                txt = ""
                if rtype in ("USER_INPUT", "user"):
                    role = "user"
                    m_obj = rec.get("message") if isinstance(rec.get("message"), dict) else {}
                    mc = m_obj.get("content")
                    if isinstance(mc, list):
                        mc = "\n".join(x.get("text", "") for x in mc if isinstance(x, dict) and x.get("text"))
                    txt = str(rec.get("content") or rec.get("user_response") or mc or "")
                    txt = WORKSPACE_STRIP_RE.sub("", txt)
                    txt = re.sub(r"</?USER_REQUEST>", "", txt).strip()
                elif rtype in ("PLANNER_RESPONSE", "assistant"):
                    role = "assistant"
                    m_obj = rec.get("message") if isinstance(rec.get("message"), dict) else {}
                    mc = m_obj.get("content")
                    if isinstance(mc, list):
                        mc = "\n".join(x.get("text", "") for x in mc if isinstance(x, dict) and x.get("type") == "text")
                    txt = str(rec.get("content") or mc or "").strip()
                if role and txt and not txt.startswith("<CONTEXT_SUMMARY>"):
                    clean_txt = SECRET_REDACT_RE.sub("[REDACTED]", txt)
                    if len(clean_txt) > 900:
                        clean_txt = clean_txt[:900] + "…"
                    msgs.append({"role": role, "text": clean_txt, "time": str(ts_raw)[:19].replace("T", " ")})
    except OSError:
        pass

    return {
        "ok": True,
        "sid": sid,
        "title": title,
        "agent": agent,
        "project": proj,
        "totalTurns": len(msgs),
        "messages": msgs[-max(4, min(40, limit)):],
    }


usage_cache: dict = {"t": 0.0, "data": None}


def collect_local_usage(days: int = 14) -> dict:
    now = time.time()
    if usage_cache["data"] is not None and (now - usage_cache["t"]) < 45:
        return usage_cache["data"]
    script = HERE.parent / "gateway" / "usage" / "usage_collect.py"
    if script.is_file():
        rc, out = sh([sys.executable, str(script), "--days", str(days), "--host-key", "local"], 25)
        if rc == 0 and out.strip():
            try:
                parsed = json.loads(out)
                if isinstance(parsed, dict):
                    usage_cache["data"] = parsed
                    usage_cache["t"] = now
                    return parsed
            except ValueError:
                pass
    empty = {"generated": int(now * 1000), "days": [], "checks": {"reconciled": True, "unpriced": []}}
    usage_cache["data"] = empty
    usage_cache["t"] = now
    return empty


def agy_sessions() -> dict:
    return scan_local_antigravity_sessions()


def parse_df(text: str) -> list[dict]:
    vols = []
    for line in text.strip().splitlines()[1:]:
        p = line.split()
        if len(p) >= 6 and p[4].endswith("%"):
            mount = " ".join(p[5:]) if len(p) > 6 and p[5].startswith("/") else p[-1]
            try:
                vols.append({"mount": mount, "size": p[1], "used": p[2], "avail": p[3], "pct": int(p[4][:-1])})
            except ValueError:
                pass
    return vols


def collect_disks() -> dict:
    out: dict = {}
    for h in HOSTS:
        hid = h["id"]
        mounts = [m for m in (h.get("mounts") or ["/"]) if m]
        if h.get("local"):
            valid_mounts = [m for m in mounts if Path(m).exists()] or ["/"]
            rc, txt = sh(["df", "-h", *valid_mounts], 8)
            out[hid] = parse_df(txt) if rc == 0 else None
        else:
            if not host_reachable(h):
                out[hid] = None
                continue
            target = str(h.get("ssh") or h.get("host"))
            quoted = " ".join(f"'{m}'" for m in mounts)
            rc, txt = ssh(target, f"df -h {quoted} 2>/dev/null || df -h /", 10)
            out[hid] = parse_df(txt) if rc == 0 else None
    return out


def collect_gpu_ports() -> dict:
    out: dict = {}
    for h in HOSTS:
        if h.get("kind") != "gpu":
            continue
        ip = resolve_host(h)
        probes = h.get("probe_ports") or []
        out[h["id"]] = {
            "ip": ip,
            "ports": [{"name": p.get("name", f":{p['port']}"), "port": int(p["port"]), "up": port_open(ip, int(p["port"]), 0.8)} for p in probes if p.get("port")],
        }
    return out


def readme_line(d: Path) -> str:
    for name in ("README.md", "readme.md", "README.txt"):
        f = d / name
        if f.is_file():
            try:
                for line in f.read_text(encoding="utf-8", errors="ignore").splitlines()[:35]:
                    s = line.strip().lstrip("#>*- ").strip()
                    if len(s) >= 6 and not s.startswith(("```", "<", "!", "[")):
                        return s[:120]
            except OSError:
                pass
    return ""


def scan_workspace_projects() -> tuple[list[dict], list]:
    out = []
    target_dir = PROJECTS_DIR if PROJECTS_DIR.is_dir() else Path(os.path.expanduser(detect_default_projects_dir()))
    if not target_dir.is_dir():
        return out, []
    now = time.time()
    try:
        entries = sorted(target_dir.iterdir(), key=lambda p: p.name.lower())
    except OSError:
        return out, []
    for d in entries:
        if not d.is_dir() or d.name.startswith((".", "_")):
            continue
        try:
            mt = d.stat().st_mtime
        except OSError:
            continue
        out.append({
            "name": d.name,
            "path": str(d).replace(str(Path.home()), "~"),
            "days": max(0, int((now - mt) // 86400)),
            "mtime": time.strftime("%Y-%m-%d", time.localtime(mt)),
            "readme": readme_line(d),
        })
    return out, []


def skill_scan() -> dict:
    cut = time.time() - 7 * 86400
    res: dict[str, dict] = {}
    for d in glob.glob(os.path.expanduser("~/.gemini/antigravity/brain/*")):
        try:
            if os.path.getmtime(d) < cut:
                continue
        except OSError:
            continue
        tf = os.path.join(d, ".system_generated/logs/transcript.jsonl")
        if not os.path.isfile(tf):
            continue
        try:
            mt = int(os.path.getmtime(tf))
            txt = open(tf, encoding="utf-8", errors="ignore").read()
        except OSError:
            continue
        for name in set(SKILL_CALL_RE.findall(txt)):
            r = res.setdefault(name, {"files": set(), "last": 0})
            r["files"].add(tf)
            r["last"] = max(r["last"], mt)
    data: dict = {k: {"sessions": len(v["files"]), "last": v["last"] or None} for k, v in res.items()}
    data["_meta"] = {"time": int(time.time()), "basis": "近 7 天本机 Antigravity 会话真实调用技能统计"}
    return data


def build_crew(world: dict, issues: dict, catalog: dict) -> tuple[list[dict], dict]:
    now = time.time()
    raw = world.get("raw") or {}
    units: list[dict] = []
    machines: dict = {}

    for h in HOSTS:
        hid = h["id"]
        kind = h.get("kind") or "mac"
        if kind == "mac":
            units += C.from_launchd(hid, (world.get("inventory") or {}).get(hid), issues, now)
        elif kind == "gpu":
            units += C.from_windows(hid, raw.get(hid), catalog, now)
        elif kind == "nas-synology":
            for u in C.from_synology(raw.get(hid), now):
                u["machine"] = hid
                u["id"] = f"{hid}:{u['key']}"
                units.append(u)
        elif kind.startswith("nas"):
            for u in C.from_fnos(raw.get(hid), now):
                u["machine"] = hid
                u["id"] = f"{hid}:{u['key']}"
                units.append(u)

    stale = set(world.get("stale") or [])
    standby = set(world.get("standby") or [])
    for u in units:
        cat_raw = catalog.get(u["key"]) or catalog.get(u["id"]) or {}
        cat = {"name": cat_raw} if isinstance(cat_raw, str) else (cat_raw if isinstance(cat_raw, dict) else {})
        u["name"] = cat.get("name") or u["key"]
        u["job"] = cat.get("job") or cat.get("name") or u["key"]
        u["desc"] = cat.get("desc") or ""
        u["family"] = cat.get("family") or "general"
        u["web"] = bool(cat.get("web"))
        if cat.get("retired"):
            u["state"], u["state_text"] = "off", "已退役"
        if u["machine"] in stale:
            u["state"], u["state_text"] = "off", "节点暂未连通，沿用上次快照"
        if u.get("issue_key") and u["issue_key"] in issues and u["state"] != "off":
            u["state"] = "sick"
            u["state_text"] = issues[u["issue_key"]].get("detail") or u["state_text"]

    fl = world.get("fleet") or {}
    for h in HOSTS:
        hid = h["id"]
        mine = [u for u in units if u["machine"] == hid]
        is_sb = hid in standby
        is_on = (not is_sb) and (hid not in stale) and bool(
            h.get("local") or mine or raw.get(hid) or (world.get("inventory") or {}).get(hid) or (fl.get(hid) or {}).get("online")
        )
        machines[hid] = {
            "count": len(mine),
            "on": sum(1 for u in mine if u["state"] == "on"),
            "sick": sum(1 for u in mine if u["state"] == "sick"),
            "stale": hid in stale,
            "standby": is_sb,
            "online": is_on,
        }
    return units, machines


def collect_live_once() -> None:
    sess = agy_sessions()
    fl = collect_fleet(sess)
    hw: dict = {}
    with ThreadPoolExecutor(max(2, len(HOSTS))) as ex:
        futs = {}
        for h in HOSTS:
            kind = h.get("kind") or "mac"
            if kind.startswith("nas"):
                futs[h["id"]] = ex.submit(collect_nas_live, h)
            elif kind == "gpu" and not h.get("local"):
                futs[h["id"]] = ex.submit(collect_win_live, h)
        for hid, fut in futs.items():
            hw[hid] = fut.result()
    live["data"] = {"hw": hw, "fleet": fl, "sessions": sess, "time": int(time.time())}


def collect_world_once() -> None:
    t0 = time.time()
    standby = [h["id"] for h in HOSTS if not h.get("local") and h.get("standby_when_offline") and not host_reachable(h)]
    sess = (live.get("data") or {}).get("sessions") or agy_sessions()

    with ThreadPoolExecutor(max(4, len(HOSTS) + 2)) as ex:
        f_inv = {h["id"]: ex.submit(collect_inventory_for, h) for h in HOSTS if (h.get("kind") or "mac") == "mac"}
        f_raw = {}
        for h in HOSTS:
            kind = h.get("kind") or "mac"
            if kind == "gpu":
                f_raw[h["id"]] = ex.submit(collect_windows_tasks, h)
            elif kind.startswith("nas"):
                f_raw[h["id"]] = ex.submit(collect_nas_tasks, h)
        f_fleet = ex.submit(collect_fleet, sess)
        f_gpu = ex.submit(collect_gpu_ports)
        f_disk = ex.submit(collect_disks)
        f_proj = ex.submit(scan_workspace_projects)

        inv = {hid: f.result() for hid, f in f_inv.items()}
        raw = {hid: f.result() for hid, f in f_raw.items()}
        proj, loose = f_proj.result()

    world = {
        "nodes": build_nodes_meta(),
        "inventory": inv,
        "fleet": f_fleet.result(),
        "gpu": f_gpu.result(),
        "disks": f_disk.result(),
        "projects": proj,
        "hot_loose": loose,
        "metabot": [],
        "sessions": sess,
        "raw": raw,
        "bot_names": {},
        "extra": {},
        "standby": standby,
        "collected": time.strftime("%Y-%m-%d %H:%M:%S"),
        "collect_seconds": round(time.time() - t0, 2),
    }

    with lock:
        try:
            CACHE_DIR.mkdir(parents=True, exist_ok=True)
            LAST_SEEN.write_text(json.dumps({"collected": world["collected"]}, ensure_ascii=False), encoding="utf-8")
        except OSError:
            pass
        cache["world"] = world
        cache["t"] = time.time()


def current_local_session_count() -> int:
    sess = (live.get("data") or {}).get("sessions") or ((cache.get("world") or {}).get("sessions")) or {}
    return int(((sess.get("counts") or {}).get("total")) or 0)


def resolve_demo_flag(query_str: str) -> tuple[bool, bool, int]:
    """返回 (use_demo, auto_demo, local_session_count)。支持 ?demo=1 / ?demo=0 / ?mode=demo|live 显式覆盖。"""
    qs = urllib.parse.parse_qs(query_str)
    demo_param = (qs.get("demo") or [""])[0].strip().lower()
    mode_param = (qs.get("mode") or [""])[0].strip().lower()
    local_cnt = current_local_session_count()
    auto_demo = (not FORCE_DEMO) and (local_cnt == 0)

    if demo_param in ("1", "true", "yes") or mode_param == "demo":
        return True, auto_demo, local_cnt
    if demo_param in ("0", "false", "no") or mode_param == "live":
        return False, auto_demo, local_cnt
    return bool(FORCE_DEMO or local_cnt == 0), auto_demo, local_cnt


def live_loop() -> None:
    while True:
        time.sleep(5)
        try:
            collect_live_once()
        except Exception as e:
            print("live loop error:", e, flush=True)


def world_loop() -> None:
    while True:
        time.sleep(60)
        try:
            collect_world_once()
        except Exception as e:
            print("world loop error:", e, flush=True)


def skill_loop() -> None:
    while True:
        try:
            skill_cache["data"] = skill_scan()
        except Exception:
            pass
        time.sleep(900)


HUB_GET = re.compile(r"^/api/hub/(state|usage|public/status|reports/[\w.-]+)$")
HUB_POST = re.compile(r"^/api/hub/(pause|resume|drain|toggle|jobs|runs/[\w.-]+/stop|jobs/[\w.-]+/(dispatch|remove|approve|reject))$")

HIGH_RISK_DISPATCH_KINDS = {"publish", "delete", "spend", "live_service", "high_risk"}
DEFAULT_DISPATCH_KINDS = [
    {"id": "general", "name": "通用任务", "risk": "auto", "resource": "local", "note": "常规本地队列流转与自定义执行钩子", "available": True, "enabled": True},
    {"id": "research", "name": "调研与报告", "risk": "auto", "resource": "local", "note": "资料整理、架构分析与总结报告", "available": True, "enabled": True},
    {"id": "bug_hunt", "name": "代码巡检", "risk": "auto", "resource": "local", "note": "静态检查、缺陷排查与回归验证", "available": True, "enabled": True},
    {"id": "memory_review", "name": "文档与索引整理", "risk": "auto", "resource": "local", "note": "梳理工程文档与知识库索引", "available": True, "enabled": True},
    {"id": "publish", "name": "公开发布", "risk": "approval", "resource": "local", "note": "仅准备发布方案，需人工批准", "available": True, "enabled": True},
    {"id": "live_service", "name": "变更在线服务", "risk": "approval", "resource": "local", "note": "输出变更与回滚步骤，需人工批准", "available": True, "enabled": True},
    {"id": "delete", "name": "清理与删除", "risk": "approval", "resource": "local", "note": "仅列出待清理清单，绝不自动盲删", "available": True, "enabled": True},
    {"id": "spend", "name": "预算与采购", "risk": "approval", "resource": "local", "note": "仅核算清单与金额，绝不自动扣款", "available": True, "enabled": True},
]


def _read_json_file(fp: Path, default: dict | None = None) -> dict:
    try:
        if fp.is_file():
            d = json.loads(fp.read_text(encoding="utf-8"))
            if isinstance(d, dict):
                return d
    except Exception:
        pass
    return {} if default is None else default


def _write_json_atomic(fp: Path, data: dict) -> None:
    fp.parent.mkdir(parents=True, exist_ok=True)
    tmp = fp.with_name(fp.name + ".tmp")
    payload = json.dumps(data, ensure_ascii=False).encode("utf-8")
    fd = os.open(str(tmp), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        os.write(fd, payload)
    finally:
        os.close(fd)
    os.replace(str(tmp), str(fp))


def _is_tcp_listening(host: str, port: int, timeout_s: float = 0.25) -> bool:
    try:
        with socket.create_connection((host, port), timeout=timeout_s):
            return True
    except OSError:
        return False


def _resolve_external_hub_base() -> str:
    now = time.time()
    if now - float(_hub_probe_cache.get("t") or 0.0) < 2.5:
        return str(_hub_probe_cache.get("base") or "")

    resolved = ""
    if HUB_BASE:
        parsed = urllib.parse.urlsplit(HUB_BASE)
        host = parsed.hostname or "127.0.0.1"
        port = parsed.port or (443 if parsed.scheme == "https" else 80)
        if _is_tcp_listening(host, port):
            resolved = HUB_BASE
    elif _is_tcp_listening("127.0.0.1", HUB_PORT):
        resolved = f"http://127.0.0.1:{HUB_PORT}"

    _hub_probe_cache["t"] = now
    _hub_probe_cache["base"] = resolved
    return resolved


def _load_local_accounts_state() -> dict:
    base = _read_json_file(ACCOUNTS_FILE, {})
    accounts = base.get("accounts") if isinstance(base.get("accounts"), list) and base.get("accounts") else [
        {"id": "primary", "label": "主力订阅账号", "plan": "订阅配额", "enabled": True, "current": True}
    ]
    saved_machines = [m for m in (base.get("machines") or []) if isinstance(m, dict) and m.get("id")]
    saved_m_map = {str(m["id"]): m for m in saved_machines}

    machines: list[dict] = []
    seen_m: set[str] = set()
    for h in HOSTS:
        if not isinstance(h, dict) or not h.get("id"):
            continue
        mid = str(h["id"])
        seen_m.add(mid)
        prev = saved_m_map.get(mid, {})
        machines.append({
            "id": mid,
            "name": str(prev.get("name") or h.get("name") or mid),
            "note": str(prev.get("note") or h.get("shortRole") or h.get("spec") or ("本机工作站" if h.get("local") else "集群节点")),
            "enabled": bool(prev["enabled"]) if "enabled" in prev else True,
            "connected": True,
            "online": True,
        })
    for prev in saved_machines:
        mid = str(prev["id"])
        if mid not in seen_m:
            machines.append({"connected": True, "online": True, "enabled": True, **prev, "id": mid})
    if not machines:
        host_name = socket.gethostname().split(".")[0] or "LocalHost"
        machines = [{"id": "local", "name": host_name, "note": "本机工作站", "enabled": True, "connected": True, "online": True}]

    saved_kinds = [k for k in (base.get("kinds") or []) if isinstance(k, dict) and k.get("id")]
    saved_k_map = {str(k["id"]): k for k in saved_kinds}
    seen_k: set[str] = set()
    kinds: list[dict] = []
    for k in DEFAULT_DISPATCH_KINDS:
        kid = str(k["id"])
        seen_k.add(kid)
        prev = saved_k_map.get(kid, {})
        kinds.append({
            **k,
            **prev,
            "id": kid,
            "risk": k["risk"],
            "enabled": bool(prev["enabled"]) if "enabled" in prev else bool(k["enabled"]),
        })
    for prev in saved_kinds:
        kid = str(prev["id"])
        if kid not in seen_k:
            kinds.append({"available": True, "enabled": True, "risk": "auto", "resource": "local", "note": "", **prev, "id": kid})

    return {"paused": bool(base.get("paused", False)), "accounts": accounts, "machines": machines, "kinds": kinds}


def _load_dispatch_queue_state() -> dict:
    today_str = dt.date.today().isoformat()
    base = _read_json_file(DISPATCH_QUEUE_FILE, {})
    raw_next = base.get("next_id")
    next_id = int(raw_next) if isinstance(raw_next, int) and raw_next >= 1 else 1
    jobs = [j for j in (base.get("jobs") or []) if isinstance(j, dict)]
    running = [r for r in (base.get("running") or []) if isinstance(r, dict)]
    raw_reports = base.get("reports")
    reports = raw_reports if isinstance(raw_reports, dict) else {}
    raw_today = base.get("today") if isinstance(base.get("today"), dict) else {}
    if raw_today.get("date") == today_str:
        today = {
            "date": today_str,
            "dispatched": int(raw_today.get("dispatched") or 0),
            "done": int(raw_today.get("done") or 0),
            "cost": float(raw_today.get("cost") or 0.0),
        }
    else:
        today = {"date": today_str, "dispatched": 0, "done": 0, "cost": 0.0}
    return {"next_id": next_id, "jobs": jobs, "running": running, "reports": reports, "today": today}


def _save_dispatch_queue_state(q: dict) -> None:
    reports = q.get("reports") or {}
    if isinstance(reports, dict) and len(reports) > 120:
        ordered = sorted(
            reports.items(),
            key=lambda kv: str((kv[1] or {}).get("finished_at") or (kv[1] or {}).get("started_at") or ""),
            reverse=True,
        )
        q["reports"] = dict(ordered[:100])
    _write_json_atomic(DISPATCH_QUEUE_FILE, q)


def _recent_dispatch_reports(reports_map: dict, limit: int = 20) -> list[dict]:
    items = [r for r in (reports_map or {}).values() if isinstance(r, dict) and r.get("run_id")]
    items.sort(key=lambda r: str(r.get("finished_at") or r.get("started_at") or ""), reverse=True)
    out: list[dict] = []
    for r in items[:limit]:
        out.append({
            "run_id": str(r.get("run_id")),
            "title": str(r.get("title") or ""),
            "kind": str(r.get("kind") or "general"),
            "kind_name": str(r.get("kind_name") or r.get("kind") or "通用任务"),
            "machine": str(r.get("machine") or "local"),
            "machine_name": str(r.get("machine_name") or r.get("machine") or "本机"),
            "status": str(r.get("status") or "done"),
            "finished_at": r.get("finished_at") or r.get("started_at") or dt.datetime.now(dt.timezone.utc).isoformat(),
            "duration_s": float(r.get("duration_s") or 0.0),
            "cost_usd": float(r.get("cost_usd") or 0.0),
            "error": r.get("error"),
        })
    return out


def _builtin_hub_call(method: str, sub_path: str, body: bytes | None = None) -> tuple[int, bytes]:
    def _resp(code: int, payload: dict) -> tuple[int, bytes]:
        return code, json.dumps(payload, ensure_ascii=False).encode("utf-8")

    now_iso = dt.datetime.now(dt.timezone.utc).isoformat()
    with hub_state_lock:
        loc_st = _load_local_accounts_state()
        q = _load_dispatch_queue_state()
        hub_state = "paused" if loc_st["paused"] else "running"

        if method == "GET":
            usage_days: list = []
            raw_usage = _read_json_file(GATE_USAGE_FILE, {})
            if isinstance(raw_usage.get("days"), list):
                usage_days = raw_usage["days"][-7:]
            usage_obj = {
                "target": 90,
                "accounts": loc_st["accounts"],
                "tokens": {"generated_at": now_iso, "days": usage_days},
            }
            if sub_path == "usage":
                return _resp(200, usage_obj)

            queued_cnt = sum(1 for j in q["jobs"] if j.get("status") == "queued")
            appr_cnt = sum(1 for j in q["jobs"] if j.get("status") == "awaiting_approval")
            if loc_st["paused"]:
                headline = "内置派活队列已暂停"
            elif q["running"]:
                headline = f"内置队列正在执行 {len(q['running'])} 项任务"
            elif appr_cnt > 0:
                headline = f"{appr_cnt} 项高风险任务等待人工批准"
            elif queued_cnt > 0:
                headline = f"{queued_cnt} 项任务在内置队列中待派发"
            else:
                headline = f"内置派活队列就绪（监听 :{HUB_PORT} 可无缝切换外部跨机调度器）"

            if sub_path == "public/status":
                return _resp(200, {
                    "version": 1,
                    "updated_at": now_iso,
                    "paused": loc_st["paused"],
                    "hub_state": hub_state,
                    "hub_mode": "built_in",
                    "headline": headline,
                    "machines": loc_st["machines"],
                    "accounts": loc_st["accounts"],
                    "running": q["running"],
                    "queue": {"queued": queued_cnt, "awaiting_approval": appr_cnt},
                    "today": q["today"],
                })

            if sub_path == "state":
                norm_running = [
                    {**r, "id": r.get("id") or r.get("run_id"), "run_id": r.get("run_id") or r.get("id")}
                    for r in q["running"]
                ]
                return _resp(200, {
                    "paused": loc_st["paused"],
                    "hub_state": hub_state,
                    "hub_mode": "built_in",
                    "headline": headline,
                    "alert": None,
                    "limits": {"near": 85, "bad": 97},
                    "today": q["today"],
                    "pacing": {"target": 90, "text": "当前已暂停自动派发" if loc_st["paused"] else "内置轻量持久化队列运行中"},
                    "jobs": q["jobs"],
                    "running": norm_running,
                    "reports": _recent_dispatch_reports(q["reports"], 20),
                    "accounts": loc_st["accounts"],
                    "machines": loc_st["machines"],
                    "kinds": loc_st["kinds"],
                    "usage": usage_obj,
                })

            if sub_path.startswith("reports/"):
                run_id = sub_path.split("reports/", 1)[1]
                rep = q["reports"].get(run_id)
                if not isinstance(rep, dict):
                    return _resp(404, {"error": "未找到该调度报告"})
                return _resp(200, {
                    "ok": True,
                    "run_id": rep.get("run_id", run_id),
                    "title": rep.get("title", ""),
                    "status": rep.get("status", "done"),
                    "finished_at": rep.get("finished_at"),
                    "text": str(rep.get("text") or ""),
                    "images": rep.get("images") if isinstance(rep.get("images"), list) else [],
                })
            return _resp(404, {"error": "未找到该调度查询接口"})

        payload: dict = {}
        if body:
            try:
                parsed = json.loads(body.decode("utf-8"))
                if isinstance(parsed, dict):
                    payload = parsed
            except Exception:
                return _resp(400, {"error": "请求 JSON 格式无效"})

        if sub_path == "pause":
            loc_st["paused"] = True
            _write_json_atomic(ACCOUNTS_FILE, loc_st)
            return _resp(200, {"ok": True, "paused": True, "message": "已暂停派活"})

        if sub_path == "resume":
            loc_st["paused"] = False
            _write_json_atomic(ACCOUNTS_FILE, loc_st)
            return _resp(200, {"ok": True, "paused": False, "message": "已恢复派活"})

        if sub_path == "drain":
            cleared = len(q["jobs"])
            q["jobs"] = []
            _save_dispatch_queue_state(q)
            return _resp(200, {"ok": True, "cleared": cleared, "message": f"已排空 {cleared} 项待派发任务" if cleared else "当前队列已为空"})

        if sub_path == "toggle":
            t_type = str(payload.get("type") or "")
            t_id = str(payload.get("id") or "")
            enabled = bool(payload.get("enabled"))
            key_map = {"account": "accounts", "machine": "machines", "kind": "kinds"}
            list_key = key_map.get(t_type, "")
            if list_key and isinstance(loc_st.get(list_key), list):
                matched = False
                for item in loc_st[list_key]:
                    if str(item.get("id")) == t_id:
                        item["enabled"] = enabled
                        matched = True
                        break
                if not matched and t_id:
                    loc_st[list_key].append({"id": t_id, "label": t_id, "name": t_id, "plan": "订阅配额", "enabled": enabled, "connected": True, "online": True, "available": True})
                _write_json_atomic(ACCOUNTS_FILE, loc_st)
            return _resp(200, {"ok": True, "message": "已更新本地开关配置"})

        if sub_path == "jobs":
            kind_id = str(payload.get("kind") or "general").strip() or "general"
            kind_obj = next((k for k in loc_st["kinds"] if str(k.get("id")) == kind_id), None)
            is_high_risk = bool(
                payload.get("require_approval") is True
                or payload.get("risk") == "approval"
                or (kind_obj and kind_obj.get("risk") == "approval")
                or kind_id in HIGH_RISK_DISPATCH_KINDS
            )
            job_id = int(q["next_id"])
            q["next_id"] = job_id + 1
            raw_title = str(payload.get("title") or "").strip()
            raw_prompt = str(payload.get("prompt") or "")
            title = raw_title or (raw_prompt.strip()[:48] if raw_prompt.strip() else f"派活任务 #{job_id}")
            job = {
                "id": job_id,
                "title": title,
                "kind": kind_id,
                "kind_name": (kind_obj or {}).get("name") or kind_id,
                "risk": "approval" if is_high_risk else "auto",
                "prompt": raw_prompt,
                "target": str(payload.get("target") or "local").strip() or "local",
                "status": "awaiting_approval" if is_high_risk else "queued",
                "approved": False,
                "run_id": None,
                "created_at": now_iso,
            }
            q["jobs"].append(job)
            _save_dispatch_queue_state(q)
            return _resp(200, {
                "ok": True,
                "id": job_id,
                "status": job["status"],
                "message": "已加入待审批队列，等待人工确认" if is_high_risk else "已加入内置派活队列",
            })

        m_job = re.match(r"^jobs/([\w.-]+)/(dispatch|remove|approve|reject)$", sub_path)
        if m_job:
            raw_id, act = m_job.group(1), m_job.group(2)
            idx = next((i for i, j in enumerate(q["jobs"]) if str(j.get("id")) == raw_id), -1)
            if idx < 0:
                return _resp(404, {"ok": False, "error": "未找到该队列任务"})
            job = q["jobs"][idx]
            if act == "approve":
                job["approved"] = True
                job["approved_at"] = now_iso
                if job.get("status") == "awaiting_approval":
                    job["status"] = "queued"
                _save_dispatch_queue_state(q)
                return _resp(200, {"ok": True, "id": job["id"], "status": job["status"], "approved": True, "message": "已记录批准状态（安全模式不盲跑高危命令）"})
            if act in ("reject", "remove"):
                q["jobs"].pop(idx)
                _save_dispatch_queue_state(q)
                msg = "已驳回并移出派活队列" if act == "reject" else "已从派活队列移除"
                return _resp(200, {"ok": True, "id": job["id"], "status": "rejected" if act == "reject" else "removed", "message": msg})
            if act == "dispatch":
                if (job.get("risk") == "approval" or job.get("status") == "awaiting_approval") and not job.get("approved"):
                    return _resp(400, {"ok": False, "error": "该高风险任务尚未批准，请先调用 approve 确认"})
                q["jobs"].pop(idx)
                run_id = f"run-{job['id']}-{int(time.time() * 1000):x}"
                target_m = next((m for m in loc_st["machines"] if str(m.get("id")) == str(job.get("target"))), None) or loc_st["machines"][0]
                q["today"]["dispatched"] = int(q["today"].get("dispatched") or 0) + 1
                q["today"]["done"] = int(q["today"].get("done") or 0) + 1
                report_text = "\n".join([
                    f"# 调度执行回执 · {job.get('title')}",
                    "",
                    f"- 运行编号：`{run_id}`",
                    f"- 任务编号：`{job.get('id')}`",
                    f"- 任务类型：{job.get('kind_name') or job.get('kind')} (`{job.get('kind')}`)",
                    f"- 目标节点：{target_m.get('name')} (`{target_m.get('id')}`)",
                    f"- 完成时间：{now_iso}",
                    "- 执行模式：内置安全持久化队列回执",
                    "",
                    "## 任务说明",
                    "",
                    str(job.get("prompt") or "（无附加提示词）"),
                ])
                q["reports"][run_id] = {
                    "run_id": run_id,
                    "job_id": job.get("id"),
                    "title": job.get("title"),
                    "kind": job.get("kind", "general"),
                    "kind_name": job.get("kind_name") or job.get("kind") or "通用任务",
                    "machine": target_m.get("id", "local"),
                    "machine_name": target_m.get("name", "本机"),
                    "status": "done",
                    "started_at": now_iso,
                    "finished_at": now_iso,
                    "duration_s": 0.1,
                    "cost_usd": 0.0,
                    "error": None,
                    "text": report_text,
                    "images": [],
                }
                _save_dispatch_queue_state(q)
                return _resp(200, {"ok": True, "id": job["id"], "run_id": run_id, "status": "done", "message": "已由内置队列派发并生成回执报告"})

        m_stop = re.match(r"^runs/([\w.-]+)/stop$", sub_path)
        if m_stop:
            run_id = m_stop.group(1)
            idx = next((i for i, r in enumerate(q["running"]) if str(r.get("run_id") or r.get("id")) == run_id), -1)
            if idx >= 0:
                item = q["running"].pop(idx)
                q["reports"][run_id] = {
                    **(q["reports"].get(run_id) or {}),
                    "run_id": run_id,
                    "title": item.get("title") or run_id,
                    "kind": item.get("kind") or "general",
                    "kind_name": item.get("kind_name") or item.get("kind") or "通用任务",
                    "machine": item.get("machine") or "local",
                    "machine_name": item.get("machine_name") or "本机",
                    "status": "stopped",
                    "started_at": item.get("started_at") or now_iso,
                    "finished_at": now_iso,
                    "duration_s": 0.1,
                    "cost_usd": 0.0,
                    "error": "已手动停止",
                    "text": f"# 任务已停止 · {item.get('title') or run_id}\n\n已于 {now_iso} 收到停止指令。",
                    "images": [],
                }
                _save_dispatch_queue_state(q)
                return _resp(200, {"ok": True, "run_id": run_id, "status": "stopped", "message": "已停止该运行任务"})
            if run_id in q["reports"]:
                return _resp(200, {"ok": True, "run_id": run_id, "status": q["reports"][run_id].get("status", "done"), "message": "该任务已结束"})
            return _resp(200, {"ok": True, "run_id": run_id, "status": "stopped", "message": "未发现活跃运行实例，已确认停止状态"})

    return _resp(404, {"error": "不支持该调度操作"})


def hub_call(method: str, path: str, body: bytes | None = None) -> tuple[int, bytes]:
    sub_path = path.split("/api/hub/", 1)[1]
    ext_base = _resolve_external_hub_base()
    if not ext_base:
        return _builtin_hub_call(method, sub_path, body)

    url = ext_base + "/api/" + sub_path
    req = urllib.request.Request(url, data=body if method == "POST" else None, method=method, headers={"Content-Type": "application/json"})
    try:
        with NOPROXY.open(req, timeout=10) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        return e.code, e.read()
    except Exception:
        _hub_probe_cache["t"] = 0.0
        _hub_probe_cache["base"] = ""
        return _builtin_hub_call(method, sub_path, body)


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k) -> None:
        super().__init__(*a, directory=str(STATIC), **k)

    def log_message(self, *a) -> None:
        pass

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

    def send_raw(self, code: int, body: bytes, ctype: str = "application/json; charset=utf-8") -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_json(self, d: dict) -> None:
        self.send_raw(200, json.dumps(d, ensure_ascii=False).encode("utf-8"))

    def resolve_index_bytes(self) -> bytes:
        return (STATIC / "v4/index.html").read_bytes()

    def do_HEAD(self) -> None:
        path = self.path.split("?")[0]
        if path in ("/", "/index.html"):
            b = self.resolve_index_bytes()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(b)))
            self.end_headers()
            return
        super().do_HEAD()

    def do_POST(self) -> None:
        path = self.path.split("?")[0]
        if not HUB_POST.match(path):
            return self.send_raw(403, json.dumps({"error": "不支持该写入请求"}, ensure_ascii=False).encode("utf-8"))
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n) if n else b"{}"
        self.send_raw(*hub_call("POST", path, body))

    def do_GET(self) -> None:
        parsed_url = urllib.parse.urlsplit(self.path)
        path = parsed_url.path
        use_demo, auto_demo, local_cnt = resolve_demo_flag(parsed_url.query)

        if HUB_GET.match(path):
            return self.send_raw(*hub_call("GET", path))
        if path == "/version":
            files = [f for f in (STATIC / "v4").glob("*") if f.is_file()]
            v = max((int(f.stat().st_mtime * 1000) for f in files), default=1)
            return self.send_json({"v": v})
        if path in ("/", "/index.html"):
            return self.send_raw(200, self.resolve_index_bytes(), "text/html; charset=utf-8")

        if path == "/api/mode":
            return self.send_json({
                "demoMode": use_demo,
                "autoDemo": auto_demo,
                "forceDemo": FORCE_DEMO,
                "localSessionCount": local_cnt,
                "projectsDir": str(PROJECTS_DIR),
            })

        if path in ("/api/tickets", "/api/capabilities", "/api/projects", "/api/schedule"):
            if use_demo:
                bundle = build_demo_bundle()
                key_map = {
                    "/api/tickets": "tickets",
                    "/api/capabilities": "capabilities",
                    "/api/projects": "projects",
                    "/api/schedule": "schedule",
                }
                return self.send_json(bundle[key_map[path]])
            with lock:
                w = cache["world"]
            if w is None:
                return self.send_json({"loading": True})
            try:
                cat = json.loads(CATALOG.read_text(encoding="utf-8"))
            except Exception:
                cat = {}
            units, _ = build_crew(w, {}, cat)
            now = time.time()
            host_map = {h["id"]: str(h.get("host") or "127.0.0.1") for h in HOSTS}
            if path == "/api/tickets":
                d = Z.tickets([], [], {}, now)
            elif path == "/api/capabilities":
                d = Z.capabilities(units, skill_cache["data"], now, CFG.get("capabilities"))
            elif path == "/api/projects":
                d = Z.projects(units, {}, cat, now, CFG.get("projects"), w.get("projects"), host_map)
            else:
                d = Z.schedule(units, None, now)
            d["generated"] = int(now)
            d["demoMode"] = False
            return self.send_json(d)

        if path == "/api/live":
            if use_demo:
                lv = build_demo_bundle()["live"]
                return self.send_json({**lv, "demoMode": True, "autoDemo": auto_demo, "localSessionCount": local_cnt})
            base_lv = live["data"]
            if not base_lv:
                return self.send_json({"loading": True})
            return self.send_json({**base_lv, "demoMode": False, "autoDemo": auto_demo, "localSessionCount": local_cnt})

        if path == "/api/fleet":
            if use_demo:
                return self.send_json(build_demo_bundle()["fleet"])
            fl_map = ((live.get("data") or {}).get("fleet") or {})
            if not fl_map and cache.get("world"):
                fl_map = cache["world"].get("fleet") or {}
            return self.send_json({"machines": list(fl_map.values()), "t": time.time()})

        if path == "/api/usage":
            if use_demo:
                return self.send_json(build_demo_bundle()["usage"])
            return self.send_json(collect_local_usage(14))

        if path == "/api/session-preview":
            qs = urllib.parse.parse_qs(parsed_url.query)
            sid = (qs.get("sid") or qs.get("id") or [""])[0].strip()
            return self.send_json(read_session_preview(sid, 16, use_demo=use_demo))

        if path in ("/api/world", "/api/town"):
            if use_demo:
                tw = build_demo_bundle()["town"]
                return self.send_json({
                    **tw,
                    "demoMode": True,
                    "autoDemo": auto_demo,
                    "forceDemo": FORCE_DEMO,
                    "localSessionCount": local_cnt,
                })
            with lock:
                w = cache["world"]
            if w is None:
                return self.send_json({"loading": True})
            try:
                cat = json.loads(CATALOG.read_text(encoding="utf-8"))
            except Exception:
                cat = {}
            units, machines = build_crew(w, {}, cat)
            pub = {k: v for k, v in w.items() if k not in ("raw", "extra")}
            pub["sessions"] = (live.get("data") or {}).get("sessions") or w.get("sessions")
            hl = {"issues": {}, "latest": None, "mtime": None}
            return self.send_json({
                **pub,
                "health": hl,
                "catalog": cat,
                "crew": units,
                "machines": machines,
                "demoMode": False,
                "autoDemo": auto_demo,
                "forceDemo": FORCE_DEMO,
                "localSessionCount": local_cnt,
            })

        super().do_GET()


if __name__ == "__main__":
    # 启动前同步完成首轮本机探测，确保首屏与各 /api/* 接口毫秒直出非 loading 状态
    try:
        skill_cache["data"] = skill_scan()
        collect_live_once()
        collect_world_once()
    except Exception as init_err:
        print("initial collect warning:", init_err, flush=True)
    threading.Thread(target=skill_loop, daemon=True).start()
    threading.Thread(target=world_loop, daemon=True).start()
    threading.Thread(target=live_loop, daemon=True).start()
    ThreadingHTTPServer.request_queue_size = 256
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
