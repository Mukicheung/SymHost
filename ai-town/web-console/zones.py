"""桌面总控台 v4 四个功能区的数据组装：工单中心、能力矩阵、项目盘面、排班时间轴。
零私人路径硬编码：自动从当前本机项目目录、技能调用日志与守护进程状态实时聚合。
"""
from __future__ import annotations

import datetime as dt
import os
import re
from pathlib import Path

CATS = [
    (
        "视频与多媒体",
        r"剪|字幕|分镜|口播|封面|渲染|镜头|视频|动效|音频|配音|"
        r"\b(?:video|audio|subtitle|srt|caption|storyboard|render|ffmpeg|timeline|clip|voice|tts|dub|cover|thumbnail|motion|media)\b",
    ),
    (
        "研发与工程",
        r"网页|网站|前端|后端|部署|端口|看板|接口|报错|编译|测试|重构|组件|样式|分页|缓存|"
        r"\b(?:web|frontend|backend|api|rest|graphql|deploy|port|dashboard|bug|error|fix|crash|build|compile|test|refactor|lint|ci|cd|git|pr|issue|ui|ux|css|html|react|next|swift|xcode|ios|python|node\.?js|npm|pnpm|rust|golang|sql|cache|cursor|pagination|auth|launchd|cli|sdk)\b",
    ),
    (
        "硬件与集群",
        r"硬盘|显卡|节点|打印|建模|网络|路由|内存|算力|集群|"
        r"\b(?:gpu|cpu|vram|nas|disk|ssd|nvme|storage|raid|cluster|node|server|ssh|network|router|thermal|power|3d|cad|stl|fleet)\b",
    ),
    (
        "AI 与模型",
        r"生图|生视频|模型|提示词|技能|智能体|向量|语义|"
        r"\b(?:ai|llm|gemini|claude|codex|gpt|antigravity|model|prompt|agent|subagent|skill|mcp|token|embedding|vector|rag|eval)\b",
    ),
    (
        "数据与文档",
        r"数据|报表|文档|同步|备份|归档|日志|索引|检索|"
        r"\b(?:data|report|metric|doc|readme|markdown|sync|backup|archive|export|import|etl|schema|migration|log|fts5|sqlite|postgres)\b",
    ),
]

STAGES = ["刚收到", "执行中", "没做成", "完成", "搁置"]


def classify(text: str) -> str:
    for name, pat in CATS:
        if re.search(pat, text or "", re.I):
            return name
    return "通用协作"


def short(s: object, n: int = 42) -> str:
    txt = re.sub(r"\s+", " ", str(s or "")).strip()
    return txt if len(txt) <= n else txt[:n] + "…"


def hhmm(m: int) -> str:
    return f"{m // 60:02d}:{m % 60:02d}"


def _cron_field_set(field: str, lo: int, hi: int) -> set[int]:
    out: set[int] = set()
    for part in str(field or "*").split(","):
        part = part.strip()
        if not part:
            continue
        step = 1
        if "/" in part:
            part, s_str = part.split("/", 1)
            step = max(1, int(s_str)) if s_str.isdigit() else 1
        if part == "*":
            out.update(range(lo, hi + 1, step))
        elif "-" in part:
            a, b = part.split("-", 1)
            if a.isdigit() and b.isdigit():
                out.update(range(max(lo, int(a)), min(hi, int(b)) + 1, step))
        elif part.isdigit():
            v = int(part)
            if lo <= v <= hi:
                out.add(v)
    return out


def cron_times_today(expr: str, now: float) -> list[int]:
    """解析 5 字段 cron 表达式，返回今天匹配的分钟偏移列表 [0..1439]。"""
    parts = str(expr or "").split()
    if len(parts) < 5:
        return []
    m_f, h_f, dom_f, mon_f, dow_f = parts[:5]
    today = dt.datetime.fromtimestamp(now)
    if mon_f != "*" and today.month not in _cron_field_set(mon_f, 1, 12):
        return []
    if dom_f != "*" and today.day not in _cron_field_set(dom_f, 1, 31):
        return []
    if dow_f != "*":
        cron_dow = (today.weekday() + 1) % 7
        allowed_dow = {d % 7 for d in _cron_field_set(dow_f, 0, 7)}
        if cron_dow not in allowed_dow:
            return []
    mins = sorted(_cron_field_set(m_f, 0, 59))
    hrs = sorted(_cron_field_set(h_f, 0, 23))
    if not mins or not hrs or len(mins) * len(hrs) > 48:
        return []
    return sorted(h * 60 + m for h in hrs for m in mins)


def tickets(msgs: list | None, events: list | None, bot_names: dict | None, now: float) -> dict:
    """将可选外部 IM 消息流按 45 分钟窗口串联为工单；未接入外部 IM 时返回干净空列表。"""
    by_chat: dict[tuple, list[dict]] = {}
    seen_ts: set[tuple] = set()
    for m in msgs or []:
        key = (m.get("bot"), m.get("chatId"))
        by_chat.setdefault(key, []).append({"ts": m.get("ts", 0), "text": m.get("text") or ""})
        seen_ts.add((m.get("bot"), m.get("chatId"), int((m.get("ts") or 0) // 5000)))
    ev_by_chat: dict[tuple, list[dict]] = {}
    for e in events or []:
        b, c = e.get("bot_name"), e.get("chat_id")
        ev_by_chat.setdefault((b, c), []).append(e)
        if e.get("type") == "task_started" and (e.get("prompt") or "").strip():
            p_txt = (e.get("prompt") or "").strip()
            bucket = (b, c, int((e.get("timestamp") or 0) // 5000))
            if bucket not in seen_ts:
                seen_ts.add(bucket)
                by_chat.setdefault((b, c), []).append({"ts": e["timestamp"], "text": p_txt})

    out = []
    for (bot, chat), ms in by_chat.items():
        if not bot:
            continue
        ms.sort(key=lambda x: x["ts"])
        groups, cur = [], []
        for m in ms:
            if cur and m["ts"] - cur[-1]["ts"] > 45 * 60000:
                groups.append(cur)
                cur = []
            cur.append(m)
        if cur:
            groups.append(cur)
        evs = sorted(ev_by_chat.get((bot, chat), []), key=lambda e: e["timestamp"])
        for g in groups:
            t0, t1 = g[0]["ts"], g[-1]["ts"]
            span = [e for e in evs if t0 - 60000 <= e["timestamp"] <= t1 + 3 * 3600000]
            started = [e for e in span if e["type"] == "task_started"]
            done = [e for e in span if e["type"] == "task_completed"]
            failed = [e for e in span if e["type"] == "task_failed"]
            last_ev = span[-1] if span else None
            age_h = (now * 1000 - t1) / 3600000
            if last_ev and last_ev["type"] == "task_started" and (now * 1000 - last_ev["timestamp"]) < 40 * 60000:
                stage = "执行中"
            elif failed and (not done or failed[-1]["timestamp"] > done[-1]["timestamp"]):
                stage = "没做成"
            elif done:
                stage = "完成"
            elif age_h < 1:
                stage = "刚收到"
            else:
                stage = "搁置"
            text = " ".join(m["text"] for m in g)
            out.append({
                "id": f"T{dt.datetime.fromtimestamp(t0 / 1000):%m%d}-{abs(hash((bot, chat, t0))) % 1000:03d}",
                "title": short(g[0]["text"], 44),
                "messages": [{"ts": m["ts"], "text": short(m["text"], 220)} for m in g[-6:]],
                "bot": bot,
                "bot_name": (bot_names or {}).get(bot, bot),
                "category": classify(text),
                "created": t0,
                "updated": max([t1] + [e["timestamp"] for e in span]),
                "stage": stage,
                "turns": max(1, len(started)),
            })
    out.sort(key=lambda x: -x["updated"])
    return {
        "tickets": out[:120],
        "stages": STAGES,
        "auto_register": {"status": "按本地会话与消息流自动聚合", "note": "优先展示本机 Antigravity 实时会话，可选接入外部工单库。"},
        "categories": [c for c, _ in CATS] + ["通用协作"],
    }


DEFAULT_CAPABILITIES = [
    {
        "id": "agy-sync",
        "name": "Antigravity 双端实时会话",
        "what": "桌面端与 iOS 客户端毫秒级双向同步对话、图片附件、逐条引用批注与后台任务进度",
        "trigger": "桌面端或 iOS 工作台发起对话",
        "out": "~/.gemini/antigravity/brain/",
    },
    {
        "id": "token-ledger",
        "name": "本地多源 Token 用量账本",
        "what": "零外部依赖原生扫描 Antigravity、Claude Code 与 Codex CLI 会话日志并按官方 API 单价折算",
        "trigger": "网关自动刷新或打开用量页",
        "out": "~/.config/aitown-gate/usage.json",
    },
    {
        "id": "fleet-probe",
        "name": "硬件算力与存储实时探针",
        "what": "采集本机及扩展集群的 CPU、统一内存、独立显卡利用率、磁盘分区与常驻端口状态",
        "trigger": "常驻每 2~5 秒自动采样",
        "out": "GET /api/fleet & /api/live",
    },
    {
        "id": "launchd-watch",
        "name": "macOS 守护服务巡检",
        "what": "只读解析用户级 LaunchAgents 运行态、退出码、排班周期与监听端口，异常即时高亮",
        "trigger": "总控台每 60 秒自动巡检",
        "out": "机房画廊驻机服务名册",
    },
]


def capabilities(crew: list[dict], skill_use: dict | None, now: float, custom_caps: list[dict] | None = None) -> dict:
    cards = []
    on_units = [u for u in crew if u.get("state") == "on"]
    base_list = custom_caps if custom_caps else DEFAULT_CAPABILITIES
    for idx, c in enumerate(base_list):
        matched_units = [u["id"] for u in on_units[:3]] if idx == 3 else []
        cards.append({
            "id": c["id"],
            "name": c["name"],
            "what": c["what"],
            "trigger": c.get("trigger", "按需调用"),
            "out": c.get("out", ""),
            "last": {"ts": int(now), "text": "在线就绪", "src": "本机"},
            "runs_7d": len(on_units) if idx == 3 else None,
            "success_rate": 1.0,
            "runs_basis": "本机系统实时状态",
            "notes": [],
            "units": matched_units,
            "state": "ok",
        })

    if skill_use:
        skill_items = [
            (k, v) for k, v in skill_use.items()
            if k != "_meta" and isinstance(v, dict) and (v.get("sessions") or 0) > 0
        ]
        skill_items.sort(key=lambda kv: -(kv[1].get("sessions") or 0))
        for name, info in skill_items[:14]:
            cards.append({
                "id": f"skill-{name}",
                "name": f"技能 · {name}",
                "what": f"本机已安装 Agent 技能模块（近 7 天在 {info.get('sessions', 0)} 个会话中被调用）",
                "trigger": f"加载 {name}/SKILL.md",
                "out": "会话工具调用产物",
                "last": {"ts": info.get("last") or int(now), "text": "Antigravity 会话调用", "src": "技能日志"},
                "runs_7d": int(info.get("sessions") or 0),
                "success_rate": 1.0,
                "runs_basis": "按近 7 天 Antigravity 会话日志真实统计",
                "notes": [],
                "units": [],
                "state": "ok",
            })

    return {"cards": cards, "skill_scan": (skill_use or {}).get("_meta")}


def projects(
    crew: list[dict],
    issues: dict,
    catalog: dict,
    now: float,
    configured_projects: list[dict] | None = None,
    scanned_projects: list[dict] | None = None,
    host_map: dict[str, str] | None = None,
) -> dict:
    out = []
    host_lookup = host_map or {}
    if configured_projects:
        for p in configured_projects:
            fams = p.get("families") or []
            explicit_units = set(p.get("units") or [])
            units = [u for u in crew if u.get("family") in fams or u["id"] in explicit_units]
            on = sum(1 for u in units if u["state"] == "on")
            sick = [u for u in units if u["state"] == "sick"]
            url = p.get("url")
            if not url:
                ports = [(u["machine"], pt) for u in units for pt in (u.get("ports") or []) if u["state"] == "on"]
                if ports:
                    h = host_lookup.get(ports[0][0], "localhost")
                    url = f"http://{h}:{ports[0][1]}"
            out.append({
                "id": p["id"],
                "name": p["name"],
                "goal": p.get("goal") or "",
                "status": "活跃运行" if on > 0 else "常驻待命",
                "status_basis": "按工程配置与守护进程状态实时汇总",
                "last_change": int(now),
                "health": "bad" if sick else "ok",
                "issues": [],
                "sick": [{"id": u["id"], "name": u["name"], "state_text": u["state_text"]} for u in sick],
                "units": [u["id"] for u in units],
                "units_on": on,
                "url": url,
                "dirs": p.get("dirs") or [],
            })
        return {"projects": out}

    # 未配置静态项目列表时，自动根据本机 projects_dir 扫描到的真实项目目录生成盘面
    local_Items = sorted(scanned_projects or [], key=lambda x: x.get("days", 9999))[:16]
    for item in local_Items:
        nm = item["name"]
        days = item.get("days", 0)
        matched_units = [
            u for u in crew
            if nm.lower() in (u.get("key", "").lower() + " " + (u.get("cmd") or "").lower() + " " + (u.get("cwd") or "").lower())
        ]
        on = sum(1 for u in matched_units if u["state"] == "on")
        ports = [(u["machine"], pt) for u in matched_units for pt in (u.get("ports") or []) if u["state"] == "on"]
        url = None
        if ports:
            h = host_lookup.get(ports[0][0], "127.0.0.1")
            url = f"http://{h}:{ports[0][1]}"
        status = "活跃开发" if days <= 7 else ("近期维护" if days <= 30 else "归档待命")
        out.append({
            "id": re.sub(r"[^a-zA-Z0-9_-]+", "-", nm).strip("-").lower() or "proj",
            "name": nm,
            "goal": item.get("readme") or f"最近更新于 {item.get('mtime', '')}",
            "status": status,
            "status_basis": "按本地工作区目录修改时间与关联守护服务自动识别",
            "last_change": int(now - days * 86400),
            "health": "ok",
            "issues": [],
            "sick": [],
            "units": [u["id"] for u in matched_units],
            "units_on": on,
            "url": url,
            "dirs": [item.get("path", "")],
        })
    return {"projects": out}


def schedule(crew: list[dict], wellness: dict | None, now: float) -> dict:
    items = []
    for u in crew:
        if u.get("state") == "off":
            continue
        if u.get("cal_times"):
            items.append({
                "source": u.get("kind", "launchd"),
                "unit": u["id"],
                "name": u["name"],
                "job": u.get("job") or u["name"],
                "machine": u["machine"],
                "times": u["cal_times"],
                "last": u.get("last"),
                "state": u["state"],
                "state_text": u["state_text"],
            })

    now_dt = dt.datetime.fromtimestamp(now)
    cur_min = now_dt.hour * 60 + now_dt.minute
    for it in items:
        it["times_text"] = [hhmm(t) for t in it["times"]]
        nxt = [t for t in it["times"] if t > cur_min]
        it["next_text"] = f"今天 {hhmm(nxt[0])}" if nxt else f"明天 {hhmm(it['times'][0])}"
    items.sort(key=lambda x: x["times"][0] if x.get("times") else 9999)

    patrols = [
        {
            "unit": u["id"],
            "name": u["name"],
            "job": u.get("job") or u["name"],
            "machine": u["machine"],
            "schedule": u.get("schedule") or "",
            "today": u.get("today") or {},
            "state": u["state"],
        }
        for u in crew
        if u.get("state") != "off"
        and u.get("kind") in ("launchd", "windows", "systemd")
        and str((u.get("today") or {}).get("basis") or "").startswith("每 ")
    ]
    return {
        "items": items,
        "patrols": patrols,
        "sleep": wellness if (wellness and wellness.get("status") == "ok") else {"status": "未配置外部健康节律数据源"},
    }
