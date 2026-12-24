"""把各台机器上挂的任务整理成「单位」名单：一个任务一个人，带身份卡要用的字段。

单位字段：
  id 唯一键 · machine 住在哪台机器 · kind 任务类型 · key 任务原名
  state on 在岗 / rest 休息（等下一班）/ sick 生病（报错、起不来）/ off 请假（停用、机器离线）
  state_text · schedule 上班时间 · today {n, basis} 今天出勤 · total {n, basis} 累计
  last {ts, text} 最近一次 · since 本次在岗起始 · log · cmd · ports · issue_key
"""
import datetime as dt
import json, re, time

WIN_RESULT = {0: "正常结束", 1: "报错（返回 1）", 267009: "正在运行", 267011: "还没跑过", 267014: "被系统中止",
              3221225786: "关机时被中断", 2147942402: "找不到要运行的程序", 2147946720: "被拒绝"}
WIN_SICK = {1, 2147942402, 2147946720}


def midnight(now):
    d = dt.datetime.fromtimestamp(now)
    return d.replace(hour=0, minute=0, second=0, microsecond=0).timestamp()


def every_text(sec):
    if sec % 3600 == 0:
        return f"每 {sec // 3600} 小时"
    if sec % 60 == 0:
        return f"每 {sec // 60} 分钟"
    return f"每 {sec} 秒"


def count_interval(sec, since, now):
    """今天按间隔应跑几次（从零点或本次开机起算）。"""
    start = max(midnight(now), since or 0)
    return int((now - start) // sec) if sec else 0


def count_cal(items, now):
    d = dt.datetime.fromtimestamp(now)
    wd = (d.weekday() + 1) % 7  # launchd: 0=周日
    n = 0
    for c in items or []:
        if c.get("Weekday") is not None and c["Weekday"] % 7 != wd:
            continue
        if c.get("Day") is not None and c["Day"] != d.day:
            continue
        h, m = c.get("Hour"), c.get("Minute") or 0
        if h is None:
            n += sum(1 for hh in range(24) if (hh, m) <= (d.hour, d.minute))
        elif (h, m) <= (d.hour, d.minute):
            n += 1
    return n


def cal_today(items, now):
    d = dt.datetime.fromtimestamp(now)
    wd = (d.weekday() + 1) % 7
    out = []
    for c in items or []:
        if c.get("Weekday") is not None and c["Weekday"] % 7 != wd:
            continue
        if c.get("Day") is not None and c["Day"] != d.day:
            continue
        m = c.get("Minute") or 0
        out += [h * 60 + m for h in range(24)] if c.get("Hour") is None else [c["Hour"] * 60 + m]
    return sorted(set(out))


# ── launchd（两台 Mac + M6）────────────────────────────────────────────
def from_launchd(host, items, issues, now):
    out = []
    for x in items or []:
        label = x["label"]
        is_managed = bool(x.get("managed", False))
        u = {"id": f"{host}:{label}", "machine": host, "kind": "launchd", "key": label, "schedule": x.get("schedule") or "",
             "log": x.get("log"), "cmd": x.get("cmd"), "ports": x.get("ports") or [],
             "managed": is_managed,
             "issue_key": f"launchd:{host}:{label}" if is_managed else ""}
        runs, lx = x.get("runs"), x.get("last_exit")
        exit_ = x.get("exit")
        lm = x.get("log_mtime")
        if x.get("disabled") and not x.get("pid"):
            u["state"], u["state_text"] = "off", "已停用（主动关掉的）"
        elif x.get("pid"):
            u["state"], u["since"] = "on", x.get("started")
            u["state_text"] = "在岗"
        elif not is_managed:
            # 无关第三方 LaunchAgents 的历史非 0 退出码不置顶标红吓人，详情里仍如实保留最后退出码
            if x.get("interval") or x.get("cal"):
                u["state"], u["state_text"] = "rest", "等下一班"
            else:
                u["state"], u["state_text"] = "off", "第三方后台项（当前未运行）"
        elif exit_ == 78:
            u["state"], u["state_text"] = "sick", "起不来（launchd 配置错误 78）"
        elif exit_ not in (None, 0, -15, -9):
            u["state"], u["state_text"] = "sick", f"上一班报错退出（{exit_}）"
        elif x.get("keepalive"):
            u["state"], u["state_text"] = "sick", "常驻岗位但没在运行"
        elif x.get("schedule") in ("手动", ""):
            u["state"], u["state_text"] = "off", "手动任务，没人叫就不上班"
        else:
            u["state"], u["state_text"] = "rest", "等下一班"
        if x.get("keepalive"):
            u["today"] = {"n": None, "basis": "常驻，全天在岗"}
        elif x.get("interval"):
            u["today"] = {"n": count_interval(x["interval"], None, now), "basis": f"{every_text(x['interval'])}，按排班推算"}
        elif x.get("cal"):
            u["today"] = {"n": count_cal(x["cal"], now), "basis": "按排班时间"}
            u["cal_times"] = cal_today(x["cal"], now)
        else:
            u["today"] = {"n": None, "basis": x.get("schedule") or ""}
        if runs is not None:
            u["total"] = {"n": runs, "basis": "这台机器开机以来 launchd 拉起的次数"}
        if lm:
            res = "正常" if (lx in (0, None) and exit_ in (0, None, -15, -9)) else f"退出码 {lx if lx is not None else exit_}"
            u["last"] = {"ts": lm, "text": f"最后写日志 · {res}"}
        out.append(u)
    return out


# ── Windows 计划任务（5090 / 3090）──────────────────────────────────────
def win_trigger(trig, now):
    """返回 (上班时间文字, 间隔秒, 今天次数)。"""
    texts, iv = [], None
    for t in (trig or "").split(";"):
        if not t:
            continue
        cls, start, rep, days = (t.split("|") + ["", "", "", ""])[:4]
        if "Logon" in cls:
            texts.append("登录时")
        elif "Boot" in cls:
            texts.append("开机时")
        elif "Daily" in cls:
            texts.append(f"每天 {start[11:16]}" if start else "每天")
        elif "Time" in cls:
            m = re.match(r"P(?:T(?:(\d+)H)?(?:(\d+)M)?)?", rep or "")
            if rep and m and (m.group(1) or m.group(2)):
                iv = int(m.group(1) or 0) * 3600 + int(m.group(2) or 0) * 60
                texts.append(every_text(iv))
            else:
                texts.append(f"一次性 {start[:10]}" if start else "一次性")
        else:
            texts.append(cls.replace("MSFT_Task", "").replace("Trigger", ""))
    return "、".join(dict.fromkeys(texts)) or "手动", iv


def from_windows(mid, raw, catalog, now):
    if not raw:
        return []
    procs = raw.get("procs") or []
    listen = {x["port"]: x["pid"] for x in raw.get("listen") or []}
    out = []
    for t in raw.get("tasks") or []:
        name = t["name"]
        key = re.sub(r"_[0-9a-f]{16,}$", "", name)
        cat = catalog.get(f"{mid}:{key}", {})
        sched, iv = win_trigger(t.get("trig"), now)
        res = t.get("result")
        cmd = t.get("cmd") or ""
        u = {"id": f"{mid}:{key}", "machine": mid, "kind": "windows", "key": name, "schedule": sched, "cmd": cmd,
             "ports": [], "issue_key": None}
        # 任务本身跑完了，但它拉起的常驻进程还在 = 在岗
        alive = None
        hint = cat.get("alive") or {}
        port = hint.get("port")
        for p in procs:
            pc = (p.get("cmd") or "")
            if hint.get("proc") and hint["proc"].lower() in pc.lower():
                alive = p
        if port and port in listen:
            alive = alive or {"start": None}
            u["ports"] = [port]
        if t.get("state") == "Running" or alive:
            u["state"], u["state_text"] = "on", "在岗"
            if alive and alive.get("start"):
                u["since"] = int(dt.datetime.fromisoformat(alive["start"]).timestamp())
        elif t.get("state") == "Disabled":
            u["state"], u["state_text"] = "off", "停用"
        elif res in WIN_SICK:
            u["state"], u["state_text"] = "sick", f"上一班{WIN_RESULT.get(res)}"
        elif sched.startswith("一次性"):
            u["state"], u["state_text"] = "off", "一次性任务，干完退场了"
        elif iv:
            u["state"], u["state_text"] = "rest", "等下一班"
        elif hint:
            u["state"], u["state_text"] = "sick", "该常驻的进程没在跑"
        else:
            u["state"], u["state_text"] = "rest", "登录或开机时才上班"
        u["today"] = {"n": count_interval(iv, None, now), "basis": f"{every_text(iv)}，按排班推算"} if iv else {"n": None, "basis": sched}
        if t.get("last"):
            u["last"] = {"ts": int(dt.datetime.fromisoformat(t["last"]).timestamp()), "text": WIN_RESULT.get(res, f"返回 {res}")}
        out.append(u)
    return out


# ── 群晖任务计划 ────────────────────────────────────────────────────────
CRON_RE = re.compile(r"^(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+\S+\s+/usr/syno/bin/synoschedtask --run id=(\d+)")


def cron_field(f, lo, hi):
    if f == "*":
        return list(range(lo, hi + 1))
    vals = []
    for part in f.split(","):
        if "/" in part:
            base, step = part.split("/")
            a = lo if base == "*" else int(base)
            vals += list(range(a, hi + 1, int(step)))
        elif "-" in part:
            a, b = part.split("-")
            vals += list(range(int(a), int(b) + 1))
        else:
            vals.append(int(part))
    return vals


def cron_text_count(fields, now):
    mi, hr, dom, mon, dow = fields
    d = dt.datetime.fromtimestamp(now)
    mins, hrs = cron_field(mi, 0, 59), cron_field(hr, 0, 23)
    doms, dows = cron_field(dom, 1, 31), [x % 7 for x in cron_field(dow, 0, 7)]
    wd = (d.weekday() + 1) % 7
    today = (dom == "*" or d.day in doms) and (dow == "*" or wd in dows) and (mon == "*" or d.month in cron_field(mon, 1, 12))
    n = sum(1 for h in hrs for m in mins if (h, m) <= (d.hour, d.minute)) if today else 0
    if len(hrs) == 24 and len(mins) == 1:
        t = f"每小时 :{mins[0]:02d}"
    else:
        t = "、".join(f"{h:02d}:{m:02d}" for h in hrs[:3] for m in mins[:1]) + (" 等" if len(hrs) > 3 else "")
    if dow != "*":
        t = "每周" + "".join("日一二三四五六"[x] for x in sorted(set(dows))) + " " + t
    elif dom != "*":
        t = f"每月 {dom} 日（{mon} 月）" + t if mon != "*" else f"每月 {dom} 日 " + t
    else:
        t = "每天 " + t
    return t, n


def parse_synology(text):
    tasks, cron = {}, {}
    if not text:
        return None
    part, cur = "task", None
    for line in text.splitlines():
        if line.startswith("@@ "):
            cur = line[3:].split(".")[0]
            tasks[cur] = {}
            continue
        if line.startswith("@@CRON"):
            part = "cron"
            continue
        if part == "task" and cur and "=" in line:
            k, v = line.split("=", 1)
            tasks[cur][k.strip()] = v.strip()
        elif part == "cron":
            m = CRON_RE.match(line.strip())
            if m:
                cron[m.group(6)] = m.groups()[:5]
    return {"tasks": tasks, "cron": cron}


def from_synology(raw, now):
    if not raw:
        return []
    out = []
    for tid, t in sorted(raw["tasks"].items(), key=lambda kv: int(kv[0])):
        name = t.get("name") or f"任务 {tid}"
        try:
            script = json.loads(t.get("app args") or "{}").get("script", "")
        except ValueError:
            script = ""
        u = {"id": f"synology:{name}", "machine": "synology", "kind": "synology", "key": name, "cmd": (script or t.get("app", ""))[:300],
             "ports": [], "issue_key": None}
        c = raw["cron"].get(tid)
        if c:
            u["schedule"], n = cron_text_count(c, now)
            import zones
            cron_fn = getattr(zones, "cron_times_today", None)
            ts = cron_fn(" ".join(c), now) if callable(cron_fn) else []
            if 0 < len(ts) <= 6:
                u["cal_times"] = ts
            u["today"] = {"n": n, "basis": "按群晖任务计划的排班"}
        else:
            u["schedule"], u["today"] = "不在排班里", {"n": None, "basis": ""}
        if t.get("state") != "enabled":
            u["state"], u["state_text"] = "off", "在群晖里停用了"
        else:
            u["state"], u["state_text"] = "rest", "等下一班（群晖不对外报运行结果）"
        out.append(u)
    return out


# ── 飞牛：自建 systemd 定时器 + Docker 容器 ─────────────────────────────
def parse_fnos(text):
    if not text:
        return None
    timers, conts, cur = {}, {}, None
    for line in text.splitlines():
        if line.startswith("@@T "):
            cur = timers.setdefault(line[4:].strip(), {})
        elif line.startswith("@@C"):
            cur = None
        elif cur is not None and "=" in line:
            k, v = line.split("=", 1)
            if k == "ExecStart":
                m = re.search(r"path=(\S+)", v)
                v = m.group(1) if m else v
            cur[k] = (cur.get(k, "") + " " + v).strip()
        else:
            m = re.match(r"\s*(\d+)\s+(\w{3} \w{3}\s+\d+ [\d:]+ \d{4})\s+\S*docker-([0-9a-f]{12})\S*\s+(.*)", line)
            if m and m.group(3) not in conts:
                conts[m.group(3)] = {"start": m.group(2), "cmd": m.group(4)}
    return {"timers": timers, "containers": conts}


def usec_ts(s):
    """systemd 的时间串（Fri 2026-11-13 16:20:02 CST）→ 时间戳。"""
    m = re.search(r"(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2})", s or "")
    return int(time.mktime(time.strptime(m.group(1), "%Y-%m-%d %H:%M:%S"))) if m else None


def from_fnos(raw, now):
    if not raw:
        return []
    out = []
    for name, t in raw["timers"].items():
        iv = None
        m = re.search(r"OnUnitActiveUSec=(\d+)min", t.get("TimersMonotonic", "")) or re.search(r"OnUnitActiveSec=(\d+)min", t.get("TimersMonotonic", ""))
        if m:
            iv = int(m.group(1)) * 60
        u = {"id": f"fnos:{name}", "machine": "fnos", "kind": "systemd", "key": name + ".timer", "cmd": t.get("ExecStart", "")[:300],
             "ports": [], "issue_key": None, "schedule": every_text(iv) if iv else "定时器"}
        u["today"] = {"n": count_interval(iv, None, now), "basis": f"{every_text(iv)}，按排班推算"} if iv else {"n": None, "basis": ""}
        last = usec_ts(t.get("LastTriggerUSec"))
        ok = t.get("Result") == "success"
        if last:
            u["last"] = {"ts": last, "text": "正常" if ok else f"结果 {t.get('Result')}"}
        u["state"], u["state_text"] = ("rest", "等下一班") if ok else ("sick", f"上一班没成功（{t.get('Result')}）")
        if t.get("ActiveState") == "inactive" and t.get("UnitFileState") == "disabled":
            u["state"], u["state_text"] = "off", "定时器停用"
        out.append(u)
    for cid, c in raw["containers"].items():
        nm = c["cmd"].split()[0].strip("/").split("/")[0] or cid
        u = {"id": f"fnos:docker:{nm}", "machine": "fnos", "kind": "docker", "key": f"容器 {cid}", "cmd": c["cmd"][:300],
             "ports": [], "issue_key": None, "schedule": "常驻（Docker 容器）", "state": "on", "state_text": "在岗",
             "today": {"n": None, "basis": "常驻，全天在岗"}}
        try:
            u["since"] = int(time.mktime(time.strptime(c["start"], "%a %b %d %H:%M:%S %Y")))
        except ValueError:
            pass
        out.append(u)
    return out
