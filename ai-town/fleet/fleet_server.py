#!/usr/bin/env python3
"""Fleet 多机算力画廊服务（默认监听 :8800，提供单机苹果风画廊、并排对比与 GET /api/fleet）。

零私人拓扑硬编码：
- 若存在 ../config/hosts.json（或环境变量 AITOWN_HOSTS_CONFIG 指定路径），自动加载其中配置的 2~N 台 Mac / GPU 主机；
- 若未配置 hosts.json，开箱即用自动探测并实时采样当前本机 Mac 的 CPU / 统一内存 / GPU / 磁盘与活跃进程！

用法：
  python3 fleet_server.py [port]
"""
from __future__ import annotations

import json
import os
import re
import socket
import sys
import threading
import time
import urllib.error
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import fleet_agent

ROOT = Path(__file__).resolve().parent
STATIC = ROOT / "static"
DEFAULT_CONFIG_PATHS = [
    Path(os.environ["AITOWN_HOSTS_CONFIG"]) if os.environ.get("AITOWN_HOSTS_CONFIG") else None,
    ROOT.parent / "config" / "hosts.json",
    ROOT / "hosts.json",
]
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else int(os.environ.get("FLEET_PORT", os.environ.get("PORT", "8800")))
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def load_machines() -> list[dict]:
    for p in DEFAULT_CONFIG_PATHS:
        if p and p.is_file():
            try:
                cfg = json.loads(p.read_text(encoding="utf-8"))
                hosts = [
                    h for h in (cfg.get("hosts") or [])
                    if h.get("kind") in ("mac", "gpu", "gpu-manager")
                ]
                if hosts:
                    out = []
                    for h in hosts:
                        out.append({
                            "id": h["id"],
                            "name": h.get("name") or h["id"],
                            "role": h.get("shortRole") or h.get("role") or "计算节点",
                            "spec": h.get("spec") or "Workstation",
                            "kind": h.get("kind") or "mac",
                            "local": bool(h.get("local")),
                            "host": h.get("host") or "127.0.0.1",
                            "fallback": h.get("fallback") or h.get("host") or "127.0.0.1",
                            "agent_port": int(h.get("agent_port") or 18801),
                            "image": h.get("image") or ("rtx5090.webp" if h.get("kind") == "gpu" else "mac-studio.webp"),
                            "fans": h.get("fans") or [],
                            "exhaust": bool(h.get("exhaust")),
                            "link": h.get("link"),
                            "idle_text": h.get("idle_text") or "在线待命",
                            "probe_ports": h.get("probe_ports") or [],
                        })
                    return out
            except Exception:
                pass

    spec, default_img = fleet_agent.detect_mac_spec()
    hostname = socket.gethostname().split(".")[0] or "Local Mac"
    return [
        {
            "id": "local",
            "name": hostname,
            "role": "本机工作站",
            "spec": spec,
            "kind": "mac",
            "local": True,
            "host": "127.0.0.1",
            "fallback": "127.0.0.1",
            "agent_port": 18801,
            "image": default_img,
            "fans": [],
            "exhaust": False,
            "idle_text": "本机在线运行中",
            "probe_ports": [],
        }
    ]


MACHINES = load_machines()


def resolve(m: dict) -> str:
    try:
        return socket.gethostbyname(m["host"])
    except OSError:
        return m.get("fallback", m["host"])


def fetch(url: str, timeout: float = 2.5) -> dict:
    with _opener.open(url, timeout=timeout) as r:
        return json.loads(r.read() or b"{}")


def gb(b: float) -> float:
    return round(b / (1024 ** 3), 1)


def stat(label: str, value, unit: str = "", note: str = "", meter: float | None = None) -> dict:
    return {"label": label, "value": value, "unit": unit, "note": note, "meter": meter}


def gpu_stats(g: dict | None, host: dict | None = None) -> list[dict]:
    if not g:
        return [stat("GPU 利用率", "—", "%"), stat("显存", "—", "GB"), stat("功耗", "—", "W"), stat("温度", "—", "°C")]
    fan = g.get("fan")
    return [
        stat("GPU 利用率", g["util"], "%", f"CPU {host['cpu']}%" if host and host.get("cpu") is not None else ""),
        stat(
            "显存",
            round(g["mem_used"] / 1024, 1),
            f"/ {round(g['mem_total'] / 1024)} GB",
            "",
            round(g["mem_used"] / max(1, g["mem_total"]) * 100, 1),
        ),
        stat("功耗", g["power"], "W", f"上限 {g['power_limit']} W" if g.get("power_limit") else ""),
        stat("温度", g["temp"], "°C", "风扇 —" if fan is None else ("风扇 0% · 低温停转" if fan == 0 else f"风扇 {fan}%")),
    ]


SYSTEM_PROCS = {
    "mds": "Spotlight 索引",
    "mds_stores": "Spotlight 索引",
    "mdworker": "Spotlight 索引",
    "mdworker_shared": "Spotlight 索引",
    "mediaanalysisd": "照片分析",
    "photoanalysisd": "照片分析",
    "backupd": "时间机器备份",
    "softwareupdated": "系统更新",
    "MTLCompilerService": "图形编译",
    "kernel_task": "系统内核",
    "WindowServer": "窗口绘制",
    "blender": "Blender",
    "python": "Python",
    "python3": "Python",
    "node": "Node.js",
}


def clean_proc(name: str) -> str:
    if name in SYSTEM_PROCS:
        return SYSTEM_PROCS[name]
    name = re.sub(r"\s*\(.*?\)\s*$", "", name)
    name = re.sub(r"\s+Helper$", "", name)
    return name.strip()


def overview(cpu=None, mem_used=None, mem_total=None, gpu=None, gpu_util=None, services=(), power=None, temp=None) -> dict:
    need = [x for x in services if x.get("needed", True)]
    return {
        "cpu": cpu,
        "mem": [gb(mem_used), max(1, round(mem_total / (1024 ** 3)))] if mem_used and mem_total else None,
        "gpu": gpu["util"] if gpu else gpu_util,
        "vram": [round(gpu["mem_used"] / 1024, 1), max(1, round(gpu["mem_total"] / 1024))]
        if gpu
        else ([gb(mem_used), max(1, round(mem_total / (1024 ** 3)))] if mem_used and mem_total else None),
        "vram_unified": not gpu,
        "power": [gpu["power"], gpu.get("power_limit")] if gpu else ([power, None] if power else None),
        "temp": gpu["temp"] if gpu else temp,
        "fan": gpu.get("fan") if gpu else None,
        "svc": [sum(1 for x in need if x.get("up")), len(need)] if services else None,
        "svc_all_up": all(x.get("up") for x in need),
    }


def top_names(a: dict) -> str:
    out = []
    for t in a.get("top") or []:
        n = clean_proc(t["name"])
        if n and n not in out:
            out.append(n)
    return "、".join(out[:2])


def build(m: dict, raw: dict | None, err: str) -> dict:
    out = {k: m.get(k) for k in ("id", "name", "role", "spec", "image", "fans", "link", "exhaust")}
    out.update(online=raw is not None, busy=False, motion={"fan": None, "power": 0, "power_limit": 1}, services=[], ov=None)
    if raw is None:
        out.update(assignment="离线" + (f"（{err}）" if err else ""), stats=[])
        return out
    if m["kind"] == "mac":
        a = raw
        down = [s["name"] for s in a.get("services", []) if not s["up"]]
        up = [s["name"] for s in a.get("services", []) if s["up"]]
        parts = []
        if m.get("local"):
            ai_cnt = int(a.get("claude") or 0)
            parts.append(f"{ai_cnt} 个 AI 进程活跃" if ai_cnt > 0 else m.get("idle_text", "本机就绪"))
        elif not a.get("services"):
            parts.append(m.get("idle_text", "待命"))
        else:
            parts.append("、".join(up) + " 在线" if up else "服务待启动")
        if top_names(a):
            parts.append("活跃进程：" + top_names(a))
        if down:
            parts.append("、".join(down) + " 离线")

        if a.get("services"):
            last = stat("服务", len(up), f"/ {len(a.get('services', []))} 在线")
        else:
            last = stat("磁盘可用", a.get("disk_free_gb", "—"), "GB")

        mem_tot_gb = max(1, round((a.get("mem_total") or 1) / (1024 ** 3)))
        mem_used_b = a.get("mem_used") or 0
        out.update(
            assignment=" · ".join(parts),
            busy=(a.get("cpu") or 0) >= 60,
            stats=[
                stat("CPU", a.get("cpu") if a.get("cpu") is not None else "—", "%", f"温度 {a['temp']}°C" if a.get("temp") else ""),
                stat("内存", gb(mem_used_b), f"/ {mem_tot_gb} GB", "统一内存", round(mem_used_b / max(1, a.get("mem_total") or 1) * 100, 1)),
                stat("GPU", a.get("gpu_util") if a.get("gpu_util") is not None else "—", "%", f"整机 {a['power']} W" if a.get("power") else ""),
                last,
            ],
            services=a.get("services", []),
            ov=overview(
                a.get("cpu"),
                a.get("mem_used"),
                a.get("mem_total"),
                None,
                a.get("gpu_util"),
                a.get("services", []),
                a.get("power"),
                a.get("temp"),
            ),
        )
        return out

    a, g = raw, raw.get("gpu")
    svc = {s["name"]: s for s in a.get("services", [])}
    comfy = svc.get("ComfyUI", {})
    if comfy.get("running") or comfy.get("pending"):
        text = f"渲染队列：{comfy.get('running', 0)} 个执行中，{comfy.get('pending', 0)} 个排队"
    elif g and g.get("util", 0) >= 30:
        text = "显卡高负载运行中" + ("：" + top_names(a) if top_names(a) else "")
    else:
        up_names = [n for n, s in svc.items() if s.get("up")]
        text = "在线待命" + (" · " + "、".join(up_names) if up_names else "")
    out.update(
        assignment=text,
        busy=bool(g and g.get("util", 0) >= 30) or bool(comfy.get("running")),
        stats=gpu_stats(g, a),
        services=a.get("services", []),
        ov=overview(a.get("cpu"), a.get("mem_used"), a.get("mem_total"), g, None, a.get("services", [])),
        motion={
            "fan": g.get("fan") if g else None,
            "power": g["power"] if g else 0,
            "power_limit": g.get("power_limit", 1) if g else 1,
        },
    )
    return out


class Fleet:
    def __init__(self) -> None:
        self.data: dict = {"machines": [build(m, None, "正在初始化") for m in MACHINES], "t": 0, "online": 0, "busy": 0}
        self.refresh_once()

    def poll_one(self, m: dict) -> dict:
        port = m.get("agent_port", 18801)
        ip = resolve(m)
        url = f"http://{ip}:{port}/api/agent"
        try:
            raw = fetch(url, timeout=1.8)
            if time.time() - raw.get("t", 0) > 25:
                return build(m, None, "数据停更")
            return build(m, raw, "")
        except Exception:
            if m.get("local"):
                raw = fleet_agent.collect_local_snapshot(m["id"], m.get("probe_ports") or [], use_macmon=False)
                return build(m, raw, "")
            return build(m, None, "")

    def refresh_once(self) -> None:
        results: list[dict | None] = [None] * len(MACHINES)

        def work(i: int, m: dict) -> None:
            results[i] = self.poll_one(m)

        ts = [threading.Thread(target=work, args=(i, m)) for i, m in enumerate(MACHINES)]
        for t in ts:
            t.start()
        for t in ts:
            t.join(5)
        ms = [r if r else build(MACHINES[i], None, "超时") for i, r in enumerate(results)]
        self.data = {
            "machines": ms,
            "t": time.time(),
            "online": sum(1 for x in ms if x["online"]),
            "busy": sum(1 for x in ms if x["busy"]),
        }

    def loop(self) -> None:
        while True:
            time.sleep(2)
            try:
                self.refresh_once()
            except Exception:
                pass


FLEET = Fleet()
MIME = {
    ".html": "text/html; charset=utf-8",
    ".css": "text/css; charset=utf-8",
    ".js": "text/javascript; charset=utf-8",
    ".webp": "image/webp",
    ".png": "image/png",
    ".svg": "image/svg+xml",
}
CSP = "default-src 'self'; style-src 'self'; script-src 'self'; img-src 'self' data:; connect-src 'self'"


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a) -> None:
        pass

    def send(self, code: int, body: bytes, ctype: str) -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Security-Policy", CSP)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:
        p = self.path.split("?")[0]
        if p == "/api/fleet":
            return self.send(200, json.dumps(FLEET.data, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")
        name = "index.html" if p in ("/", "/index.html") else p.lstrip("/")
        f = (STATIC / name).resolve()
        if STATIC in f.parents and f.is_file():
            return self.send(200, f.read_bytes(), MIME.get(f.suffix, "application/octet-stream"))
        self.send(404, b"not found", "text/plain")


if __name__ == "__main__":
    threading.Thread(target=FLEET.loop, daemon=True).start()
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
