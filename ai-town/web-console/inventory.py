#!/usr/bin/env python3
"""在 macOS 节点上只读采集当前用户的 LaunchAgents 任务状态与监听端口，输出 JSON（纯标准库）。"""
from __future__ import annotations

import json
import os
import plistlib
import re
import subprocess
import sys
import time

HOME = os.path.expanduser("~")
AGENTS = os.path.join(HOME, "Library", "LaunchAgents")
RAW_PREFIXES = [x.strip() for x in os.environ.get("AITOWN_LAUNCHD_PREFIXES", "").split(",") if x.strip()]
MANAGED_LABEL_RE = re.compile(
    r"(?:aitown|ai-town|symhost|palimpsest|chat-recall|agy-web|antigravity-zh|token-ledger)",
    re.I,
)


def run(cmd: list[str], timeout: int = 10) -> str:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.stdout if r.returncode == 0 or r.stdout else ""
    except Exception:
        return ""


def mask_paths(s: str) -> str:
    if not s:
        return ""
    out = s.replace(HOME, "~")
    out = re.sub(r"/Users/[^/\s\"']+", "~", out)
    return out


def listening_ports() -> dict[int, set[int]]:
    by_pid: dict[int, set[int]] = {}
    pid = None
    for line in run(["lsof", "-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pn"], 6).splitlines():
        if line.startswith("p"):
            try:
                pid = int(line[1:])
            except ValueError:
                pid = None
        elif line.startswith("n") and pid is not None:
            m = re.search(r":(\d+)$", line)
            if m:
                by_pid.setdefault(pid, set()).add(int(m.group(1)))
    return by_pid


def child_map() -> dict[int, list[int]]:
    kids: dict[int, list[int]] = {}
    for line in run(["ps", "-Ao", "pid=,ppid="], 4).splitlines():
        p = line.split()
        if len(p) == 2:
            try:
                kids.setdefault(int(p[1]), []).append(int(p[0]))
            except ValueError:
                pass
    return kids


def proc_starts() -> dict[int, int]:
    out: dict[int, int] = {}
    for line in run(["ps", "-Ao", "pid=,lstart="], 4).splitlines():
        p = line.split(None, 1)
        if len(p) == 2:
            try:
                out[int(p[0])] = int(time.mktime(time.strptime(p[1].strip(), "%a %b %d %H:%M:%S %Y")))
            except Exception:
                pass
    return out


def cal_items(pl: dict) -> list[dict] | None:
    cal = pl.get("StartCalendarInterval")
    if not cal:
        return None
    items = cal if isinstance(cal, list) else [cal]
    return [{k: c.get(k) for k in ("Hour", "Minute", "Weekday", "Day")} for c in items if isinstance(c, dict)]


def describe_schedule(pl: dict) -> str:
    if pl.get("KeepAlive"):
        return "常驻"
    if "StartInterval" in pl:
        s = max(1, int(pl["StartInterval"]))
        if s >= 3600 and s % 3600 == 0:
            return f"每 {s // 3600} 小时"
        if s >= 60:
            return f"每 {s // 60} 分钟"
        return f"每 {s} 秒"
    cal = pl.get("StartCalendarInterval")
    if cal:
        items = [c for c in (cal if isinstance(cal, list) else [cal]) if isinstance(c, dict)]
        txt = []
        for c in items[:4]:
            h, m = c.get("Hour"), c.get("Minute", 0)
            wd = c.get("Weekday")
            day = ("周" + "日一二三四五六日"[wd % 7] + " ") if isinstance(wd, int) else ""
            if c.get("Day"):
                day = f"每月 {c['Day']} 日 "
            txt.append(f"{day}{h:02d}:{m:02d}" if isinstance(h, int) else f"每小时 :{int(m or 0):02d}")
        return "定时 " + "、".join(txt) + (" 等" if len(items) > 4 else "")
    if pl.get("WatchPaths"):
        return "文件变化时"
    if pl.get("RunAtLoad"):
        return "登录时启动"
    return "手动"


def matches_filter(label: str, user_plist_labels: set[str]) -> bool:
    if label.startswith("com.apple."):
        return False
    if RAW_PREFIXES:
        return any(label.startswith(p) for p in RAW_PREFIXES)
    return label in user_plist_labels


def main() -> None:
    user_plists: dict[str, str] = {}
    if os.path.isdir(AGENTS):
        for fn in sorted(os.listdir(AGENTS)):
            if fn.endswith(".plist") and not fn.startswith("."):
                user_plists[fn[:-6]] = os.path.join(AGENTS, fn)

    ports = listening_ports()
    kids = child_map()
    starts = proc_starts()

    uid = os.getuid()
    dis_txt = run(["launchctl", "print-disabled", f"gui/{uid}"], 4)
    disabled_set = set(re.findall(r'"([^"]+)" => (?:disabled|true)', dis_txt))

    listed: dict[str, tuple[int | None, int | None]] = {}
    for line in run(["launchctl", "list"], 5).splitlines()[1:]:
        parts = line.split("\t")
        if len(parts) != 3:
            continue
        pid_s, status_s, label = parts
        pid = None if pid_s == "-" else (int(pid_s) if pid_s.isdigit() else None)
        exit_code = int(status_s) if re.match(r"^-?\d+$", status_s) else None
        listed[label] = (pid, exit_code)

    candidate_labels = sorted(set(user_plists.keys()) | {lb for lb in listed if matches_filter(lb, set(user_plists.keys()))})
    out = []
    for label in candidate_labels:
        if not matches_filter(label, set(user_plists.keys())):
            continue
        pid, exit_code = listed.get(label, (None, None))
        is_managed = bool(RAW_PREFIXES or MANAGED_LABEL_RE.search(label))
        item: dict = {"label": label, "pid": pid, "exit": exit_code, "managed": is_managed}
        plist_path = user_plists.get(label) or os.path.join(AGENTS, label + ".plist")
        try:
            with open(plist_path, "rb") as fh:
                pl = plistlib.load(fh)
            args = pl.get("ProgramArguments") or ([pl["Program"]] if "Program" in pl else [])
            item.update(
                plist=mask_paths(plist_path),
                cmd=mask_paths(" ".join(str(a) for a in args))[:360],
                cwd=mask_paths(str(pl.get("WorkingDirectory") or "")),
                log=mask_paths(str(pl.get("StandardOutPath") or pl.get("StandardErrorPath") or "")),
                schedule=describe_schedule(pl),
                interval=pl.get("StartInterval"),
                cal=cal_items(pl),
                keepalive=bool(pl.get("KeepAlive")),
                disabled=bool(pl.get("Disabled")) or (label in disabled_set),
            )
            mt = 0.0
            for k in ("StandardOutPath", "StandardErrorPath"):
                lp = pl.get(k)
                if isinstance(lp, str) and os.path.exists(lp):
                    mt = max(mt, os.path.getmtime(lp))
            item["log_mtime"] = int(mt) or None
        except Exception:
            item.update(plist="", cmd="", cwd="", log="", schedule="", disabled=(label in disabled_set))

        item["runs"] = None
        item["last_exit"] = exit_code
        item["started"] = starts.get(pid) if pid else None
        if pid:
            ps_ports = set(ports.get(pid, set()))
            for k in kids.get(pid, []):
                ps_ports |= ports.get(k, set())
                for gk in kids.get(k, []):
                    ps_ports |= ports.get(gk, set())
            item["ports"] = sorted(p for p in ps_ports if p < 49152)
        else:
            item["ports"] = []
        out.append(item)

    json.dump(out, sys.stdout, ensure_ascii=False)


if __name__ == "__main__":
    main()
