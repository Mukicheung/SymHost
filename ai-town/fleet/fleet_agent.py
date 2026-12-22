#!/usr/bin/env python3
"""Fleet 单机只读探针（默认监听 :18801，提供 GET /api/agent）。

支持 macOS（纯标准库 + 系统自带 sysctl / top / vm_stat / ioreg / ps / macmon）、
Linux（/proc + nvidia-smi）与 Windows（psutil + nvidia-smi）。
也可被 fleet_server.py 与 web-console/server.py 直接 import 调用 collect_local_snapshot() 零配置采样当前本机。

用法：
  python3 fleet_agent.py [profile_id] [--port 18801]
"""
from __future__ import annotations

import argparse
import json
import os
import platform
import re
import shutil
import socket
import subprocess
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SYSTEM = platform.system()
WINDOWS = SYSTEM == "Windows"
MACOS = SYSTEM == "Darwin"
NO_WINDOW = 0x08000000 if WINDOWS else 0
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def run_cmd(cmd: list[str], timeout: int = 8) -> str:
    try:
        return subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            creationflags=NO_WINDOW,
        ).stdout
    except Exception:
        return ""


def http_json(url: str, timeout: float = 2.5) -> dict:
    with _opener.open(url, timeout=timeout) as r:
        return json.loads(r.read() or b"{}")


def detect_mac_spec() -> tuple[str, str]:
    """自动检测当前 Mac 的型号与芯片/内存规格，返回 (model_name, spec_str)。"""
    brand = run_cmd(["sysctl", "-n", "machdep.cpu.brand_string"], 3).strip() or "Apple Silicon"
    hw_model = run_cmd(["sysctl", "-n", "hw.model"], 3).strip()
    mem_bytes = int(run_cmd(["sysctl", "-n", "hw.memsize"], 3).strip() or 0)
    mem_gb = round(mem_bytes / (1024 ** 3)) if mem_bytes else 0
    model_name = socket.gethostname().split(".")[0] or "Mac"
    if "Mac16" in hw_model or "Studio" in model_name or mem_gb >= 64:
        default_img = "mac-studio.webp"
    else:
        default_img = "mac-mini.webp"
    spec = f"{brand} · {mem_gb} GB" if mem_gb else brand
    return spec, default_img


def mac_cpu_fast() -> int:
    out = run_cmd(["top", "-l", "1", "-n", "0", "-s", "0"], 4)
    m = re.findall(r"CPU usage:\s*([\d.]+)%\s*user,\s*([\d.]+)%\s*sys", out)
    if m:
        return min(100, max(0, round(float(m[-1][0]) + float(m[-1][1]))))
    try:
        cores = os.cpu_count() or 8
        return min(100, max(0, round(os.getloadavg()[0] / cores * 100)))
    except Exception:
        return 0


def mac_mem() -> tuple[int, int]:
    total = int(run_cmd(["sysctl", "-n", "hw.memsize"], 3).strip() or 0)
    vm = run_cmd(["vm_stat"], 3)
    m_pg = re.search(r"page size of (\d+)", vm)
    page = int(m_pg.group(1)) if m_pg else 16384

    def pages(label: str) -> int:
        m = re.search(label + r":\s+(\d+)", vm)
        return int(m.group(1)) if m else 0

    used = (pages("Pages active") + pages("Pages wired down") + pages("Pages occupied by compressor")) * page
    return used, total


def mac_gpu() -> int | None:
    out = run_cmd(["ioreg", "-r", "-d", "1", "-w", "0", "-c", "IOAccelerator"], 3)
    m = re.search(r'"Device Utilization %"=(\d+)', out)
    return int(m.group(1)) if m else None


def mac_top() -> list[dict]:
    rows = run_cmd(["ps", "-Aceo", "pcpu,comm", "-r"], 4).splitlines()[1:8]
    out = []
    for r in rows:
        parts = r.strip().split(None, 1)
        if len(parts) == 2 and parts[1] not in ("kernel_task", "WindowServer", "ps", "top"):
            try:
                out.append({"name": parts[1][:40], "cpu": round(float(parts[0]))})
            except ValueError:
                pass
    return out[:3]


def macmon_sample() -> dict | None:
    for exe in ("/opt/homebrew/bin/macmon", os.path.expanduser("~/bin/macmon")):
        if os.path.exists(exe):
            out = run_cmd([exe, "pipe", "-s", "1", "-i", "500"], timeout=4).strip().splitlines()
            if out:
                try:
                    return json.loads(out[-1])
                except ValueError:
                    return None
    return None


def mac_listening() -> set[int]:
    ports: set[int] = set()
    for line in run_cmd(["lsof", "-nP", "-iTCP", "-sTCP:LISTEN"], 5).splitlines()[1:]:
        m = re.search(r":(\d+) \(LISTEN\)", line)
        if m:
            ports.add(int(m.group(1)))
    return ports


def count_local_ai_sessions() -> int:
    """统计本机当前活跃的 AI CLI / Antigravity 会话进程数。"""
    comms = [x.strip() for x in run_cmd(["ps", "-Aco", "comm"], 4).splitlines()]
    return sum(1 for c in comms if c in ("claude", "codex", "agy"))


def nvidia_sample() -> dict | None:
    out = run_cmd(
        [
            "nvidia-smi",
            "--query-gpu=name,memory.used,memory.total,utilization.gpu,power.draw,power.limit,temperature.gpu,fan.speed",
            "--format=csv,noheader,nounits",
        ],
        5,
    ).strip()
    if not out:
        return None
    try:
        n, used, total, util, pw, lim, temp, fan = [x.strip() for x in out.splitlines()[0].split(",")]
        used_f, total_f = float(used), float(total)
        if not 0 <= used_f <= total_f * 1.05:
            used_f = min(max(0.0, used_f), total_f)
        return {
            "name": n,
            "mem_used": int(used_f),
            "mem_total": int(total_f),
            "util": int(float(util)),
            "power": round(float(pw)),
            "power_limit": round(float(lim)),
            "temp": int(float(temp)),
            "fan": int(float(fan)) if fan.replace(".", "", 1).isdigit() else None,
        }
    except Exception:
        return None


def win_sample() -> tuple[int, int, int, set[int], list[dict]]:
    try:
        import psutil  # type: ignore

        vm = psutil.virtual_memory()
        listening = {c.laddr.port for c in psutil.net_connections("tcp") if c.status == psutil.CONN_LISTEN}
        cpu = round(psutil.cpu_percent(interval=0.4))
        ncpu = psutil.cpu_count() or 1
        tops = []
        for p in psutil.process_iter(["name", "cpu_percent"]):
            try:
                nm = p.info.get("name") or ""
                c = (p.info.get("cpu_percent") or 0.0) / ncpu
                if c >= 1 and nm not in ("System Idle Process", "System"):
                    tops.append({"name": nm.replace(".exe", "")[:40], "cpu": round(c)})
            except Exception:
                pass
        tops.sort(key=lambda x: -x["cpu"])
        return cpu, vm.used, vm.total, listening, tops[:3]
    except ImportError:
        used, total = 0, 0
        try:
            import ctypes

            class MEMORYSTATUSEX(ctypes.Structure):
                _fields_ = [
                    ("dwLength", ctypes.c_ulong),
                    ("dwMemoryLoad", ctypes.c_ulong),
                    ("ullTotalPhys", ctypes.c_ulonglong),
                    ("ullAvailPhys", ctypes.c_ulonglong),
                    ("ullTotalPageFile", ctypes.c_ulonglong),
                    ("ullAvailPageFile", ctypes.c_ulonglong),
                    ("ullTotalVirtual", ctypes.c_ulonglong),
                    ("ullAvailVirtual", ctypes.c_ulonglong),
                    ("sullAvailExtendedVirtual", ctypes.c_ulonglong),
                ]

            stat = MEMORYSTATUSEX()
            stat.dwLength = ctypes.sizeof(stat)
            if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(stat)):  # type: ignore[attr-defined]
                total = int(stat.ullTotalPhys)
                used = max(0, total - int(stat.ullAvailPhys))
        except Exception:
            pass
        cpu = 0
        wmic_cpu = run_cmd(["wmic", "cpu", "get", "loadpercentage"], 4)
        m_cpu = re.search(r"(\d+)", wmic_cpu)
        if m_cpu:
            cpu = min(100, max(0, int(m_cpu.group(1))))
        listening_ports: set[int] = set()
        for line in run_cmd(["netstat", "-ano", "-p", "tcp"], 5).splitlines():
            if "LISTENING" not in line.upper():
                continue
            parts = line.split()
            if len(parts) >= 2 and ":" in parts[1]:
                port_s = parts[1].rsplit(":", 1)[-1]
                if port_s.isdigit():
                    listening_ports.add(int(port_s))
        return cpu, used, total, listening_ports, []


def linux_listening() -> set[int]:
    ports: set[int] = set()
    for proc_net in ("/proc/net/tcp", "/proc/net/tcp6"):
        try:
            with open(proc_net, encoding="utf-8") as fh:
                for line in fh.read().splitlines()[1:]:
                    cols = line.split()
                    if len(cols) >= 4 and cols[3].upper() == "0A":
                        local_addr = cols[1]
                        if ":" in local_addr:
                            port_hex = local_addr.rsplit(":", 1)[-1]
                            ports.add(int(port_hex, 16))
        except OSError:
            continue
        except ValueError:
            continue
    return ports


def linux_top() -> list[dict]:
    out = run_cmd(["ps", "-eo", "pcpu,comm", "--sort=-pcpu"], 4)
    if not out:
        out = run_cmd(["ps", "-eo", "pcpu,comm"], 4)
    rows = []
    for r in out.splitlines()[1:]:
        parts = r.strip().split(None, 1)
        if len(parts) == 2 and parts[1] not in ("ps", "top"):
            try:
                rows.append({"name": parts[1][:40], "cpu": round(float(parts[0]))})
            except ValueError:
                pass
    rows.sort(key=lambda x: -x["cpu"])
    return rows[:3]


def linux_sample() -> tuple[int, int, int, set[int], list[dict]]:
    mem: dict[str, int] = {}
    try:
        with open("/proc/meminfo", encoding="utf-8") as fh:
            for line in fh:
                if ":" in line:
                    k, v = line.split(":", 1)
                    mem[k.strip()] = int(v.split()[0]) * 1024
    except Exception:
        pass
    total = mem.get("MemTotal", 0)
    used = max(0, total - mem.get("MemAvailable", 0))
    try:
        cores = os.cpu_count() or 4
        cpu = min(100, max(0, round(os.getloadavg()[0] / cores * 100)))
    except Exception:
        cpu = 0
    return cpu, used, total, linux_listening(), linux_top()


def collect_local_snapshot(profile: str = "local", service_defs: list[dict] | None = None, use_macmon: bool = False) -> dict:
    snap: dict = {
        "profile": profile,
        "host": socket.gethostname(),
        "ok": True,
        "t": time.time(),
    }
    if WINDOWS:
        cpu, used, total, listening, tops = win_sample()
        snap["gpu"] = nvidia_sample()
    elif MACOS:
        mm = macmon_sample() if use_macmon else None
        if mm:
            cpu = round(mm.get("cpu_usage_pct", 0) * 100)
            used, total = mm["memory"]["ram_usage"], mm["memory"]["ram_total"]
            snap["gpu_util"] = round(mm.get("gpu_usage", [0, 0])[1] * 100)
            snap["power"] = round(mm.get("sys_power") or mm.get("all_power") or 0)
            snap["temp"] = round(mm.get("temp", {}).get("cpu_temp_avg") or 0) or None
            fans = [f["rpm"] / f["max_rpm"] for f in mm.get("fans", []) if f.get("max_rpm")]
            snap["fan"] = round(max(fans) * 100) if fans else None
        else:
            cpu = mac_cpu_fast()
            used, total = mac_mem()
            snap["gpu_util"] = mac_gpu()
        listening = mac_listening()
        tops = mac_top()
        snap["claude"] = count_local_ai_sessions()
    else:
        cpu, used, total, listening, tops = linux_sample()
        gpu = nvidia_sample()
        if gpu:
            snap["gpu"] = gpu

    snap.update(cpu=cpu, mem_used=used, mem_total=total, top=tops)
    try:
        snap["disk_free_gb"] = round(shutil.disk_usage("C:\\" if WINDOWS else "/").free / (1024 ** 3))
    except Exception:
        pass

    svc = []
    for s in service_defs or []:
        port = int(s.get("port") or 0)
        item = {"name": s.get("name") or f":{port}", "up": port in listening}
        if item["up"] and s.get("kind") == "comfy":
            try:
                q = http_json(f"http://127.0.0.1:{port}/queue")
                item["running"] = len(q.get("queue_running", []))
                item["pending"] = len(q.get("queue_pending", []))
            except Exception:
                pass
        svc.append(item)
    snap["services"] = svc
    return snap


class AgentRunner:
    def __init__(self, profile: str, services: list[dict]) -> None:
        self.profile = profile
        self.services = services
        self.snap: dict = collect_local_snapshot(profile, services, use_macmon=False)

    def loop(self) -> None:
        while True:
            try:
                self.snap = collect_local_snapshot(self.profile, self.services, use_macmon=True)
            except Exception as e:
                self.snap = dict(self.snap, error=str(e))
            time.sleep(2)


RUNNER: AgentRunner | None = None


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a) -> None:
        pass

    def do_GET(self) -> None:
        if self.path.split("?")[0] != "/api/agent":
            self.send_response(404)
            self.end_headers()
            return
        body = json.dumps(RUNNER.snap if RUNNER else {}, ensure_ascii=False).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


def main() -> None:
    global RUNNER
    ap = argparse.ArgumentParser(description="AI 小镇单机算力探针")
    ap.add_argument("profile", nargs="?", default="local", help="节点 ID（默认 local）")
    ap.add_argument("--port", type=int, default=int(os.environ.get("FLEET_AGENT_PORT", "18801")))
    args = ap.parse_args()

    RUNNER = AgentRunner(args.profile, [])
    threading.Thread(target=RUNNER.loop, daemon=True).start()
    ThreadingHTTPServer(("0.0.0.0", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
