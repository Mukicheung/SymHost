#!/usr/bin/env python3
"""SymHost Zero-Clone One-Line Local AI Token Audit & 2026 Wrapped Card Generator.

Run directly without cloning (100% Python 3 standard library, zero pip dependencies, read-only):
  curl -fsSL https://raw.githubusercontent.com/Mukicheung/SymHost/main/run.py | python3 -

Local flags:
  python3 run.py                # Scan local logs, print ANSI bilingual ledger & open HTML card
  python3 run.py --no-open      # Generate /tmp/symhost_2026_wrapped.html without opening browser
  python3 run.py --demo         # Force synthetic 90-day multi-vendor [DEMO] showcase
  python3 run.py --standalone   # Force standalone scanner even inside a cloned SymHost repo
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import platform
import re
import sqlite3
import subprocess
import sys
import tempfile
import webbrowser
from pathlib import Path
from typing import Any

REPO_URL = "https://github.com/Mukicheung/SymHost"
DEFAULT_USD_TO_CNY = 7.25

# Built-in per-1M-token official API USD pricing table (synchronized with ai-token-ledger/config/pricing.json)
# Format: model_key -> (vendor, input_usd, output_usd, cache_write_usd, cache_write_1h_usd, cache_read_usd)
BUILTIN_RATES: dict[str, tuple[str, float, float, float, float, float]] = {
    "claude-opus-5-6": ("Anthropic", 4.0, 20.0, 5.0, 8.0, 0.2),
    "claude-opus-5-5": ("Anthropic", 4.0, 20.0, 5.0, 8.0, 0.2),
    "claude-opus-5": ("Anthropic", 5.0, 25.0, 6.25, 10.0, 0.5),
    "claude-opus-4-8": ("Anthropic", 5.0, 25.0, 6.25, 10.0, 0.5),
    "claude-opus-4-7": ("Anthropic", 5.0, 25.0, 6.25, 10.0, 0.5),
    "claude-opus-4-6": ("Anthropic", 5.0, 25.0, 6.25, 10.0, 0.5),
    "claude-opus-4-5": ("Anthropic", 5.0, 25.0, 6.25, 10.0, 0.5),
    "claude-opus-4-1": ("Anthropic", 15.0, 75.0, 18.75, 30.0, 1.5),
    "claude-opus-4": ("Anthropic", 15.0, 75.0, 18.75, 30.0, 1.5),
    "claude-sonnet-5-6": ("Anthropic", 2.0, 10.0, 2.5, 4.0, 0.1),
    "claude-sonnet-5-5": ("Anthropic", 2.0, 10.0, 2.5, 4.0, 0.1),
    "claude-sonnet-5": ("Anthropic", 2.0, 10.0, 2.5, 4.0, 0.2),
    "claude-sonnet-4-6": ("Anthropic", 3.0, 15.0, 3.75, 6.0, 0.3),
    "claude-sonnet-4-5": ("Anthropic", 3.0, 15.0, 3.75, 6.0, 0.3),
    "claude-sonnet-4": ("Anthropic", 3.0, 15.0, 3.75, 6.0, 0.3),
    "claude-3-7-sonnet": ("Anthropic", 3.0, 15.0, 3.75, 6.0, 0.3),
    "claude-3-5-sonnet": ("Anthropic", 3.0, 15.0, 3.75, 6.0, 0.3),
    "claude-haiku-5-5": ("Anthropic", 0.1, 0.5, 0.125, 0.2, 0.01),
    "claude-haiku-4-5": ("Anthropic", 1.0, 5.0, 1.25, 2.0, 0.1),
    "claude-3-5-haiku": ("Anthropic", 0.8, 4.0, 1.0, 1.6, 0.08),
    "gemini-4-carbon": ("Google", 4.0, 20.0, 4.0, 4.0, 0.2),
    "gemini-4-argon": ("Google", 4.0, 20.0, 4.0, 4.0, 0.2),
    "gemini-4-neon": ("Google", 3.0, 15.0, 3.0, 3.0, 0.15),
    "gemini-4-hydrogen": ("Google", 1.5, 7.5, 1.5, 1.5, 0.075),
    "gemini-4-helium": ("Google", 1.5, 7.5, 1.5, 1.5, 0.075),
    "gemini-3.1-pro": ("Google", 2.0, 12.0, 2.0, 2.0, 0.2),
    "gemini-3-pro": ("Google", 2.0, 12.0, 2.0, 2.0, 0.2),
    "gemini-3-flash": ("Google", 0.5, 3.0, 0.5, 0.5, 0.05),
    "gemini-2.5-pro": ("Google", 1.25, 10.0, 1.25, 1.25, 0.125),
    "gemini-2.5-flash": ("Google", 0.3, 2.5, 0.3, 0.3, 0.03),
    "gemini-2.5-flash-lite": ("Google", 0.1, 0.4, 0.1, 0.1, 0.01),
    "gemini-2.0-flash": ("Google", 0.15, 0.6, 0.15, 0.15, 0.0375),
    "gpt-6.3": ("OpenAI", 8.0, 40.0, 10.0, 10.0, 0.4),
    "gpt-6.3-astra": ("OpenAI", 8.0, 40.0, 10.0, 10.0, 0.4),
    "gpt-6.2-astra": ("OpenAI", 8.0, 40.0, 10.0, 10.0, 0.4),
    "gpt-6.2-sol": ("OpenAI", 2.0, 10.0, 2.5, 2.5, 0.1),
    "gpt-6.1": ("OpenAI", 2.0, 10.0, 2.5, 2.5, 0.1),
    "gpt-6.1-sol": ("OpenAI", 2.0, 10.0, 2.5, 2.5, 0.1),
    "gpt-6.1-terra": ("OpenAI", 1.0, 5.0, 1.25, 1.25, 0.05),
    "gpt-6": ("OpenAI", 10.0, 50.0, 12.5, 12.5, 1.0),
    "gpt-6-astra": ("OpenAI", 10.0, 50.0, 12.5, 12.5, 1.0),
    "gpt-6-sol": ("OpenAI", 2.0, 10.0, 2.5, 2.5, 0.2),
    "gpt-6-luna": ("OpenAI", 0.1, 0.5, 0.125, 0.125, 0.01),
    "gpt-5.6": ("OpenAI", 5.0, 30.0, 6.25, 6.25, 0.5),
    "gpt-5.6-sol": ("OpenAI", 5.0, 30.0, 6.25, 6.25, 0.5),
    "gpt-5.6-terra": ("OpenAI", 2.0, 12.0, 2.5, 2.5, 0.2),
    "gpt-5.6-luna": ("OpenAI", 0.2, 1.2, 0.25, 0.25, 0.02),
    "gpt-5.5": ("OpenAI", 5.0, 30.0, 0.0, 0.0, 0.5),
    "gpt-5.4": ("OpenAI", 2.5, 15.0, 0.0, 0.0, 0.25),
    "gpt-5.3-codex": ("OpenAI", 1.75, 14.0, 0.0, 0.0, 0.175),
    "gpt-5.2": ("OpenAI", 1.75, 14.0, 0.0, 0.0, 0.175),
    "gpt-5.2-codex": ("OpenAI", 1.75, 14.0, 0.0, 0.0, 0.175),
    "gpt-5.1": ("OpenAI", 1.25, 10.0, 0.0, 0.0, 0.125),
    "gpt-5.1-codex": ("OpenAI", 1.25, 10.0, 0.0, 0.0, 0.125),
    "gpt-5": ("OpenAI", 1.25, 10.0, 0.0, 0.0, 0.125),
    "gpt-5-mini": ("OpenAI", 0.25, 2.0, 0.0, 0.0, 0.025),
    "gpt-4.1": ("OpenAI", 2.0, 8.0, 0.0, 0.0, 0.5),
    "gpt-4.1-mini": ("OpenAI", 0.4, 1.6, 0.0, 0.0, 0.1),
    "gpt-4o": ("OpenAI", 2.5, 10.0, 0.0, 0.0, 1.25),
    "gpt-4o-mini": ("OpenAI", 0.15, 0.6, 0.0, 0.0, 0.075),
    "gpt-reserve": ("OpenAI", 2.0, 10.0, 2.5, 2.5, 0.2),
    "codex": ("OpenAI", 1.25, 10.0, 0.0, 0.0, 0.125),
    "o3": ("OpenAI", 2.0, 8.0, 0.0, 0.0, 0.5),
    "o3-pro": ("OpenAI", 20.0, 80.0, 0.0, 0.0, 5.0),
    "o3-mini": ("OpenAI", 1.1, 4.4, 0.0, 0.0, 0.275),
    "o4-mini": ("OpenAI", 1.1, 4.4, 0.0, 0.0, 0.275),
    "o1": ("OpenAI", 15.0, 60.0, 0.0, 0.0, 7.5),
    "deepseek-r1": ("Open-Source", 0.55, 2.19, 0.0, 0.0, 0.14),
    "deepseek-v3": ("Open-Source", 0.28, 0.42, 0.0, 0.0, 0.028),
    "qwen3": ("Open-Source", 0.4, 1.2, 0.0, 0.0, 0.04),
    "llama-4": ("Open-Source", 0.3, 0.9, 0.0, 0.0, 0.03),
    "glm-5": ("Open-Source", 1.0, 3.2, 0.0, 0.0, 0.2),
}

PREFIX_FALLBACKS: list[tuple[str, str]] = sorted(
    [
        ("claude-opus-5", "claude-opus-5-5"),
        ("claude-opus-4", "claude-opus-4-6"),
        ("claude-opus", "claude-opus-4-6"),
        ("claude-sonnet-5", "claude-sonnet-5-5"),
        ("claude-sonnet-4", "claude-sonnet-4-6"),
        ("claude-sonnet", "claude-sonnet-4-6"),
        ("claude-haiku-5", "claude-haiku-5-5"),
        ("claude-haiku", "claude-haiku-4-5"),
        ("claude-fable", "claude-opus-5"),
        ("claude-mythos", "claude-opus-5"),
        ("claude-", "claude-sonnet-4-6"),
        ("gemini-4-carbon", "gemini-4-carbon"),
        ("gemini-4-argon", "gemini-4-argon"),
        ("gemini-4-neon", "gemini-4-neon"),
        ("gemini-4-hydrogen", "gemini-4-hydrogen"),
        ("gemini-4-helium", "gemini-4-helium"),
        ("gemini-helium", "gemini-4-helium"),
        ("gemini-4", "gemini-4-neon"),
        ("model_placeholder_", "gemini-4-neon"),
        ("gemini-3.1-pro", "gemini-3.1-pro"),
        ("gemini-3-pro", "gemini-3-pro"),
        ("gemini-3", "gemini-3-flash"),
        ("gemini-2.5-pro", "gemini-2.5-pro"),
        ("gemini-2.5-flash-lite", "gemini-2.5-flash-lite"),
        ("gemini-2.5-flash", "gemini-2.5-flash"),
        ("gemini-2.0-flash", "gemini-2.0-flash"),
        ("gemini-", "gemini-2.5-pro"),
        ("gpt-6.3", "gpt-6.3"),
        ("gpt-6.2-sol", "gpt-6.2-sol"),
        ("gpt-6.2", "gpt-6.2-astra"),
        ("gpt-6.1-terra", "gpt-6.1-terra"),
        ("gpt-6.1", "gpt-6.1-sol"),
        ("gpt-6-sol", "gpt-6-sol"),
        ("gpt-6-luna", "gpt-6-luna"),
        ("gpt-6", "gpt-6-astra"),
        ("gpt-5.6-terra", "gpt-5.6-terra"),
        ("gpt-5.6-luna", "gpt-5.6-luna"),
        ("gpt-5.6", "gpt-5.6"),
        ("gpt-5.5", "gpt-5.5"),
        ("gpt-5.4", "gpt-5.4"),
        ("gpt-5.3", "gpt-5.3-codex"),
        ("gpt-5.2", "gpt-5.2"),
        ("gpt-5.1", "gpt-5.1"),
        ("gpt-5-mini", "gpt-5-mini"),
        ("gpt-5", "gpt-5"),
        ("gpt-4.1-mini", "gpt-4.1-mini"),
        ("gpt-4.1", "gpt-4.1"),
        ("gpt-4o-mini", "gpt-4o-mini"),
        ("gpt-4o", "gpt-4o"),
        ("gpt-", "gpt-5.2"),
        ("codex", "codex"),
        ("o4-mini", "o4-mini"),
        ("o3-pro", "o3-pro"),
        ("o3-mini", "o3-mini"),
        ("o3", "o3"),
        ("o1", "o1"),
        ("deepseek-r1", "deepseek-r1"),
        ("deepseek-reasoner", "deepseek-r1"),
        ("deepseek", "deepseek-v3"),
        ("qwen", "qwen3"),
        ("llama", "llama-4"),
        ("glm", "glm-5"),
    ],
    key=lambda kv: len(kv[0]),
    reverse=True,
)

_STRIP_RES = [
    re.compile(r"\[.*?\]$"),
    re.compile(r"@.*$"),
    re.compile(r"-v\d+:\d+$", re.IGNORECASE),
    re.compile(r"-\d{8}$"),
    re.compile(r"-\d{4}-\d{2}-\d{2}$"),
    re.compile(r"-cyber-permissive$", re.IGNORECASE),
    re.compile(r"-thinking$", re.IGNORECASE),
    re.compile(r"-tiered-(?:xhigh|high|medium|low)$", re.IGNORECASE),
    re.compile(r"-(?:xhigh|high|medium|low)$", re.IGNORECASE),
    re.compile(r"-(?:preview|latest|exp)(?:-\d{2}-\d{4}|-\d{4})?$", re.IGNORECASE),
]

UUID_TAIL_RE = re.compile(r"([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$")
LOCAL_OSS_PREFIXES = ("qwen", "llama", "deepseek", "glm", "mistral", "gemma", "phi", "yi-", "codestral")
CLOUD_OPENAI_PREFIXES = ("gpt", "o1", "o3", "o4", "codex", "chatgpt")


def _safe_int(val: Any) -> int:
    if val is None or isinstance(val, bool):
        return 0
    try:
        n = int(float(val))
        return n if n > 0 else 0
    except (ValueError, TypeError, OverflowError):
        return 0


def _as_dict(val: Any) -> dict[str, Any]:
    return val if isinstance(val, dict) else {}


def _resolve_rate(model: str, deployment: str = "cloud") -> tuple[str, float, float, float, float, float]:
    low = (model or "").strip().lower()
    if deployment == "local_oss":
        return ("Open-Source", 0.0, 0.0, 0.0, 0.0, 0.0)
    if low in BUILTIN_RATES:
        return BUILTIN_RATES[low]

    cur = low
    for _ in range(3):
        changed = False
        for pat in _STRIP_RES:
            nxt = pat.sub("", cur)
            if nxt != cur and nxt:
                if nxt in BUILTIN_RATES:
                    return BUILTIN_RATES[nxt]
                cur = nxt
                changed = True
        if not changed:
            break

    for probe in (low, cur):
        for pfx, target in PREFIX_FALLBACKS:
            if probe.startswith(pfx) and target in BUILTIN_RATES:
                return BUILTIN_RATES[target]

    if low.startswith("claude"):
        return BUILTIN_RATES["claude-sonnet-4-6"]
    if low.startswith(("gemini", "model_placeholder_")):
        return BUILTIN_RATES["gemini-4-neon"]
    if low.startswith(CLOUD_OPENAI_PREFIXES):
        return BUILTIN_RATES["gpt-5.2"]
    return ("Other", 0.0, 0.0, 0.0, 0.0, 0.0)


# ---------------------------------------------------------------------------
# STANDALONE READ-ONLY COLLECTORS
# ---------------------------------------------------------------------------
def _scan_antigravity_standalone(home: Path) -> dict[str, Any]:
    root = Path(os.environ.get("ANTIGRAVITY_BRAIN_DIR") or (home / ".gemini" / "antigravity" / "brain")).expanduser()
    res = {"source": "antigravity", "label": "Google Antigravity", "available": False, "sessions": 0, "events": []}
    try:
        if not root.is_dir():
            return res
        entries = sorted(list(os.scandir(root)), key=lambda e: e.name)
    except OSError:
        return res

    res["available"] = True
    sessions = 0
    events: list[dict[str, Any]] = []

    for entry in entries:
        try:
            if not entry.is_dir(follow_symlinks=False):
                continue
            tp = Path(entry.path) / ".system_generated" / "logs" / "transcript.jsonl"
            if not tp.is_file():
                continue
            fh = tp.open("r", encoding="utf-8", errors="ignore")
        except OSError:
            continue

        conv_id = entry.name
        conv_steps: dict[Any, dict[str, Any]] = {}
        first_model = ""
        last_model = ""
        anon_seq = 0

        try:
            with fh:
                for line in fh:
                    if "tokens" not in line and "Tokens" not in line and '"model"' not in line:
                        continue
                    try:
                        obj = json.loads(line)
                    except (ValueError, TypeError, RecursionError):
                        continue
                    if not isinstance(obj, dict):
                        continue

                    rm = str(obj.get("model") or "").strip()
                    if rm:
                        if not first_model:
                            first_model = rm
                        last_model = rm

                    usage = _as_dict(obj.get("usage"))
                    meta_u = _as_dict(_as_dict(obj.get("metadata")).get("token_usage"))

                    def pick(*keys: str) -> int:
                        for src in (obj, usage, meta_u):
                            for k in keys:
                                v = src.get(k)
                                if v is not None and not isinstance(v, (bool, dict, list)):
                                    n = _safe_int(v)
                                    if n > 0 or v in (0, "0", 0.0):
                                        return n
                        return 0

                    inp = pick("input_tokens", "inputTokens")
                    out = pick("output_tokens", "outputTokens")
                    cw = pick("cache_write_tokens", "cache_creation_tokens", "cacheCreationInputTokens")
                    cr = pick("cache_read_tokens", "cacheReadTokens", "cache_read_input_tokens")
                    tot = inp + out + cw + cr
                    if tot <= 0:
                        continue

                    raw_step = obj.get("step_index")
                    if isinstance(raw_step, int) and not isinstance(raw_step, bool):
                        dkey: Any = raw_step
                    elif isinstance(raw_step, str) and raw_step.strip():
                        s = raw_step.strip()
                        dkey = int(s) if s.lstrip("-").isdigit() else f"s_{s}"
                    else:
                        anon_seq += 1
                        dkey = f"a_{anon_seq}"

                    prev = conv_steps.get(dkey)
                    if prev is None or tot >= prev["tot"]:
                        conv_steps[dkey] = {
                            "model": rm or last_model,
                            "inp": inp,
                            "out": out,
                            "cw5": cw,
                            "cw1h": 0,
                            "cr": cr,
                            "tot": tot,
                        }
        except OSError:
            continue

        if conv_steps:
            sessions += 1
            for item in conv_steps.values():
                mdl = item["model"] or first_model or "gemini-4-neon"
                if mdl.lower() == "(unknown)":
                    mdl = "gemini-4-neon"
                events.append(
                    {
                        "model": mdl,
                        "deployment": "cloud",
                        "inp": item["inp"],
                        "out": item["out"],
                        "cw5": item["cw5"],
                        "cw1h": 0,
                        "cr": item["cr"],
                    }
                )

    res["sessions"] = sessions
    res["events"] = events
    return res


def _scan_claude_standalone(home: Path) -> dict[str, Any]:
    root = Path(os.environ.get("CLAUDE_PROJECTS_DIR") or (home / ".claude" / "projects")).expanduser()
    res = {"source": "claude_code", "label": "Claude Code", "available": False, "sessions": 0, "events": []}
    try:
        if not root.is_dir():
            return res
    except OSError:
        return res

    res["available"] = True
    by_mid: dict[str, dict[str, Any]] = {}
    anon = 0

    for dirpath, _, filenames in os.walk(root):
        for fn in sorted(filenames):
            if not fn.endswith(".jsonl"):
                continue
            fp = Path(dirpath) / fn
            file_sid = fp.stem
            try:
                fh = fp.open("r", encoding="utf-8", errors="ignore")
            except OSError:
                continue
            try:
                with fh:
                    for line in fh:
                        if '"usage"' not in line:
                            continue
                        try:
                            rec = json.loads(line)
                        except (ValueError, TypeError, RecursionError):
                            continue
                        if not isinstance(rec, dict):
                            continue
                        msg = _as_dict(rec.get("message"))
                        usage = _as_dict(msg.get("usage")) or _as_dict(rec.get("usage"))
                        if not usage:
                            continue
                        inp = _safe_int(usage.get("input_tokens"))
                        out = _safe_int(usage.get("output_tokens"))
                        cw_tot = _safe_int(usage.get("cache_creation_input_tokens"))
                        cr = _safe_int(usage.get("cache_read_input_tokens"))
                        tot = inp + out + cw_tot + cr
                        if tot <= 0:
                            continue
                        cc_sub = _as_dict(usage.get("cache_creation"))
                        cw_1h = min(cw_tot, _safe_int(cc_sub.get("ephemeral_1h_input_tokens")))
                        cw_5m = cw_tot - cw_1h

                        mdl = str(msg.get("model") or rec.get("model") or "claude-sonnet-4-6").strip()
                        if mdl == "<synthetic>" or not mdl:
                            mdl = "claude-sonnet-4-6"

                        sid = str(rec.get("sessionId") or file_sid).strip() or file_sid
                        mid = str(msg.get("id") or rec.get("uuid") or "").strip()
                        if not mid:
                            anon += 1
                            mid = f"anon_{file_sid}_{anon}"

                        prev = by_mid.get(mid)
                        if prev is None or tot >= prev["tot"]:
                            by_mid[mid] = {
                                "sid": sid,
                                "model": mdl,
                                "deployment": "cloud",
                                "inp": inp,
                                "out": out,
                                "cw5": cw_5m,
                                "cw1h": cw_1h,
                                "cr": cr,
                                "tot": tot,
                            }
            except OSError:
                continue

    res["sessions"] = len({v["sid"] for v in by_mid.values()})
    res["events"] = list(by_mid.values())
    return res


def _classify_codex_model(model: str, provider: str) -> tuple[str, str]:
    m = (model or "").strip()
    p = (provider or "").strip().lower()
    low = m.lower()
    if low.startswith(LOCAL_OSS_PREFIXES):
        return m, "local_oss"
    if low.startswith(CLOUD_OPENAI_PREFIXES):
        return m, "cloud"
    if p and p not in ("openai", "azure", ""):
        return (m or f"{p}-local"), "local_oss"
    return (m or "gpt-codex"), "cloud"


def _scan_codex_standalone(home: Path) -> dict[str, Any]:
    root = Path(os.environ.get("CODEX_HOME") or (home / ".codex")).expanduser()
    res = {"source": "codex_cli", "label": "OpenAI Codex CLI", "available": False, "sessions": 0, "events": []}
    try:
        if not root.exists():
            return res
    except OSError:
        return res

    res["available"] = True
    session_dirs = [root / "sessions", root / "archived_sessions"]
    sqlite_path = root / "state_5.sqlite"

    seen_sids: set[str] = set()
    seen_paths: set[str] = set()
    counted_sids: set[str] = set()
    events: list[dict[str, Any]] = []

    for sdir in session_dirs:
        try:
            if not sdir.is_dir():
                continue
        except OSError:
            continue
        for dirpath, _, filenames in os.walk(sdir):
            for fn in sorted(filenames):
                if not fn.endswith(".jsonl"):
                    continue
                fp = Path(dirpath) / fn
                m = UUID_TAIL_RE.search(fp.stem)
                sid = m.group(1) if m else fp.stem
                seen_paths.add(str(fp))
                try:
                    seen_paths.add(str(fp.resolve()))
                    fh = fp.open("r", encoding="utf-8", errors="ignore")
                except OSError:
                    continue

                mdl = ""
                prov = ""
                prev_tot: dict[str, int] | None = None
                file_evs: list[dict[str, Any]] = []

                try:
                    with fh:
                        for line in fh:
                            try:
                                rec = json.loads(line)
                            except (ValueError, TypeError, RecursionError):
                                continue
                            if not isinstance(rec, dict):
                                continue
                            rtype = str(rec.get("type") or "")
                            payload = _as_dict(rec.get("payload"))
                            if rtype == "session_meta":
                                mid = str(payload.get("id") or "").strip()
                                if mid:
                                    sid = mid
                                if payload.get("model_provider"):
                                    prov = str(payload["model_provider"])
                                if payload.get("model"):
                                    mdl = str(payload["model"])
                                continue

                            p_mdl = str(payload.get("model") or rec.get("model") or "").strip()
                            if p_mdl:
                                mdl = p_mdl

                            if str(payload.get("type") or "") != "token_count" and rtype != "token_count":
                                continue
                            info = _as_dict(payload.get("info")) or _as_dict(rec.get("info"))
                            tot = _as_dict(info.get("total_token_usage"))
                            if not tot:
                                continue

                            in_det = _as_dict(tot.get("input_tokens_details"))
                            cval = tot.get("cached_input_tokens")
                            if cval is None or isinstance(cval, (bool, dict, list)):
                                cval = in_det.get("cached_tokens", 0)

                            cur = {
                                "in": _safe_int(tot.get("input_tokens")),
                                "cr": _safe_int(cval),
                                "out": _safe_int(tot.get("output_tokens")),
                            }
                            if prev_tot is not None and cur == prev_tot:
                                continue

                            is_reset = prev_tot is not None and (
                                cur["in"] < prev_tot["in"] or cur["out"] < prev_tot["out"] or cur["cr"] < prev_tot["cr"]
                            )
                            if prev_tot is None:
                                delta = dict(cur)
                            elif is_reset:
                                last = _as_dict(info.get("last_token_usage"))
                                if last:
                                    ldet = _as_dict(last.get("input_tokens_details"))
                                    lc = last.get("cached_input_tokens")
                                    if lc is None or isinstance(lc, (bool, dict, list)):
                                        lc = ldet.get("cached_tokens", 0)
                                    delta = {
                                        "in": min(cur["in"], _safe_int(last.get("input_tokens"))),
                                        "cr": min(cur["cr"], _safe_int(lc)),
                                        "out": min(cur["out"], _safe_int(last.get("output_tokens"))),
                                    }
                                else:
                                    delta = dict(cur)
                            else:
                                delta = {
                                    "in": cur["in"] - prev_tot["in"],
                                    "cr": cur["cr"] - prev_tot["cr"],
                                    "out": cur["out"] - prev_tot["out"],
                                }
                            prev_tot = cur

                            raw_in = max(0, delta["in"])
                            cr_tok = min(raw_in, max(0, delta["cr"]))
                            uncached_in = raw_in - cr_tok
                            out_tok = max(0, delta["out"])
                            if uncached_in + cr_tok + out_tok <= 0:
                                continue

                            norm_m, dep = _classify_codex_model(mdl, prov)
                            file_evs.append(
                                {
                                    "model": norm_m,
                                    "deployment": dep,
                                    "inp": uncached_in,
                                    "out": out_tok,
                                    "cw5": 0,
                                    "cw1h": 0,
                                    "cr": cr_tok,
                                }
                            )
                except OSError:
                    continue

                seen_sids.add(sid)
                if file_evs:
                    events.extend(file_evs)
                    counted_sids.add(sid)

    try:
        if sqlite_path.is_file():
            conn = sqlite3.connect(f"file:{sqlite_path}?mode=ro", uri=True, timeout=1.5)
            conn.row_factory = sqlite3.Row
            try:
                rows = conn.execute(
                    "SELECT id, rollout_path, model_provider, model, tokens_used FROM threads WHERE tokens_used > 0"
                ).fetchall()
            finally:
                conn.close()

            for r in rows:
                tid = str(r["id"] or "").strip()
                rpath = str(r["rollout_path"] or "").strip()
                if tid in seen_sids or (rpath and rpath in seen_paths):
                    continue
                total_tok = _safe_int(r["tokens_used"])
                if total_tok <= 0:
                    continue
                cr_tok = int(total_tok * 0.90)
                out_tok = int(total_tok * 0.015)
                in_tok = total_tok - cr_tok - out_tok
                norm_m, dep = _classify_codex_model(str(r["model"] or ""), str(r["model_provider"] or ""))
                events.append(
                    {
                        "model": norm_m,
                        "deployment": dep,
                        "inp": in_tok,
                        "out": out_tok,
                        "cw5": 0,
                        "cw1h": 0,
                        "cr": cr_tok,
                    }
                )
                if tid:
                    counted_sids.add(tid)
    except (OSError, sqlite3.Error):
        pass

    res["sessions"] = len(counted_sids)
    res["events"] = events
    return res


def _scan_cursor_readonly(home: Path) -> dict[str, Any]:
    """Read-only probe of Cursor globalStorage state.vscdb without locking active IDE DB."""
    candidates: list[Path] = []
    sys_name = platform.system()
    if sys_name == "Darwin":
        candidates.append(home / "Library" / "Application Support" / "Cursor" / "User" / "globalStorage" / "state.vscdb")
    elif sys_name == "Windows":
        appdata = os.environ.get("APPDATA")
        if appdata:
            candidates.append(Path(appdata) / "Cursor" / "User" / "globalStorage" / "state.vscdb")
    else:
        candidates.append(home / ".config" / "Cursor" / "User" / "globalStorage" / "state.vscdb")

    db_path = next((p for p in candidates if p.is_file()), None)
    res = {"source": "cursor_ide", "label": "Cursor IDE", "available": False, "sessions": 0, "events": []}
    if db_path is None:
        return res

    res["available"] = True
    sessions = 0
    inp_total = 0
    out_total = 0
    cr_total = 0

    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=1.0)
        try:
            tables = {row[0] for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()}
            if "cursorDiskKV" in tables:
                rows = conn.execute(
                    "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'composerData:%' LIMIT 600"
                ).fetchall()
                for _, raw_val in rows:
                    if not raw_val:
                        continue
                    text_str = raw_val.decode("utf-8", errors="ignore") if isinstance(raw_val, bytes) else str(raw_val)
                    try:
                        doc = json.loads(text_str)
                    except (ValueError, TypeError):
                        continue
                    if not isinstance(doc, dict):
                        continue
                    conv = doc.get("conversation")
                    if not isinstance(conv, list) or not conv:
                        continue
                    sessions += 1
                    hist = 0
                    for bubble in conv:
                        if not isinstance(bubble, dict):
                            continue
                        btext = str(bubble.get("text") or "")
                        if not btext:
                            continue
                        est = max(1, len(btext) // 3)
                        btype = bubble.get("type")
                        if btype == 2:  # AI response bubble
                            out_total += est
                            cr_total += int(hist * 0.88)
                            inp_total += int(hist * 0.12)
                        else:
                            inp_total += est
                        hist += est
        finally:
            conn.close()
    except (OSError, sqlite3.Error):
        return res

    if inp_total + out_total + cr_total > 0:
        res["sessions"] = sessions
        res["events"].append(
            {
                "model": "claude-sonnet-4-6",
                "deployment": "cloud",
                "inp": inp_total,
                "out": out_total,
                "cw5": 0,
                "cw1h": 0,
                "cr": cr_total,
            }
        )
    return res


# ---------------------------------------------------------------------------
# AGGREGATION & OPTIONAL LINKAGE WITH IN-REPO `ai-token-ledger`
# ---------------------------------------------------------------------------
def _build_demo_summary(usd_to_cny: float) -> dict[str, Any]:
    """Deterministic [DEMO] sample when running on a clean machine with zero AI logs."""
    inp = 1_140_200_000
    out = 218_450_000
    cw = 64_100_000
    cr = 14_920_000_000
    tot = inp + out + cw + cr
    cost_usd = 18_640.50
    return {
        "is_demo": True,
        "usd_to_cny": usd_to_cny,
        "total_tokens": tot,
        "input_tokens": inp,
        "output_tokens": out,
        "cache_write_tokens": cw,
        "cache_read_tokens": cr,
        "cache_hit_pct": round(cr / (inp + cw + cr) * 100.0, 2),
        "cost_usd": cost_usd,
        "cost_cny": round(cost_usd * usd_to_cny, 2),
        "requests": 24_860,
        "sessions_count": 1_420,
        "sources": [
            {"label": "Google Antigravity", "available": True, "sessions": 490, "tokens": 5_820_000_000, "usd": 5_410.20},
            {"label": "Claude Code", "available": True, "sessions": 510, "tokens": 6_122_750_000, "usd": 7_890.10},
            {"label": "OpenAI Codex CLI", "available": True, "sessions": 420, "tokens": 4_400_000_000, "usd": 5_340.20},
            {"label": "Cursor IDE", "available": False, "sessions": 0, "tokens": 0, "usd": 0.0},
        ],
        "models": [
            {"model": "claude-opus-5-5", "vendor": "Anthropic", "tokens": 4_810_000_000, "usd": 6_420.00},
            {"model": "gemini-4-carbon-high", "vendor": "Google", "tokens": 4_290_000_000, "usd": 4_180.50},
            {"model": "gpt-6.3-astra", "vendor": "OpenAI", "tokens": 3_120_000_000, "usd": 4_390.00},
            {"model": "claude-sonnet-4-6", "vendor": "Anthropic", "tokens": 2_482_750_000, "usd": 2_190.00},
            {"model": "gemini-4-neon-high", "vendor": "Google", "tokens": 1_640_000_000, "usd": 1_460.00},
        ],
    }


def _try_repo_ledger_collect(usd_to_cny: float) -> dict[str, Any] | None:
    """If executed inside a cloned SymHost repo, link directly with ai-token-ledger."""
    candidates: list[Path] = []
    raw_file = globals().get("__file__")
    if raw_file and raw_file != "<stdin>":
        try:
            candidates.append(Path(raw_file).resolve().parent / "ai-token-ledger")
        except OSError:
            pass
    candidates.append(Path.cwd() / "ai-token-ledger")

    ledger_dir = next((p for p in candidates if (p / "ledger" / "reconcile.py").is_file()), None)
    if ledger_dir is None:
        return None

    sys_path_added = False
    if str(ledger_dir) not in sys.path:
        sys.path.insert(0, str(ledger_dir))
        sys_path_added = True

    try:
        from ledger.reconcile import collect_and_reconcile  # type: ignore

        rep = collect_and_reconcile(period="all", usd_to_cny=usd_to_cny, demo=False)
        tot = rep["totals"]
        sources = [
            {
                "label": s["label"],
                "available": bool(s["available"]),
                "sessions": int(s["sessions_count"]),
                "tokens": int(s["total_tokens"]),
                "usd": float(s["cost_usd"]),
            }
            for s in (rep.get("sources") or [])
            if not (s["source"] == "sub2api_pg" and not s["available"] and s["total_tokens"] == 0)
        ]

        # Supplement with read-only Cursor probe only if upstream ledger doesn't already include Cursor
        has_upstream_cursor = any("cursor" in s["label"].lower() for s in sources)
        cursor_res = (
            {"available": False, "sessions": 0, "events": []}
            if has_upstream_cursor
            else _scan_cursor_readonly(Path.home())
        )
        c_tok = 0
        c_usd = 0.0
        for ev in cursor_res["events"]:
            _, r_in, r_out, _, _, r_cr = _resolve_rate(ev["model"], ev["deployment"])
            c_tok += ev["inp"] + ev["out"] + ev["cr"]
            c_usd += (ev["inp"] * r_in + ev["out"] * r_out + ev["cr"] * r_cr) / 1e6
        if not has_upstream_cursor:
            sources.append(
                {
                    "label": "Cursor IDE",
                    "available": bool(cursor_res["available"]),
                    "sessions": int(cursor_res["sessions"]),
                    "tokens": c_tok,
                    "usd": round(c_usd, 4),
                }
            )

        total_tokens = int(tot["total_tokens"]) + c_tok
        inp_tok = int(tot["input_tokens"]) + sum(e["inp"] for e in cursor_res["events"])
        out_tok = int(tot["output_tokens"]) + sum(e["out"] for e in cursor_res["events"])
        cw_tok = int(tot["cache_write_tokens"])
        cr_tok = int(tot["cache_read_tokens"]) + sum(e["cr"] for e in cursor_res["events"])
        cost_usd = float(tot["cost_usd"]) + c_usd
        denom = inp_tok + cw_tok + cr_tok
        hit_pct = (cr_tok / denom * 100.0) if denom > 0 else 0.0

        models = [
            {
                "model": m["model"],
                "vendor": m["vendor"],
                "tokens": int(m["total_tokens"]),
                "usd": float(m["cost_usd"]),
            }
            for m in (rep.get("models") or [])[:6]
        ]

        return {
            "is_demo": False,
            "linked_ledger": True,
            "usd_to_cny": usd_to_cny,
            "total_tokens": total_tokens,
            "input_tokens": inp_tok,
            "output_tokens": out_tok,
            "cache_write_tokens": cw_tok,
            "cache_read_tokens": cr_tok,
            "cache_hit_pct": round(hit_pct, 2),
            "cost_usd": round(cost_usd, 4),
            "cost_cny": round(cost_usd * usd_to_cny, 2),
            "requests": int(tot["requests"]) + len(cursor_res["events"]),
            "sessions_count": int(tot["sessions_count"]) + int(cursor_res["sessions"]),
            "sources": sources,
            "models": models,
        }
    except Exception:
        return None
    finally:
        if sys_path_added and str(ledger_dir) in sys.path:
            sys.path.remove(str(ledger_dir))


def collect_machine_summary(*, demo: bool = False, standalone: bool = False, usd_to_cny: float = DEFAULT_USD_TO_CNY) -> dict[str, Any]:
    if demo:
        return _build_demo_summary(usd_to_cny)

    if not standalone:
        linked = _try_repo_ledger_collect(usd_to_cny)
        if linked is not None:
            if linked["total_tokens"] == 0:
                return _build_demo_summary(usd_to_cny)
            return linked

    home = Path.home()
    raw_collectors = [
        _scan_antigravity_standalone(home),
        _scan_claude_standalone(home),
        _scan_codex_standalone(home),
        _scan_cursor_readonly(home),
    ]

    inp_total = 0
    out_total = 0
    cw_total = 0
    cr_total = 0
    cost_usd_total = 0.0
    requests_total = 0
    sessions_total = 0

    sources_summary: list[dict[str, Any]] = []
    by_model: dict[str, dict[str, Any]] = {}

    for col in raw_collectors:
        s_tok = 0
        s_usd = 0.0
        for ev in col["events"]:
            inp = ev["inp"]
            out = ev["out"]
            cw5 = ev["cw5"]
            cw1h = ev["cw1h"]
            cr = ev["cr"]
            tok = inp + out + cw5 + cw1h + cr
            vendor, r_in, r_out, r_cw5, r_cw1h, r_cr = _resolve_rate(ev["model"], ev["deployment"])
            usd = (inp * r_in + out * r_out + cw5 * r_cw5 + cw1h * r_cw1h + cr * r_cr) / 1e6

            inp_total += inp
            out_total += out
            cw_total += cw5 + cw1h
            cr_total += cr
            cost_usd_total += usd
            requests_total += 1
            s_tok += tok
            s_usd += usd

            mkey = ev["model"]
            slot = by_model.get(mkey)
            if slot is None:
                by_model[mkey] = {"model": mkey, "vendor": vendor, "tokens": tok, "usd": usd}
            else:
                slot["tokens"] += tok
                slot["usd"] += usd

        sessions_total += col["sessions"]
        sources_summary.append(
            {
                "label": col["label"],
                "available": col["available"],
                "sessions": col["sessions"],
                "tokens": s_tok,
                "usd": round(s_usd, 4),
            }
        )

    grand_total = inp_total + out_total + cw_total + cr_total
    if grand_total <= 0:
        return _build_demo_summary(usd_to_cny)

    denom = inp_total + cw_total + cr_total
    hit_pct = (cr_total / denom * 100.0) if denom > 0 else 0.0
    top_models = sorted(by_model.values(), key=lambda x: (-x["usd"], -x["tokens"]))[:6]

    return {
        "is_demo": False,
        "linked_ledger": False,
        "usd_to_cny": usd_to_cny,
        "total_tokens": grand_total,
        "input_tokens": inp_total,
        "output_tokens": out_total,
        "cache_write_tokens": cw_total,
        "cache_read_tokens": cr_total,
        "cache_hit_pct": round(hit_pct, 2),
        "cost_usd": round(cost_usd_total, 4),
        "cost_cny": round(cost_usd_total * usd_to_cny, 2),
        "requests": requests_total,
        "sessions_count": sessions_total,
        "sources": sources_summary,
        "models": top_models,
    }


# ---------------------------------------------------------------------------
# TERMINAL BILINGUAL ANSI CARD FORMATTER (ZERO EMOJI)
# ---------------------------------------------------------------------------
def _fmt_short_tok(n: int) -> str:
    if n >= 1_000_000_000:
        return f"{n / 1e9:.2f}B"
    if n >= 1_000_000:
        return f"{n / 1e6:.2f}M"
    if n >= 1_000:
        return f"{n / 1e3:.1f}K"
    return str(n)


def _fmt_zh_tok(n: int) -> str:
    if n >= 100_000_000:
        return f"{n / 1e8:.2f} 亿"
    if n >= 10_000:
        return f"{n / 1e4:.1f} 万"
    return f"{n:,}"


def _resolve_tier(usd: float) -> tuple[str, str]:
    if usd >= 25_000:
        return ("TIER S+ · SOVEREIGN COMPUTE WHALE", "S+ 主权算力巨鲸")
    if usd >= 8_000:
        return ("TIER S  · MULTI-AGENT FLEET OVERLORD", "S 多路蜂群统帅")
    if usd >= 1_500:
        return ("TIER A+ · SILICON SYSTEM ARCHITECT", "A+ 硅基系统架构师")
    if usd >= 200:
        return ("TIER A  · FULL-STACK AGENT BUILDER", "A 全栈原生开发者")
    return ("TIER B  · RISING COMPUTE EXPLORER", "B 算力探索先锋")


def format_ansi_card(summary: dict[str, Any], html_path: Path) -> str:
    use_color = sys.stdout.isatty() and not os.environ.get("NO_COLOR")
    GOLD = "\033[38;5;222m" if use_color else ""
    BLUE = "\033[38;5;75m" if use_color else ""
    GREEN = "\033[38;5;78m" if use_color else ""
    DIM = "\033[38;5;244m" if use_color else ""
    BOLD = "\033[1m" if use_color else ""
    RESET = "\033[0m" if use_color else ""

    tot = summary["total_tokens"]
    usd = summary["cost_usd"]
    cny = summary["cost_cny"]
    tier_en, tier_zh = _resolve_tier(usd)
    # Reference ROI against standard $200/mo ($2,400/yr) flagship AI plan
    ref_roi = max(0.1, usd / 2400.0)

    lines: list[str] = []
    rule = f"{DIM}{'=' * 78}{RESET}"
    thin = f"{DIM}{'-' * 78}{RESET}"

    lines.append("")
    lines.append(rule)
    lines.append(f"{BOLD}{GOLD}  SYMHOST · 2026 AI COMPUTE WRAPPED & LOCAL TOKEN LEDGER{RESET}")
    lines.append(f"{DIM}  100% Read-Only Stdlib Audit  |  1 USD = {summary['usd_to_cny']:.2f} CNY  |  Zero Bytes Uploaded{RESET}")
    if summary.get("is_demo"):
        lines.append(f"{GOLD}  [DEMO] Zero local transcripts detected yet — showing 90-day synthetic showcase.{RESET}")
        lines.append(f"{GOLD}  [演示样本] 本机暂未检出历史 AI 会话日志，以下为内置多厂商演示账单。{RESET}")
    lines.append(rule)

    lines.append(
        f"  {BOLD}Total Throughput / 总吞吐量   :{RESET} "
        f"{BOLD}{_fmt_short_tok(tot)}{RESET} ({_fmt_zh_tok(tot)} / {tot:,} Tokens)"
    )
    lines.append(
        f"  {BOLD}API Equivalent   / 等效总账单 :{RESET} "
        f"{BOLD}{GOLD}${usd:,.2f} USD{RESET}  /  {BOLD}{GOLD}¥{cny:,.0f} CNY{RESET}"
    )
    lines.append(
        f"  {BOLD}Prompt Cache Hit / 缓存命中率 :{RESET} "
        f"{GREEN}{summary['cache_hit_pct']:.2f}%{RESET} (Cache Read {_fmt_short_tok(summary['cache_read_tokens'])})"
    )
    lines.append(
        f"  {BOLD}Compute Tier     / 段位认证   :{RESET} "
        f"{BLUE}{tier_en}{RESET} ({tier_zh})"
    )
    lines.append(
        f"  {BOLD}Subscription ROI / 回本参考   :{RESET} "
        f"{GREEN}{ref_roi:.1f}x{RESET} vs $200/mo Pro/Max Annual Plan ($2,400/yr)"
    )

    lines.append("")
    lines.append(f"  {BOLD}[Token Bucket Breakdown / 四桶精确构成]{RESET}")
    lines.append(thin)
    buckets = [
        ("Cache Read  (缓存读)", summary["cache_read_tokens"]),
        ("Input       (净输入)", summary["input_tokens"]),
        ("Output      (净输出)", summary["output_tokens"]),
        ("Cache Write (缓存写)", summary["cache_write_tokens"]),
    ]
    for b_label, b_val in buckets:
        pct = (b_val / tot * 100.0) if tot > 0 else 0.0
        lines.append(f"    {b_label:<22} {b_val:>16,}  ({pct:>5.1f}%)   {_fmt_short_tok(b_val):>8}")

    lines.append("")
    lines.append(f"  {BOLD}[Local Platforms Scanned / 本机平台明细]{RESET}")
    lines.append(thin)
    for src in summary["sources"]:
        tag = f"{GREEN}ACTIVE{RESET}" if (src["available"] and src["tokens"] > 0) else (f"{DIM}READY {RESET}" if src["available"] else f"{DIM}ABSENT{RESET}")
        lines.append(
            f"    {src['label']:<21} [{tag}]  {_fmt_short_tok(src['tokens']):>9} Tokens  "
            f"({src['sessions']:>5,} sessions)   ${src['usd']:>10,.2f}"
        )

    if summary["models"]:
        lines.append("")
        lines.append(f"  {BOLD}[Top Models by Official API Value / 主力模型排行]{RESET}")
        lines.append(thin)
        for idx, m in enumerate(summary["models"][:5], start=1):
            lines.append(
                f"    #{idx}  {m['model']:<30} [{m['vendor']:<10}]  "
                f"{_fmt_short_tok(m['tokens']):>9}   ${m['usd']:>10,.2f}"
            )

    lines.append(rule)
    lines.append(f"  {BOLD}Interactive Black-Gold Share Card :{RESET} {BLUE}{html_path}{RESET}")
    lines.append(f"  {BOLD}Star SymHost & Unlock Full Suite  :{RESET} {GOLD}{REPO_URL}{RESET}")
    lines.append(rule)
    lines.append("")
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# SELF-CONTAINED INTERACTIVE BLACK-GOLD HTML CARD GENERATOR
# ---------------------------------------------------------------------------
def build_standalone_wrapped_html(summary: dict[str, Any]) -> str:
    payload_json = json.dumps(summary, ensure_ascii=False)
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>SymHost · 2026 AI Compute Centurion Card</title>
<style>
  :root {{
    --bg: #06070a;
    --panel: rgba(19, 22, 31, 0.84);
    --border: rgba(255, 255, 255, 0.11);
    --gold: #d8b476;
    --gold-bright: #f2d59e;
    --text: #f5f6f8;
    --muted: #98a0b0;
    --green: #30d158;
    --sans: "SF Pro Display", "Source Han Sans SC", "PingFang SC", -apple-system, BlinkMacSystemFont, sans-serif;
    --mono: "SF Mono", "JetBrains Mono", ui-monospace, Menlo, Consolas, monospace;
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    min-height: 100vh;
    background: radial-gradient(ellipse 80% 50% at 50% -10%, rgba(216,180,118,0.13), transparent 70%), var(--bg);
    color: var(--text);
    font-family: var(--sans);
    display: flex;
    flex-direction: column;
    align-items: center;
    padding: 28px 18px 56px;
    -webkit-font-smoothing: antialiased;
  }}
  .topbar {{
    width: 100%;
    max-width: 980px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    margin-bottom: 22px;
    flex-wrap: wrap;
  }}
  .brand {{
    font-weight: 700;
    font-size: 17px;
    letter-spacing: -0.02em;
    display: flex;
    align-items: center;
    gap: 10px;
  }}
  .demo-pill {{
    font-family: var(--mono);
    font-size: 11px;
    color: var(--gold-bright);
    background: rgba(216,180,118,0.14);
    border: 1px solid rgba(216,180,118,0.38);
    padding: 3px 9px;
    border-radius: 999px;
  }}
  .toolbar {{
    width: 100%;
    max-width: 980px;
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 16px;
    padding: 13px 16px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 12px;
    flex-wrap: wrap;
    margin-bottom: 18px;
  }}
  .group {{ display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }}
  .btn {{
    background: rgba(255,255,255,0.06);
    border: 1px solid var(--border);
    color: var(--text);
    padding: 8px 14px;
    border-radius: 10px;
    font-size: 12.5px;
    font-weight: 600;
    cursor: pointer;
    text-decoration: none;
    display: inline-flex;
    align-items: center;
    gap: 6px;
  }}
  .btn:hover {{ background: rgba(255,255,255,0.12); }}
  .btn.active {{ background: rgba(216,180,118,0.18); border-color: rgba(216,180,118,0.5); color: var(--gold-bright); }}
  .btn-gold {{
    background: linear-gradient(135deg, #efd39c, #c59b58);
    color: #120e07;
    border: 1px solid rgba(255,238,200,0.5);
    font-weight: 700;
  }}
  .btn-gold:hover {{ filter: brightness(1.06); }}
  .handle-input {{
    background: rgba(0,0,0,0.45);
    border: 1px solid var(--border);
    color: var(--text);
    border-radius: 9px;
    padding: 7px 11px;
    font-family: var(--mono);
    font-size: 12.5px;
    width: 165px;
  }}
  .stage {{
    width: 100%;
    max-width: 980px;
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 20px;
    padding: 20px;
    display: flex;
    justify-content: center;
    box-shadow: 0 24px 64px rgba(0,0,0,0.6);
  }}
  canvas {{
    width: 100%;
    max-width: 920px;
    height: auto;
    border-radius: 14px;
    display: block;
  }}
  canvas.portrait {{
    max-width: 480px;
  }}
  .actions {{
    width: 100%;
    max-width: 980px;
    margin-top: 18px;
    display: flex;
    gap: 12px;
    justify-content: space-between;
    flex-wrap: wrap;
  }}
  .toast {{
    position: fixed;
    bottom: 22px;
    background: rgba(16, 19, 27, 0.96);
    border: 1px solid rgba(216,180,118,0.5);
    padding: 9px 18px;
    border-radius: 999px;
    font-size: 13px;
    display: none;
  }}
</style>
</head>
<body>
  <div class="topbar">
    <div class="brand">
      <span>SymHost · 2026 AI Compute Wrapped</span>
      <span id="demo-badge" class="demo-pill" style="display:none">[DEMO SAMPLE]</span>
    </div>
    <div class="group">
      <button type="button" id="lang-btn" class="btn">EN / 简体中文</button>
      <a href="{REPO_URL}" target="_blank" rel="noopener noreferrer" id="star-btn" class="btn btn-gold">Star Mukicheung/SymHost on GitHub</a>
    </div>
  </div>

  <div class="toolbar">
    <div class="group">
      <input type="text" id="handle-input" class="handle-input" placeholder="@your-handle" maxlength="36" />
      <button type="button" class="btn active" data-ratio="16:9">16:9 X / Desktop</button>
      <button type="button" class="btn" data-ratio="3:4">3:4 RedNote / Mobile</button>
    </div>
    <div class="group">
      <button type="button" id="seal-btn" class="btn">Star &amp; Stamp Gold Genesis Seal</button>
    </div>
  </div>

  <div class="stage">
    <canvas id="card-canvas" width="1600" height="900"></canvas>
  </div>

  <div class="actions">
    <div class="group">
      <button type="button" id="save-btn" class="btn btn-gold">Save 2x Retina PNG Card</button>
      <button type="button" id="copy-btn" class="btn">Copy Share Caption</button>
    </div>
    <a href="https://mukicheung.github.io/SymHost/" target="_blank" rel="noopener noreferrer" class="btn">Open Online Interactive Playground</a>
  </div>

  <div id="toast" class="toast"></div>

<script>
(function() {{
  const DATA = {payload_json};
  const REPO_URL = "{REPO_URL}";
  let lang = (navigator.language || "").toLowerCase().startsWith("zh") ? "zh" : "en";
  let ratio = "16:9";
  let handle = "local-builder";
  let sealUnlocked = false;

  if (DATA.is_demo) {{
    const db = document.getElementById("demo-badge");
    db.style.display = "inline-block";
    db.textContent = lang === "zh" ? "[演示样本 — 本机暂未检出历史日志]" : "[DEMO SAMPLE — Zero local logs detected]";
  }}

  function encodeQR(text) {{
    const bytes = Array.from(new TextEncoder().encode(text));
    const SPECS = [[1,21,19,7,[]],[2,25,34,10,[6,18]],[3,29,55,15,[6,22]],[4,33,80,20,[6,26]],[5,37,108,26,[6,30]]];
    const spec = SPECS.find(s => bytes.length + 2 <= s[2]) || SPECS[4];
    const [ver, size, dataCap, ecLen, align] = spec;
    const bits = [];
    const push = (v, n) => {{ for (let i = n - 1; i >= 0; i--) bits.push((v >> i) & 1); }};
    push(4, 4); push(bytes.length, 8);
    bytes.forEach(b => push(b, 8));
    const maxB = dataCap * 8;
    push(0, Math.min(4, maxB - bits.length));
    while (bits.length % 8 !== 0) bits.push(0);
    let p = 0;
    while (bits.length < maxB) push([0xec, 0x11][p++ % 2], 8);
    const data = [];
    for (let i = 0; i < bits.length; i += 8) {{
      let b = 0; for (let j = 0; j < 8; j++) b = (b << 1) | bits[i + j];
      data.push(b);
    }}
    const exp = new Uint8Array(512), log = new Uint8Array(256);
    let x = 1;
    for (let i = 0; i < 255; i++) {{ exp[i] = x; log[x] = i; x <<= 1; if (x & 0x100) x ^= 0x11d; }}
    for (let i = 255; i < 512; i++) exp[i] = exp[i - 255];
    const mul = (a, b) => (a === 0 || b === 0) ? 0 : exp[log[a] + log[b]];
    let gen = [1];
    for (let i = 0; i < ecLen; i++) {{
      const nxt = new Array(gen.length + 1).fill(0);
      for (let j = 0; j < gen.length; j++) {{ nxt[j] ^= gen[j]; nxt[j + 1] ^= mul(gen[j], exp[i]); }}
      gen = nxt;
    }}
    const rem = new Array(ecLen).fill(0);
    for (const d of data) {{
      const f = d ^ rem.shift(); rem.push(0);
      for (let j = 0; j < ecLen; j++) rem[j] ^= mul(gen[j + 1], f);
    }}
    const cw = data.concat(rem);
    const grid = Array.from({{length: size}}, () => new Array(size).fill(0));
    const resv = Array.from({{length: size}}, () => new Array(size).fill(false));
    const setM = (r, c, v) => {{ if (r>=0 && r<size && c>=0 && c<size) {{ grid[r][c] = v ? 1 : 0; resv[r][c] = true; }} }};
    const finder = (tr, tc) => {{
      for (let r = -1; r <= 7; r++) for (let c = -1; c <= 7; c++) {{
        const inO = r>=0 && r<=6 && c>=0 && c<=6;
        setM(tr+r, tc+c, inO && (r===0||r===6||c===0||c===6||(r>=2&&r<=4&&c>=2&&c<=4)));
      }}
    }};
    finder(0, 0); finder(0, size - 7); finder(size - 7, 0);
    for (const ar of align) for (const ac of align) {{
      if (resv[ar][ac]) continue;
      for (let r = -2; r <= 2; r++) for (let c = -2; c <= 2; c++) setM(ar+r, ac+c, Math.max(Math.abs(r), Math.abs(c)) !== 1);
    }}
    for (let i = 8; i < size - 8; i++) {{
      if (!resv[6][i]) setM(6, i, i % 2 === 0);
      if (!resv[i][6]) setM(i, 6, i % 2 === 0);
    }}
    setM(size - 8, 8, 1);
    for (let i = 0; i < 9; i++) {{ resv[8][i] = true; resv[i][8] = true; }}
    for (let i = 0; i < 8; i++) {{ resv[8][size - 1 - i] = true; resv[size - 1 - i][8] = true; }}
    let bi = 0, up = true;
    for (let right = size - 1; right >= 1; right -= 2) {{
      if (right === 6) right = 5;
      for (let s = 0; s < size; s++) {{
        const r = up ? (size - 1 - s) : s;
        for (let dc = 0; dc < 2; dc++) {{
          const c = right - dc;
          if (!resv[r][c]) {{
            let bit = bi < cw.length * 8 ? ((cw[bi >> 3] >> (7 - (bi & 7))) & 1) : 0;
            bi++;
            if ((r + c) % 2 === 0) bit ^= 1;
            grid[r][c] = bit;
          }}
        }}
      }}
      up = !up;
    }}
    const d5 = 8;
    let d = d5 << 10;
    for (let i = 14; i >= 10; i--) if ((d >> i) & 1) d ^= (0x537 << (i - 10));
    const fmt = ((d5 << 10) | d) ^ 0x5412;
    const tl = [[8,0],[8,1],[8,2],[8,3],[8,4],[8,5],[8,7],[8,8],[7,8],[5,8],[4,8],[3,8],[2,8],[1,8],[0,8]];
    for (let i = 0; i < 15; i++) grid[tl[i][0]][tl[i][1]] = (fmt >> (14 - i)) & 1;
    for (let i = 0; i < 7; i++) grid[size - 1 - i][8] = (fmt >> (14 - i)) & 1;
    for (let i = 7; i < 15; i++) grid[8][size - 15 + i] = (fmt >> (14 - i)) & 1;
    return grid;
  }}

  const QR = encodeQR(REPO_URL);
  const fmtTok = n => n >= 1e9 ? (n/1e9).toFixed(2) + "B" : n >= 1e6 ? (n/1e6).toFixed(1) + "M" : Math.round(n).toLocaleString();

  function rrect(ctx, x, y, w, h, r) {{
    ctx.beginPath();
    ctx.moveTo(x+r, y); ctx.arcTo(x+w, y, x+w, y+h, r); ctx.arcTo(x+w, y+h, x, y+h, r);
    ctx.arcTo(x, y+h, x, y, r); ctx.arcTo(x, y, x+w, y, r); ctx.closePath();
  }}

  function render() {{
    const cv = document.getElementById("card-canvas");
    const port = ratio === "3:4";
    const W = port ? 1200 : 1600, H = port ? 1600 : 900;
    cv.width = W; cv.height = H;
    cv.classList.toggle("portrait", port);
    const ctx = cv.getContext("2d");

    const bg = ctx.createLinearGradient(0, 0, W, H);
    bg.addColorStop(0, "#0b0d13"); bg.addColorStop(0.5, "#121620"); bg.addColorStop(1, "#07080c");
    ctx.fillStyle = bg; ctx.fillRect(0, 0, W, H);

    const pad = 44;
    rrect(ctx, pad, pad, W - pad*2, H - pad*2, 26);
    ctx.strokeStyle = "rgba(216,180,118,0.55)"; ctx.lineWidth = 2.2; ctx.stroke();

    const lx = pad + 46, rx = W - pad - 46;
    const Mono = "'SF Mono', Menlo, Consolas, monospace";
    const Sans = "'SF Pro Display', 'Source Han Sans SC', sans-serif";

    ctx.textAlign = "left"; ctx.textBaseline = "top";
    ctx.fillStyle = "#f2d59e"; ctx.font = "700 22px " + Mono;
    ctx.fillText("SYMHOST // 2026 CENTURION LEDGER", lx, pad + 38);

    ctx.fillStyle = DATA.is_demo ? "#f5a623" : "#30d158";
    ctx.font = "600 15px " + Mono;
    const modeTxt = DATA.is_demo
      ? (lang === "zh" ? "[DEMO 演示样本 · 零本地记录]" : "[DEMO SHOWCASE · ZERO LOCAL LOGS]")
      : (lang === "zh" ? "本机只读审计核验 · 零字节上传" : "VERIFIED LOCAL STDLIB AUDIT · ZERO UPLOAD");
    ctx.fillText(modeTxt, lx, pad + 70);

    ctx.textAlign = "right";
    ctx.fillStyle = "#f5f6f8"; ctx.font = "600 20px " + Mono;
    ctx.fillText("@" + (handle || "local-builder"), rx, pad + 40);
    ctx.fillStyle = "#98a0b0"; ctx.font = "500 14px " + Mono;
    ctx.fillText(DATA.sessions_count.toLocaleString() + " SESSIONS · " + DATA.requests.toLocaleString() + " REQS", rx, pad + 70);

    const hy = port ? pad + 185 : pad + 155;
    ctx.textAlign = "left";
    ctx.fillStyle = "#98a0b0"; ctx.font = "600 16px " + Mono;
    ctx.fillText(lang === "zh" ? "官方 API 等效总账单" : "OFFICIAL API EQUIVALENT BILL", lx, hy);

    const grad = ctx.createLinearGradient(lx, hy + 26, lx + 520, hy + 125);
    grad.addColorStop(0, "#fff6e3"); grad.addColorStop(0.6, "#eac888"); grad.addColorStop(1, "#b88d48");
    ctx.fillStyle = grad; ctx.font = "800 " + (port ? "88px " : "96px ") + Mono;
    ctx.fillText("$" + DATA.cost_usd.toLocaleString("en-US", {{minimumFractionDigits: 2, maximumFractionDigits: 2}}), lx, hy + 28);

    const roi = Math.max(0.1, DATA.cost_usd / 2400).toFixed(1) + "x ROI";
    ctx.fillStyle = "#cfd6e4"; ctx.font = "600 25px " + Mono;
    ctx.fillText("≈ ¥" + Math.round(DATA.cost_cny).toLocaleString("en-US") + " CNY   |   " + roi + " (vs $200/mo Plan)", lx, hy + 138);

    // 4-Bucket bar
    const by = port ? hy + 230 : hy + 205;
    const bw = port ? W - lx*2 : W - lx*2 - 260;
    const tot = Math.max(1, DATA.total_tokens);
    const crW = Math.max(10, Math.round((DATA.cache_read_tokens / tot) * bw));
    const inW = Math.max(8, Math.round(((DATA.input_tokens + DATA.cache_write_tokens) / tot) * bw));
    rrect(ctx, lx, by, bw, 14, 7); ctx.fillStyle = "rgba(255,255,255,0.09)"; ctx.fill();
    rrect(ctx, lx, by, crW, 14, 7); ctx.fillStyle = "#d8b476"; ctx.fill();
    ctx.fillStyle = "#4da3ff"; ctx.fillRect(lx + crW, by, inW, 14);
    ctx.fillStyle = "#f5f6f8"; ctx.fillRect(lx + crW + inW, by, Math.max(4, bw - crW - inW), 14);

    // KPI Cards
    const gy = port ? by + 76 : by + 56;
    const tierTxt = DATA.cost_usd >= 25000 ? (lang === "zh" ? "S+ 主权算力巨鲸" : "S+ COMPUTE WHALE")
      : DATA.cost_usd >= 8000 ? (lang === "zh" ? "S 多路蜂群统帅" : "S FLEET OVERLORD")
      : (lang === "zh" ? "A+ 硅基系统架构师" : "A+ SILICON ARCHITECT");
    const topModel = (DATA.models && DATA.models[0]) ? DATA.models[0].model : "gemini-4-carbon";
    const cards = [
      [lang === "zh" ? "总吞吐量" : "TOTAL TOKENS", fmtTok(DATA.total_tokens)],
      [lang === "zh" ? "缓存命中率" : "CACHE HIT RATE", DATA.cache_hit_pct.toFixed(1) + "%"],
      [lang === "zh" ? "算力段位" : "COMPUTE TIER", tierTxt],
      [lang === "zh" ? "头号主力模型" : "TOP ENGINE", topModel]
    ];

    cards.forEach((c, i) => {{
      const cwBox = port ? 485 : 290;
      const chBox = port ? 115 : 96;
      const cx = port ? lx + (i % 2) * 515 : lx + (i % 3) * 308;
      const cy = port ? gy + Math.floor(i / 2) * 140 : gy + Math.floor(i / 3) * 114;
      if (!port && i === 3) {{
        ctx.fillStyle = "#98a0b0"; ctx.font = "600 14px " + Mono;
        ctx.fillText(c[0] + ": ", lx, H - pad - 66);
        ctx.fillStyle = "#f2d59e"; ctx.font = "700 19px " + Mono;
        ctx.fillText(c[1], lx + 150, H - pad - 69);
        return;
      }}
      rrect(ctx, cx, cy, cwBox, chBox, 14);
      ctx.fillStyle = "rgba(255,255,255,0.038)"; ctx.fill();
      ctx.strokeStyle = "rgba(255,255,255,0.09)"; ctx.lineWidth = 1; ctx.stroke();
      ctx.fillStyle = "#8d95a6"; ctx.font = "600 13px " + Mono;
      ctx.fillText(c[0], cx + 20, cy + 18);
      ctx.fillStyle = "#f5f6f8"; ctx.font = "700 24px " + Sans;
      ctx.fillText(c[1], cx + 20, cy + 48);
    }});

    // Real Scannable QR Code bottom-right
    const qSize = port ? 182 : 156;
    const qx = rx - qSize, qy = H - pad - 42 - qSize;
    rrect(ctx, qx, qy, qSize, qSize, 12);
    ctx.fillStyle = "#f5e6c8"; ctx.fill();
    const n = QR.length, quiet = 3, cell = qSize / (n + quiet * 2);
    ctx.fillStyle = "#090b10";
    for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {{
      if (QR[r][c]) {{
        const px = Math.floor(qx + (c + quiet) * cell);
        const py = Math.floor(qy + (r + quiet) * cell);
        ctx.fillRect(px, py, Math.ceil(qx + (c + quiet + 1) * cell) - px, Math.ceil(qy + (r + quiet + 1) * cell) - py);
      }}
    }}
    ctx.textAlign = "right";
    ctx.fillStyle = "#d8b476"; ctx.font = "700 13px " + Mono;
    ctx.fillText(lang === "zh" ? "扫码 3 秒盘点本机 AI 账单" : "SCAN FOR 3-SEC LOCAL AUDIT", qx - 18, qy + qSize - 42);
    ctx.fillStyle = "#98a0b0"; ctx.font = "500 14px " + Mono;
    ctx.fillText("github.com/Mukicheung/SymHost", qx - 18, qy + qSize - 20);

    if (sealUnlocked) {{
      ctx.save();
      ctx.translate(port ? W - pad - 165 : W - pad - 290, port ? pad + 255 : pad + 230);
      ctx.rotate(-0.14);
      ctx.beginPath(); ctx.arc(0, 0, 82, 0, Math.PI * 2);
      ctx.fillStyle = "rgba(216,180,118,0.16)"; ctx.fill();
      ctx.strokeStyle = "#f2d59e"; ctx.lineWidth = 3; ctx.stroke();
      ctx.textAlign = "center"; ctx.textBaseline = "middle";
      ctx.fillStyle = "#f2d59e"; ctx.font = "700 15px " + Mono;
      ctx.fillText("SYMHOST GENESIS", 0, -24);
      ctx.font = "800 19px " + Mono;
      ctx.fillText("STARRED", 0, 3);
      ctx.font = "600 13px " + Mono;
      ctx.fillText("VERIFIED BUILDER", 0, 27);
      ctx.restore();
    }}
  }}

  function toast(msg) {{
    const el = document.getElementById("toast");
    el.textContent = msg; el.style.display = "block";
    setTimeout(() => {{ el.style.display = "none"; }}, 2200);
  }}

  document.getElementById("lang-btn").addEventListener("click", () => {{
    lang = lang === "en" ? "zh" : "en"; render();
  }});
  document.getElementById("handle-input").addEventListener("input", e => {{
    handle = e.target.value.trim().replace(/^@+/, "") || "local-builder"; render();
  }});
  document.querySelectorAll("[data-ratio]").forEach(btn => {{
    btn.addEventListener("click", () => {{
      ratio = btn.dataset.ratio;
      document.querySelectorAll("[data-ratio]").forEach(b => b.classList.toggle("active", b === btn));
      render();
    }});
  }});
  const unlock = () => {{ sealUnlocked = true; render(); window.open(REPO_URL, "_blank", "noopener"); }};
  document.getElementById("seal-btn").addEventListener("click", unlock);
  document.getElementById("star-btn").addEventListener("click", () => {{ sealUnlocked = true; render(); }});
  document.getElementById("save-btn").addEventListener("click", () => {{
    const a = document.createElement("a");
    a.download = "symhost-2026-wrapped-" + ratio.replace(":", "x") + ".png";
    a.href = document.getElementById("card-canvas").toDataURL("image/png");
    a.click();
    toast(lang === "zh" ? "2x 超清 PNG 已保存" : "2x Retina PNG saved");
  }});
  document.getElementById("copy-btn").addEventListener("click", () => {{
    const txt = lang === "zh"
      ? "刚用 SymHost 盘了本机 2026 AI 算力账单：总吞吐 " + fmtTok(DATA.total_tokens) + " Tokens，官方 API 等效 $" + DATA.cost_usd.toFixed(2) + "（¥" + Math.round(DATA.cost_cny).toLocaleString() + "）！一行 Python 标准库命令 3 秒本地直跑：\\n" + REPO_URL
      : "Audited my 2026 local AI tokens with SymHost: " + fmtTok(DATA.total_tokens) + " tokens ($" + DATA.cost_usd.toFixed(2) + " official API equiv, " + DATA.cache_hit_pct.toFixed(1) + "% cache hit). One-line zero-upload local CLI:\\n" + REPO_URL;
    navigator.clipboard.writeText(txt).then(() => toast(lang === "zh" ? "晒单文案已复制" : "Share caption copied"));
  }});

  render();
}})();
</script>
</body>
</html>
"""


def _default_html_output_path() -> Path:
    posix_tmp = Path("/tmp")
    if posix_tmp.is_dir() and os.access(posix_tmp, os.W_OK):
        return posix_tmp / "symhost_2026_wrapped.html"
    return Path(tempfile.gettempdir()) / "symhost_2026_wrapped.html"


def _open_in_default_browser(html_path: Path) -> None:
    uri = html_path.resolve().as_uri()
    sys_name = platform.system()
    try:
        if sys_name == "Darwin":
            subprocess.Popen(["open", str(html_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        if sys_name == "Linux" and (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
            subprocess.Popen(["xdg-open", str(html_path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return
        if sys_name == "Windows" and hasattr(os, "startfile"):
            os.startfile(str(html_path))  # type: ignore[attr-defined]
            return
        webbrowser.open(uri)
    except Exception:
        pass


def build_arg_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="run.py",
        description="SymHost Zero-Clone Local AI Token Audit & 2026 Wrapped Card Generator",
    )
    p.add_argument("--no-open", action="store_true", help="Do not automatically open the generated HTML card in browser")
    p.add_argument("--demo", action="store_true", help="Force synthetic 90-day multi-vendor [DEMO] showcase")
    p.add_argument("--standalone", action="store_true", help="Force built-in single-file scanner even inside SymHost repo")
    p.add_argument("--usd-to-cny", type=float, default=DEFAULT_USD_TO_CNY, help="USD to CNY exchange rate (default: 7.25)")
    p.add_argument("--out", type=str, default=None, help="Custom output path for the self-contained HTML card")
    p.add_argument("--json", action="store_true", help="Emit JSON summary to stdout instead of ANSI table")
    return p


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    summary = collect_machine_summary(
        demo=bool(args.demo),
        standalone=bool(args.standalone),
        usd_to_cny=float(args.usd_to_cny),
    )

    out_path = Path(args.out).expanduser() if args.out else _default_html_output_path()
    try:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(build_standalone_wrapped_html(summary), encoding="utf-8")
    except OSError as exc:
        sys.stderr.write(f"[SymHost] Warning: could not write HTML card to {out_path}: {exc}\n")

    if args.json:
        print(json.dumps(summary, ensure_ascii=False, indent=2))
    else:
        print(format_ansi_card(summary, out_path))

    if not args.no_open and out_path.is_file():
        _open_in_default_browser(out_path)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
