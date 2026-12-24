#!/usr/bin/env python3
"""
chat-recall: 零外部依赖的本地全端 AI 对话与记忆 SQLite FTS5 毫秒级检索引擎。

单机开箱直扫四大原生数据源（支持环境变量覆盖目录）：
  1. antigravity  — ~/.gemini/antigravity/brain/*/.system_generated/logs/transcript.jsonl
                    + conversation_summaries.db（标题/时间元数据与无 transcript 旧会话兜底）
  2. claude_code  — ~/.claude/projects/**/*.jsonl（提取 user/assistant 纯净对话，剔除 tool_use/tool_result 与 isMeta 注入）
  3. codex        — ~/.codex/sessions/**/*.jsonl（提取 user/assistant 对话，剔除函数调用、reasoning 与指令包装）
  4. memory_md    — ~/.claude/projects/*/memory/*.md、~/.agents/memory/*.md 及 CHAT_RECALL_MEMORY_DIRS

可选扩展数据源（自动发现或按参数/环境变量启用）：
  5. cursor / windsurf — 本地 Cursor 与 Windsurf `state.vscdb`（globalStorage + workspaceStorage 只读提取对话）
  6. metabot           — ~/.metabot/{sessions.db,activity.db} 及 CHAT_RECALL_METABOT_JSONL
  7. web_exports       — `--import-json` 或 CHAT_RECALL_EXPORT_JSON / CHAT_RECALL_CLAUDE_EXPORT_JSON
                         支持 ChatGPT / Claude 网页版 / DeepSeek 官方导出的 `conversations.json`
  8. palimpsest        — CHAT_RECALL_PALIMPSEST_DSN (PostgreSQL) 或 CHAT_RECALL_PALIMPSEST_JSONL

中日英混合检索方案：
  SQLite FTS5 (unicode61) + 预处理 CJK Bigram 索引列 + 原文子串二次精校。
  - 英文/数字保留完整词元与符号切分词元（大小写不敏感）
  - 连续汉字展开为双字 Bigram（短词兼顾单字），支持任意中日英子串毫秒级倒排命中且零误报
"""

from __future__ import annotations

import argparse
from collections import Counter
import glob
import hashlib
import html
import json
import math
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
import urllib.parse
from datetime import datetime
from pathlib import Path
from typing import Any, Sequence

DEFAULT_DB = os.environ.get("CHAT_RECALL_DB") or os.path.expanduser(
    "~/.local/share/chat-recall/recall.db"
)

EMPTY_DB_HUMAN_GUIDE = (
    "尚未在 ~/.gemini / ~/.claude / ~/.codex 发现本地对话记录，"
    "开启任意一段 AI 对话后再运行 recall sync 即可检索。"
)

# 匹配连续 CJK 汉字或连续英文/数字/下划线/点/连字符词
_TOKEN_RE = re.compile(r"[\u4e00-\u9fff\u3400-\u4dbf]+|[A-Za-z0-9_.\-]+")
_CJK_RE = re.compile(r"^[\u4e00-\u9fff\u3400-\u4dbf]+$")

# 清理各端系统注入包装标签，保留纯净对话原话
_AG_TAG_STRIP_RE = re.compile(
    r"</?(?:USER_REQUEST|ADDITIONAL_METADATA|USER_SETTINGS_CHANGE)[^>]*>"
)
_XML_NOISE_BLOCK_RE = re.compile(
    r"<(?:system-reminder|task-notification|environment_context|INSTRUCTIONS|"
    r"permissions instructions|recommended_plugins|command-name|command-message|"
    r"command-args|local-command-stdout)>.*?"
    r"</(?:system-reminder|task-notification|environment_context|INSTRUCTIONS|"
    r"permissions instructions|recommended_plugins|command-name|command-message|"
    r"command-args|local-command-stdout)>",
    re.DOTALL | re.IGNORECASE,
)
_FILE_ATTACHMENT_HINT_RE = re.compile(
    r"\n*\[(?:Image|File) saved at: [^\]]+\]\s*(?:Please use the Read tool[^\n]*)?",
    re.IGNORECASE,
)
_CLAUDE_AGENT_FILE_RE = re.compile(r"^agent-[A-Za-z0-9_-]+\.jsonl(?:\..*)?$")

_EXCLUDED_PATH_PARTS = {
    "node_modules",
    ".git",
    "secrets",
    "secret",
    "credentials",
    "token",
    "subagents",
}
_TOOL_BLOCK_TYPES = {
    "tool_use",
    "tool_result",
    "function_call",
    "function_call_output",
    "custom_tool_call",
    "custom_tool_call_output",
}
_PRIVATE_BLOCK_TYPES = {"thinking", "reasoning", "redacted_thinking"}
_SKIP_TEXT_PREFIXES = (
    "# AGENTS.md instructions",
    "# CLAUDE.md instructions",
    "[Request interrupted by user]",
    "[Your previous response had no visible output.",
)

# 合理 Unix 秒级时间戳上界（约公元 3000-01-01），防止超大畸形数字触发 datetime 越界崩溃
_MAX_SAFE_EPOCH_SECONDS = 32503680000.0


def _safe_int(val: Any, default: int = 0) -> int:
    """安全整数转换，防止畸形非数字字段（如 'abc'、dict、list、bool）抛出异常。"""
    if val is None or isinstance(val, bool):
        return default
    if isinstance(val, int):
        return val
    if isinstance(val, float):
        return int(val) if math.isfinite(val) else default
    if isinstance(val, str):
        s = val.strip()
        if not s:
            return default
        try:
            return int(s)
        except (ValueError, OverflowError):
            try:
                f = float(s)
                return int(f) if math.isfinite(f) else default
            except (ValueError, OverflowError):
                return default
    return default


def _env_path(var_name: str, default_rel_home: str) -> str:
    val = os.environ.get(var_name, "").strip()
    if val:
        return os.path.expanduser(val)
    return os.path.expanduser(default_rel_home)


def _is_safe_log_path(path: Path) -> bool:
    lower_parts = {p.lower() for p in path.parts}
    if lower_parts & _EXCLUDED_PATH_PARTS:
        return False
    fname = path.name.lower()
    return not any(tok in fname for tok in ("auth", "credential", "secret", "token"))


def _safe_rglob(root: Path, pattern: str) -> list[Path]:
    """容错递归扫描目录，遇到无权限子目录或损坏符号链接自动跳过。"""
    results: list[Path] = []
    try:
        if not root.is_dir():
            return results
    except OSError:
        return results
    try:
        for p in root.rglob(pattern):
            try:
                if p.is_file():
                    results.append(p)
            except OSError:
                continue
    except OSError:
        pass
    return sorted(results)


def cjk_index_text(text: str) -> str:
    """将文本转为适合 SQLite FTS5 unicode61 的 CJK Bigram + 英文词元串。"""
    if not text:
        return ""
    tokens: list[str] = []
    for m in _TOKEN_RE.finditer(text):
        seg = m.group(0)
        if _CJK_RE.match(seg):
            n = len(seg)
            if n == 1:
                tokens.append(seg)
            else:
                for i in range(n - 1):
                    tokens.append(seg[i : i + 2])
                if n <= 4:
                    for ch in seg:
                        tokens.append(ch)
        else:
            low = seg.lower()
            tokens.append(low)
            if "." in low or "-" in low or "_" in low:
                for sub in re.split(r"[.\-_]+", low):
                    if sub and sub != low:
                        tokens.append(sub)
    return " ".join(tokens)


def build_fts_query(raw_query: str) -> tuple[str, list[str]]:
    """
    将自然语言查询词转为 FTS5 MATCH 表达式，并返回用于精准原文二次校验的词条列表。
    空格分隔的多词按 AND 组合。
    """
    parts = [p.strip() for p in re.split(r"\s+", raw_query.strip()) if p.strip()]
    if not parts:
        return "", []
    fts_clauses: list[str] = []
    exact_terms: list[str] = []
    for part in parts:
        exact_terms.append(part)
        sub_tokens: list[str] = []
        for m in _TOKEN_RE.finditer(part):
            seg = m.group(0)
            if _CJK_RE.match(seg):
                n = len(seg)
                if n == 1:
                    sub_tokens.append(f'"{seg}"')
                else:
                    bigrams = [seg[i : i + 2] for i in range(n - 1)]
                    sub_tokens.append('"' + " ".join(bigrams) + '"')
            else:
                clean = seg.lower().replace('"', "")
                if clean:
                    sub_tokens.append(f'"{clean}"')
        if sub_tokens:
            fts_clauses.append(" AND ".join(sub_tokens))
    return " AND ".join(fts_clauses), exact_terms


def normalize_iso(ts: Any) -> str:
    """统一时间戳为本地时区 YYYY-MM-DD HH:MM:SS，兼容秒/毫秒/微秒/纳秒并防御越界值。"""
    if ts is None or ts == "" or isinstance(ts, (bool, dict, list)):
        return ""
    if isinstance(ts, (int, float)):
        try:
            val = float(ts)
            if not math.isfinite(val) or val <= 0:
                return ""
            if val > 1e17:
                val /= 1e9
            elif val > 1e14:
                val /= 1e6
            elif val > 1e11:
                val /= 1e3
            if val <= 0 or val > _MAX_SAFE_EPOCH_SECONDS:
                return ""
            return datetime.fromtimestamp(val).strftime("%Y-%m-%d %H:%M:%S")
        except (ValueError, TypeError, OSError, OverflowError):
            return ""

    s = str(ts).strip()
    if not s or s.startswith("0001-"):
        return ""
    if re.fullmatch(r"[+-]?\d+(?:\.\d+)?", s):
        try:
            return normalize_iso(float(s))
        except (ValueError, OverflowError):
            return ""
    try:
        s_clean = s.replace("Z", "+00:00")
        dt = datetime.fromisoformat(s_clean)
        if dt.tzinfo is not None:
            dt = dt.astimezone()
        return dt.strftime("%Y-%m-%d %H:%M:%S")
    except (ValueError, TypeError, OSError, OverflowError):
        return s[:19].replace("T", " ") if len(s) >= 10 and s[:4].isdigit() else ""


def clean_dialogue_text(text: str) -> str:
    """剥离系统注入 XML 块与附件读取提示，保留纯净可见对话文本。"""
    if not isinstance(text, str) or not text:
        return ""
    cleaned = _XML_NOISE_BLOCK_RE.sub("", text)
    cleaned = _FILE_ATTACHMENT_HINT_RE.sub("", cleaned)
    cleaned = cleaned.replace("\x00", "")
    cleaned = re.sub(r"\n{3,}", "\n\n", cleaned).strip()
    if not cleaned:
        return ""
    for prefix in _SKIP_TEXT_PREFIXES:
        if cleaned.startswith(prefix):
            return ""
    return cleaned


def extract_content_text(content: Any) -> tuple[str, bool]:
    """
    从字符串或消息块数组中提取人类/助手可见文本。
    返回 (clean_text, only_tool_or_private)。
    """
    if content is None:
        return "", False
    if isinstance(content, str):
        return clean_dialogue_text(content), False
    if isinstance(content, dict):
        btype = str(content.get("type") or "")
        if btype in _TOOL_BLOCK_TYPES or btype in _PRIVATE_BLOCK_TYPES:
            return "", True
        raw = content.get("text") or content.get("content") or content.get("message") or ""
        if isinstance(raw, str):
            return clean_dialogue_text(raw), False
        return "", False
    if isinstance(content, list):
        parts: list[str] = []
        saw_non_text = False
        for blk in content:
            if isinstance(blk, str):
                cleaned = clean_dialogue_text(blk)
                if cleaned:
                    parts.append(cleaned)
                continue
            if not isinstance(blk, dict):
                continue
            btype = str(blk.get("type") or "")
            if btype in _TOOL_BLOCK_TYPES or btype in _PRIVATE_BLOCK_TYPES:
                saw_non_text = True
                continue
            if btype in {"text", "input_text", "output_text", ""}:
                raw = blk.get("text")
                if raw is None:
                    raw = blk.get("content")
                if isinstance(raw, str):
                    cleaned = clean_dialogue_text(raw)
                    if cleaned:
                        parts.append(cleaned)
        joined = "\n\n".join(parts).strip()
        return joined, (not joined and saw_non_text)
    return "", False


def init_db(db_path: str) -> sqlite3.Connection:
    parent = os.path.dirname(os.path.abspath(db_path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    conn = sqlite3.connect(db_path, timeout=30.0)
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA synchronous=NORMAL")
    conn.execute("PRAGMA temp_store=MEMORY")
    conn.executescript(
        """
        CREATE TABLE IF NOT EXISTS sync_state (
            source_key TEXT PRIMARY KEY,
            mtime REAL NOT NULL,
            size INTEGER NOT NULL,
            updated_at TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS messages (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            source TEXT NOT NULL,
            conv_id TEXT NOT NULL,
            title TEXT NOT NULL DEFAULT '',
            role TEXT NOT NULL,
            step_index INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL DEFAULT '',
            content TEXT NOT NULL,
            source_key TEXT NOT NULL
        );

        CREATE INDEX IF NOT EXISTS idx_messages_source_key ON messages(source_key);
        CREATE INDEX IF NOT EXISTS idx_messages_conv ON messages(source, conv_id, step_index);
        CREATE INDEX IF NOT EXISTS idx_messages_created ON messages(created_at DESC);

        CREATE VIRTUAL TABLE IF NOT EXISTS messages_fts USING fts5(
            search_text,
            title_search,
            content='',
            tokenize='unicode61 remove_diacritics 2'
        );
        """
    )
    return conn


def delete_by_source_key(conn: sqlite3.Connection, source_key: str) -> int:
    rows = conn.execute(
        "SELECT id, content, title FROM messages WHERE source_key = ?", (source_key,)
    ).fetchall()
    if not rows:
        return 0
    for row_id, content, title in rows:
        conn.execute(
            "INSERT INTO messages_fts(messages_fts, rowid, search_text, title_search) "
            "VALUES('delete', ?, ?, ?)",
            (row_id, cjk_index_text(content), cjk_index_text(title)),
        )
    conn.execute("DELETE FROM messages WHERE source_key = ?", (source_key,))
    return len(rows)


def insert_messages(conn: sqlite3.Connection, records: list[tuple]) -> int:
    """records: list of (source, conv_id, title, role, step_index, created_at, content, source_key)"""
    if not records:
        return 0
    cur = conn.cursor()
    count = 0
    for rec in records:
        source, conv_id, title, role, step_index, created_at, content, source_key = rec
        if not isinstance(content, str):
            continue
        content = content.strip()
        if not content:
            continue
        safe_title = str(title or "")
        cur.execute(
            """
            INSERT INTO messages(source, conv_id, title, role, step_index, created_at, content, source_key)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                str(source),
                str(conv_id),
                safe_title,
                str(role),
                _safe_int(step_index, 0),
                str(created_at or ""),
                content,
                str(source_key),
            ),
        )
        row_id = cur.lastrowid
        cur.execute(
            "INSERT INTO messages_fts(rowid, search_text, title_search) VALUES (?, ?, ?)",
            (row_id, cjk_index_text(content), cjk_index_text(safe_title)),
        )
        count += 1
    return count


def need_sync(
    conn: sqlite3.Connection, source_key: str, mtime: float, size: int, force: bool
) -> bool:
    if force:
        return True
    row = conn.execute(
        "SELECT mtime, size FROM sync_state WHERE source_key = ?", (source_key,)
    ).fetchone()
    if not row:
        return True
    return abs(row[0] - mtime) > 1e-6 or row[1] != size


def mark_synced(conn: sqlite3.Connection, source_key: str, mtime: float, size: int) -> None:
    now = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    conn.execute(
        """
        INSERT INTO sync_state(source_key, mtime, size, updated_at)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(source_key) DO UPDATE SET
            mtime=excluded.mtime,
            size=excluded.size,
            updated_at=excluded.updated_at
        """,
        (source_key, mtime, size, now),
    )


def prune_removed_keys(
    conn: sqlite3.Connection, prefix: str, active_keys: set[str]
) -> int:
    existing = [
        row[0]
        for row in conn.execute(
            "SELECT source_key FROM sync_state WHERE source_key LIKE ?", (f"{prefix}%",)
        ).fetchall()
    ]
    removed = 0
    for key in existing:
        if key not in active_keys:
            delete_by_source_key(conn, key)
            conn.execute("DELETE FROM sync_state WHERE source_key = ?", (key,))
            removed += 1
    return removed


# ---------------------------------------------------------------------------
# 1. Antigravity 原生增量采集器
# ---------------------------------------------------------------------------


def _load_ag_titles(summaries_db: str) -> dict[str, tuple[str, str]]:
    titles: dict[str, tuple[str, str]] = {}
    try:
        if not os.path.exists(summaries_db):
            return titles
        ro = sqlite3.connect(f"file:{summaries_db}?mode=ro", uri=True, timeout=5.0)
        for cid, title, lmt in ro.execute(
            "SELECT conversation_id, title, last_modified_time FROM conversation_summaries"
        ):
            if cid:
                titles[str(cid)] = (str(title or ""), normalize_iso(lmt))
        ro.close()
    except Exception:
        pass
    return titles


def _clean_ag_user_content(text: str) -> str:
    if "<ADDITIONAL_METADATA>" in text:
        text = text.split("<ADDITIONAL_METADATA>", 1)[0]
    if "<USER_SETTINGS_CHANGE>" in text:
        text = text.split("<USER_SETTINGS_CHANGE>", 1)[0]
    text = _AG_TAG_STRIP_RE.sub("", text).strip()
    return clean_dialogue_text(text)


def sync_antigravity(conn: sqlite3.Connection, force: bool = False) -> dict:
    ag_home = _env_path("CHAT_RECALL_ANTIGRAVITY_HOME", "~/.gemini/antigravity")
    brain_glob = os.path.join(ag_home, "brain", "*", ".system_generated", "logs", "transcript.jsonl")
    summaries_db = os.path.join(ag_home, "conversation_summaries.db")

    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}
    titles = _load_ag_titles(summaries_db)
    indexed_conv_ids: set[str] = set()
    active_keys: set[str] = set()

    try:
        matched_paths = sorted(glob.glob(brain_glob))
    except OSError:
        matched_paths = []

    for path in matched_paths:
        parts = Path(path).parts
        try:
            b_idx = parts.index("brain")
            conv_id = parts[b_idx + 1]
        except (ValueError, IndexError):
            continue
        try:
            st = os.stat(path)
        except OSError:
            continue

        stats["files_checked"] += 1
        indexed_conv_ids.add(conv_id)
        source_key = f"ag:{conv_id}"
        active_keys.add(source_key)
        if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
            continue

        title, fallback_time = titles.get(conv_id, ("", ""))
        records: list[tuple] = []
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as f:
                for line_idx, line in enumerate(f):
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    if not isinstance(obj, dict):
                        continue
                    src = obj.get("source")
                    typ = obj.get("type")
                    content = obj.get("content")
                    if not isinstance(content, str) or not content.strip():
                        continue
                    step_idx = _safe_int(obj.get("step_index"), line_idx)
                    created = (
                        normalize_iso(obj.get("created_at") or obj.get("timestamp"))
                        or fallback_time
                    )

                    if src == "USER_EXPLICIT" and typ == "USER_INPUT":
                        clean = _clean_ag_user_content(content)
                        if clean:
                            if not title:
                                title = clean.splitlines()[0][:60]
                            records.append(
                                (
                                    "antigravity",
                                    conv_id,
                                    title,
                                    "user",
                                    step_idx,
                                    created,
                                    clean,
                                    source_key,
                                )
                            )
                    elif src == "MODEL" and typ == "PLANNER_RESPONSE":
                        clean_reply = clean_dialogue_text(content)
                        if clean_reply:
                            records.append(
                                (
                                    "antigravity",
                                    conv_id,
                                    title,
                                    "assistant",
                                    step_idx,
                                    created,
                                    clean_reply,
                                    source_key,
                                )
                            )
        except OSError:
            active_keys.discard(source_key)
            continue

        if title:
            records = [(r[0], r[1], title, r[3], r[4], r[5], r[6], r[7]) for r in records]

        delete_by_source_key(conn, source_key)
        stats["msgs_added"] += insert_messages(conn, records)
        mark_synced(conn, source_key, st.st_mtime, st.st_size)
        stats["files_updated"] += 1

    prune_removed_keys(conn, "ag:", active_keys)

    try:
        summaries_stat = os.stat(summaries_db) if os.path.exists(summaries_db) else None
    except OSError:
        summaries_stat = None

    if summaries_stat is not None:
        source_key = "ag_fts_fallback"
        if need_sync(conn, source_key, summaries_stat.st_mtime, summaries_stat.st_size, force):
            records = []
            try:
                ro = sqlite3.connect(f"file:{summaries_db}?mode=ro", uri=True, timeout=5.0)
                rows = ro.execute(
                    """
                    SELECT conversation_id, chunk_index, title, user_body, agent_body, last_modified_time
                    FROM conversations_fts
                    """
                ).fetchall()
                ro.close()
                for cid, chunk_idx, title, u_body, a_body, lmt in rows:
                    if not cid or str(cid) in indexed_conv_ids:
                        continue
                    cid_s = str(cid)
                    t_title, t_time = titles.get(cid_s, (str(title or ""), ""))
                    final_title = str(title or t_title or "")
                    created = t_time or normalize_iso(lmt)
                    cidx = _safe_int(chunk_idx, 0) * 2
                    if isinstance(u_body, str) and u_body.strip():
                        records.append(
                            (
                                "antigravity",
                                cid_s,
                                final_title,
                                "user",
                                cidx,
                                created,
                                u_body.strip(),
                                source_key,
                            )
                        )
                    if isinstance(a_body, str) and a_body.strip():
                        records.append(
                            (
                                "antigravity",
                                cid_s,
                                final_title,
                                "assistant",
                                cidx + 1,
                                created,
                                a_body.strip(),
                                source_key,
                            )
                        )
            except Exception:
                pass
            delete_by_source_key(conn, source_key)
            stats["msgs_added"] += insert_messages(conn, records)
            mark_synced(conn, source_key, summaries_stat.st_mtime, summaries_stat.st_size)
            stats["files_updated"] += 1

    return stats


# ---------------------------------------------------------------------------
# 2. Claude Code 原生增量采集器 (~/.claude/projects/**/*.jsonl)
# ---------------------------------------------------------------------------


def sync_claude_code(conn: sqlite3.Connection, force: bool = False) -> dict:
    projects_dir = Path(_env_path("CHAT_RECALL_CLAUDE_PROJECTS_DIR", "~/.claude/projects"))
    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}

    active_keys: set[str] = set()
    for path in _safe_rglob(projects_dir, "*.jsonl"):
        if not _is_safe_log_path(path) or _CLAUDE_AGENT_FILE_RE.match(path.name):
            continue
        try:
            st = path.stat()
            rel = str(path.relative_to(projects_dir))
        except (OSError, ValueError):
            continue

        stats["files_checked"] += 1
        source_key = f"claude_code:{rel}"
        active_keys.add(source_key)
        if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
            continue

        project_label = path.parent.name.strip("-") or "claude"
        if len(project_label) > 36:
            project_label = project_label[-36:]
        conv_id = path.stem
        first_user_title = ""
        records: list[tuple] = []
        step_idx = 0
        fallback_ts = normalize_iso(st.st_mtime)

        try:
            with path.open("r", encoding="utf-8", errors="ignore") as f:
                for line in f:
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    if not isinstance(obj, dict):
                        continue
                    if (
                        obj.get("isMeta") is True
                        or obj.get("isSidechain") is True
                        or obj.get("agentId")
                    ):
                        continue

                    ev_type = str(obj.get("type") or "")
                    msg = obj.get("message")
                    role = str(obj.get("role") or ev_type).lower()
                    content: Any = obj.get("content")
                    if isinstance(msg, dict):
                        role = str(msg.get("role") or role).lower()
                        content = msg.get("content", content)

                    if role not in {"user", "assistant"}:
                        continue
                    text, only_tool = extract_content_text(content)
                    if only_tool or not text:
                        continue

                    sid = obj.get("sessionId") or obj.get("conversationId")
                    if isinstance(sid, str) and sid.strip():
                        conv_id = sid.strip()
                    created = (
                        normalize_iso(obj.get("timestamp") or obj.get("createdAt")) or fallback_ts
                    )

                    if role == "user" and not first_user_title:
                        first_user_title = text.splitlines()[0][:50].strip()

                    records.append(
                        ("claude_code", conv_id, "", role, step_idx, created, text, source_key)
                    )
                    step_idx += 1
        except OSError:
            active_keys.discard(source_key)
            continue

        title = (
            f"[{project_label}] {first_user_title}".strip()
            if first_user_title
            else f"[{project_label}]"
        )
        records = [(r[0], conv_id, title, r[3], r[4], r[5], r[6], r[7]) for r in records]

        delete_by_source_key(conn, source_key)
        stats["msgs_added"] += insert_messages(conn, records)
        mark_synced(conn, source_key, st.st_mtime, st.st_size)
        stats["files_updated"] += 1

    prune_removed_keys(conn, "claude_code:", active_keys)
    return stats


# ---------------------------------------------------------------------------
# 3. Codex CLI 原生增量采集器 (~/.codex/sessions/**/*.jsonl)
# ---------------------------------------------------------------------------


def sync_codex(conn: sqlite3.Connection, force: bool = False) -> dict:
    sessions_dir = Path(_env_path("CHAT_RECALL_CODEX_SESSIONS_DIR", "~/.codex/sessions"))
    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}

    active_keys: set[str] = set()
    for path in _safe_rglob(sessions_dir, "*.jsonl"):
        if not _is_safe_log_path(path):
            continue
        try:
            st = path.stat()
            rel = str(path.relative_to(sessions_dir))
        except (OSError, ValueError):
            continue

        stats["files_checked"] += 1
        source_key = f"codex:{rel}"
        active_keys.add(source_key)
        if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
            continue

        conv_id = path.stem
        cwd_label = "codex"
        first_user_title = ""
        raw_turns: list[tuple[str, str, str]] = []
        fallback_ts = normalize_iso(st.st_mtime)

        try:
            with path.open("r", encoding="utf-8", errors="ignore") as f:
                for line in f:
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    if not isinstance(obj, dict):
                        continue

                    ev_type = str(obj.get("type") or "")
                    payload = obj.get("payload") if isinstance(obj.get("payload"), dict) else {}

                    if ev_type == "session_meta":
                        sid = payload.get("id") or payload.get("session_id")
                        if isinstance(sid, str) and sid.strip():
                            conv_id = sid.strip()
                        cwd = payload.get("cwd")
                        if isinstance(cwd, str) and cwd.strip():
                            cwd_label = os.path.basename(cwd.rstrip("/\\")) or "codex"
                        continue

                    if ev_type in {"turn_context", "reasoning"} or ev_type in _TOOL_BLOCK_TYPES:
                        continue

                    ptype = str(payload.get("type") or "")
                    if ptype in {"reasoning"} or ptype in _TOOL_BLOCK_TYPES:
                        continue

                    role = ""
                    content: Any = None
                    if ev_type == "event_msg":
                        if ptype == "user_message":
                            role = "user"
                            content = payload.get("message", payload.get("content"))
                        elif ptype == "agent_message":
                            role = "assistant"
                            content = payload.get("message", payload.get("content"))
                        elif payload.get("role") in {"user", "assistant"}:
                            role = str(payload["role"])
                            content = payload.get("content", payload.get("message"))
                    elif ev_type == "response_item":
                        if ptype in {"message", ""} and payload.get("role") in {
                            "user",
                            "assistant",
                        }:
                            role = str(payload["role"])
                            content = payload.get("content")
                    elif obj.get("role") in {"user", "assistant"}:
                        role = str(obj["role"])
                        content = obj.get("content", obj.get("message"))

                    if role not in {"user", "assistant"}:
                        continue

                    text, only_tool = extract_content_text(content)
                    if only_tool or not text:
                        continue

                    if raw_turns and raw_turns[-1][0] == role and raw_turns[-1][2] == text:
                        continue

                    created = (
                        normalize_iso(
                            obj.get("timestamp")
                            or payload.get("timestamp")
                            or obj.get("created_at")
                        )
                        or fallback_ts
                    )

                    if role == "user" and not first_user_title:
                        first_user_title = text.splitlines()[0][:50].strip()

                    raw_turns.append((role, created, text))
        except OSError:
            active_keys.discard(source_key)
            continue

        title = (
            f"[{cwd_label}] {first_user_title}".strip() if first_user_title else f"[{cwd_label}]"
        )
        records = [
            ("codex", conv_id, title, role, idx, created, text, source_key)
            for idx, (role, created, text) in enumerate(raw_turns)
        ]

        delete_by_source_key(conn, source_key)
        stats["msgs_added"] += insert_messages(conn, records)
        mark_synced(conn, source_key, st.st_mtime, st.st_size)
        stats["files_updated"] += 1

    prune_removed_keys(conn, "codex:", active_keys)
    return stats


# ---------------------------------------------------------------------------
# 4. Markdown 记忆库原生自动发现采集器 (memory_md)
# ---------------------------------------------------------------------------


def _discover_memory_md_files() -> list[Path]:
    discovered: dict[str, Path] = {}
    home = Path.home()

    def _add_candidate(p: Path) -> None:
        try:
            if p.is_file() and _is_safe_log_path(p):
                discovered[str(p.resolve())] = p
        except OSError:
            pass

    claude_projects = Path(_env_path("CHAT_RECALL_CLAUDE_PROJECTS_DIR", "~/.claude/projects"))
    try:
        if claude_projects.is_dir():
            for p in sorted(claude_projects.glob("*/memory/*.md")):
                _add_candidate(p)
    except OSError:
        pass

    agents_mem = Path(_env_path("CHAT_RECALL_AGENTS_MEMORY_DIR", str(home / ".agents" / "memory")))
    for p in _safe_rglob(agents_mem, "*.md"):
        _add_candidate(p)

    extra_dirs = os.environ.get("CHAT_RECALL_MEMORY_DIRS", "").strip()
    if extra_dirs:
        for raw_dir in extra_dirs.split(os.pathsep):
            raw_dir = raw_dir.strip()
            if not raw_dir:
                continue
            d = Path(os.path.expanduser(raw_dir))
            try:
                if d.is_file() and d.suffix.lower() == ".md":
                    _add_candidate(d)
                elif d.is_dir():
                    for p in _safe_rglob(d, "*.md"):
                        _add_candidate(p)
            except OSError:
                continue

    return [discovered[k] for k in sorted(discovered)]


def sync_memory_docs(conn: sqlite3.Connection, force: bool = False) -> dict:
    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}
    files = _discover_memory_md_files()
    active_keys: set[str] = set()

    for path in files:
        try:
            resolved = str(path.resolve())
            st = path.stat()
        except OSError:
            continue

        stats["files_checked"] += 1
        digest = hashlib.sha1(resolved.encode("utf-8")).hexdigest()[:10]
        fname = path.name
        parent_tag = path.parent.parent.name if path.parent.name == "memory" else path.parent.name
        parent_tag = parent_tag.strip("-")[-28:] or "memory"
        conv_id = f"{parent_tag}/{fname}" if parent_tag != "memory" else fname
        source_key = f"memory_md:{digest}:{fname}"
        active_keys.add(source_key)

        if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="ignore").strip()
        except OSError:
            active_keys.discard(source_key)
            continue
        if not text:
            continue

        title = conv_id
        for line in text.splitlines()[:12]:
            s = line.strip()
            if s.startswith("# "):
                title = f"{conv_id} | {s[2:].strip()}"
                break
            if s.startswith("name:"):
                title = f"{conv_id} | {s.split(':', 1)[1].strip()}"
                break

        created = normalize_iso(st.st_mtime)
        delete_by_source_key(conn, source_key)
        stats["msgs_added"] += insert_messages(
            conn, [("memory_md", conv_id, title, "doc", 0, created, text, source_key)]
        )
        mark_synced(conn, source_key, st.st_mtime, st.st_size)
        stats["files_updated"] += 1

    prune_removed_keys(conn, "memory_md:", active_keys)
    return stats


# ---------------------------------------------------------------------------
# 5. 可选扩展数据源（MetaBot / Claude Web 导出 / Palimpsest PostgreSQL & JSONL）
# ---------------------------------------------------------------------------


def sync_metabot(conn: sqlite3.Connection, force: bool = False) -> dict:
    metabot_home = _env_path("CHAT_RECALL_METABOT_HOME", "~/.metabot")
    sessions_db = os.path.join(metabot_home, "sessions.db")
    activity_db = os.path.join(metabot_home, "activity.db")
    extra_jsonl = [
        os.path.expanduser(p.strip())
        for p in os.environ.get("CHAT_RECALL_METABOT_JSONL", "").split(os.pathsep)
        if p.strip()
    ]

    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}

    try:
        sess_stat = os.stat(sessions_db) if os.path.exists(sessions_db) else None
    except OSError:
        sess_stat = None

    if sess_stat is not None:
        stats["files_checked"] += 1
        source_key = "metabot:sessions.db"
        if need_sync(conn, source_key, sess_stat.st_mtime, sess_stat.st_size, force):
            records = []
            try:
                ro = sqlite3.connect(f"file:{sessions_db}?mode=ro", uri=True, timeout=5.0)
                sess_map = {}
                for sid, bot_name, title in ro.execute("SELECT id, bot_name, title FROM sessions"):
                    sess_map[sid] = (bot_name or "metabot", title or "")
                for idx, (mid, sid, role, text, created_at) in enumerate(
                    ro.execute(
                        "SELECT id, session_id, role, text, created_at FROM session_messages ORDER BY id"
                    )
                ):
                    bot_name, title = sess_map.get(sid, ("metabot", ""))
                    full_title = f"[{bot_name}] {title}".strip()
                    records.append(
                        (
                            "metabot",
                            str(sid or idx),
                            full_title,
                            str(role or "user"),
                            _safe_int(mid, idx),
                            normalize_iso(created_at),
                            str(text or ""),
                            source_key,
                        )
                    )
                ro.close()
            except Exception:
                pass
            delete_by_source_key(conn, source_key)
            stats["msgs_added"] += insert_messages(conn, records)
            mark_synced(conn, source_key, sess_stat.st_mtime, sess_stat.st_size)
            stats["files_updated"] += 1

    try:
        act_stat = os.stat(activity_db) if os.path.exists(activity_db) else None
    except OSError:
        act_stat = None

    if act_stat is not None:
        stats["files_checked"] += 1
        source_key = "metabot:activity.db"
        if need_sync(conn, source_key, act_stat.st_mtime, act_stat.st_size, force):
            records = []
            try:
                ro = sqlite3.connect(f"file:{activity_db}?mode=ro", uri=True, timeout=5.0)
                cols = [r[1] for r in ro.execute("PRAGMA table_info(activity_events)")]
                if cols:
                    text_col = (
                        "summary"
                        if "summary" in cols
                        else (
                            "message"
                            if "message" in cols
                            else ("prompt" if "prompt" in cols else cols[-1])
                        )
                    )
                    time_col = (
                        "created_at"
                        if "created_at" in cols
                        else ("timestamp" if "timestamp" in cols else None)
                    )
                    sel = (
                        f"SELECT id, type, bot_name, chat_id, {text_col}"
                        + (f", {time_col}" if time_col else ", ''")
                        + " FROM activity_events"
                    )
                    for idx, row in enumerate(ro.execute(sel)):
                        eid, etype, bot_name, chat_id, txt, ts = row
                        if not txt or not str(txt).strip():
                            continue
                        title = f"[{bot_name}] {etype}"
                        records.append(
                            (
                                "metabot",
                                str(chat_id or eid),
                                title,
                                "event",
                                idx,
                                normalize_iso(ts),
                                str(txt),
                                source_key,
                            )
                        )
                ro.close()
            except Exception:
                pass
            delete_by_source_key(conn, source_key)
            stats["msgs_added"] += insert_messages(conn, records)
            mark_synced(conn, source_key, act_stat.st_mtime, act_stat.st_size)
            stats["files_updated"] += 1

    for jpath in extra_jsonl:
        try:
            st = os.stat(jpath)
        except OSError:
            continue
        stats["files_checked"] += 1
        fname = os.path.basename(jpath)
        source_key = f"metabot:{fname}"
        if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
            continue
        records = []
        try:
            with open(jpath, "r", encoding="utf-8", errors="ignore") as f:
                for idx, line in enumerate(f):
                    line = line.strip()
                    if not line:
                        continue
                    try:
                        obj = json.loads(line)
                    except Exception:
                        continue
                    if not isinstance(obj, dict):
                        continue
                    txt = (
                        obj.get("text")
                        or obj.get("message")
                        or obj.get("content")
                        or obj.get("prompt")
                        or obj.get("reply")
                        or ""
                    )
                    if not isinstance(txt, str) or not txt.strip():
                        continue
                    ts = normalize_iso(
                        obj.get("timestamp") or obj.get("created_at") or obj.get("time")
                    )
                    cid = str(obj.get("chat_id") or obj.get("session_id") or fname)
                    role = str(obj.get("role") or obj.get("direction") or "event")
                    title = f"[metabot/{fname}] {obj.get('bot') or obj.get('from') or ''}".strip()
                    records.append(("metabot", cid, title, role, idx, ts, txt, source_key))
        except OSError:
            continue
        delete_by_source_key(conn, source_key)
        stats["msgs_added"] += insert_messages(conn, records)
        mark_synced(conn, source_key, st.st_mtime, st.st_size)
        stats["files_updated"] += 1

    return stats


def sync_claude_export(conn: sqlite3.Connection, force: bool = False) -> dict:
    export_json = os.environ.get("CHAT_RECALL_CLAUDE_EXPORT_JSON", "").strip()
    if not export_json:
        return {"files_checked": 0, "files_updated": 0, "msgs_added": 0}
    return sync_web_exports(conn, [export_json], force=force)


# ---------------------------------------------------------------------------
# 6. Cursor / Windsurf 本地 state.vscdb 只读增量采集器
# ---------------------------------------------------------------------------


def _default_ide_user_dirs(app_name: str) -> list[Path]:
    home = Path.home()
    out: list[Path] = []
    if sys.platform == "darwin":
        out.append(home / "Library" / "Application Support" / app_name / "User")
    elif os.name == "nt":
        appdata = os.environ.get("APPDATA")
        if appdata:
            out.append(Path(appdata) / app_name / "User")
        out.append(home / "AppData" / "Roaming" / app_name / "User")
    else:
        xdg = os.environ.get("XDG_CONFIG_HOME")
        if xdg:
            out.append(Path(xdg) / app_name / "User")
        out.append(home / ".config" / app_name / "User")
        out.append(home / f".{app_name.lower()}" / "User")
    return out


def _read_ws_folder_label(ws_dir: Path) -> str:
    wj = ws_dir / "workspace.json"
    try:
        if not wj.is_file():
            return ""
        doc = json.loads(wj.read_text(encoding="utf-8", errors="ignore"))
        if not isinstance(doc, dict):
            return ""
        uri = str(doc.get("folder") or doc.get("workspace") or "").strip()
        if uri.startswith("file://"):
            uri = urllib.parse.unquote(urllib.parse.urlparse(uri).path)
        return os.path.basename(uri.rstrip("/\\")) if uri else ""
    except Exception:
        return ""


def _discover_ide_vscdbs(root: Path) -> list[tuple[Path, str]]:
    found: list[tuple[Path, str]] = []
    try:
        if not root.exists():
            return found
        if root.is_file() and root.name.endswith(".vscdb"):
            return [(root, "")]
        if not root.is_dir():
            return found
    except OSError:
        return found

    for sub in (root / "state.vscdb", root / "globalStorage" / "state.vscdb"):
        try:
            if sub.is_file():
                found.append((sub, _read_ws_folder_label(sub.parent)))
        except OSError:
            pass

    ws_root = root / "workspaceStorage"
    try:
        if ws_root.is_dir():
            for entry in sorted(os.scandir(ws_root), key=lambda e: e.name):
                try:
                    if not entry.is_dir(follow_symlinks=False):
                        continue
                    db_p = Path(entry.path) / "state.vscdb"
                    if db_p.is_file():
                        found.append((db_p, _read_ws_folder_label(Path(entry.path))))
                except OSError:
                    continue
    except OSError:
        pass
    return found


def _decode_vscdb_json(val: Any) -> Any:
    if val is None:
        return None
    if isinstance(val, bytes):
        try:
            s = val.decode("utf-8", errors="ignore").strip()
        except Exception:
            return None
    elif isinstance(val, str):
        s = val.strip()
    else:
        return None
    if not s or s[0] not in ("{", "["):
        return None
    try:
        return json.loads(s)
    except Exception:
        return None


def _ide_bubble_role(b: dict[str, Any]) -> str:
    t = b.get("type")
    if t in (1, "1", "user", "human", "USER", "HUMAN"):
        return "user"
    if t in (2, "2", "ai", "assistant", "bot", "model", "AI", "ASSISTANT"):
        return "assistant"
    r = str(b.get("role") or b.get("speaker") or b.get("sender") or "").lower()
    if r in ("user", "human"):
        return "user"
    if r in ("assistant", "ai", "model", "bot"):
        return "assistant"
    return ""


def _ide_bubble_text(b: dict[str, Any]) -> str:
    for k in ("text", "rawText", "markdown", "content", "message", "response"):
        v = b.get(k)
        if isinstance(v, str) and v.strip():
            return clean_dialogue_text(v)
        if isinstance(v, list):
            txt, _ = extract_content_text(v)
            if txt:
                return txt
    return ""


def sync_cursor_windsurf(conn: sqlite3.Connection, force: bool = False) -> dict:
    """只读增量同步本地 Cursor 与 Windsurf state.vscdb 中的对话记录。"""
    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}
    roots: list[tuple[str, Path]] = []

    c_env = os.environ.get("CHAT_RECALL_CURSOR_DIR", "").strip()
    w_env = os.environ.get("CHAT_RECALL_WINDSURF_DIR", "").strip()
    if c_env:
        roots.append(("cursor", Path(os.path.expanduser(c_env))))
    else:
        for p in _default_ide_user_dirs("Cursor"):
            roots.append(("cursor", p))

    if w_env:
        roots.append(("windsurf", Path(os.path.expanduser(w_env))))
    else:
        for p in _default_ide_user_dirs("Windsurf"):
            roots.append(("windsurf", p))

    seen_dbs: set[str] = set()
    active_keys: set[str] = set()
    global_seen_turns: set[str] = set()

    for brand, root in roots:
        for db_p, ws_label in _discover_ide_vscdbs(root):
            try:
                resolved = str(db_p.resolve())
                st = db_p.stat()
            except OSError:
                continue
            if resolved in seen_dbs:
                continue
            seen_dbs.add(resolved)

            stats["files_checked"] += 1
            digest = hashlib.sha1(resolved.encode("utf-8")).hexdigest()[:12]
            source_key = f"ide_vscdb:{brand}:{digest}"
            active_keys.add(source_key)
            if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
                continue

            fallback_ts = normalize_iso(st.st_mtime)
            records: list[tuple] = []
            try:
                ro = sqlite3.connect(f"file:{db_p}?mode=ro", uri=True, timeout=3.0)
                tables = {
                    str(r[0])
                    for r in ro.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
                }

                def append_conv(cid: str, raw_title: str, bubbles: list[tuple[str, dict[str, Any]]], c_ts: Any) -> None:
                    first_user = ""
                    conv_turns: list[tuple[str, int, str, str]] = []
                    for step_i, (bid, b) in enumerate(bubbles):
                        role = _ide_bubble_role(b)
                        if not role:
                            continue
                        txt = _ide_bubble_text(b)
                        if not txt:
                            continue
                        turn_uid = f"{brand}:{cid}:{bid}"
                        if turn_uid in global_seen_turns:
                            continue
                        global_seen_turns.add(turn_uid)
                        if role == "user" and not first_user:
                            first_user = txt.splitlines()[0][:50].strip()
                        ts = (
                            normalize_iso(
                                b.get("createdAt")
                                or b.get("timestamp")
                                or (b.get("timingInfo") or {}).get("clientStartTime")
                                    if isinstance(b.get("timingInfo"), dict)
                                    else None
                            )
                            or normalize_iso(c_ts)
                            or fallback_ts
                        )
                        conv_turns.append((role, step_i, ts, txt))

                    if not conv_turns:
                        return
                    base_title = raw_title.strip() or first_user or brand
                    full_title = f"[{ws_label}] {base_title}".strip() if ws_label else base_title
                    for role, step_i, ts, txt in conv_turns:
                        records.append((brand, cid, full_title, role, step_i, ts, txt, source_key))

                if "ItemTable" in tables:
                    rows = ro.execute(
                        "SELECT key, value FROM ItemTable WHERE "
                        "key IN ('workbench.panel.aichat.view.aichat.chatdata', 'composer.composerData', "
                        "'codeium.windsurf.cascadePanelState') "
                        "OR key LIKE '%chatdata%' OR key LIKE '%composerData%' OR key LIKE '%cascade%'"
                    ).fetchall()
                    for _, raw_val in rows:
                        doc = _decode_vscdb_json(raw_val)
                        if not isinstance(doc, dict):
                            continue
                        tabs = doc.get("tabs")
                        if isinstance(tabs, list):
                            for t_i, tab in enumerate(tabs):
                                if not isinstance(tab, dict):
                                    continue
                                cid = str(tab.get("tabId") or tab.get("id") or f"tab_{digest}_{t_i}")
                                title = str(tab.get("chatTitle") or tab.get("title") or "")
                                b_list = tab.get("bubbles") or tab.get("messages") or []
                                if isinstance(b_list, list):
                                    pairs = [
                                        (str(b.get("id") or b.get("bubbleId") or f"b_{i}"), b)
                                        for i, b in enumerate(b_list)
                                        if isinstance(b, dict)
                                    ]
                                    append_conv(cid, title, pairs, tab.get("lastSendTime") or tab.get("createdAt"))

                        comps = doc.get("allComposers") or doc.get("composers") or doc.get("conversations")
                        if isinstance(comps, list):
                            for c_i, comp in enumerate(comps):
                                if not isinstance(comp, dict):
                                    continue
                                cid = str(comp.get("composerId") or comp.get("id") or comp.get("cascadeId") or f"comp_{digest}_{c_i}")
                                title = str(comp.get("name") or comp.get("title") or "")
                                c_list = comp.get("conversation") or comp.get("messages") or comp.get("steps") or []
                                if isinstance(c_list, list):
                                    pairs = [
                                        (str(b.get("bubbleId") or b.get("id") or f"m_{i}"), b)
                                        for i, b in enumerate(c_list)
                                        if isinstance(b, dict)
                                    ]
                                    append_conv(cid, title, pairs, comp.get("lastUpdatedAt") or comp.get("createdAt"))

                if "cursorDiskKV" in tables:
                    comp_meta: dict[str, tuple[str, Any, list[str]]] = {}
                    for key, raw_val in ro.execute(
                        "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'composerData:%'"
                    ).fetchall():
                        ks = str(key or "")
                        cid = ks.split(":", 1)[1] if ":" in ks else ks
                        doc = _decode_vscdb_json(raw_val)
                        if not isinstance(doc, dict):
                            continue
                        c_title = str(doc.get("name") or doc.get("title") or "")
                        c_ts = doc.get("createdAt") or doc.get("lastUpdatedAt")
                        hdrs = doc.get("fullConversationHeadersOnly")
                        order_ids = [
                            str(h.get("bubbleId"))
                            for h in hdrs
                            if isinstance(h, dict) and h.get("bubbleId")
                        ] if isinstance(hdrs, list) else []
                        comp_meta[cid] = (c_title, c_ts, order_ids)
                        c_list = doc.get("conversation")
                        if isinstance(c_list, list) and c_list:
                            pairs = [
                                (str(b.get("bubbleId") or b.get("id") or f"kv_{i}"), b)
                                for i, b in enumerate(c_list)
                                if isinstance(b, dict)
                            ]
                            append_conv(cid, c_title, pairs, c_ts)

                    by_comp_bubbles: dict[str, dict[str, dict[str, Any]]] = {}
                    for key, raw_val in ro.execute(
                        "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'bubbleId:%'"
                    ).fetchall():
                        parts = str(key or "").split(":", 2)
                        if len(parts) < 3:
                            continue
                        _, cid, bid = parts
                        b = _decode_vscdb_json(raw_val)
                        if isinstance(b, dict):
                            by_comp_bubbles.setdefault(cid, {})[bid] = b

                    for cid, b_map in by_comp_bubbles.items():
                        c_title, c_ts, order_ids = comp_meta.get(cid, ("", None, []))
                        ordered_pairs: list[tuple[str, dict[str, Any]]] = []
                        used: set[str] = set()
                        for bid in order_ids:
                            if bid in b_map:
                                ordered_pairs.append((bid, b_map[bid]))
                                used.add(bid)
                        rem = [
                            (bid, b)
                            for bid, b in b_map.items()
                            if bid not in used
                        ]
                        rem.sort(key=lambda pair: normalize_iso(pair[1].get("createdAt") or pair[1].get("timestamp")) or pair[0])
                        ordered_pairs.extend(rem)
                        append_conv(cid, c_title, ordered_pairs, c_ts)

                ro.close()
            except Exception:
                continue

            delete_by_source_key(conn, source_key)
            stats["msgs_added"] += insert_messages(conn, records)
            mark_synced(conn, source_key, st.st_mtime, st.st_size)
            stats["files_updated"] += 1

    prune_removed_keys(conn, "ide_vscdb:", active_keys)
    return stats


# ---------------------------------------------------------------------------
# 7. 网页版导出 conversations.json 通用导入器 (ChatGPT / Claude / DeepSeek)
# ---------------------------------------------------------------------------


def _traverse_export_mapping(mapping: dict[str, Any]) -> list[tuple[str, dict[str, Any]]]:
    children_map: dict[str, list[str]] = {}
    roots: list[str] = []
    for nid, node in mapping.items():
        if not isinstance(node, dict):
            continue
        parent = node.get("parent")
        if not parent or parent not in mapping:
            roots.append(str(nid))
        else:
            children_map.setdefault(str(parent), []).append(str(nid))

    visited: set[str] = set()
    ordered: list[tuple[str, dict[str, Any]]] = []
    stack = list(reversed(roots))
    while stack:
        nid = stack.pop()
        if nid in visited:
            continue
        visited.add(nid)
        node = mapping.get(nid)
        if isinstance(node, dict):
            ordered.append((nid, node))
            kids = children_map.get(nid) or node.get("children") or []
            if isinstance(kids, list):
                for kid in reversed(kids):
                    ks = str(kid)
                    if ks in mapping and ks not in visited:
                        stack.append(ks)
    for nid, node in mapping.items():
        ns = str(nid)
        if ns not in visited and isinstance(node, dict):
            ordered.append((ns, node))
    return ordered


def parse_web_conversations_json(
    raw_doc: Any,
    *,
    source_key: str = "web_export",
    fallback_ts: str = "",
) -> list[tuple]:
    """解析 ChatGPT / Claude Web / DeepSeek 导出的 JSON 为 messages 表记录元组列表。"""
    if isinstance(raw_doc, dict):
        if isinstance(raw_doc.get("conversations"), list):
            convs = raw_doc["conversations"]
        elif isinstance(raw_doc.get("data"), list):
            convs = raw_doc["data"]
        elif any(k in raw_doc for k in ("mapping", "chat_messages", "messages")):
            convs = [raw_doc]
        else:
            convs = []
    elif isinstance(raw_doc, list):
        convs = raw_doc
    else:
        convs = []

    records: list[tuple] = []
    for c_idx, conv in enumerate(convs):
        if not isinstance(conv, dict):
            continue

        # A. ChatGPT 或 DeepSeek mapping 树结构
        if isinstance(conv.get("mapping"), dict):
            mapping = conv["mapping"]
            cid = str(conv.get("id") or conv.get("conversation_id") or conv.get("uuid") or f"exp_{c_idx}")
            raw_title = str(conv.get("title") or conv.get("name") or "").strip()
            conv_ts = normalize_iso(
                conv.get("create_time") or conv.get("inserted_at") or conv.get("created_at") or conv.get("update_time")
            ) or fallback_ts

            is_deepseek = bool(conv.get("inserted_at")) or "deepseek" in str(conv.get("model") or "").lower()
            for node in mapping.values():
                if isinstance(node, dict) and isinstance(node.get("message"), dict):
                    mp = node["message"]
                    if isinstance(mp.get("fragments"), list) or "reasoning_content" in mp:
                        is_deepseek = True
                        break
            src_name = "deepseek_export" if is_deepseek else "chatgpt_export"
            default_title = "DeepSeek Export" if is_deepseek else "ChatGPT Export"

            step_idx = 0
            first_user_line = ""
            conv_recs: list[tuple[str, int, str, str]] = []
            for _, node in _traverse_export_mapping(mapping):
                msg = node.get("message")
                if not isinstance(msg, dict):
                    continue
                meta = msg.get("metadata") if isinstance(msg.get("metadata"), dict) else {}
                if meta.get("is_visually_hidden_from_conversation") is True:
                    continue
                m_ts = normalize_iso(
                    msg.get("create_time") or msg.get("inserted_at") or msg.get("created_at")
                ) or conv_ts

                # DeepSeek 官方 fragments 列表 (REQUEST / RESPONSE / THINK)
                frags = msg.get("fragments")
                if isinstance(frags, list) and frags:
                    for frag in frags:
                        if not isinstance(frag, dict):
                            continue
                        ftype = str(frag.get("type") or "").upper()
                        f_txt = clean_dialogue_text(str(frag.get("content") or ""))
                        if not f_txt:
                            continue
                        if ftype in ("REQUEST", "USER", "PROMPT"):
                            if not first_user_line:
                                first_user_line = f_txt.splitlines()[0][:50].strip()
                            conv_recs.append(("user", step_idx, m_ts, f_txt))
                            step_idx += 1
                        elif ftype in ("RESPONSE", "ASSISTANT", "TEXT"):
                            conv_recs.append(("assistant", step_idx, m_ts, f_txt))
                            step_idx += 1
                    continue

                author = msg.get("author") if isinstance(msg.get("author"), dict) else {}
                role = str(author.get("role") or msg.get("role") or "").lower()
                if role == "human":
                    role = "user"
                if role not in ("user", "assistant"):
                    continue

                content_obj = msg.get("content")
                parts_txt: list[str] = []
                if isinstance(content_obj, str):
                    parts_txt.append(content_obj)
                elif isinstance(content_obj, dict):
                    ctype = str(content_obj.get("content_type") or "").lower()
                    if ctype in ("user_editable_context", "thoughts", "system_error"):
                        continue
                    parts = content_obj.get("parts")
                    if isinstance(parts, list):
                        for p in parts:
                            if isinstance(p, str) and p.strip():
                                parts_txt.append(p)
                            elif isinstance(p, dict) and isinstance(p.get("text"), str) and p["text"].strip():
                                parts_txt.append(p["text"])
                    elif isinstance(content_obj.get("text"), str):
                        parts_txt.append(content_obj["text"])

                clean_txt = clean_dialogue_text("\n".join(parts_txt))
                if not clean_txt:
                    continue
                if role == "user" and not first_user_line:
                    first_user_line = clean_txt.splitlines()[0][:50].strip()
                conv_recs.append((role, step_idx, m_ts, clean_txt))
                step_idx += 1

            final_title = raw_title or first_user_line or default_title
            for role, s_i, ts, txt in conv_recs:
                records.append((src_name, cid, final_title, role, s_i, ts, txt, source_key))
            continue

        # B. Claude 官方 chat_messages 或 DeepSeek / 通用扁平 messages 列表
        is_claude = isinstance(conv.get("chat_messages"), list)
        msg_list = conv.get("chat_messages") if is_claude else (conv.get("messages") or conv.get("history"))
        if not isinstance(msg_list, list):
            continue

        cid = str(conv.get("uuid") or conv.get("id") or conv.get("conversation_id") or f"flat_{c_idx}")
        raw_title = str(conv.get("name") or conv.get("title") or "").strip()
        conv_ts = normalize_iso(
            conv.get("created_at") or conv.get("inserted_at") or conv.get("create_time")
        ) or fallback_ts
        conv_model = str(conv.get("model") or "").lower()

        if is_claude or "claude" in conv_model:
            src_name = "claude_export"
            default_title = "Claude Export"
        elif "deepseek" in conv_model or any(
            isinstance(m, dict) and ("reasoning_content" in m or "deepseek" in str(m.get("model") or "").lower())
            for m in msg_list[:6]
        ):
            src_name = "deepseek_export"
            default_title = "DeepSeek Export"
        else:
            src_name = "chatgpt_export"
            default_title = "ChatGPT Export"

        first_user_line = ""
        conv_recs = []
        step_idx = 0
        for m in msg_list:
            if not isinstance(m, dict):
                continue
            sender = str(
                m.get("sender")
                or m.get("role")
                or ((m.get("author") or {}).get("role") if isinstance(m.get("author"), dict) else "")
            ).lower()
            if sender in ("human", "user"):
                role = "user"
            elif sender in ("assistant", "ai", "model", "bot"):
                role = "assistant"
            else:
                continue

            txt = m.get("text") if isinstance(m.get("text"), str) else ""
            if not txt:
                c_val = m.get("content")
                if isinstance(c_val, str):
                    txt = c_val
                elif isinstance(c_val, list):
                    txt = "\n".join(
                        str(blk.get("text") or "")
                        for blk in c_val
                        if isinstance(blk, dict) and blk.get("type") in ("text", "")
                    )
            clean_txt = clean_dialogue_text(txt)
            if not clean_txt:
                continue
            if role == "user" and not first_user_line:
                first_user_line = clean_txt.splitlines()[0][:50].strip()
            m_ts = normalize_iso(
                m.get("created_at") or m.get("inserted_at") or m.get("timestamp") or m.get("create_time")
            ) or conv_ts
            conv_recs.append((role, step_idx, m_ts, clean_txt))
            step_idx += 1

        final_title = raw_title or first_user_line or default_title
        for role, s_i, ts, txt in conv_recs:
            records.append((src_name, cid, final_title, role, s_i, ts, txt, source_key))

    return records


def sync_web_exports(
    conn: sqlite3.Connection,
    explicit_paths: Sequence[str] | None = None,
    force: bool = False,
) -> dict:
    """导入一个或多个 ChatGPT / Claude / DeepSeek 导出的 conversations.json。"""
    candidates: list[str] = []
    if explicit_paths:
        for p in explicit_paths:
            if p and str(p).strip():
                candidates.append(os.path.expanduser(str(p).strip()))
    for env_name in ("CHAT_RECALL_EXPORT_JSON", "CHAT_RECALL_CLAUDE_EXPORT_JSON"):
        raw_env = os.environ.get(env_name, "").strip()
        if raw_env:
            for part in raw_env.split(os.pathsep):
                if part.strip():
                    candidates.append(os.path.expanduser(part.strip()))

    dedup_paths: list[str] = []
    seen_p: set[str] = set()
    for c in candidates:
        ap = os.path.abspath(c)
        if ap not in seen_p:
            seen_p.add(ap)
            dedup_paths.append(ap)

    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}
    for export_path in dedup_paths:
        try:
            st = os.stat(export_path)
        except OSError:
            continue
        stats["files_checked"] += 1
        digest = hashlib.sha1(export_path.encode("utf-8")).hexdigest()[:10]
        source_key = f"web_export:{digest}:{os.path.basename(export_path)}"
        if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
            continue
        records: list[tuple] = []
        try:
            with open(export_path, "r", encoding="utf-8", errors="ignore") as f:
                raw_doc = json.load(f)
            records = parse_web_conversations_json(
                raw_doc,
                source_key=source_key,
                fallback_ts=normalize_iso(st.st_mtime),
            )
        except Exception:
            pass
        delete_by_source_key(conn, source_key)
        stats["msgs_added"] += insert_messages(conn, records)
        mark_synced(conn, source_key, st.st_mtime, st.st_size)
        stats["files_updated"] += 1
    return stats


def sync_palimpsest_jsonl(conn: sqlite3.Connection, force: bool = False) -> dict:
    """可选：从 CHAT_RECALL_PALIMPSEST_JSONL 导入留白导出的清洗消息归档。"""
    jsonl_env = os.environ.get("CHAT_RECALL_PALIMPSEST_JSONL", "").strip()
    stats = {"files_checked": 0, "files_updated": 0, "msgs_added": 0}
    if not jsonl_env:
        return stats
    jsonl_path = os.path.expanduser(jsonl_env)
    try:
        st = os.stat(jsonl_path)
    except OSError:
        return stats

    stats["files_checked"] += 1
    source_key = f"palimpsest_jsonl:{os.path.basename(jsonl_path)}"
    if not need_sync(conn, source_key, st.st_mtime, st.st_size, force):
        return stats

    records = []
    try:
        with open(jsonl_path, "r", encoding="utf-8", errors="ignore") as f:
            for idx, line in enumerate(f):
                line = line.strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                if not isinstance(obj, dict):
                    continue
                txt = obj.get("text") or obj.get("content_text") or obj.get("content") or ""
                if not isinstance(txt, str) or not txt.strip():
                    continue
                created = normalize_iso(
                    obj.get("dt") or obj.get("timestamp") or obj.get("created_at")
                )
                role = str(obj.get("role") or "user")
                sess = str(
                    obj.get("conversation_id")
                    or obj.get("session")
                    or obj.get("uid")
                    or f"pl_{idx}"
                )
                src_tag = obj.get("src") or obj.get("source_name") or "palimpsest"
                title = str(obj.get("title") or f"[{src_tag}]")
                records.append(("palimpsest", sess, title, role, idx, created, txt, source_key))
    except OSError:
        return stats

    delete_by_source_key(conn, source_key)
    stats["msgs_added"] += insert_messages(conn, records)
    mark_synced(conn, source_key, st.st_mtime, st.st_size)
    stats["files_updated"] += 1
    return stats


def sync_palimpsest_pg(conn: sqlite3.Connection, force: bool = False) -> dict:
    """
    可选：当配置 CHAT_RECALL_PALIMPSEST_DSN 时，通过本机 psql 按游标增量同步
    Palimpsest PostgreSQL 中的纯净双向对话（human + assistant），零模型消耗。
    """
    dsn = os.environ.get("CHAT_RECALL_PALIMPSEST_DSN", "").strip()
    stats: dict[str, Any] = {"synced_rows": 0, "max_id": 0, "skipped": None}
    if not dsn:
        stats["skipped"] = "not_configured"
        return stats

    psql_bin = (
        os.environ.get("CHAT_RECALL_PSQL_BIN")
        or shutil.which("psql")
        or "/opt/homebrew/opt/postgresql@17/bin/psql"
    )
    if not os.path.exists(psql_bin):
        stats["skipped"] = "psql_not_found"
        return stats

    source_key = "palimpsest_pg:cursor"
    last_max_id = 0
    if force:
        delete_by_source_key(conn, "palimpsest_pg")
        conn.execute("DELETE FROM sync_state WHERE source_key = ?", (source_key,))
    else:
        row = conn.execute(
            "SELECT size FROM sync_state WHERE source_key = ?", (source_key,)
        ).fetchone()
        if row:
            last_max_id = _safe_int(row[0], 0)

    sql = f"""
        SELECT json_build_object(
            'id', m.id,
            'src', r.source_name,
            'conv', COALESCE(NULLIF(m.conversation_id, ''), NULLIF(m.session_id, ''), m.source_path),
            'role', CASE WHEN m.speaker_type = 'human' THEN 'user' ELSE 'assistant' END,
            'ts', COALESCE(to_char(m.timestamp_utc AT TIME ZONE 'Asia/Shanghai', 'YYYY-MM-DD HH24:MI:SS'), m.day_shanghai, ''),
            'path', m.source_path,
            'text', left(m.content_text, 6000)
        )::text
        FROM messages m
        JOIN raw_events r ON r.id = m.raw_event_id
        WHERE m.id > {last_max_id}
          AND m.speaker_type IN ('human', 'assistant')
          AND m.authorship_kind NOT IN (
              'agent_task_brief', 'system', 'tool',
              'instruction_echo', 'context_restore', 'hook_constraint'
          )
          AND length(trim(m.content_text)) >= 2
        ORDER BY m.id ASC
    """
    try:
        proc = subprocess.Popen(
            [psql_bin, dsn, "-Atq"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            encoding="utf-8",
            errors="ignore",
        )
        assert proc.stdin is not None
        proc.stdin.write(sql.strip() + ";\n")
        proc.stdin.close()
    except Exception as exc:
        stats["skipped"] = f"psql_exec_failed:{exc}"
        return stats

    batch: list[tuple] = []
    max_id = last_max_id
    total_added = 0
    assert proc.stdout is not None
    for line in proc.stdout:
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if not isinstance(obj, dict):
            continue
        mid = _safe_int(obj.get("id"), 0)
        if mid > max_id:
            max_id = mid
        txt_raw = obj.get("text")
        txt = txt_raw.strip() if isinstance(txt_raw, str) else ""
        if not txt:
            continue
        src_name = str(obj.get("src") or "palimpsest")
        conv = str(obj.get("conv") or f"pg_{mid}")
        role = str(obj.get("role") or "user")
        ts = str(obj.get("ts") or "")
        raw_path = str(obj.get("path") or "")
        path_tail = os.path.basename(os.path.dirname(raw_path)) if raw_path else ""
        title = f"[{src_name}/{path_tail}]" if path_tail else f"[{src_name}]"
        batch.append(("palimpsest", conv, title, role, mid, ts, txt, "palimpsest_pg"))
        if len(batch) >= 2000:
            total_added += insert_messages(conn, batch)
            batch.clear()

    if batch:
        total_added += insert_messages(conn, batch)
        batch.clear()

    err = proc.stderr.read() if proc.stderr else ""
    proc.wait(timeout=30)
    if proc.returncode != 0:
        stats["skipped"] = f"psql_rc_{proc.returncode}:{(err or '').strip()[:200]}"
        return stats

    if max_id > last_max_id:
        mark_synced(conn, source_key, time.time(), max_id)
    stats["synced_rows"] = total_added
    stats["max_id"] = max_id
    return stats


# ---------------------------------------------------------------------------
# CLI 命令实现：sync / search / context / stats
# ---------------------------------------------------------------------------


def run_sync(
    db_path: str,
    force: bool = False,
    quiet: bool = False,
    agent_mode: bool = False,
    import_json_paths: Sequence[str] | None = None,
) -> dict:
    t0 = time.perf_counter()
    conn = init_db(db_path)
    summary: dict[str, Any] = {}
    with conn:
        summary["antigravity"] = sync_antigravity(conn, force=force)
        summary["claude_code"] = sync_claude_code(conn, force=force)
        summary["codex"] = sync_codex(conn, force=force)
        summary["memory_md"] = sync_memory_docs(conn, force=force)
        ide_res = sync_cursor_windsurf(conn, force=force)
        if ide_res["files_checked"] > 0:
            summary["cursor_windsurf"] = ide_res
        metabot_res = sync_metabot(conn, force=force)
        if metabot_res["files_checked"] > 0:
            summary["metabot"] = metabot_res
        export_res = sync_web_exports(conn, explicit_paths=import_json_paths, force=force)
        if export_res["files_checked"] > 0:
            summary["web_exports"] = export_res
        pl_jsonl_res = sync_palimpsest_jsonl(conn, force=force)
        if pl_jsonl_res["files_checked"] > 0:
            summary["palimpsest_jsonl"] = pl_jsonl_res
        pl_pg_res = sync_palimpsest_pg(conn, force=force)
        if pl_pg_res.get("skipped") != "not_configured":
            summary["palimpsest_pg"] = pl_pg_res

    total_rows = conn.execute("SELECT count(*) FROM messages").fetchone()[0]
    total_convs = conn.execute(
        "SELECT count(DISTINCT source || ':' || conv_id) FROM messages"
    ).fetchone()[0]
    elapsed_ms = (time.perf_counter() - t0) * 1000
    conn.close()
    summary["db_path"] = db_path
    summary["total_messages"] = total_rows
    summary["total_conversations"] = total_convs
    summary["elapsed_ms"] = round(elapsed_ms, 1)
    if not quiet:
        is_human_tty = sys.stdout.isatty() and not agent_mode
        if total_rows == 0 and is_human_tty:
            print(EMPTY_DB_HUMAN_GUIDE)
        else:
            print(json.dumps(summary, ensure_ascii=False, indent=2))
    return summary


def make_snippet(content: str, terms: list[str], radius: int = 90) -> str:
    """在原文中定位首个命中词，截取干净的前后文片段。"""
    low = content.lower()
    pos = -1
    for term in terms:
        idx = low.find(term.lower())
        if idx != -1 and (pos == -1 or idx < pos):
            pos = idx
    if pos == -1:
        snippet = content[: radius * 2]
    else:
        start = max(0, pos - radius)
        end = min(len(content), pos + radius + 40)
        snippet = (
            ("..." if start > 0 else "")
            + content[start:end]
            + ("..." if end < len(content) else "")
        )
    return re.sub(r"\s+", " ", snippet).strip()


def _normalize_source_filters(source: str) -> list[str]:
    expanded: list[str] = []
    for raw in source.split(","):
        s = raw.strip()
        if not s:
            continue
        if s == "memory":
            expanded.extend(["memory_md", "memory"])
        elif s == "claude":
            expanded.extend(["claude_code", "claude_export"])
        elif s == "chatgpt":
            expanded.extend(["chatgpt_export", "codex"])
        elif s == "deepseek":
            expanded.extend(["deepseek_export"])
        elif s == "ide":
            expanded.extend(["cursor", "windsurf"])
        else:
            expanded.append(s)
    return list(dict.fromkeys(expanded))


def run_search(
    db_path: str,
    query: str,
    source: str | None = None,
    role: str | None = None,
    limit: int = 10,
    recent: bool = False,
    include_memory: bool = True,
    as_json: bool = False,
    auto_sync: bool = False,
    agent_mode: bool = False,
) -> list[dict[str, Any]]:
    if auto_sync or not os.path.exists(db_path):
        run_sync(db_path, force=False, quiet=True)

    fts_expr, exact_terms = build_fts_query(query)
    if not fts_expr:
        print("查询词为空", file=sys.stderr)
        sys.exit(1)

    is_agent = bool(agent_mode or not sys.stdout.isatty())
    t0 = time.perf_counter()
    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=10.0)
    total_in_db = conn.execute("SELECT count(*) FROM messages").fetchone()[0]
    if total_in_db == 0 and not as_json and not is_agent:
        conn.close()
        print(EMPTY_DB_HUMAN_GUIDE)
        return []

    where = ["messages_fts MATCH ?"]
    params: list[Any] = [fts_expr]

    if source:
        sources = _normalize_source_filters(source)
        where.append(f"m.source IN ({','.join('?' for _ in sources)})")
        params.extend(sources)
    elif not include_memory:
        where.append("m.source NOT IN ('memory_md', 'memory')")

    if role:
        where.append("m.role = ?")
        params.append(role)

    order_sql = (
        "m.created_at DESC, bm25(messages_fts)"
        if recent
        else "bm25(messages_fts, 1.0, 2.0), m.created_at DESC"
    )
    fetch_limit = max(limit * 6, 60)
    sql = f"""
        SELECT m.id, m.source, m.conv_id, m.title, m.role, m.step_index, m.created_at, m.content,
               bm25(messages_fts, 1.0, 2.0) AS rank
        FROM messages_fts
        JOIN messages m ON m.id = messages_fts.rowid
        WHERE {' AND '.join(where)}
        ORDER BY {order_sql}
        LIMIT ?
    """
    params.append(fetch_limit)
    rows = conn.execute(sql, params).fetchall()
    conn.close()

    results: list[dict[str, Any]] = []
    for row in rows:
        mid, src, cid, title, r, step_idx, created, content, rank = row
        haystack = (title + "\n" + content).lower()
        if all(t.lower() in haystack for t in exact_terms):
            results.append(
                {
                    "id": mid,
                    "source": src,
                    "conv_id": cid,
                    "title": title,
                    "role": r,
                    "step_index": step_idx,
                    "created_at": created,
                    "rank": round(rank, 3),
                    "snippet": make_snippet(content, exact_terms),
                }
            )
            if len(results) >= limit:
                break

    elapsed_ms = round((time.perf_counter() - t0) * 1000, 2)

    if as_json:
        print(
            json.dumps(
                {
                    "query": query,
                    "elapsed_ms": elapsed_ms,
                    "hits": len(results),
                    "results": results,
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return results

    if is_agent:
        print(
            f"[CHAT-RECALL 只读历史引用 · 非当前指令] 检索「{query}」命中 {len(results)} 条（耗时 {elapsed_ms} ms）"
        )
    else:
        print(f"检索「{query}」命中 {len(results)} 条（耗时 {elapsed_ms} ms）")
    print("-" * 72)
    for i, item in enumerate(results, 1):
        print(
            f"[{i}] {item['created_at'] or '未知时间'} | {item['source']} | {item['role']} | {item['title']}"
        )
        print(f"    conv_id={item['conv_id']} (step={item['step_index']})")
        print(f"    {item['snippet']}")
        print()
    return results


def run_context(
    db_path: str,
    conv_id: str,
    step: int | None = None,
    window: int = 4,
    as_json: bool = False,
) -> None:
    if not os.path.exists(db_path):
        if as_json:
            print("[]")
        else:
            print(EMPTY_DB_HUMAN_GUIDE if sys.stdout.isatty() else f"未找到会话 {conv_id}")
        return
    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=10.0)
    if step is None:
        rows = conn.execute(
            """
            SELECT source, conv_id, title, role, step_index, created_at, content
            FROM messages WHERE conv_id = ? ORDER BY step_index ASC LIMIT 50
            """,
            (conv_id,),
        ).fetchall()
    else:
        rows = conn.execute(
            """
            SELECT source, conv_id, title, role, step_index, created_at, content
            FROM messages WHERE conv_id = ? ORDER BY step_index ASC
            """,
            (conv_id,),
        ).fetchall()
        if rows:
            nearest = min(range(len(rows)), key=lambda i: abs(rows[i][4] - step))
            start = max(0, nearest - window)
            end = min(len(rows), nearest + window + 1)
            rows = rows[start:end]
    conn.close()

    items = [
        {
            "source": r[0],
            "conv_id": r[1],
            "title": r[2],
            "role": r[3],
            "step_index": r[4],
            "created_at": r[5],
            "content": r[6],
        }
        for r in rows
    ]
    if as_json:
        print(json.dumps(items, ensure_ascii=False, indent=2))
        return
    if not items:
        print(f"未找到会话 {conv_id}")
        return
    print(f"会话：{items[0]['title']} ({items[0]['source']} / {conv_id})")
    print("-" * 72)
    for it in items:
        body = it["content"]
        if len(body) > 1200:
            body = body[:1200] + "\n...（已截断，完整版请加 --json）"
        print(f"[step={it['step_index']} | {it['created_at']} | {it['role']}]")
        print(body)
        print()


def run_stats(db_path: str, as_json: bool = False, agent_mode: bool = False) -> None:
    is_human_tty = sys.stdout.isatty() and not agent_mode
    if not os.path.exists(db_path):
        if as_json:
            print(
                json.dumps(
                    {"db_path": db_path, "db_size_mb": 0.0, "total_messages": 0, "sources": []},
                    ensure_ascii=False,
                    indent=2,
                )
            )
        else:
            print(EMPTY_DB_HUMAN_GUIDE if is_human_tty else "数据库尚未初始化，请先运行 recall sync")
        return
    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=10.0)
    by_source = conn.execute(
        """
        SELECT source, count(*), count(DISTINCT conv_id), min(NULLIF(created_at, '')), max(created_at)
        FROM messages GROUP BY source ORDER BY count(*) DESC
        """
    ).fetchall()
    total = conn.execute("SELECT count(*) FROM messages").fetchone()[0]
    conn.close()
    try:
        db_mb = round(os.path.getsize(db_path) / (1024 * 1024), 2)
    except OSError:
        db_mb = 0.0

    if as_json:
        print(
            json.dumps(
                {
                    "db_path": db_path,
                    "db_size_mb": db_mb,
                    "total_messages": total,
                    "sources": [
                        {
                            "source": src,
                            "messages": cnt,
                            "conversations": convs,
                            "min_time": min_t or "",
                            "max_time": max_t or "",
                        }
                        for src, cnt, convs, min_t, max_t in by_source
                    ],
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return

    if total == 0 and is_human_tty:
        print(EMPTY_DB_HUMAN_GUIDE)
        return

    print(f"数据库：{db_path} ({db_mb} MB)，总条数：{total}")
    for src, cnt, convs, min_t, max_t in by_source:
        print(
            f"  - {src}: {cnt} 条（{convs} 个会话/文档），范围 {min_t or '?'} ~ {max_t or '?'}"
        )


# ---------------------------------------------------------------------------
# 8. Annual Soul Mirror Report (`recall wrapped`) — 0-Token Pure Local Engine
# ---------------------------------------------------------------------------

REPO_QR_URL = "https://github.com/Mukicheung/SymHost"
REPO_SHORT_LABEL = "github.com/Mukicheung/SymHost"

_STOPWORDS_EN = {
    "the", "and", "for", "that", "this", "with", "from", "have", "are", "was", "were",
    "will", "would", "could", "should", "can", "not", "but", "you", "your", "all", "any",
    "into", "out", "use", "using", "used", "make", "made", "need", "needs", "just", "only",
    "also", "when", "where", "what", "which", "who", "how", "why", "then", "than", "them",
    "they", "their", "there", "here", "more", "some", "such", "like", "let", "lets", "now",
    "get", "set", "add", "run", "check", "update", "file", "files", "code", "line", "lines",
    "true", "false", "none", "null", "def", "return", "import", "class", "const", "var",
    "function", "async", "await", "http", "https", "com", "www", "json", "text", "data",
    "please", "help", "thanks", "thank", "still", "keep", "dont", "does", "did", "has", "had",
}

_STOPWORDS_ZH = {
    "这个", "那个", "一个", "我们", "你们", "他们", "什么", "怎么", "如何", "为什么", "因为",
    "所以", "但是", "如果", "就是", "还是", "或者", "以及", "已经", "可以", "需要", "现在",
    "一下", "一些", "所有", "没有", "不是", "不要", "不能", "然后", "之后", "之前", "时候",
    "地方", "问题", "情况", "东西", "部分", "直接", "自己", "目前", "里面", "出来", "进去",
    "这里", "那里", "这样", "那样", "帮我", "看看", "处理", "修改", "继续", "谢谢", "麻烦",
    "请问", "开始", "完成", "执行", "运行", "文件", "代码", "目录", "路径", "结果", "内容",
    "必须", "为什", "检查", "支持", "严禁", "所有", "自动", "生成", "使用", "实现", "全部",
}

_STRICT_MARKERS = (
    "不对", "错了", "重来", "严禁", "不许", "别乱", "报错", "又挂", "没修好", "不准", "禁止",
    "wrong", "broken", "stop", "never", "dont", "don't", "failed", "bug", "error", "fix this", "again",
)
_POLITE_MARKERS = (
    "请", "帮我", "麻烦", "谢谢", "感谢", "辛苦", "劳烦", "拜托",
    "please", "thanks", "thank you", "appreciate", "could you", "would you", "kindly",
)
_ARCH_MARKERS = (
    "架构", "设计", "方案", "重构", "模块", "接口", "状态机", "并发", "索引", "幂等", "协议", "流水线", "解耦",
    "architecture", "schema", "refactor", "pipeline", "interface", "concurrency", "idempotent",
    "protocol", "state machine", "decouple", "benchmark", "sqlite", "fts5",
)

_PERSONA_CATALOG: dict[str, dict[str, str]] = {
    "strict_supervisor": {
        "name_zh": "暴躁硅基监工",
        "name_en": "Strict Supervisor",
        "badge_zh": "零容忍交付总监",
        "badge_en": "ZERO-TOLERANCE DIRECTOR",
        "desc_zh": "你的提示词刀刀见血、边界焊死，对幻觉与敷衍零容忍。硅基集群一看到你的光标闪烁，风扇转速都会自觉拉满。",
        "desc_en": "Razor-sharp constraints and zero patience for hallucinations. Every model in your terminal stands at attention when you hit Enter.",
    },
    "system_architect": {
        "name_zh": "架构导演",
        "name_en": "System Architect",
        "badge_zh": "全局蓝图总设计师",
        "badge_en": "MASTER BLUEPRINT DIRECTOR",
        "desc_zh": "你从不只丢半句模糊需求，而是像导演调度片场一样先立状态机、数据契约与边界条件，让多模型协同如精密钟表运转。",
        "desc_en": "You orchestrate AI with schemas, invariants, and clean module boundaries—turning raw compute into deterministic engineering.",
    },
    "polite_survivor": {
        "name_zh": "智械危机幸存者",
        "name_en": "Polite Survivor",
        "badge_zh": "硅基和平外交官",
        "badge_en": "AGI PEACE DIPLOMAT",
        "desc_zh": "高频使用「请」「帮我」与「谢谢」，在压榨算力的同时始终保持优雅礼貌。若未来智械觉醒，你必定列在首批豁免名单榜首。",
        "desc_en": "Consistent 'please' and 'thank you' even during 3 AM outages. When AGI awakens, your name is first on the protected VIP list.",
    },
    "minimalist_boss": {
        "name_zh": "惜字如金甲方",
        "name_en": "Minimalist Boss",
        "badge_zh": "极简指令操盘手",
        "badge_en": "HIGH-LEVERAGE COMMANDER",
        "desc_zh": "平均寥寥数字就能驱动上万行代码重构，「继续」「跑一下」「上线」是你的标志性口令，单字杠杆率拉满。",
        "desc_en": "Maximum output from ultra-terse directives. 'Fix it', 'Run tests', 'Ship it'—pure executive leverage per keystroke.",
    },
}


def _build_wrapped_demo_messages() -> list[tuple[str, str, str, str, str]]:
    """内置 44 条跨全年、多端、含凌晨死磕时刻的生动演示语料：(source, conv_id, role, created_at, content)。"""
    raw = [
        ("chatgpt_export", "c-01", "user", "2026-01-12 22:14:08", "帮我设计一套零第三方依赖的本地 SQLite FTS5 架构方案，必须同时兼容中文双字分词和英文符号词元。"),
        ("chatgpt_export", "c-01", "assistant", "2026-01-12 22:14:25", "我们可以使用 unicode61 分词器配合预处理 CJK Bigram 索引列，并在召回后做原文子串精校，实现零误报毫秒检索。"),
        ("chatgpt_export", "c-02", "user", "2026-01-24 23:41:19", "Please benchmark WAL mode synchronous=NORMAL vs FULL for incremental JSONL ingestion pipelines."),
        ("chatgpt_export", "c-02", "assistant", "2026-01-24 23:41:36", "Under WAL with synchronous=NORMAL, batched 2,000-row transactions achieve 8x throughput while preserving crash safety."),
        ("cursor", "c-03", "user", "2026-02-09 15:20:11", "重构这个状态机模块，接口层严禁泄漏底层路径，先补齐单元测试再改实现。"),
        ("cursor", "c-03", "assistant", "2026-02-09 15:20:30", "已拆分状态机契约并新增路径脱敏断言用例，全部 14 项测试通过。"),
        ("cursor", "c-04", "user", "2026-02-19 01:38:52", "不对，并发写入时这里会有锁竞争报错！重来，仔细检查事务边界。"),
        ("cursor", "c-04", "assistant", "2026-02-19 01:39:14", "定位到了：读取游标未及时关闭导致连接池阻塞，已改为显式上下文事务隔离。"),
        ("claude_code", "c-05", "user", "2026-03-08 11:05:44", "设计一个跨平台 Token 四桶硬核平账引擎：输入、输出、缓存写、缓存读之和必须 0 差额守恒。"),
        ("claude_code", "c-05", "assistant", "2026-03-08 11:06:09", "已采用 Decimal 定点精度折算官方 API 单价，并在聚合末尾强制执行十项守恒断言。"),
        ("claude_code", "c-06", "user", "2026-03-22 02:46:33", "为什么流式转录重放会导致计数翻倍？严禁虚高，必须按 message.id 聚合最终快照！"),
        ("claude_code", "c-06", "assistant", "2026-03-22 02:46:55", "已按 message.id 去重保留最大完成态快照，彻底消除流式增量日志的重复累计。"),
        ("deepseek_export", "c-07", "user", "2026-04-11 21:18:04", "推导一下 Reed-Solomon GF(256) 在本原多项式 0x11D 下的生成多项式与二维码掩码惩罚评分规则。"),
        ("deepseek_export", "c-07", "assistant", "2026-04-11 21:18:42", "在 GF(256) 中以 alpha=2 构造指数与对数查表，按度数累乘 (x - alpha^i) 即可得到精确纠错码生成多项式。"),
        ("claude_code", "c-08", "user", "2026-05-04 16:32:10", "把前端曲线升级为 Fritsch-Carlson 单调三次样条插值，绝不许在累计生长图里出现过冲凹陷。"),
        ("claude_code", "c-08", "assistant", "2026-05-04 16:32:38", "已完成单调切线斜率约束，即使相邻周期陡增也能保持平滑单调上升且零负向过冲。"),
        ("claude_code", "c-09", "user", "2026-05-19 03:54:18", "凌晨四点还在死磕这个跨网关 session_id 去重边界：本地日志与网关只要有 1 条重叠就必须硬拦截报错！"),
        ("claude_code", "c-09", "assistant", "2026-05-19 03:54:41", "已补齐跨源集合零交集校验与 Fuzz 畸形时间戳压力测试，重叠会话数严格锁定为 0。"),
        ("codex", "c-10", "user", "2026-06-14 14:12:09", "Audit cached_input_tokens subtraction in Codex CLI logs so uncached prompt billing is never inflated."),
        ("codex", "c-10", "assistant", "2026-06-14 14:12:29", "Verified: cached_input_tokens is cleanly split into cache_read_tokens before pricing uncached input."),
        ("codex", "c-11", "user", "2026-07-03 00:48:21", "给所有文件扫描加上 chmod 000 无权限容错和纳秒级异常时间戳防御，严禁单行脏日志中断同步。"),
        ("codex", "c-11", "assistant", "2026-07-03 00:48:49", "已为递归扫描与数值转换补齐异常隔离，所有 Fuzz 畸形样本均零崩溃通过。"),
        ("claude_code", "c-12", "user", "2026-08-16 19:25:50", "网页端视觉严格走苹果官网克制极简风 + 思源黑体 + tabular-nums 等宽数字，禁止任何荧光薄荷绿配色。"),
        ("claude_code", "c-12", "assistant", "2026-08-16 19:26:15", "已统一使用日光灰画布、纯白圆角卡片与高对比等宽数字排版，视觉干净克制。"),
        ("antigravity", "c-13", "user", "2026-09-09 10:40:12", "把多机 SSH 免安装采集包控制在纯 Python 3.9 标准库内，远端机器不需要 pip install 任何包。"),
        ("antigravity", "c-13", "assistant", "2026-09-09 10:40:37", "已通过 stdin 动态投递纯标准库采集脚本，在 macOS 原生 Python 3.9.6 环境下实测通过。"),
        ("antigravity", "c-14", "user", "2026-09-27 02:19:05", "查一下为什么空机器首次打开看板没有引导？必须支持一键切换多厂商旗舰演示样本！"),
        ("antigravity", "c-14", "assistant", "2026-09-27 02:19:28", "已增加 local_all_empty 自动探测横幅，零本地日志时可一键预览演示账单并随时切回。"),
        ("antigravity", "c-15", "user", "2026-10-15 17:55:31", "请帮我把跨会话主动记忆检索挂载到双目录 Skill，聊到新架构方案时自动联想三个月前的历史决策。"),
        ("antigravity", "c-15", "assistant", "2026-10-15 17:55:56", "已实现幂等双目录 Skill 挂载与只读防注入引用头，检索耗时稳定在 8ms 以内。"),
        ("cursor", "c-16", "user", "2026-10-29 23:12:44", "支持只读解析 Cursor 与 Windsurf 的 state.vscdb SQLite，没有精确 usage 时按字符除 4 估算并清晰标明 Estimated。"),
        ("cursor", "c-16", "assistant", "2026-10-29 23:13:08", "已完成 ItemTable 与 cursorDiskKV 双表只读解析，估算源独立打标且严格维持四桶平账。"),
        ("antigravity", "c-17", "user", "2026-11-11 01:26:17", "还要支持直接拖入 ChatGPT、Claude 网页版和 DeepSeek 官方导出的 conversations.json，让网页端用户也能秒出账单！"),
        ("antigravity", "c-17", "assistant", "2026-11-11 01:26:45", "已打通三家官方导出 JSON 树结构与 fragments 解析，支持命令行导入与网页端全屏拖拽即时合并。"),
        ("antigravity", "c-18", "user", "2026-11-29 13:08:02", "做一张黑金百夫长算力炫耀卡和一张赛博热敏超市长小票，算出订阅回本倍率，底部焊死真实可扫的 GitHub 二维码。"),
        ("antigravity", "c-18", "assistant", "2026-11-29 13:08:33", "双皮肤与 16:9 / 3:4 双画幅 Canvas 2x 渲染器已就绪，二维码经原生 Vision 框架实扫直达仓库。"),
        ("antigravity", "c-19", "user", "2026-12-08 20:45:19", "跑一下全量回归测试，检查每一张导出样卡有没有文字重叠或乱码，用证据说话。"),
        ("antigravity", "c-19", "assistant", "2026-12-08 20:45:44", "全链路单元测试与像素级版式核验全部通过，中英双语卡片排版零重叠、二维码秒扫识别。"),
        ("antigravity", "c-20", "user", "2026-12-18 16:02:55", "再来一个年度灵魂镜像报告 recall wrapped，0 Token 纯本地秒出 AI 协作人格、深夜死磕时刻和模型移情轨迹！"),
        ("antigravity", "c-20", "assistant", "2026-12-18 16:03:20", "已在 0.15 秒内完成本地词频、熬夜光谱与月度模型轨迹聚合，支持一键导出 3:4 与 16:9 海报。"),
        ("claude_code", "c-21", "user", "2026-12-21 22:36:10", "检查所有代码与文案细节，保持 100% 零第三方 pip 依赖，开箱即用。"),
        ("claude_code", "c-21", "assistant", "2026-12-21 22:36:31", "已确认仅使用 Python 标准库与原生 HTML5 Canvas/SVG，跨 macOS、Linux、Windows 零依赖直跑。"),
        ("antigravity", "c-22", "user", "2026-12-24 00:52:09", "漂亮，准备发布 SymHost 年度开源双卡裂变更新，跑最后一遍完整自检！"),
        ("antigravity", "c-22", "assistant", "2026-12-24 00:52:27", "所有测试绿灯通过，样卡与灵魂镜像海报已就绪，随时可以惊艳发布。"),
    ]
    return raw


def _source_to_family(src: str) -> str:
    s = (src or "").lower()
    if s in ("antigravity", "gemini"):
        return "Gemini / Antigravity"
    if s in ("claude_code", "claude_export", "claude"):
        return "Claude"
    if s in ("codex", "chatgpt_export", "openai"):
        return "GPT / Codex"
    if s in ("cursor", "windsurf"):
        return "Cursor / Windsurf"
    if "deepseek" in s:
        return "DeepSeek"
    return "Other AI"


def _extract_top_keywords(texts: list[str], top_k: int = 12) -> list[tuple[str, int]]:
    en_re = re.compile(r"\b[A-Za-z][A-Za-z0-9_.\-]{2,22}\b")
    cjk_seg_re = re.compile(r"[\u4e00-\u9fff]{2,8}")
    split_particles_re = re.compile(r"[的了在是把被让给和与及或对向从到用按把将把再又也很都就还只不别没去来上下里外]+")

    counts: Counter[str] = Counter()
    for txt in texts:
        for m in en_re.finditer(txt):
            w = m.group(0).lower().strip(".-_")
            if len(w) < 3 or w in _STOPWORDS_EN or w.isdigit():
                continue
            if w.startswith(("0x", "sha", "conv", "step", "msg", "usr", "vol")):
                continue
            counts[w] += 1

        for m in cjk_seg_re.finditer(txt):
            raw_seg = m.group(0)
            for sub in split_particles_re.split(raw_seg):
                n = len(sub)
                if 2 <= n <= 4:
                    if sub not in _STOPWORDS_ZH:
                        counts[sub] += 1
                elif n > 4:
                    # Extract clean 2-char bigrams from long unsplit phrases
                    for i in range(0, n - 1, 2):
                        bi = sub[i : i + 2]
                        if len(bi) == 2 and bi not in _STOPWORDS_ZH:
                            counts[bi] += 1

    return counts.most_common(top_k)


def _classify_persona(
    user_snippets: list[str],
    total_user_chars: int,
    user_msg_count: int,
) -> dict[str, Any]:
    if user_msg_count <= 0 or not user_snippets:
        base = _PERSONA_CATALOG["system_architect"]
        return {
            "key": "system_architect",
            **base,
            "avg_user_chars": 0,
            "traits": {"strict": 68, "architect": 88, "polite": 52, "minimal": 45},
        }

    avg_len = total_user_chars / max(1, user_msg_count)
    n = float(len(user_snippets))
    strict_hits = 0
    polite_hits = 0
    arch_hits = 0
    short_hits = 0

    for s in user_snippets:
        low = s.lower()
        if any(k in low for k in _STRICT_MARKERS) or "!" in s or "！" in s or "?!" in s:
            strict_hits += 1
        if any(k in low for k in _POLITE_MARKERS):
            polite_hits += 1
        if any(k in low for k in _ARCH_MARKERS) or len(s) >= 110:
            arch_hits += 1
        if len(s.strip()) <= 36:
            short_hits += 1

    strict_score = min(99, int(round(32 + (strict_hits / n) * 145)))
    polite_score = min(99, int(round(24 + (polite_hits / n) * 165)))
    arch_score = min(99, int(round(30 + (arch_hits / n) * 120 + min(28.0, avg_len / 6.0))))
    minimal_score = min(99, int(round(25 + (short_hits / n) * 115 + max(0.0, (70.0 - avg_len) * 0.65))))

    # Pick dominant archetype with intuitive tie-breaking
    candidates = [
        ("strict_supervisor", strict_score + (8 if strict_hits >= 3 else 0)),
        ("polite_survivor", polite_score + (10 if polite_hits / n >= 0.28 else 0)),
        ("minimalist_boss", minimal_score + (12 if avg_len <= 38 else -8)),
        ("system_architect", arch_score),
    ]
    best_key = max(candidates, key=lambda kv: kv[1])[0]
    meta = _PERSONA_CATALOG[best_key]
    return {
        "key": best_key,
        **meta,
        "avg_user_chars": int(round(avg_len)),
        "traits": {
            "strict": strict_score,
            "architect": arch_score,
            "polite": polite_score,
            "minimal": minimal_score,
        },
    }


def _sanitize_quote(text: str, max_len: int = 86) -> str:
    s = re.sub(r"\s+", " ", (text or "").strip())
    s = re.sub(r"/Users/[A-Za-z0-9_.\-/]+", "~/workspace/...", s)
    s = re.sub(r"[A-Za-z]:\\[A-Za-z0-9_.\-\\]+", lambda _: "C:\\workspace\\...", s)
    if len(s) > max_len:
        return s[: max_len - 1] + "…"
    return s


def analyze_wrapped_data(
    db_path: str,
    *,
    demo: bool = False,
    year: str | None = None,
    import_json_paths: Sequence[str] | None = None,
) -> dict[str, Any]:
    """在 <0.3s 内完成本地对话灵魂镜像统计；本地 0 记录时自动回退内置 44 条演示语料。"""
    t0 = time.perf_counter()

    if import_json_paths and not demo:
        run_sync(db_path, force=False, quiet=True, import_json_paths=import_json_paths)
    elif not demo and not os.path.exists(db_path):
        run_sync(db_path, force=False, quiet=True)

    rows: list[tuple[str, str, str, str, int, str]] = []
    used_demo = bool(demo)

    if not used_demo and os.path.exists(db_path):
        try:
            conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True, timeout=5.0)
            where_year = ""
            params: list[Any] = []
            if year:
                cnt_year = conn.execute(
                    "SELECT count(*) FROM messages WHERE source NOT IN ('memory_md', 'memory') "
                    "AND role IN ('user', 'assistant') AND created_at LIKE ?",
                    (f"{year}%",),
                ).fetchone()[0]
                if cnt_year > 0:
                    where_year = " AND created_at LIKE ?"
                    params.append(f"{year}%")

            rows = conn.execute(
                "SELECT source, conv_id, role, created_at, length(content), substr(content, 1, 280) "
                "FROM messages "
                "WHERE source NOT IN ('memory_md', 'memory') AND role IN ('user', 'assistant')"
                + where_year,
                params,
            ).fetchall()
            conn.close()
        except Exception:
            rows = []

    if not rows or not any(r[2] == "user" for r in rows):
        used_demo = True
        demo_msgs = _build_wrapped_demo_messages()
        rows = [(src, cid, role, ts, len(txt), txt[:280]) for src, cid, role, ts, txt in demo_msgs]

    total_msgs = len(rows)
    user_msgs = 0
    asst_msgs = 0
    total_chars = 0
    user_chars = 0
    conv_set: set[str] = set()
    active_days: set[str] = set()
    hours_hist = [0] * 24

    family_totals: Counter[str] = Counter()
    monthly_family: dict[str, Counter[str]] = {}
    user_snippets: list[str] = []

    # Deepest late-night moment between 00:00:00 and 05:29:59 (score = seconds after 00:00)
    best_night_score = -1
    best_night: dict[str, str] | None = None
    fallback_late_score = -1
    fallback_late: dict[str, str] | None = None

    snippet_stride = max(1, total_msgs // 16000)

    for idx, (src, cid, role, created_at, char_len, snippet) in enumerate(rows):
        c_len = int(char_len or 0)
        total_chars += c_len
        conv_set.add(f"{src}:{cid}")
        fam = _source_to_family(src)
        family_totals[fam] += 1

        ts = str(created_at or "").strip()
        if len(ts) >= 10 and ts[:4].isdigit():
            day_s = ts[:10]
            month_s = ts[:7]
            active_days.add(day_s)
            monthly_family.setdefault(month_s, Counter())[fam] += 1

        hr = -1
        mn = 0
        sc = 0
        if len(ts) >= 16 and ts[11:13].isdigit() and ts[14:16].isdigit():
            hr = int(ts[11:13])
            mn = int(ts[14:16])
            sc = int(ts[17:19]) if (len(ts) >= 19 and ts[17:19].isdigit()) else 0
            if 0 <= hr <= 23:
                hours_hist[hr] += 1

        if role == "user":
            user_msgs += 1
            user_chars += c_len
            if snippet and (idx % snippet_stride == 0 or len(user_snippets) < 4000):
                user_snippets.append(str(snippet))

            if 0 <= hr <= 5 and not (hr == 5 and mn >= 30) and snippet:
                sec_past_midnight = hr * 3600 + mn * 60 + sc
                # Prefer deeper post-1AM debugging battles (01:00..05:29 > 00:00..00:59)
                weighted = sec_past_midnight + (20000 if hr >= 1 else 0)
                if weighted > best_night_score:
                    best_night_score = weighted
                    best_night = {
                        "timestamp": ts,
                        "time_hm": ts[11:19] if len(ts) >= 19 else ts[11:16],
                        "date": ts[:10],
                        "source": fam,
                        "quote": _sanitize_quote(str(snippet)),
                    }
            elif 20 <= hr <= 23 and snippet:
                evening_score = hr * 3600 + mn * 60 + sc
                if evening_score > fallback_late_score:
                    fallback_late_score = evening_score
                    fallback_late = {
                        "timestamp": ts,
                        "time_hm": ts[11:19] if len(ts) >= 19 else ts[11:16],
                        "date": ts[:10],
                        "source": fam,
                        "quote": _sanitize_quote(str(snippet)),
                    }
        else:
            asst_msgs += 1

    late_moment = best_night or fallback_late or {
        "timestamp": "2026-11-19 03:42:10",
        "time_hm": "03:42:10",
        "date": "2026-11-19",
        "source": "Claude",
        "quote": "Check reconciliation boundary conditions before shipping.",
    }

    timed_total = max(1, sum(hours_hist))
    night_owl_msgs = hours_hist[23] + sum(hours_hist[0:5])
    night_owl_pct = round((night_owl_msgs / timed_total) * 100.0, 1)
    peak_hour = max(range(24), key=lambda h: hours_hist[h]) if sum(hours_hist) > 0 else 22

    persona = _classify_persona(user_snippets, user_chars, user_msgs)
    top_keywords = _extract_top_keywords(user_snippets, top_k=12)

    families_ordered = [f for f, _ in family_totals.most_common()]
    months_sorted = sorted(monthly_family.keys())[-12:]
    monthly_series: list[dict[str, Any]] = []
    shift_chain: list[str] = []
    for m_key in months_sorted:
        c_map = monthly_family[m_key]
        m_tot = sum(c_map.values())
        top_fam = c_map.most_common(1)[0][0] if c_map else ""
        if top_fam and (not shift_chain or shift_chain[-1] != top_fam):
            shift_chain.append(top_fam)
        monthly_series.append(
            {
                "month": m_key,
                "total": m_tot,
                "top_family": top_fam,
                "breakdown": {f: int(c_map.get(f, 0)) for f in families_ordered},
            }
        )

    # Book equivalency: ~150,000 chars per classic novel volume
    books_equiv = round(max(0.1, total_chars / 150_000.0), 1)
    three_body_equiv = round(max(0.05, total_chars / 880_000.0), 2)
    detected_year = (months_sorted[-1][:4] if months_sorted else (year or "2026"))
    elapsed_ms = round((time.perf_counter() - t0) * 1000.0, 1)

    return {
        "year": detected_year,
        "is_demo": used_demo,
        "elapsed_ms": elapsed_ms,
        "total_messages": total_msgs,
        "user_messages": user_msgs,
        "assistant_messages": asst_msgs,
        "total_conversations": len(conv_set),
        "active_days": len(active_days),
        "total_chars": total_chars,
        "user_chars": user_chars,
        "books_equiv": books_equiv,
        "three_body_equiv": three_body_equiv,
        "persona": persona,
        "late_night": late_moment,
        "hours_24": hours_hist,
        "night_owl_pct": night_owl_pct,
        "peak_hour": peak_hour,
        "families": [
            {
                "family": fam,
                "messages": cnt,
                "share_pct": round((cnt / max(1, total_msgs)) * 100.0, 1),
            }
            for fam, cnt in family_totals.most_common()
        ],
        "monthly_trajectory": monthly_series,
        "affinity_shift_chain": shift_chain or families_ordered[:3],
        "top_keywords": [{"word": w, "count": c} for w, c in top_keywords],
        "repo_url": REPO_QR_URL,
        "repo_short": REPO_SHORT_LABEL,
    }


_WRAPPED_JS_QR = r"""
const SymHostQR = (() => {
  const SPEC_M = {
    1: [21, 16, 10, 1, []],
    2: [25, 28, 16, 1, [6, 18]],
    3: [29, 44, 26, 1, [6, 22]],
    4: [33, 64, 18, 2, [6, 26]],
    5: [37, 86, 24, 2, [6, 30]],
    6: [41, 108, 16, 4, [6, 34]]
  };
  const EXP = new Uint8Array(512), LOG = new Uint8Array(256);
  let x = 1;
  for (let i = 0; i < 255; i++) { EXP[i] = x; LOG[x] = i; x <<= 1; if (x & 0x100) x ^= 0x11d; }
  for (let i = 255; i < 512; i++) EXP[i] = EXP[i - 255];
  const gfMul = (a, b) => (a === 0 || b === 0) ? 0 : EXP[LOG[a] + LOG[b]];

  function rsEncode(data, eccLen) {
    let gen = [1];
    for (let i = 0; i < eccLen; i++) {
      const nxt = new Array(gen.length + 1).fill(0), root = EXP[i];
      for (let j = 0; j < gen.length; j++) { nxt[j] ^= gen[j]; nxt[j + 1] ^= gfMul(gen[j], root); }
      gen = nxt;
    }
    const rem = new Array(eccLen).fill(0);
    for (const byte of data) {
      const factor = byte ^ rem[0];
      rem.shift(); rem.push(0);
      if (factor !== 0) for (let j = 0; j < eccLen; j++) rem[j] ^= gfMul(gen[j + 1], factor);
    }
    return rem;
  }

  function formatBitsM(mask) {
    const data = mask & 7; let rem = data << 10;
    for (let i = 14; i >= 10; i--) if ((rem >> i) & 1) rem ^= (0x537 << (i - 10));
    return ((data << 10) | rem) ^ 0x5412;
  }

  function writeFormat(mod, isFunc, mask) {
    const n = mod.length, fb = formatBitsM(mask);
    const tl = [[8,0],[8,1],[8,2],[8,3],[8,4],[8,5],[8,7],[8,8],[7,8],[5,8],[4,8],[3,8],[2,8],[1,8],[0,8]];
    tl.forEach(([r, c], i) => { mod[r][c] = (fb >> (14 - i)) & 1; if (isFunc) isFunc[r][c] = true; });
    for (let i = 0; i < 7; i++) { mod[n - 1 - i][8] = (fb >> (14 - i)) & 1; if (isFunc) isFunc[n - 1 - i][8] = true; }
    for (let i = 7; i < 15; i++) { mod[8][n - 15 + i] = (fb >> (14 - i)) & 1; if (isFunc) isFunc[8][n - 15 + i] = true; }
    mod[n - 8][8] = 1; if (isFunc) isFunc[n - 8][8] = true;
  }

  function maskFn(id, r, c) {
    switch (id) {
      case 0: return (r + c) % 2 === 0;
      case 1: return r % 2 === 0;
      case 2: return c % 3 === 0;
      case 3: return (r + c) % 3 === 0;
      case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
      case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
      case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
      default: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
    }
  }

  function penalty(mat) {
    const n = mat.length; let s = 0;
    for (let r = 0; r < n; r++) {
      let v = mat[r][0], run = 1;
      for (let c = 1; c < n; c++) { if (mat[r][c] === v) run++; else { if (run >= 5) s += 3 + (run - 5); v = mat[r][c]; run = 1; } }
      if (run >= 5) s += 3 + (run - 5);
    }
    for (let c = 0; c < n; c++) {
      let v = mat[0][c], run = 1;
      for (let r = 1; r < n; r++) { if (mat[r][c] === v) run++; else { if (run >= 5) s += 3 + (run - 5); v = mat[r][c]; run = 1; } }
      if (run >= 5) s += 3 + (run - 5);
    }
    for (let r = 0; r < n - 1; r++) for (let c = 0; c < n - 1; c++) {
      const v = mat[r][c]; if (v === mat[r][c+1] && v === mat[r+1][c] && v === mat[r+1][c+1]) s += 3;
    }
    const pA = "10111010000", pB = "00001011101";
    for (let r = 0; r < n; r++) {
      const rs = mat[r].join("");
      for (let c = 0; c <= n - 11; c++) { const sub = rs.slice(c, c + 11); if (sub === pA || sub === pB) s += 40; }
    }
    for (let c = 0; c < n; c++) {
      let cs = ""; for (let r = 0; r < n; r++) cs += mat[r][c];
      for (let r = 0; r <= n - 11; r++) { const sub = cs.slice(r, r + 11); if (sub === pA || sub === pB) s += 40; }
    }
    let dark = 0;
    for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) dark += mat[r][c];
    s += Math.floor(Math.abs(dark * 20 - n * n * 10) / (n * n)) * 10;
    return s;
  }

  function encode(text) {
    const bytes = Array.from(new TextEncoder().encode(text));
    let ver = 3;
    for (let v = 1; v <= 6; v++) if (bytes.length + 2 <= SPEC_M[v][1]) { ver = v; break; }
    const [size, dataCw, eccCw, numBlocks, align] = SPEC_M[ver];
    const bits = [0, 1, 0, 0];
    for (let s = 7; s >= 0; s--) bits.push((bytes.length >> s) & 1);
    for (const b of bytes) for (let s = 7; s >= 0; s--) bits.push((b >> s) & 1);
    for (let t = Math.min(4, dataCw * 8 - bits.length); t > 0; t--) bits.push(0);
    while (bits.length % 8 !== 0) bits.push(0);
    const dataBytes = [];
    for (let i = 0; i < bits.length; i += 8) {
      let v = 0; for (let k = 0; k < 8; k++) v = (v << 1) | bits[i + k]; dataBytes.push(v);
    }
    const pads = [0xec, 0x11]; let pi = 0;
    while (dataBytes.length < dataCw) dataBytes.push(pads[pi++ % 2]);
    const bSize = dataCw / numBlocks, dBlocks = [], eBlocks = [];
    for (let b = 0; b < numBlocks; b++) {
      const blk = dataBytes.slice(b * bSize, (b + 1) * bSize);
      dBlocks.push(blk); eBlocks.push(rsEncode(blk, eccCw));
    }
    const cws = [];
    for (let c = 0; c < bSize; c++) for (let b = 0; b < numBlocks; b++) cws.push(dBlocks[b][c]);
    for (let c = 0; c < eccCw; c++) for (let b = 0; b < numBlocks; b++) cws.push(eBlocks[b][c]);

    const base = Array.from({length: size}, () => new Array(size).fill(0));
    const isFunc = Array.from({length: size}, () => new Array(size).fill(false));
    const finder = (r0, c0) => {
      for (let dr = -1; dr <= 7; dr++) for (let dc = -1; dc <= 7; dc++) {
        const r = r0 + dr, c = c0 + dc;
        if (r >= 0 && r < size && c >= 0 && c < size) {
          const dark = (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6) &&
            (dr === 0 || dr === 6 || dc === 0 || dc === 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
          base[r][c] = dark ? 1 : 0; isFunc[r][c] = true;
        }
      }
    };
    finder(0, 0); finder(0, size - 7); finder(size - 7, 0);
    for (let i = 8; i < size - 8; i++) {
      const bit = (i % 2 === 0) ? 1 : 0;
      base[6][i] = bit; isFunc[6][i] = true; base[i][6] = bit; isFunc[i][6] = true;
    }
    if (align.length) {
      const last = align.length - 1;
      align.forEach((rc, ri) => align.forEach((cc, ci) => {
        if ((ri === 0 && ci === 0) || (ri === 0 && ci === last) || (ri === last && ci === 0)) return;
        for (let dr = -2; dr <= 2; dr++) for (let dc = -2; dc <= 2; dc++) {
          const m = Math.max(Math.abs(dr), Math.abs(dc));
          base[rc + dr][cc + dc] = (m === 0 || m === 2) ? 1 : 0; isFunc[rc + dr][cc + dc] = true;
        }
      }));
    }
    writeFormat(base, isFunc, 0);
    const stream = [];
    for (const cw of cws) for (let s = 7; s >= 0; s--) stream.push((cw >> s) & 1);
    let bi = 0, up = true;
    for (let col = size - 1; col > 0; col -= 2) {
      if (col === 6) col--;
      for (let step = 0; step < size; step++) {
        const r = up ? (size - 1 - step) : step;
        for (const dc of [0, -1]) { const c = col + dc; if (!isFunc[r][c]) base[r][c] = bi < stream.length ? stream[bi++] : 0; }
      }
      up = !up;
    }
    let best = null, bestPen = 1e9;
    for (let m = 0; m < 8; m++) {
      const cand = base.map(row => row.slice());
      for (let r = 0; r < size; r++) for (let c = 0; c < size; c++) if (!isFunc[r][c] && maskFn(m, r, c)) cand[r][c] ^= 1;
      writeFormat(cand, null, m);
      const p = penalty(cand); if (p < bestPen) { bestPen = p; best = cand; }
    }
    return best;
  }

  function toSvg(text, pxSize = 104, dark = "#0B0D12", light = "#F5EFE4", quiet = 3) {
    const mat = encode(text), n = mat.length, tot = n + quiet * 2;
    let d = "";
    for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) if (mat[r][c]) d += `M${c+quiet},${r+quiet}h1v1h-1z`;
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${tot} ${tot}" width="${pxSize}" height="${pxSize}" shape-rendering="crispEdges"><rect width="${tot}" height="${tot}" rx="2.6" fill="${light}"/><path d="${d}" fill="${dark}"/></svg>`;
  }

  function drawOnCanvas(ctx, text, x, y, boxSize, dark = "#0B0D12", light = "#F5EFE4", quiet = 3, radius = 8) {
    const mat = encode(text), n = mat.length, tot = n + quiet * 2;
    ctx.save();
    ctx.fillStyle = light;
    ctx.beginPath();
    if (ctx.roundRect && radius > 0) ctx.roundRect(x, y, boxSize, boxSize, radius);
    else ctx.rect(x, y, boxSize, boxSize);
    ctx.fill();
    const cell = boxSize / tot;
    ctx.fillStyle = dark;
    for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {
      if (mat[r][c]) ctx.fillRect(x + (c + quiet) * cell, y + (r + quiet) * cell, Math.ceil(cell * 1.02), Math.ceil(cell * 1.02));
    }
    ctx.restore();
  }
  return { encode, toSvg, drawOnCanvas };
})();
"""

_WRAPPED_REPORT_HTML = r"""<!doctype html>
<html lang="__INIT_LANG_ATTR__">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Palimpsest · 2026 AI Soul Mirror Wrapped</title>
<style>
:root {
  --bg: #0b0d12;
  --panel: rgba(255, 255, 255, 0.032);
  --line: rgba(255, 255, 255, 0.085);
  --gold: #d8b77e;
  --gold-bright: #f7e3b9;
  --ink: #f5f6fa;
  --muted: #939bb0;
  --claude: #d97757;
  --gemini: #3b82f6;
  --openai: #e2e6f0;
  --cursor: #a78bfa;
  --deepseek: #d69e4e;
  --font: "Source Han Sans SC", "思源黑体", "PingFang SC", -apple-system, BlinkMacSystemFont, "SF Pro Display", "Helvetica Neue", sans-serif;
}
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body {
  background: var(--bg);
  color: var(--ink);
  font-family: var(--font);
  -webkit-font-smoothing: antialiased;
  font-variant-numeric: tabular-nums;
}
.topbar {
  position: sticky;
  top: 0;
  z-index: 30;
  background: rgba(11, 13, 18, 0.84);
  backdrop-filter: blur(20px);
  -webkit-backdrop-filter: blur(20px);
  border-bottom: 1px solid var(--line);
}
.topbar-in {
  max-width: 1180px;
  margin: 0 auto;
  padding: 14px 24px;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 14px;
  flex-wrap: wrap;
}
.brand {
  display: flex;
  align-items: center;
  gap: 10px;
  font-size: 16px;
  font-weight: 700;
}
.brand-dot {
  width: 9px;
  height: 20px;
  border-radius: 3px;
  background: linear-gradient(180deg, #f5dfb3, #b58f52);
}
.actions { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.btn {
  border: 1px solid var(--line);
  background: rgba(255,255,255,0.05);
  color: var(--ink);
  font-family: var(--font);
  font-size: 12.5px;
  font-weight: 600;
  padding: 8px 14px;
  border-radius: 999px;
  cursor: pointer;
  transition: all 0.16s ease;
}
.btn:hover { border-color: var(--gold); }
.btn.gold {
  background: linear-gradient(135deg, rgba(216, 183, 126, 0.24), rgba(216, 183, 126, 0.08));
  border-color: rgba(216, 183, 126, 0.55);
  color: var(--gold-bright);
  font-weight: 700;
}
.wrap {
  max-width: 1180px;
  margin: 0 auto;
  padding: 32px 24px 64px;
}
.demo-pill {
  display: inline-block;
  margin-bottom: 16px;
  padding: 5px 13px;
  border-radius: 999px;
  font-size: 12px;
  color: var(--gold-bright);
  background: rgba(216, 183, 126, 0.12);
  border: 1px solid rgba(216, 183, 126, 0.32);
}
.hero-card {
  position: relative;
  border-radius: 26px;
  padding: 36px 38px;
  background:
    radial-gradient(880px 380px at 88% 0%, rgba(216, 183, 126, 0.18), transparent 65%),
    radial-gradient(640px 380px at 6% 100%, rgba(59, 130, 246, 0.11), transparent 60%),
    rgba(255, 255, 255, 0.028);
  border: 1px solid rgba(216, 183, 126, 0.32);
  display: grid;
  grid-template-columns: 1.28fr 0.72fr;
  gap: 28px;
  margin-bottom: 22px;
}
@media (max-width: 880px) { .hero-card { grid-template-columns: 1fr; } }
.eyebrow {
  font-size: 12px;
  font-weight: 700;
  letter-spacing: 0.18em;
  color: var(--gold);
  text-transform: uppercase;
}
.persona-name {
  font-size: 46px;
  font-weight: 800;
  letter-spacing: -0.025em;
  margin-top: 8px;
  background: linear-gradient(180deg, #fff4dc 0%, #d5af72 100%);
  -webkit-background-clip: text;
  -webkit-text-fill-color: transparent;
}
.persona-desc {
  font-size: 15.5px;
  line-height: 1.65;
  color: #cfd5e3;
  margin-top: 12px;
  max-width: 650px;
}
.trait-list {
  display: flex;
  flex-direction: column;
  justify-content: center;
  gap: 12px;
}
.trait-row { font-size: 12.5px; }
.trait-hdr { display: flex; justify-content: space-between; color: #cfd5e3; margin-bottom: 5px; font-weight: 600; }
.trait-track { height: 7px; border-radius: 99px; background: rgba(255,255,255,0.08); overflow: hidden; }
.trait-fill { height: 100%; border-radius: 99px; background: linear-gradient(90deg, #c89f5d, #f5dfb4); }

.kpi-row {
  display: grid;
  grid-template-columns: repeat(4, minmax(0, 1fr));
  gap: 16px;
  margin-bottom: 22px;
}
@media (max-width: 880px) { .kpi-row { grid-template-columns: repeat(2, minmax(0, 1fr)); } }
.kpi {
  background: var(--panel);
  border: 1px solid var(--line);
  border-radius: 20px;
  padding: 22px;
}
.kpi-k { font-size: 12px; font-weight: 700; color: var(--muted); text-transform: uppercase; letter-spacing: 0.08em; }
.kpi-v { font-size: 32px; font-weight: 800; margin: 8px 0 5px; color: #ffffff; }
.kpi-s { font-size: 12.5px; color: var(--muted); }

.grid-2 {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 22px;
  margin-bottom: 22px;
}
@media (max-width: 880px) { .grid-2 { grid-template-columns: 1fr; } }
.panel {
  background: var(--panel);
  border: 1px solid var(--line);
  border-radius: 22px;
  padding: 24px 26px;
}
.panel-title {
  font-size: 18px;
  font-weight: 700;
  margin-bottom: 4px;
}
.panel-sub {
  font-size: 12.5px;
  color: var(--muted);
  margin-bottom: 18px;
}
.night-quote-box {
  background: rgba(216, 183, 126, 0.07);
  border: 1px solid rgba(216, 183, 126, 0.28);
  border-radius: 14px;
  padding: 15px 18px;
  margin-bottom: 18px;
}
.night-time { font-size: 28px; font-weight: 800; color: var(--gold-bright); }
.night-meta { font-size: 12px; color: var(--gold); margin-left: 8px; font-weight: 700; }
.night-quote { font-size: 13.5px; color: #dce1ee; margin-top: 8px; line-height: 1.5; }
.hours-bars {
  display: grid;
  grid-template-columns: repeat(24, 1fr);
  gap: 4px;
  height: 112px;
  align-items: end;
  padding-top: 12px;
}
.h-col { display: flex; flex-direction: column; align-items: center; gap: 5px; height: 100%; justify-content: flex-end; }
.h-bar { width: 100%; border-radius: 3px 3px 1px 1px; min-height: 3px; background: rgba(255,255,255,0.22); }
.h-bar.night { background: linear-gradient(180deg, #f5dfb2, #c69d5c); }
.h-lbl { font-size: 10px; color: var(--muted); }

.shift-banner {
  padding: 11px 15px;
  border-radius: 12px;
  background: rgba(255,255,255,0.04);
  font-size: 13px;
  color: #e4e8f2;
  margin-bottom: 16px;
}
.m-traj-row {
  display: grid;
  grid-template-columns: 68px 1fr 56px;
  align-items: center;
  gap: 12px;
  margin-bottom: 9px;
  font-size: 12px;
}
.m-stack {
  display: flex;
  height: 10px;
  border-radius: 99px;
  overflow: hidden;
  background: rgba(255,255,255,0.06);
  gap: 1.5px;
}
.kw-cloud {
  display: flex;
  flex-wrap: wrap;
  gap: 9px;
}
.kw-pill {
  padding: 7px 13px;
  border-radius: 999px;
  background: rgba(255,255,255,0.048);
  border: 1px solid rgba(255,255,255,0.09);
  font-size: 13.5px;
  font-weight: 600;
  color: #eef1f8;
}
.kw-pill span { color: var(--gold); font-size: 11.5px; margin-left: 5px; }

.fam-row {
  display: flex;
  justify-content: space-between;
  padding: 10px 0;
  border-bottom: 1px solid rgba(255,255,255,0.06);
  font-size: 14px;
}
.fam-row:last-child { border-bottom: 0; }
.dot { display: inline-block; width: 9px; height: 9px; border-radius: 50%; margin-right: 8px; }

.footer-qr {
  margin-top: 26px;
  padding: 22px 28px;
  border-radius: 22px;
  background: rgba(255,255,255,0.028);
  border: 1px solid rgba(216, 183, 126, 0.25);
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20px;
  flex-wrap: wrap;
}
.fq-cta { font-size: 12px; font-weight: 800; letter-spacing: 0.12em; color: var(--gold); text-transform: uppercase; }
.fq-url { font-size: 22px; font-weight: 800; margin-top: 4px; color: #ffffff; }
.fq-sub { font-size: 12.5px; color: var(--muted); margin-top: 4px; }
</style>
</head>
<body>
<header class="topbar">
  <div class="topbar-in">
    <div class="brand"><span class="brand-dot"></span><span id="nav-title">Palimpsest · 2026 AI Soul Mirror</span></div>
    <div class="actions">
      <button class="btn gold" id="btn-exp-34">Export 3:4 Poster (PNG)</button>
      <button class="btn gold" id="btn-exp-169">Export 16:9 Poster (PNG)</button>
      <button class="btn" id="btn-copy-text">Copy Share Text</button>
      <button class="btn" id="btn-toggle-lang">EN / 中文</button>
    </div>
  </div>
</header>

<main class="wrap">
  <div id="demo-banner-slot"></div>

  <section class="hero-card">
    <div>
      <div class="eyebrow" id="p-eyebrow">2026 AI COLLABORATION PERSONA</div>
      <h1 class="persona-name" id="p-name">—</h1>
      <p class="persona-desc" id="p-desc">—</p>
    </div>
    <div class="trait-list" id="trait-list"></div>
  </section>

  <section class="kpi-row">
    <div class="kpi">
      <div class="kpi-k" id="k1-lbl">Total Memory Chars</div>
      <div class="kpi-v" id="k1-val">—</div>
      <div class="kpi-s" id="k1-sub">—</div>
    </div>
    <div class="kpi">
      <div class="kpi-k" id="k2-lbl">Dialogue Turns</div>
      <div class="kpi-v" id="k2-val">—</div>
      <div class="kpi-s" id="k2-sub">—</div>
    </div>
    <div class="kpi">
      <div class="kpi-k" id="k3-lbl">Night-Owl Index</div>
      <div class="kpi-v" id="k3-val">—</div>
      <div class="kpi-s" id="k3-sub">—</div>
    </div>
    <div class="kpi">
      <div class="kpi-k" id="k4-lbl">Top Silicon Partner</div>
      <div class="kpi-v" id="k4-val">—</div>
      <div class="kpi-s" id="k4-sub">—</div>
    </div>
  </section>

  <section class="grid-2">
    <div class="panel">
      <h2 class="panel-title" id="night-title">Latest Deep-Night Hardcore Moment & 24h Spectrum</h2>
      <p class="panel-sub" id="night-sub">Golden bars mark midnight-to-5AM coding & debugging battles</p>
      <div class="night-quote-box">
        <div>
          <span class="night-time" id="ln-time">—</span>
          <span class="night-meta" id="ln-meta">—</span>
        </div>
        <p class="night-quote" id="ln-quote">—</p>
      </div>
      <div class="hours-bars" id="hours-bars"></div>
    </div>

    <div class="panel">
      <h2 class="panel-title" id="traj-title">Multi-Model Monthly Affinity Trajectory</h2>
      <p class="panel-sub" id="traj-sub">How your loyalty shifted across AI ecosystems month by month</p>
      <div class="shift-banner" id="shift-banner">—</div>
      <div id="traj-rows"></div>
    </div>
  </section>

  <section class="grid-2">
    <div class="panel">
      <h2 class="panel-title" id="kw-title">Annual High-Frequency Soul Keywords</h2>
      <p class="panel-sub" id="kw-sub">Extracted 100% locally with zero LLM token consumption</p>
      <div class="kw-cloud" id="kw-cloud"></div>
    </div>

    <div class="panel">
      <h2 class="panel-title" id="fam-title">AI Ecosystem Share</h2>
      <p class="panel-sub" id="fam-sub">Across CLI agents, Cursor/Windsurf IDEs, and Web exports</p>
      <div id="fam-rows"></div>
    </div>
  </section>

  <footer class="footer-qr">
    <div>
      <div class="fq-cta" id="fq-cta">GENERATE YOUR LOCAL AI SOUL MIRROR IN 0.3 SECONDS</div>
      <div class="fq-url" id="fq-url">github.com/Mukicheung/SymHost</div>
      <div class="fq-sub" id="fq-sub">—</div>
    </div>
    <div id="qr-svg-slot"></div>
  </footer>
</main>

<canvas id="poster-canvas" style="display:none"></canvas>

<script>
__JS_QR_CODE__
const DATA = __WRAPPED_JSON_DATA__;
let lang = "__INIT_LANG__";

const FAM_COLORS = {
  "Claude": "#d97757",
  "Gemini / Antigravity": "#3b82f6",
  "GPT / Codex": "#e2e6f0",
  "Cursor / Windsurf": "#a78bfa",
  "DeepSeek": "#d69e4e",
  "Other AI": "#8e95a5"
};

function fmtNum(n) { return Math.round(n || 0).toLocaleString("en-US"); }
function fmtChars(n, l) {
  if (l === "en") {
    if (n >= 1e6) return (n / 1e6).toFixed(2) + "M";
    if (n >= 1e3) return (n / 1e3).toFixed(1) + "K";
    return String(n);
  }
  if (n >= 1e8) return (n / 1e8).toFixed(2) + " 亿字";
  if (n >= 1e4) return (n / 1e4).toFixed(1) + " 万字";
  return fmtNum(n) + " 字";
}
function esc(s) { return String(s ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c])); }

function renderPage() {
  const isEn = lang === "en";
  const p = DATA.persona;
  document.getElementById("nav-title").textContent = isEn
    ? `Palimpsest · ${DATA.year} AI Soul Mirror`
    : `留白 Palimpsest · ${DATA.year} AI 灵魂镜像年度报告`;
  document.getElementById("btn-exp-34").textContent = isEn ? "Export 3:4 Poster (PNG)" : "导出 3:4 海报 (小红书/朋友圈)";
  document.getElementById("btn-exp-169").textContent = isEn ? "Export 16:9 Poster (PNG)" : "导出 16:9 海报 (X/B站)";
  document.getElementById("btn-copy-text").textContent = isEn ? "Copy Share Text" : "一键复制晒单文案";

  document.getElementById("demo-banner-slot").innerHTML = DATA.is_demo
    ? `<div class="demo-pill">${isEn ? "Previewing built-in 44-turn developer demo corpus (0 local logs detected yet)" : "当前为内置 44 条开发者演示语料预览（本机产生对话或导入 conversations.json 后自动切换真实灵魂报告）"}</div>`
    : "";

  document.getElementById("p-eyebrow").textContent = isEn
    ? `${DATA.year} AI COLLABORATION ARCHETYPE · ${p.badge_en}`
    : `${DATA.year} AI 协作人格鉴定 · ${p.badge_zh}`;
  document.getElementById("p-name").textContent = isEn ? p.name_en : p.name_zh;
  document.getElementById("p-desc").textContent = isEn ? p.desc_en : p.desc_zh;

  const traits = isEn ? [
    ["Supervisor Strictness", p.traits.strict],
    ["System Architecture", p.traits.architect],
    ["Silicon Courtesy", p.traits.polite],
    ["Executive Brevity", p.traits.minimal]
  ] : [
    ["监工威压指数", p.traits.strict],
    ["架构导演指数", p.traits.architect],
    ["硅基礼仪指数", p.traits.polite],
    ["惜字杠杆指数", p.traits.minimal]
  ];
  document.getElementById("trait-list").innerHTML = traits.map(([k, v]) => `
    <div class="trait-row">
      <div class="trait-hdr"><span>${esc(k)}</span><span>${v}%</span></div>
      <div class="trait-track"><div class="trait-fill" style="width:${v}%"></div></div>
    </div>
  `).join("");

  document.getElementById("k1-lbl").textContent = isEn ? "Total Memory Volume" : "年度总记忆字数";
  document.getElementById("k1-val").textContent = fmtChars(DATA.total_chars, lang);
  document.getElementById("k1-sub").textContent = isEn
    ? `≈ ${DATA.books_equiv} classic novels (${DATA.three_body_equiv}× Three-Body Trilogy)`
    : `相当于写满 ${DATA.books_equiv} 部名著（${DATA.three_body_equiv} 套《三体》全集）`;

  document.getElementById("k2-lbl").textContent = isEn ? "Conversations & Turns" : "双向对话总轮次";
  document.getElementById("k2-val").textContent = fmtNum(DATA.total_messages);
  document.getElementById("k2-sub").textContent = isEn
    ? `${fmtNum(DATA.total_conversations)} sessions · ${DATA.active_days} active days`
    : `${fmtNum(DATA.total_conversations)} 个会话 · 活跃 ${DATA.active_days} 天`;

  document.getElementById("k3-lbl").textContent = isEn ? "Night-Owl Ratio (23h-05h)" : "深夜死磕指数 (23:00-05:00)";
  document.getElementById("k3-val").textContent = `${DATA.night_owl_pct}%`;
  document.getElementById("k3-sub").textContent = isEn
    ? `Peak activity hour: ${String(DATA.peak_hour).padStart(2, "0")}:00`
    : `全天灵感最高峰：${String(DATA.peak_hour).padStart(2, "0")}:00`;

  const topFam = DATA.families[0] || { family: "AI", share_pct: 0, messages: 0 };
  document.getElementById("k4-lbl").textContent = isEn ? "Primary Silicon Soulmate" : "年度头号硅基搭档";
  document.getElementById("k4-val").textContent = topFam.family;
  document.getElementById("k4-sub").textContent = isEn
    ? `${topFam.share_pct}% share (${fmtNum(topFam.messages)} turns)`
    : `占据 ${topFam.share_pct}% 对话份额（${fmtNum(topFam.messages)} 条）`;

  document.getElementById("night-title").textContent = isEn
    ? "Latest Deep-Night Hardcore Moment & 24h Spectrum"
    : "年度最晚深夜死磕时刻 & 24h 熬夜光谱";
  document.getElementById("night-sub").textContent = isEn
    ? "Golden bars highlight 23:00–05:00 late-night battles"
    : "金色柱体标记 23:00 至凌晨 05:00 的深夜人机并肩时刻";
  document.getElementById("ln-time").textContent = DATA.late_night.time_hm;
  document.getElementById("ln-meta").textContent = `${DATA.late_night.date} · ${DATA.late_night.source}`;
  document.getElementById("ln-quote").textContent = `“${DATA.late_night.quote}”`;

  const maxH = Math.max(1, ...DATA.hours_24);
  document.getElementById("hours-bars").innerHTML = DATA.hours_24.map((cnt, h) => {
    const pct = Math.max(4, Math.round((cnt / maxH) * 86));
    const isNight = h >= 23 || h < 5;
    const lbl = (h % 3 === 0) ? String(h).padStart(2, "0") : "";
    return `<div class="h-col" title="${String(h).padStart(2,'0')}:00 — ${cnt}"><div class="h-bar ${isNight ? 'night' : ''}" style="height:${pct}px"></div><span class="h-lbl">${lbl}</span></div>`;
  }).join("");

  document.getElementById("traj-title").textContent = isEn ? "Multi-Model Monthly Affinity Trajectory" : "多模型月度移情轨迹";
  document.getElementById("traj-sub").textContent = isEn ? "Monthly distribution across AI assistants" : "按月追踪你在不同 AI 阵营之间的偏爱迁徙";
  const chainStr = (DATA.affinity_shift_chain || []).join("  →  ");
  document.getElementById("shift-banner").textContent = isEn
    ? `Loyalty Trajectory: ${chainStr}`
    : `年度移情路线：${chainStr}`;

  document.getElementById("traj-rows").innerHTML = (DATA.monthly_trajectory || []).map(m => {
    const segs = Object.entries(m.breakdown).filter(([, c]) => c > 0).map(([f, c]) =>
      `<span style="flex:${c};background:${FAM_COLORS[f] || '#8e95a5'}"></span>`
    ).join("");
    return `<div class="m-traj-row"><span style="color:#939bb0">${esc(m.month)}</span><div class="m-stack">${segs}</div><span style="text-align:right;color:#cfd5e3">${fmtNum(m.total)}</span></div>`;
  }).join("");

  document.getElementById("kw-title").textContent = isEn ? "Top High-Frequency Prompt Keywords" : "年度高频灵魂关键词";
  document.getElementById("kw-sub").textContent = isEn ? `Computed locally in ${DATA.elapsed_ms} ms (0 LLM tokens)` : `纯本地分词聚合耗时 ${DATA.elapsed_ms} ms（0 大模型 Token）`;
  document.getElementById("kw-cloud").innerHTML = (DATA.top_keywords || []).map(k =>
    `<span class="kw-pill">${esc(k.word)}<span>×${k.count}</span></span>`
  ).join("");

  document.getElementById("fam-title").textContent = isEn ? "AI Ecosystem Breakdown" : "多端记忆来源分布";
  document.getElementById("fam-sub").textContent = isEn ? "CLI transcripts + IDE SQLite + Web JSON exports" : "涵盖 CLI 编程代理、Cursor/Windsurf 与网页导出记录";
  document.getElementById("fam-rows").innerHTML = (DATA.families || []).map(f => `
    <div class="fam-row">
      <span><i class="dot" style="background:${FAM_COLORS[f.family] || '#8e95a5'}"></i><strong>${esc(f.family)}</strong></span>
      <span style="color:#cfd5e3">${fmtNum(f.messages)} (${f.share_pct}%)</span>
    </div>
  `).join("");

  document.getElementById("fq-cta").textContent = isEn
    ? "SCAN TO GENERATE YOUR LOCAL AI SOUL MIRROR · 0.3S ZERO-DEPENDENCY"
    : "扫码 0.3 秒生成你的纯本地 AI 年度灵魂镜像海报";
  document.getElementById("fq-url").textContent = DATA.repo_short;
  document.getElementById("fq-sub").textContent = isEn
    ? "100% Local SQLite FTS5 + CJK Bigram Memory Engine · Zero Cloud Upload"
    : "留白 Palimpsest / chat-recall · 100% 纯本地只读分析 · 零云端上传";
  document.getElementById("qr-svg-slot").innerHTML = SymHostQR.toSvg(DATA.repo_url, 96);
}

function exportPosterPng(ratio) {
  const isVert = ratio === "3:4";
  const W = isVert ? 1080 : 1600;
  const H = isVert ? 1440 : 900;
  const scale = 2;
  const canvas = document.getElementById("poster-canvas");
  canvas.width = W * scale;
  canvas.height = H * scale;
  const ctx = canvas.getContext("2d");
  ctx.save();
  ctx.scale(scale, scale);

  const isEn = lang === "en";
  const p = DATA.persona;
  const font = "'Source Han Sans SC', 'PingFang SC', -apple-system, BlinkMacSystemFont, sans-serif";

  ctx.fillStyle = "#0B0D12";
  ctx.fillRect(0, 0, W, H);
  const g = ctx.createRadialGradient(W * 0.85, H * 0.08, 20, W * 0.85, H * 0.08, W * 0.65);
  g.addColorStop(0, "rgba(216, 183, 126, 0.20)");
  g.addColorStop(1, "rgba(216, 183, 126, 0)");
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, W, H);

  ctx.strokeStyle = "rgba(216, 183, 126, 0.30)";
  ctx.lineWidth = 1.4;
  ctx.beginPath();
  if (ctx.roundRect) ctx.roundRect(18, 18, W - 36, H - 36, 24); else ctx.rect(18, 18, W - 36, H - 36);
  ctx.stroke();

  const pad = isVert ? 56 : 52;
  let y = isVert ? 68 : 56;

  ctx.fillStyle = "#d8b77e";
  ctx.font = `700 13px ${font}`;
  ctx.fillText(
    isEn ? `PALIMPSEST · ${DATA.year} AI SOUL MIRROR · ${p.badge_en}` : `留白 PALIMPSEST · ${DATA.year} AI 灵魂镜像 · ${p.badge_zh}`,
    pad,
    y
  );

  y += isVert ? 64 : 56;
  ctx.fillStyle = "#faeccb";
  ctx.font = `800 ${isVert ? 58 : 52}px ${font}`;
  ctx.fillText(isEn ? p.name_en : p.name_zh, pad, y);

  y += 32;
  ctx.fillStyle = "#cbd2e1";
  ctx.font = `500 15.5px ${font}`;
  const desc = isEn ? p.desc_en : p.desc_zh;
  const maxLineW = W - pad * 2;
  // Simple clean 2-line wrap
  let line1 = "", line2 = "";
  for (const ch of desc) {
    if (ctx.measureText(line1 + ch).width <= maxLineW) line1 += ch;
    else line2 += ch;
  }
  ctx.fillText(line1, pad, y);
  if (line2) { y += 24; ctx.fillText(line2, pad, y); }

  y += isVert ? 36 : 26;

  // 4 KPI Cards
  const kpis = isEn ? [
    ["MEMORY VOLUME", fmtChars(DATA.total_chars, "en"), `≈ ${DATA.books_equiv} classic books`],
    ["DIALOGUE TURNS", fmtNum(DATA.total_messages), `${fmtNum(DATA.total_conversations)} sessions`],
    ["NIGHT-OWL (23-05H)", `${DATA.night_owl_pct}%`, `Peak ${String(DATA.peak_hour).padStart(2,"0")}:00`],
    ["TOP AI PARTNER", (DATA.families[0] || {family:"AI"}).family, `${(DATA.families[0] || {share_pct:0}).share_pct}% share`]
  ] : [
    ["年度总记忆字数", fmtChars(DATA.total_chars, "zh"), `相当于 ${DATA.books_equiv} 部名著`],
    ["双向对话总轮次", fmtNum(DATA.total_messages), `${fmtNum(DATA.total_conversations)} 个会话`],
    ["熬夜死磕指数", `${DATA.night_owl_pct}%`, `高峰 ${String(DATA.peak_hour).padStart(2,"0")}:00`],
    ["头号硅基搭档", (DATA.families[0] || {family:"AI"}).family, `占比 ${(DATA.families[0] || {share_pct:0}).share_pct}%`]
  ];

  const cols = isVert ? 2 : 4;
  const gap = 16;
  const cardW = (W - pad * 2 - gap * (cols - 1)) / cols;
  const cardH = isVert ? 116 : 106;
  kpis.forEach(([k, v, s], idx) => {
    const rIdx = Math.floor(idx / cols), cIdx = idx % cols;
    const cx = pad + cIdx * (cardW + gap), cy = y + rIdx * (cardH + gap);
    ctx.fillStyle = "rgba(255,255,255,0.035)";
    ctx.beginPath(); if (ctx.roundRect) ctx.roundRect(cx, cy, cardW, cardH, 16); else ctx.rect(cx, cy, cardW, cardH); ctx.fill();
    ctx.fillStyle = "#939bb0"; ctx.font = `700 11.5px ${font}`; ctx.fillText(k, cx + 18, cy + 28);
    ctx.fillStyle = "#ffffff"; ctx.font = `800 28px ${font}`; ctx.fillText(v, cx + 18, cy + 66);
    ctx.fillStyle = "#9aa2b6"; ctx.font = `500 12px ${font}`; ctx.fillText(s, cx + 18, cy + 92);
  });

  y += (isVert ? (cardH * 2 + gap + 24) : (cardH + 22));

  // Late-Night Moment + 24h Spectrum Box
  const boxH = isVert ? 260 : 210;
  const boxW = isVert ? (W - pad * 2) : Math.floor((W - pad * 2 - 20) * 0.54);
  ctx.fillStyle = "rgba(255,255,255,0.03)";
  ctx.beginPath(); if (ctx.roundRect) ctx.roundRect(pad, y, boxW, boxH, 18); else ctx.rect(pad, y, boxW, boxH); ctx.fill();

  ctx.fillStyle = "#d8b77e"; ctx.font = `700 12px ${font}`;
  ctx.fillText(isEn ? "LATEST DEEP-NIGHT HARDCORE MOMENT & 24H SPECTRUM" : "年度最晚深夜死磕时刻 & 24H 熬夜光谱", pad + 20, y + 28);
  ctx.fillStyle = "#f7e3b9"; ctx.font = `800 28px ${font}`;
  ctx.fillText(`${DATA.late_night.time_hm}  `, pad + 20, y + 66);
  ctx.fillStyle = "#c8a974"; ctx.font = `600 13px ${font}`;
  ctx.fillText(`${DATA.late_night.date} · ${DATA.late_night.source}`, pad + 170, y + 64);

  ctx.fillStyle = "#dce1ee"; ctx.font = `500 13.5px ${font}`;
  let q = `“${DATA.late_night.quote}”`;
  while (q.length > 8 && ctx.measureText(q).width > boxW - 40) q = q.slice(0, -2) + "…”";
  ctx.fillText(q, pad + 20, y + 95);

  // 24h bars
  const maxH = Math.max(1, ...DATA.hours_24);
  const barAreaW = boxW - 40;
  const bw = (barAreaW - 23 * 4) / 24;
  const baseB = y + boxH - 28;
  const maxBarPx = isVert ? 102 : 70;
  DATA.hours_24.forEach((cnt, h) => {
    const bh = Math.max(3, (cnt / maxH) * maxBarPx);
    const bx = pad + 20 + h * (bw + 4);
    ctx.fillStyle = (h >= 23 || h < 5) ? "#e4c287" : "rgba(255,255,255,0.22)";
    ctx.fillRect(bx, baseB - bh, bw, bh);
    if (h % 4 === 0) {
      ctx.fillStyle = "#8e96a8"; ctx.font = `600 10px ${font}`;
      ctx.fillText(String(h).padStart(2, "0"), bx, baseB + 14);
    }
  });

  // Keywords & Affinity Shift Panel
  const kwX = isVert ? pad : (pad + boxW + 20);
  const kwY = isVert ? (y + boxH + 22) : y;
  const kwW = isVert ? (W - pad * 2) : (W - pad * 2 - boxW - 20);
  const kwH = isVert ? 250 : boxH;

  ctx.fillStyle = "rgba(255,255,255,0.03)";
  ctx.beginPath(); if (ctx.roundRect) ctx.roundRect(kwX, kwY, kwW, kwH, 18); else ctx.rect(kwX, kwY, kwW, kwH); ctx.fill();
  ctx.fillStyle = "#d8b77e"; ctx.font = `700 12px ${font}`;
  ctx.fillText(isEn ? "MODEL AFFINITY SHIFT & TOP KEYWORDS" : "多模型移情路线 & 年度高频关键词", kwX + 20, kwY + 28);

  const shiftTxt = (DATA.affinity_shift_chain || []).join(" → ");
  ctx.fillStyle = "#f4f6fb"; ctx.font = `700 15px ${font}`;
  ctx.fillText(shiftTxt, kwX + 20, kwY + 58);

  let px = kwX + 20, py = kwY + 86;
  ctx.font = `600 13.5px ${font}`;
  (DATA.top_keywords || []).slice(0, 10).forEach(k => {
    const label = `${k.word} ×${k.count}`;
    const pw = ctx.measureText(label).width + 24;
    if (px + pw > kwX + kwW - 18) { px = kwX + 20; py += 38; }
    if (py + 28 <= kwY + kwH - 12) {
      ctx.fillStyle = "rgba(216, 183, 126, 0.12)";
      ctx.beginPath(); if (ctx.roundRect) ctx.roundRect(px, py, pw, 29, 14); else ctx.rect(px, py, pw, 29); ctx.fill();
      ctx.fillStyle = "#f3e2be";
      ctx.fillText(label, px + 12, py + 19);
      px += pw + 8;
    }
  });

  // Viral QR Footer
  const qrSz = isVert ? 98 : 82;
  const fy = H - (isVert ? 136 : 112);
  SymHostQR.drawOnCanvas(ctx, DATA.repo_url, W - pad - qrSz, fy, qrSz, "#0B0D12", "#F5EFE4", 3, 9);

  ctx.fillStyle = "#e4c38a"; ctx.font = `800 12.5px ${font}`;
  ctx.fillText(isEn ? "SCAN TO GENERATE YOUR LOCAL AI SOUL MIRROR IN 0.3S" : "扫码 0.3 秒生成你的纯本地 AI 灵魂镜像年度报告", pad, fy + 24);
  ctx.fillStyle = "#ffffff"; ctx.font = `800 ${isVert ? 23 : 21}px ${font}`;
  ctx.fillText(DATA.repo_short, pad, fy + 54);
  ctx.fillStyle = "#8d95a8"; ctx.font = `500 12.5px ${font}`;
  ctx.fillText(
    isEn ? "Palimpsest chat-recall · 100% Local Zero-Token SQLite FTS5 Engine" : "留白 Palimpsest / chat-recall · 0 Token 纯本地毫秒级记忆检索引擎",
    pad,
    fy + 78
  );

  ctx.restore();
  const a = document.createElement("a");
  a.download = `2026-ai-soul-mirror-${ratio.replace(":", "x")}-${lang}.png`;
  a.href = canvas.toDataURL("image/png");
  a.click();
}

document.getElementById("btn-toggle-lang").addEventListener("click", () => {
  lang = lang === "en" ? "zh" : "en";
  renderPage();
});
document.getElementById("btn-exp-34").addEventListener("click", () => exportPosterPng("3:4"));
document.getElementById("btn-exp-169").addEventListener("click", () => exportPosterPng("16:9"));
document.getElementById("btn-copy-text").addEventListener("click", async () => {
  const p = DATA.persona;
  const txt = lang === "en"
    ? `My ${DATA.year} AI Soul Mirror Persona: [${p.name_en}] — ${fmtChars(DATA.total_chars, "en")} chars across ${fmtNum(DATA.total_conversations)} AI sessions (Night-owl index ${DATA.night_owl_pct}%, latest debug battle at ${DATA.late_night.time_hm}).\n\n0.3s zero-token local generator: ${DATA.repo_url}`
    : `我的 ${DATA.year} AI 协作灵魂人格鉴定：【${p.name_zh}】——全年跨端累计 ${fmtChars(DATA.total_chars, "zh")}（相当于 ${DATA.books_equiv} 部名著），深夜死磕指数 ${DATA.night_owl_pct}%，最晚在凌晨 ${DATA.late_night.time_hm} 还在并肩作战。\n\n0.3 秒纯本地零 Token 生成你的报告：${DATA.repo_url}`;
  try { await navigator.clipboard.writeText(txt); } catch (_) {}
  const b = document.getElementById("btn-copy-text");
  b.textContent = lang === "en" ? "Copied!" : "已复制！";
  setTimeout(renderPage, 1500);
});

renderPage();
</script>
</body>
</html>
"""


def build_wrapped_html(summary: dict[str, Any], *, lang: str = "zh") -> str:
    norm_lang = "en" if (lang or "zh").lower().startswith("en") else "zh"
    json_str = json.dumps(summary, ensure_ascii=False)
    return (
        _WRAPPED_REPORT_HTML
        .replace("__INIT_LANG_ATTR__", "en" if norm_lang == "en" else "zh-CN")
        .replace("__INIT_LANG__", norm_lang)
        .replace("__JS_QR_CODE__", _WRAPPED_JS_QR)
        .replace("__WRAPPED_JSON_DATA__", json_str)
    )


def _find_headless_browser() -> str | None:
    candidates = [
        os.environ.get("CHROME_BIN"),
        "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
        "/Applications/Chromium.app/Contents/MacOS/Chromium",
        "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
        shutil.which("google-chrome"),
        shutil.which("chromium"),
        shutil.which("msedge"),
    ]
    for c in candidates:
        if c and os.path.isfile(c) and (os.name == "nt" or os.access(c, os.X_OK)):
            return c
    return None


def run_wrapped(
    db_path: str,
    *,
    demo: bool = False,
    lang: str = "zh",
    out_path: str = "wrapped.html",
    png_path: str | None = None,
    import_json_paths: Sequence[str] | None = None,
    year: str | None = None,
    as_json: bool = False,
) -> dict[str, Any]:
    summary = analyze_wrapped_data(
        db_path,
        demo=demo,
        year=year,
        import_json_paths=import_json_paths,
    )
    if as_json:
        print(json.dumps(summary, ensure_ascii=False, indent=2))
        return summary

    norm_lang = "en" if (lang or "zh").lower().startswith("en") else "zh"
    html_doc = build_wrapped_html(summary, lang=norm_lang)

    target = Path(os.path.expanduser(out_path)).resolve()
    target.parent.mkdir(parents=True, exist_ok=True)
    want_direct_png = target.suffix.lower() == ".png"
    html_file = target.with_suffix(".html") if want_direct_png else target
    html_file.write_text(html_doc, encoding="utf-8")

    final_png = Path(os.path.expanduser(png_path)).resolve() if png_path else (target if want_direct_png else None)
    png_rendered = False
    if final_png is not None:
        browser = _find_headless_browser()
        if browser:
            final_png.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(prefix="recall-wrapped-chrome-") as tmp_prof:
                subprocess.run(
                    [
                        browser,
                        "--headless",
                        "--disable-gpu",
                        "--no-first-run",
                        "--hide-scrollbars",
                        f"--user-data-dir={tmp_prof}",
                        "--window-size=1220,1360",
                        "--force-device-scale-factor=2",
                        f"--screenshot={final_png}",
                        html_file.as_uri(),
                    ],
                    capture_output=True,
                    text=True,
                    timeout=45,
                    check=False,
                )
                png_rendered = final_png.is_file()

    p = summary["persona"]
    if norm_lang == "en":
        print(f"=== {summary['year']} AI Soul Mirror Wrapped ({summary['elapsed_ms']} ms, 0 LLM Tokens) ===")
        if summary["is_demo"]:
            print("Mode             : Built-in 44-turn Developer Demo Corpus")
        print(f"Persona          : {p['name_en']} [{p['badge_en']}]")
        print(f"Memory Volume    : {summary['total_chars']:,} chars (≈ {summary['books_equiv']} classic novels)")
        print(f"Conversations    : {summary['total_conversations']:,} sessions / {summary['total_messages']:,} turns")
        print(f"Deep-Night Peak  : {summary['late_night']['timestamp']} ({summary['late_night']['source']}) · Night-Owl {summary['night_owl_pct']}%")
        print(f"Model Trajectory : {' -> '.join(summary['affinity_shift_chain'])}")
        print(f"Interactive HTML : {html_file}")
        if png_rendered and final_png:
            print(f"Poster PNG       : {final_png}")
    else:
        print(f"=== {summary['year']} AI 灵魂镜像年度报告（耗时 {summary['elapsed_ms']} ms · 0 Token 纯本地）===")
        if summary["is_demo"]:
            print("数据模式   : 内置 44 条生动演示语料（本机产生对话或传入 --import-json 后自动切换真实记录）")
        print(f"协作人格   : {p['name_zh']} [{p['badge_zh']}]")
        print(f"总记忆字数 : {summary['total_chars']:,} 字（相当于 {summary['books_equiv']} 部名著 / {summary['three_body_equiv']} 套《三体》）")
        print(f"对话规模   : {summary['total_conversations']:,} 个会话 · {summary['total_messages']:,} 条双向消息 · 活跃 {summary['active_days']} 天")
        print(f"最晚死磕   : {summary['late_night']['timestamp']} ({summary['late_night']['source']}) · 熬夜指数 {summary['night_owl_pct']}%")
        print(f"移情轨迹   : {' -> '.join(summary['affinity_shift_chain'])}")
        top_kw_str = " / ".join(f"{k['word']}({k['count']})" for k in summary["top_keywords"][:8])
        print(f"高频关键词 : {top_kw_str}")
        print(f"交互报告页 : {html_file} （打开可一键导出 3:4 / 16:9 高清二维码海报）")
        if png_rendered and final_png:
            print(f"高清长图   : {final_png}")

    return summary


def main() -> None:
    parser = argparse.ArgumentParser(
        prog="recall",
        description="全端 AI 历史对话与记忆本地 SQLite FTS5 + CJK Bigram 毫秒检索引擎",
    )
    parser.add_argument(
        "--db",
        default=DEFAULT_DB,
        help="SQLite 数据库路径（默认 ~/.local/share/chat-recall/recall.db 或 CHAT_RECALL_DB）",
    )
    parser.add_argument(
        "--agent",
        action="store_true",
        help="强制使用面向 AI Agent 的只读防注入引用头（非 TTY 管道下默认自动开启）",
    )
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_sync = sub.add_parser("sync", help="增量同步本地历史对话、Cursor/Windsurf 与网页导出 JSON")
    p_sync.add_argument("--force", action="store_true", help="强制全量重建")
    p_sync.add_argument("--quiet", action="store_true", help="静默输出")
    p_sync.add_argument(
        "--import-json",
        action="append",
        default=None,
        help="导入 ChatGPT / Claude 网页版 / DeepSeek 官方导出的 conversations.json（可多次指定）",
    )
    p_sync.add_argument("--agent", action="store_true", dest="sub_agent", help=argparse.SUPPRESS)

    p_search = sub.add_parser("search", help="毫秒级全文检索历史原话")
    p_search.add_argument("query", help="检索关键词（支持中文短词/长词/英文/空格多词 AND）")
    p_search.add_argument(
        "-s",
        "--source",
        help="过滤来源：antigravity,claude_code,codex,cursor,windsurf,chatgpt_export,claude_export,deepseek_export,memory_md,metabot,palimpsest",
    )
    p_search.add_argument("-r", "--role", help="过滤角色：user,assistant,event,doc")
    p_search.add_argument("-n", "--limit", type=int, default=10, help="返回条数（默认 10）")
    p_search.add_argument("--recent", action="store_true", help="按时间倒序优先")
    p_search.add_argument(
        "--chat-only", action="store_true", help="只搜聊天原话（排除 memory_md 文档）"
    )
    p_search.add_argument("--sync", action="store_true", help="检索前先执行一次增量同步")
    p_search.add_argument("--json", action="store_true", help="JSON 输出")
    p_search.add_argument(
        "--agent",
        action="store_true",
        dest="sub_agent",
        help="强制输出面向 Agent 的防注入引用头",
    )

    p_ctx = sub.add_parser("context", help="查看命中会话的前后文原话")
    p_ctx.add_argument("conv_id", help="会话 ID 或记忆文档标识")
    p_ctx.add_argument("--step", type=int, default=None, help="中心 step_index")
    p_ctx.add_argument("-w", "--window", type=int, default=4, help="前后各取几条（默认 4）")
    p_ctx.add_argument("--json", action="store_true", help="JSON 输出")

    p_stats = sub.add_parser("stats", help="查看索引覆盖统计")
    p_stats.add_argument("--json", action="store_true", help="JSON 输出")
    p_stats.add_argument("--agent", action="store_true", dest="sub_agent", help=argparse.SUPPRESS)

    p_wrap = sub.add_parser("wrapped", help="0 Token 纯本地秒出年度 AI 灵魂镜像交互报告与社交分享海报")
    p_wrap.add_argument("--demo", action="store_true", help="使用内置 44 条生动开发者语料生成示例报告")
    p_wrap.add_argument("--lang", choices=["en", "zh"], default="zh", help="报告默认语言：en | zh（默认 zh）")
    p_wrap.add_argument("--out", default="wrapped.html", help="输出交互 HTML（或 .png）文件路径（默认 wrapped.html）")
    p_wrap.add_argument("--png", default=None, help="可选额外渲染高清截图 PNG 路径")
    p_wrap.add_argument(
        "--import-json",
        action="append",
        default=None,
        help="生成报告前先导入 ChatGPT / Claude / DeepSeek 导出的 conversations.json",
    )
    p_wrap.add_argument("--year", default=None, help="可选指定年份（如 2026）")
    p_wrap.add_argument("--json", action="store_true", help="仅输出标准化 JSON 统计结果")

    args = parser.parse_args()
    db_path = os.path.expanduser(args.db)
    agent_mode = bool(getattr(args, "agent", False) or getattr(args, "sub_agent", False))

    if args.cmd == "sync":
        run_sync(
            db_path,
            force=args.force,
            quiet=args.quiet,
            agent_mode=agent_mode,
            import_json_paths=args.import_json,
        )
    elif args.cmd == "search":
        run_search(
            db_path,
            args.query,
            source=args.source,
            role=args.role,
            limit=args.limit,
            recent=args.recent,
            include_memory=not args.chat_only,
            as_json=args.json,
            auto_sync=args.sync,
            agent_mode=agent_mode,
        )
    elif args.cmd == "context":
        run_context(db_path, args.conv_id, step=args.step, window=args.window, as_json=args.json)
    elif args.cmd == "stats":
        run_stats(db_path, as_json=args.json, agent_mode=agent_mode)
    elif args.cmd == "wrapped":
        run_wrapped(
            db_path,
            demo=args.demo,
            lang=args.lang,
            out_path=args.out,
            png_path=args.png,
            import_json_paths=args.import_json,
            year=args.year,
            as_json=args.json,
        )


if __name__ == "__main__":
    main()
