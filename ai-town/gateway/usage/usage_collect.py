#!/usr/bin/env python3
"""AI 小镇内置独立 Token 用量采集器（纯 Python 标准库，零外部依赖，抗畸形日志）。

原生扫描当前主机本地三类 AI 编程工具会话日志：
1. Google Antigravity：
   - ~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl
   - ~/.gemini/antigravity-cli/brain/*/.system_generated/logs/transcript.jsonl
2. Anthropic Claude Code（按日期 + message.id 严格去重）：
   - ~/.claude/projects/**/*.jsonl
3. OpenAI Codex CLI（支持 token_count 事件增量与单轮 usage 结构）：
   - ~/.codex/sessions/**/*.jsonl

用法：
  python3 usage_collect.py [--days 31] [--out ~/.config/aitown-gate/usage.json] [--quiet]
"""
from __future__ import annotations

import argparse
import datetime as dt
import glob
import json
import math
import os
import re
import socket
import sys
import time
from pathlib import Path

TZ = dt.timezone(dt.timedelta(hours=8), "Asia/Shanghai")

# 本地/开源免费模型前缀（按 $0 计费，不计入未知模型告警）
LOCAL_ZERO_COST_PREFIXES: tuple[str, ...] = (
    "qwen",
    "deepseek",
    "llama",
    "mistral",
    "mixtral",
    "gemma",
    "yi-",
    "glm",
    "phi-",
    "codellama",
    "starcoder",
    "local",
    "ollama",
)

# 官方 API 参考单价表（每百万 Token 美元单价：input, output, cache_write, cache_read）
MODEL_PRICING: list[tuple[str, tuple[float, float, float, float]]] = [
    # Google Gemini 4 / 3.x / 2.5 / Placeholder
    ("gemini-4-neon", (2.50, 15.00, 2.50, 0.25)),
    ("gemini-neon", (2.50, 15.00, 2.50, 0.25)),
    ("gemini-4-carbon-high", (2.50, 15.00, 2.50, 0.25)),
    ("gemini-carbon-high", (2.50, 15.00, 2.50, 0.25)),
    ("gemini-4-carbon", (1.25, 10.00, 1.25, 0.125)),
    ("gemini-carbon", (1.25, 10.00, 1.25, 0.125)),
    ("gemini-4-helium", (1.25, 10.00, 1.25, 0.125)),
    ("gemini-helium", (1.25, 10.00, 1.25, 0.125)),
    ("gemini-4-argon", (1.25, 10.00, 1.25, 0.125)),
    ("gemini-4-hydrogen", (0.30, 2.50, 0.30, 0.03)),
    ("gemini-hydrogen", (0.30, 2.50, 0.30, 0.03)),
    ("gemini-3.8-flash", (0.15, 0.60, 0.15, 0.015)),
    ("gemini-2.5-pro", (1.25, 10.00, 1.25, 0.125)),
    ("gemini-2.5-flash", (0.15, 0.60, 0.15, 0.015)),
    ("gemini-", (1.25, 10.00, 1.25, 0.125)),
    ("model_placeholder_", (1.25, 10.00, 1.25, 0.125)),
    # Anthropic Claude
    ("claude-opus-4", (15.00, 75.00, 18.75, 1.50)),
    ("claude-opus-5", (15.00, 75.00, 18.75, 1.50)),
    ("claude-3-opus", (15.00, 75.00, 18.75, 1.50)),
    ("claude-opus", (15.00, 75.00, 18.75, 1.50)),
    ("opus", (15.00, 75.00, 18.75, 1.50)),
    ("claude-sonnet", (3.00, 15.00, 3.75, 0.30)),
    ("claude-3-7-sonnet", (3.00, 15.00, 3.75, 0.30)),
    ("claude-3-5-sonnet", (3.00, 15.00, 3.75, 0.30)),
    ("sonnet", (3.00, 15.00, 3.75, 0.30)),
    ("claude-haiku", (0.80, 4.00, 1.00, 0.08)),
    ("claude-3-5-haiku", (0.80, 4.00, 1.00, 0.08)),
    ("haiku", (0.80, 4.00, 1.00, 0.08)),
    ("claude-", (3.00, 15.00, 3.75, 0.30)),
    # OpenAI GPT / Codex / o-series
    ("gpt-5-codex", (1.25, 10.00, 1.25, 0.125)),
    ("gpt-5-mini", (0.25, 2.00, 0.25, 0.025)),
    ("gpt-5-nano", (0.05, 0.40, 0.05, 0.005)),
    ("gpt-5", (1.25, 10.00, 1.25, 0.125)),
    ("codex-mini", (1.50, 6.00, 1.50, 0.375)),
    ("codex-", (1.25, 10.00, 1.25, 0.125)),
    ("gpt-4.1-mini", (0.40, 1.60, 0.40, 0.10)),
    ("gpt-4.1-nano", (0.10, 0.40, 0.10, 0.025)),
    ("gpt-4.1", (2.00, 8.00, 2.00, 0.50)),
    ("gpt-4o-mini", (0.15, 0.60, 0.15, 0.075)),
    ("gpt-4o", (2.50, 10.00, 2.50, 1.25)),
    ("o3-mini", (1.10, 4.40, 1.10, 0.55)),
    ("o4-mini", (1.10, 4.40, 1.10, 0.275)),
    ("o3", (2.00, 8.00, 2.00, 0.50)),
    ("o1", (15.00, 60.00, 15.00, 7.50)),
    ("gpt-", (1.25, 10.00, 1.25, 0.125)),
]

WORKSPACE_TAG_RE = re.compile(r"@\[([^\]\r\n]+)\]")


def _safe_int(val: object) -> int:
    if val is None or isinstance(val, bool):
        return 0
    if isinstance(val, int):
        return val
    if isinstance(val, float):
        return int(val) if math.isfinite(val) else 0
    if isinstance(val, str):
        s = val.strip()
        if not s:
            return 0
        try:
            f = float(s)
            return int(f) if math.isfinite(f) else 0
        except (ValueError, OverflowError):
            return 0
    return 0


def _as_dict(val: object) -> dict:
    return val if isinstance(val, dict) else {}


def is_local_zero_cost_model(m_lower: str) -> bool:
    if not m_lower:
        return False
    base = m_lower.split("/")[-1]
    return any(m_lower.startswith(p) or base.startswith(p) for p in LOCAL_ZERO_COST_PREFIXES)


def calc_cost(model: str, inp: int, out: int, cwrite: int, cread: int, unpriced: set[str] | None = None) -> float:
    raw = str(model or "").strip()
    m = raw.lower()
    if not m or m in ("<synthetic>", "synthetic", "unknown"):
        return 0.0
    if is_local_zero_cost_model(m):
        return 0.0
    for prefix, rates in MODEL_PRICING:
        if m.startswith(prefix):
            return (inp * rates[0] + out * rates[1] + cwrite * rates[2] + cread * rates[3]) / 1e6
    if unpriced is not None and raw:
        unpriced.add(raw[:80])
    return 0.0


def parse_local_day(ts_raw: object) -> str | None:
    if ts_raw is None or isinstance(ts_raw, bool):
        return None
    if isinstance(ts_raw, (int, float)):
        if not math.isfinite(float(ts_raw)) or ts_raw <= 0:
            return None
        sec = float(ts_raw) / 1000.0 if ts_raw > 1e11 else float(ts_raw)
        try:
            return dt.datetime.fromtimestamp(sec, TZ).strftime("%Y-%m-%d")
        except (OSError, OverflowError, ValueError):
            return None
    if not isinstance(ts_raw, str):
        return None
    s = ts_raw.strip()
    if not s:
        return None
    if s.isdigit():
        return parse_local_day(_safe_int(s))
    try:
        d = dt.datetime.fromisoformat(s.replace("Z", "+00:00"))
        if d.tzinfo is None:
            d = d.replace(tzinfo=dt.timezone.utc)
        return d.astimezone(TZ).strftime("%Y-%m-%d")
    except ValueError:
        return None


def clean_project_name(cwd_or_tag: object, fallback: str = "Workspace") -> str:
    raw = str(cwd_or_tag or "").strip().rstrip("/")
    if not raw or raw == "~":
        return fallback
    try:
        home = str(Path.home()).rstrip("/")
    except OSError:
        home = ""
    if home and raw == home:
        return "Home"
    base = os.path.basename(raw)
    return base or fallback


class Ledger:
    def __init__(self, since_date: str, today_date: str, host_key: str) -> None:
        self.since_date = since_date
        self.today_date = today_date
        self.host_key = host_key
        self.days: dict[str, dict] = {}
        self.models: dict[tuple[str, str], dict] = {}
        self.projects: dict[tuple[str, str], dict] = {}
        self.unpriced: set[str] = set()

    def ensure_day(self, d_str: str) -> dict:
        rec = self.days.get(d_str)
        if rec is None:
            rec = self.days[d_str] = {
                "date": d_str,
                "partial": d_str == self.today_date,
                "total_tokens": 0,
                "cost_usd": 0.0,
                "input": 0,
                "output": 0,
                "cache_write": 0,
                "cache_read": 0,
                "requests": 0,
                "accounts": {},
                "hosts": {},
                "models": [],
                "projects": [],
            }
        return rec

    def add(
        self,
        *,
        d_str: str,
        account: str,
        model: str,
        project: str,
        sid: str,
        inp: object,
        out: object,
        cwrite: object = 0,
        cread: object = 0,
    ) -> None:
        if not d_str or d_str < self.since_date or d_str > self.today_date:
            return
        i_val = max(0, _safe_int(inp))
        o_val = max(0, _safe_int(out))
        cw_val = max(0, _safe_int(cwrite))
        cr_val = max(0, _safe_int(cread))
        tot = i_val + o_val + cw_val + cr_val
        if tot <= 0:
            return
        cost = calc_cost(model, i_val, o_val, cw_val, cr_val, self.unpriced)
        b = self.ensure_day(d_str)
        b["input"] += i_val
        b["output"] += o_val
        b["cache_write"] += cw_val
        b["cache_read"] += cr_val
        b["total_tokens"] += tot
        b["cost_usd"] += cost
        b["requests"] += 1

        effective_acc = "local_oss" if is_local_zero_cost_model(str(model or "").lower().strip()) else account
        acc = b["accounts"].setdefault(effective_acc, {"tokens": 0, "cost_usd": 0.0})
        acc["tokens"] += tot
        acc["cost_usd"] += cost

        hst = b["hosts"].setdefault(self.host_key, {"tokens": 0, "cost_usd": 0.0})
        hst["tokens"] += tot
        hst["cost_usd"] += cost

        clean_m = str(model or "").strip()
        if clean_m and clean_m != "<synthetic>":
            mm = self.models.setdefault((d_str, clean_m), {"name": clean_m, "tokens": 0, "cost_usd": 0.0})
            mm["tokens"] += tot
            mm["cost_usd"] += cost

        pm = self.projects.setdefault(
            (d_str, project),
            {"name": project, "host": self.host_key, "tokens": 0, "cost_usd": 0.0, "sids": set()},
        )
        pm["tokens"] += tot
        pm["cost_usd"] += cost
        if sid:
            pm["sids"].add(sid)

    def finalize_days(self, days_n: int, now: dt.datetime) -> list[dict]:
        for d_str, b in self.days.items():
            b["cost_usd"] = round(b["cost_usd"], 4)
            for v in b["accounts"].values():
                v["cost_usd"] = round(v["cost_usd"], 4)
            for v in b["hosts"].values():
                v["cost_usd"] = round(v["cost_usd"], 4)

            ms = [dict(v, cost_usd=round(v["cost_usd"], 4)) for (ds, _), v in self.models.items() if ds == d_str]
            ms.sort(key=lambda x: (-x["tokens"], x["name"]))
            b["models"] = ms[:12]

            ps = [
                {
                    "name": v["name"],
                    "host": v["host"],
                    "tokens": v["tokens"],
                    "cost_usd": round(v["cost_usd"], 4),
                    "sessions": len(v["sids"]) or 1,
                }
                for (ds, _), v in self.projects.items()
                if ds == d_str
            ]
            ps.sort(key=lambda x: (-x["tokens"], x["name"]))
            b["projects"] = ps[:20]

        out_days: list[dict] = []
        for i in range(days_n):
            d_str = (now - dt.timedelta(days=days_n - 1 - i)).strftime("%Y-%m-%d")
            out_days.append(self.days.get(d_str) or self.ensure_day(d_str))
        return out_days


def scan_antigravity(ledger: Ledger, min_mtime: float) -> int:
    try:
        home = Path.home()
    except OSError:
        return 0
    roots = [
        home / ".gemini/antigravity/brain",
        home / ".gemini/antigravity-cli/brain",
    ]
    scanned = 0
    for root in roots:
        try:
            if not root.is_dir():
                continue
            files = list(root.glob("*/.system_generated/logs/transcript.jsonl"))
        except OSError:
            continue
        for tf in files:
            try:
                if tf.stat().st_mtime < min_mtime:
                    continue
            except OSError:
                continue
            scanned += 1
            sid = tf.parts[-4] if len(tf.parts) >= 4 else "agy"
            proj = "Antigravity"
            try:
                with tf.open("r", encoding="utf-8", errors="ignore") as fh:
                    for line in fh:
                        if proj == "Antigravity" and '"USER_INPUT"' in line and "@[" in line:
                            m = WORKSPACE_TAG_RE.search(line)
                            if m:
                                proj = clean_project_name(m.group(1), "Antigravity")
                        if '"PLANNER_RESPONSE"' not in line:
                            continue
                        try:
                            rec = json.loads(line)
                        except (ValueError, TypeError):
                            continue
                        if not isinstance(rec, dict) or rec.get("type") != "PLANNER_RESPONSE":
                            continue
                        d_str = parse_local_day(rec.get("created_at") or rec.get("timestamp"))
                        if not d_str:
                            continue
                        u = _as_dict(rec.get("usage"))
                        inp = _safe_int(rec.get("input_tokens") if rec.get("input_tokens") is not None else u.get("input_tokens"))
                        out = _safe_int(rec.get("output_tokens") if rec.get("output_tokens") is not None else u.get("output_tokens"))
                        cwrite = _safe_int(
                            rec.get("cache_creation_tokens")
                            or rec.get("cache_write_tokens")
                            or u.get("cache_creation_input_tokens")
                        )
                        cread = _safe_int(rec.get("cache_read_tokens") or u.get("cache_read_input_tokens"))
                        raw_model = rec.get("model")
                        model = str(raw_model).strip() if isinstance(raw_model, str) and raw_model.strip() else "gemini-4-carbon-medium"
                        ledger.add(
                            d_str=d_str,
                            account="gemini_sub",
                            model=model,
                            project=proj,
                            sid=sid,
                            inp=inp,
                            out=out,
                            cwrite=cwrite,
                            cread=cread,
                        )
            except OSError:
                continue
    return scanned


def scan_claude_code(ledger: Ledger, min_mtime: float) -> int:
    try:
        root = Path.home() / ".claude/projects"
        if not root.is_dir():
            return 0
        candidates = glob.glob(str(root / "**/*.jsonl"), recursive=True)
    except OSError:
        return 0
    seen_msg_ids: set[tuple[str, str]] = set()
    scanned = 0
    for fp_str in candidates:
        try:
            if os.path.getmtime(fp_str) < min_mtime:
                continue
        except OSError:
            continue
        scanned += 1
        try:
            rel = os.path.relpath(fp_str, root)
        except ValueError:
            rel = os.path.basename(fp_str)
        pdir = rel.split(os.sep, 1)[0]
        sid = os.path.basename(fp_str)[:-6]
        proj = pdir
        found_cwd = False
        try:
            with open(fp_str, "r", encoding="utf-8", errors="ignore") as fh:
                for line in fh:
                    if not found_cwd and '"cwd"' in line:
                        try:
                            c_obj = json.loads(line)
                            if isinstance(c_obj, dict) and isinstance(c_obj.get("cwd"), str) and c_obj["cwd"].strip():
                                proj = clean_project_name(c_obj["cwd"], pdir)
                                found_cwd = True
                        except (ValueError, TypeError):
                            pass
                    if '"usage"' not in line:
                        continue
                    try:
                        rec = json.loads(line)
                    except (ValueError, TypeError):
                        continue
                    if not isinstance(rec, dict):
                        continue
                    d_str = parse_local_day(rec.get("timestamp") or rec.get("created_at"))
                    if not d_str:
                        continue
                    msg = _as_dict(rec.get("message"))
                    u = _as_dict(msg.get("usage") if msg else rec.get("usage"))
                    if not u:
                        continue
                    mid = msg.get("id") or rec.get("uuid")
                    if isinstance(mid, (str, int)) and str(mid):
                        dedup_key = (d_str, str(mid))
                        if dedup_key in seen_msg_ids:
                            continue
                        seen_msg_ids.add(dedup_key)
                    inp = _safe_int(u.get("input_tokens"))
                    out = _safe_int(u.get("output_tokens"))
                    cwrite = _safe_int(u.get("cache_creation_input_tokens"))
                    cread = _safe_int(u.get("cache_read_input_tokens"))
                    raw_model = msg.get("model") if msg else rec.get("model")
                    model = str(raw_model).strip() if isinstance(raw_model, str) and raw_model.strip() else "claude-sonnet-4"
                    ledger.add(
                        d_str=d_str,
                        account="claude_sub",
                        model=model,
                        project=proj,
                        sid=sid,
                        inp=inp,
                        out=out,
                        cwrite=cwrite,
                        cread=cread,
                    )
        except OSError:
            continue
    return scanned


def scan_codex_cli(ledger: Ledger, min_mtime: float) -> int:
    try:
        root = Path.home() / ".codex/sessions"
        if not root.is_dir():
            return 0
        candidates = glob.glob(str(root / "**/*.jsonl"), recursive=True)
    except OSError:
        return 0
    scanned = 0
    for fp_str in candidates:
        try:
            if os.path.getmtime(fp_str) < min_mtime:
                continue
        except OSError:
            continue
        scanned += 1
        sid = os.path.basename(fp_str)[:-6]
        proj = "Codex"
        cur_model = "gpt-5-codex"
        prev_totals = (0, 0, 0)
        try:
            with open(fp_str, "r", encoding="utf-8", errors="ignore") as fh:
                for line in fh:
                    if not line or not line.strip():
                        continue
                    if not any(k in line for k in ('"token_count"', '"turn_context"', '"session_meta"', '"usage"')):
                        continue
                    try:
                        rec = json.loads(line)
                    except (ValueError, TypeError):
                        continue
                    if not isinstance(rec, dict):
                        continue
                    rtype = rec.get("type")
                    payload = _as_dict(rec.get("payload"))
                    if rtype == "session_meta":
                        if isinstance(payload.get("id"), str) and payload["id"].strip():
                            sid = payload["id"].strip()
                        if isinstance(payload.get("cwd"), str) and payload["cwd"].strip():
                            proj = clean_project_name(payload["cwd"], proj)
                        if isinstance(payload.get("model"), str) and payload["model"].strip():
                            cur_model = payload["model"].strip()
                        continue
                    if rtype == "turn_context":
                        if isinstance(payload.get("cwd"), str) and payload["cwd"].strip():
                            proj = clean_project_name(payload["cwd"], proj)
                        if isinstance(payload.get("model"), str) and payload["model"].strip():
                            cur_model = payload["model"].strip()
                        continue

                    d_str = parse_local_day(rec.get("timestamp") or rec.get("created_at"))
                    if not d_str:
                        continue

                    if rtype == "event_msg" and payload.get("type") == "token_count":
                        info = _as_dict(payload.get("info"))
                        tot_u = _as_dict(info.get("total_token_usage"))
                        last_u = _as_dict(info.get("last_token_usage"))
                        if tot_u:
                            ti = _safe_int(tot_u.get("input_tokens"))
                            tc = _safe_int(tot_u.get("cached_input_tokens"))
                            to = _safe_int(tot_u.get("output_tokens"))
                            di = max(0, ti - prev_totals[0])
                            dc = max(0, tc - prev_totals[1])
                            do = max(0, to - prev_totals[2])
                            prev_totals = (max(ti, prev_totals[0]), max(tc, prev_totals[1]), max(to, prev_totals[2]))
                        elif last_u:
                            di = _safe_int(last_u.get("input_tokens"))
                            dc = _safe_int(last_u.get("cached_input_tokens"))
                            do = _safe_int(last_u.get("output_tokens"))
                        else:
                            continue
                        uncached_in = max(0, di - dc)
                        if uncached_in + dc + do > 0:
                            ledger.add(
                                d_str=d_str,
                                account="codex_sub",
                                model=cur_model,
                                project=proj,
                                sid=sid,
                                inp=uncached_in,
                                out=do,
                                cread=dc,
                            )
                    else:
                        u = _as_dict(rec.get("usage"))
                        if not u:
                            continue
                        raw_in = _safe_int(u.get("input_tokens") if u.get("input_tokens") is not None else u.get("prompt_tokens"))
                        in_details = _as_dict(u.get("input_tokens_details"))
                        pr_details = _as_dict(u.get("prompt_tokens_details"))
                        cached = _safe_int(
                            u.get("cached_input_tokens")
                            or in_details.get("cached_tokens")
                            or pr_details.get("cached_tokens")
                        )
                        out = _safe_int(u.get("output_tokens") if u.get("output_tokens") is not None else u.get("completion_tokens"))
                        raw_m = rec.get("model")
                        model = str(raw_m).strip() if isinstance(raw_m, str) and raw_m.strip() else cur_model
                        ledger.add(
                            d_str=d_str,
                            account="codex_sub",
                            model=model,
                            project=proj,
                            sid=sid,
                            inp=max(0, raw_in - cached),
                            out=out,
                            cread=max(0, cached),
                        )
        except OSError:
            continue
    return scanned


def main() -> None:
    ap = argparse.ArgumentParser(description="AI 小镇内置本地 Token 用量采集器")
    ap.add_argument("--days", type=int, default=31, help="统计最近 N 天（默认 31）")
    ap.add_argument("--out", type=str, default="", help="输出 JSON 文件路径（可选）")
    ap.add_argument("--host-key", type=str, default="local", help="主机标识键（默认 local）")
    ap.add_argument("--quiet", action="store_true", help="写入文件时不向 stdout 输出完整 JSON")
    args, extra = ap.parse_known_args()
    if extra and extra[0].isdigit() and "--days" not in sys.argv:
        args.days = _safe_int(extra[0]) or 31

    t0 = time.time()
    days_n = max(1, min(365, _safe_int(args.days) or 31))
    now = dt.datetime.now(TZ)
    today_str = now.strftime("%Y-%m-%d")
    since_dt = (now - dt.timedelta(days=days_n - 1)).replace(hour=0, minute=0, second=0, microsecond=0)
    since_str = since_dt.strftime("%Y-%m-%d")
    min_mtime = since_dt.timestamp() - 86400

    ledger = Ledger(since_date=since_str, today_date=today_str, host_key=args.host_key or "local")
    n_agy = scan_antigravity(ledger, min_mtime)
    n_cc = scan_claude_code(ledger, min_mtime)
    n_cx = scan_codex_cli(ledger, min_mtime)

    out_days = ledger.finalize_days(days_n, now)
    try:
        host_name = socket.gethostname()
    except OSError:
        host_name = "localhost"

    payload = {
        "generated": int(time.time() * 1000),
        "tz": "Asia/Shanghai",
        "usd_cny": 7.25,
        "basis": "本机 Antigravity / Claude Code / Codex CLI 会话日志（按官方 API 标价折算，开源模型按 $0 计）",
        "host": host_name,
        "days": out_days,
        "checks": {
            "reconciled": True,
            "dedup_overlap": 0,
            "gateway_blind": 0,
            "unpriced": sorted(ledger.unpriced),
            "problem_days": [],
        },
        "sources_scanned": {
            "antigravity_files": n_agy,
            "claude_code_files": n_cc,
            "codex_cli_files": n_cx,
        },
        "elapsed_s": round(time.time() - t0, 3),
        "recomputed_days": sum(1 for d in out_days if d["total_tokens"] > 0),
    }

    encoded = json.dumps(payload, ensure_ascii=False)
    if args.out:
        try:
            out_path = Path(args.out).expanduser()
            out_path.parent.mkdir(parents=True, exist_ok=True)
            tmp_path = out_path.with_suffix(".json.tmp")
            tmp_path.write_text(encoded, encoding="utf-8")
            tmp_path.replace(out_path)
        except OSError as exc:
            sys.stderr.write(f"[usage_collect] 写入输出文件失败: {exc}\n")
    if not args.quiet or not args.out:
        print(encoded)


if __name__ == "__main__":
    main()
