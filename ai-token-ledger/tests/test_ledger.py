"""Comprehensive unit tests and malformed JSONL / permission fuzz suite for AI Token Ledger."""
from __future__ import annotations

import io
import json
import os
import sqlite3
import stat
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.request
from contextlib import redirect_stdout
from decimal import Decimal
from pathlib import Path

from collectors.antigravity import classify_antigravity_family, collect_antigravity
from collectors.claude_code import collect_claude_code
from collectors.codex_cli import classify_codex_model, collect_codex_cli
from collectors.ssh_fleet import _build_remote_bundle
from collectors.sub2api_pg import collect_sub2api_pg
from ledger.card_renderer import build_card_html, find_chrome_binary, render_card
from ledger.pricing import PricingEngine
from ledger.reconcile import (
    ReconciliationError,
    aggregate_results,
    apply_privacy_mask,
    collect_and_reconcile,
    verify_reconciliation,
)
from ledger.web_server import LedgerWebApp, create_http_server
from token_ledger import format_summary_text, main as cli_main


class TestCollectorsAndDeduplication(unittest.TestCase):
    def test_antigravity_dedup_and_checkpoint_model_inheritance(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            brain = Path(tmp) / "brain"
            conv_id = "11111111-2222-3333-4444-555555555555"
            log_dir = brain / conv_id / ".system_generated" / "logs"
            log_dir.mkdir(parents=True)
            transcript = log_dir / "transcript.jsonl"

            rows = [
                {
                    "step_index": 1,
                    "type": "PLANNER_RESPONSE",
                    "status": "IN_PROGRESS",
                    "created_at": "2026-12-20T08:00:00Z",
                    "model": "gemini-4-carbon-high",
                    "input_tokens": 10000,
                    "cache_read_tokens": 0,
                    "output_tokens": 50,
                },
                {
                    "step_index": 1,
                    "type": "PLANNER_RESPONSE",
                    "status": "DONE",
                    "created_at": "2026-12-20T08:00:05Z",
                    "model": "gemini-4-carbon-high",
                    "input_tokens": 10000,
                    "cache_read_tokens": 0,
                    "output_tokens": 500,
                },
                {
                    "step_index": 2,
                    "type": "CHECKPOINT",
                    "status": "DONE",
                    "created_at": "2026-12-20T08:05:00Z",
                    "input_tokens": 2000,
                    "cache_read_tokens": 10000,
                    "output_tokens": 300,
                },
                {
                    "step_index": 3,
                    "type": "PLANNER_RESPONSE",
                    "status": "DONE",
                    "created_at": "2026-12-20T08:10:00Z",
                    "model": "claude-opus-5-5-medium",
                    "input_tokens": 4000,
                    "cache_read_tokens": 20000,
                    "output_tokens": 1000,
                },
            ]
            transcript.write_text("\n".join(json.dumps(r) for r in rows) + "\n", encoding="utf-8")

            res = collect_antigravity(brain)
            self.assertTrue(res.available)
            self.assertEqual(res.files_scanned, 1)
            self.assertEqual(res.deduplicated_records, 1)
            self.assertEqual(len(res.events), 3)

            tot_in = sum(e.input_tokens for e in res.events)
            tot_cr = sum(e.cache_read_tokens for e in res.events)
            tot_out = sum(e.output_tokens for e in res.events)
            self.assertEqual(tot_in, 16000)
            self.assertEqual(tot_cr, 30000)
            self.assertEqual(tot_out, 1800)

            models = [e.model for e in res.events]
            self.assertEqual(models.count("gemini-4-carbon-high"), 2)
            self.assertEqual(models.count("claude-opus-5-5-medium"), 1)

            fam = classify_antigravity_family("gemini-4-hydrogen-tiered-high")
            self.assertEqual(fam["family"], "Gemini 4 Hydrogen")
            self.assertEqual(fam["vendor"], "Google")

    def test_claude_code_message_id_dedup_and_1h_cache_split(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            proj_dir = Path(tmp) / "projects" / "demo-app"
            proj_dir.mkdir(parents=True)

            s1 = proj_dir / "sess-local-001.jsonl"
            s1_rows = [
                {
                    "timestamp": "2026-12-21T02:00:00Z",
                    "cwd": "/workspace/demo-app",
                    "message": {
                        "id": "msg_abc_001",
                        "model": "claude-opus-4-6-20260205",
                        "usage": {
                            "input_tokens": 5000,
                            "output_tokens": 20,
                            "cache_creation_input_tokens": 4000,
                            "cache_creation": {"ephemeral_1h_input_tokens": 1500},
                            "cache_read_input_tokens": 20000,
                        },
                    },
                },
                {
                    "timestamp": "2026-12-21T02:00:04Z",
                    "cwd": "/workspace/demo-app",
                    "message": {
                        "id": "msg_abc_001",
                        "model": "claude-opus-4-6-20260205",
                        "usage": {
                            "input_tokens": 5000,
                            "output_tokens": 800,
                            "cache_creation_input_tokens": 4000,
                            "cache_creation": {"ephemeral_1h_input_tokens": 1500},
                            "cache_read_input_tokens": 20000,
                        },
                    },
                },
            ]
            s1.write_text("\n".join(json.dumps(r) for r in s1_rows) + "\n", encoding="utf-8")

            s2 = proj_dir / "sess-gateway-999.jsonl"
            s2.write_text(
                json.dumps(
                    {
                        "timestamp": "2026-12-21T03:00:00Z",
                        "message": {
                            "id": "msg_gw_001",
                            "model": "claude-sonnet-4-6",
                            "usage": {
                                "input_tokens": 99999,
                                "output_tokens": 11111,
                                "cache_creation_input_tokens": 0,
                                "cache_read_input_tokens": 0,
                            },
                        },
                    }
                )
                + "\n",
                encoding="utf-8",
            )

            res = collect_claude_code(Path(tmp) / "projects", skip_sessions={"sess-gateway-999"})
            self.assertEqual(res.skipped_gateway_sessions, 1)
            self.assertEqual(res.deduplicated_records, 1)
            self.assertEqual(res.counted_sessions, {"sess-local-001"})
            self.assertEqual(len(res.events), 1)

            ev = res.events[0]
            self.assertEqual(ev.input_tokens, 5000)
            self.assertEqual(ev.output_tokens, 800)
            self.assertEqual(ev.cache_write_1h_tokens, 1500)
            self.assertEqual(ev.cache_write_5m_tokens, 2500)
            self.assertEqual(ev.cache_write_tokens, 4000)
            self.assertEqual(ev.cache_read_tokens, 20000)
            self.assertEqual(ev.total_tokens, 29800)

    def test_codex_cached_input_split_and_cloud_vs_local_and_sqlite(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            codex_home = Path(tmp) / ".codex"
            day_dir = codex_home / "sessions" / "2026" / "12" / "21"
            day_dir.mkdir(parents=True)

            f_cloud = day_dir / "rollout-2026-12-21T10-00-00-019aaa00-0000-7000-8000-000000000001.jsonl"
            cloud_lines = [
                {
                    "timestamp": "2026-12-21T02:00:00Z",
                    "type": "session_meta",
                    "payload": {
                        "id": "019aaa00-0000-7000-8000-000000000001",
                        "cwd": "/workspace/cloud-proj",
                        "model_provider": "openai",
                        "model": "gpt-6.3-astra",
                    },
                },
                {
                    "timestamp": "2026-12-21T02:01:00Z",
                    "type": "event_msg",
                    "payload": {
                        "type": "token_count",
                        "info": {
                            "total_token_usage": {
                                "input_tokens": 10000,
                                "cached_input_tokens": 8000,
                                "output_tokens": 500,
                            }
                        },
                    },
                },
                {
                    "timestamp": "2026-12-21T02:01:01Z",
                    "type": "event_msg",
                    "payload": {
                        "type": "token_count",
                        "info": {
                            "total_token_usage": {
                                "input_tokens": 10000,
                                "cached_input_tokens": 8000,
                                "output_tokens": 500,
                            }
                        },
                    },
                },
                {
                    "timestamp": "2026-12-21T02:05:00Z",
                    "type": "event_msg",
                    "payload": {
                        "type": "token_count",
                        "info": {
                            "total_token_usage": {
                                "input_tokens": 25000,
                                "cached_input_tokens": 22000,
                                "output_tokens": 1200,
                            }
                        },
                    },
                },
            ]
            f_cloud.write_text("\n".join(json.dumps(x) for x in cloud_lines) + "\n", encoding="utf-8")

            f_local = day_dir / "rollout-2026-12-21T11-00-00-019bbb00-0000-7000-8000-000000000002.jsonl"
            local_lines = [
                {
                    "timestamp": "2026-12-21T03:00:00Z",
                    "type": "session_meta",
                    "payload": {
                        "id": "019bbb00-0000-7000-8000-000000000002",
                        "model_provider": "ollama",
                        "model": "qwen3-32b",
                    },
                },
                {
                    "timestamp": "2026-12-21T03:02:00Z",
                    "type": "event_msg",
                    "payload": {
                        "type": "token_count",
                        "info": {
                            "total_token_usage": {
                                "input_tokens": 6000,
                                "cached_input_tokens": 4000,
                                "output_tokens": 400,
                            }
                        },
                    },
                },
            ]
            f_local.write_text("\n".join(json.dumps(x) for x in local_lines) + "\n", encoding="utf-8")

            db_path = codex_home / "state_5.sqlite"
            conn = sqlite3.connect(str(db_path))
            with conn:
                conn.execute(
                    """
                    CREATE TABLE threads (
                        id TEXT PRIMARY KEY,
                        rollout_path TEXT NOT NULL,
                        created_at INTEGER NOT NULL,
                        created_at_ms INTEGER,
                        model_provider TEXT NOT NULL,
                        model TEXT,
                        cwd TEXT NOT NULL,
                        tokens_used INTEGER NOT NULL DEFAULT 0
                    )
                    """
                )
                conn.execute(
                    "INSERT INTO threads VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                    (
                        "019aaa00-0000-7000-8000-000000000001",
                        str(f_cloud),
                        1797818400,
                        1797818400000,
                        "openai",
                        "gpt-6.3-astra",
                        "/workspace/cloud-proj",
                        26200,
                    ),
                )
                conn.execute(
                    "INSERT INTO threads VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
                    (
                        "019ccc00-0000-7000-8000-000000000003",
                        "/nonexistent/migrated.jsonl",
                        1797732000,
                        1797732000000,
                        "openai",
                        "gpt-6.1-sol",
                        "/workspace/hist-proj",
                        100000,
                    ),
                )
            conn.close()

            res = collect_codex_cli(codex_home, include_sqlite=True)
            self.assertEqual(res.deduplicated_records, 1)
            self.assertEqual(res.diagnostics["sqlite_threads_counted"], 1)
            self.assertEqual(res.diagnostics["cloud_tokens"], 26200 + 100000)
            self.assertEqual(res.diagnostics["local_oss_tokens"], 6400)
            for ev in res.events:
                self.assertEqual(
                    ev.input_tokens + ev.output_tokens + ev.cache_write_tokens + ev.cache_read_tokens,
                    ev.total_tokens,
                )

            _, dep_gpt = classify_codex_model("o3-mini", "openai")
            _, dep_ds = classify_codex_model("deepseek-r1", "local")
            self.assertEqual(dep_gpt, "cloud")
            self.assertEqual(dep_ds, "local_oss")

    def test_cross_gateway_session_dedup_and_hard_reconciliation(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            gw_conn = sqlite3.connect(":memory:")
            with gw_conn:
                gw_conn.execute(
                    """
                    CREATE TABLE usage_logs (
                        created_at TEXT,
                        upstream_model TEXT,
                        model TEXT,
                        requested_model TEXT,
                        session_id TEXT,
                        input_tokens INTEGER,
                        output_tokens INTEGER,
                        image_output_tokens INTEGER,
                        cache_creation_tokens INTEGER,
                        cache_read_tokens INTEGER,
                        total_cost REAL
                    )
                    """
                )
                gw_conn.execute(
                    "INSERT INTO usage_logs VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    (
                        "2026-12-21T05:00:00Z",
                        "claude-sonnet-4-6",
                        "claude-sonnet-4-6",
                        "claude-sonnet-4-6",
                        "shared-session-uuid-777",
                        12000,
                        3000,
                        0,
                        5000,
                        80000,
                        0.12,
                    ),
                )

            gw_res = collect_sub2api_pg(conn_override=gw_conn)
            self.assertTrue(gw_res.available)
            self.assertEqual(gw_res.gateway_sessions, {"shared-session-uuid-777"})

            cc_root = Path(tmp) / "claude_projects" / "app"
            cc_root.mkdir(parents=True)
            for sid, inp in (("shared-session-uuid-777", 12000), ("pure-local-uuid-888", 4000)):
                (cc_root / f"{sid}.jsonl").write_text(
                    json.dumps(
                        {
                            "timestamp": "2026-12-21T05:05:00Z",
                            "message": {
                                "id": f"msg_{sid}",
                                "model": "claude-sonnet-4-6",
                                "usage": {
                                    "input_tokens": inp,
                                    "output_tokens": 1000,
                                    "cache_creation_input_tokens": 0,
                                    "cache_read_input_tokens": 10000,
                                },
                            },
                        }
                    )
                    + "\n",
                    encoding="utf-8",
                )

            cc_res = collect_claude_code(
                Path(tmp) / "claude_projects",
                skip_sessions=gw_res.gateway_sessions,
            )
            self.assertEqual(cc_res.skipped_gateway_sessions, 1)
            self.assertEqual(cc_res.counted_sessions, {"pure-local-uuid-888"})

            pricing = PricingEngine(usd_to_cny="7.25")
            report = aggregate_results([gw_res, cc_res], pricing, period="all")
            self.assertTrue(report["reconciliation"]["passed"])
            self.assertEqual(report["reconciliation"]["gateway_session_overlap"], 0)
            self.assertEqual(report["reconciliation"]["bucket_diff"], 0)
            self.assertEqual(report["totals"]["total_tokens"], 115000)

            broken = json.loads(json.dumps(report))
            broken["totals"]["input_tokens"] += 1
            with self.assertRaises(ReconciliationError):
                verify_reconciliation(broken)

            gw_conn.close()


class TestFuzzDemoAndEdgeCases(unittest.TestCase):
    def test_malformed_jsonl_nanosecond_timestamps_and_chmod_000_fuzz(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)

            # 1. Antigravity fuzz: null/[] lines, string step_index, bool tokens, nanosecond timestamps, chmod 000
            ag_good_dir = base / "ag" / "conv-fuzz" / ".system_generated" / "logs"
            ag_good_dir.mkdir(parents=True)
            ag_locked_dir = base / "ag" / "conv-locked" / ".system_generated" / "logs"
            ag_locked_dir.mkdir(parents=True)
            locked_ag_file = ag_locked_dir / "transcript.jsonl"
            locked_ag_file.write_text('{"input_tokens": 500}\n', encoding="utf-8")

            ag_lines = [
                "null",
                "[]",
                '"just a string tokens"',
                "12345",
                "{corrupted json tokens",
                json.dumps(
                    {
                        "step_index": "step-alpha-01",
                        "created_at": 1766304000123456789,  # nanosecond epoch
                        "model": ["unexpected", "list"],
                        "usage": ["not", "a", "dict"],
                        "metadata": ["not-dict"],
                        "input_tokens": "1200",
                        "cache_read_tokens": True,  # bool must NOT become 1
                        "output_tokens": 300,
                    }
                ),
                # Duplicate string step_index -> deduplicated cleanly
                json.dumps(
                    {
                        "step_index": "step-alpha-01",
                        "created_at": "1766304005123456789",
                        "model": "gemini-4-neon-high",
                        "input_tokens": 1200,
                        "cache_read_tokens": 800,
                        "output_tokens": 400,
                    }
                ),
                json.dumps(
                    {
                        "step_index": ["bad_list_index"],
                        "created_at": 99999999999999999999999999999,  # overflow timestamp falls back to mtime
                        "model": "gemini-4-carbon-medium",
                        "input_tokens": -500,  # negative clamped to 0
                        "output_tokens": 250,
                    }
                ),
            ]
            (ag_good_dir / "transcript.jsonl").write_text("\n".join(ag_lines) + "\n", encoding="utf-8")

            # 2. Claude Code fuzz: list message/usage/cache_creation, bool tokens, chmod 000
            cc_dir = base / "cc" / "fuzz-proj"
            cc_dir.mkdir(parents=True)
            locked_cc_file = cc_dir / "locked-sess.jsonl"
            locked_cc_file.write_text('{"usage": {"input_tokens": 100}}\n', encoding="utf-8")

            cc_lines = [
                'null /* "usage" */',
                '["usage", 1, 2]',
                json.dumps({"timestamp": "not-a-date", "message": ["usage-list"], "usage": "bad-str"}),
                json.dumps(
                    {
                        "timestamp": 1766304000123456,  # microsecond epoch
                        "sessionId": ["bad-sid"],
                        "cwd": {"bad": "cwd"},
                        "message": {
                            "id": ["bad-id"],
                            "model": None,
                            "usage": {
                                "input_tokens": 2000,
                                "output_tokens": False,
                                "cache_creation_input_tokens": 500,
                                "cache_creation": ["malformed-list-instead-of-dict"],
                                "cache_read_input_tokens": "3000",
                            },
                        },
                    }
                ),
            ]
            (cc_dir / "fuzz-sess.jsonl").write_text("\n".join(cc_lines) + "\n", encoding="utf-8")

            # 3. Codex CLI fuzz: list payload/info/total_token_usage/input_tokens_details, nanosecond timestamp, chmod 000
            cx_dir = base / "cx" / "sessions" / "2026"
            cx_dir.mkdir(parents=True)
            locked_cx_file = cx_dir / "locked-rollout.jsonl"
            locked_cx_file.write_text('{"type":"token_count"}\n', encoding="utf-8")

            cx_lines = [
                "null",
                "[1, 2, 3]",
                json.dumps({"type": "session_meta", "payload": ["list-payload"]}),
                json.dumps({"type": "event_msg", "payload": {"type": "token_count", "info": ["list-info"]}}),
                json.dumps(
                    {
                        "timestamp": 1766304000999888777,  # nanosecond epoch
                        "type": "event_msg",
                        "payload": {
                            "type": "token_count",
                            "model": "gpt-6.1-sol",
                            "info": {
                                "last_token_usage": ["bad-last-list"],
                                "total_token_usage": {
                                    "input_tokens": 5000,
                                    "cached_input_tokens": ["bad-cached-list"],
                                    "input_tokens_details": ["malformed-details-list"],
                                    "output_tokens": 600,
                                },
                            },
                        },
                    }
                ),
            ]
            (cx_dir / "fuzz-rollout.jsonl").write_text("\n".join(cx_lines) + "\n", encoding="utf-8")

            locked_files = [locked_ag_file, locked_cc_file, locked_cx_file]
            for lf in locked_files:
                os.chmod(lf, 0)

            try:
                report = collect_and_reconcile(
                    period="all",
                    antigravity_dir=base / "ag",
                    claude_dir=base / "cc",
                    codex_dir=base / "cx",
                )
                self.assertTrue(report["reconciliation"]["passed"])
                # AG: (1200+800+400) + 250 = 2650; CC: 2000+500+3000 = 5500; CX: 5000+600 = 5600
                if os.geteuid() != 0:
                    self.assertEqual(report["totals"]["total_tokens"], 2650 + 5500 + 5600)
            finally:
                for lf in locked_files:
                    os.chmod(lf, stat.S_IRUSR | stat.S_IWUSR)

    def test_demo_mode_reconciliation_cli_and_empty_machine_web_flow(self) -> None:
        # 1. --demo report across periods passes 100% zero-diff reconciliation & exceeds 30M tokens on 'all'
        demo_all = collect_and_reconcile(period="all", demo=True)
        self.assertTrue(demo_all["is_demo"])
        self.assertTrue(demo_all["reconciliation"]["passed"])
        self.assertGreater(demo_all["totals"]["total_tokens"], 30_000_000)
        self.assertEqual(demo_all["unpriced_models"], [])
        self.assertGreaterEqual(len(demo_all["monthly_timeline"]), 3)

        demo_7d = collect_and_reconcile(period="7d", demo=True)
        self.assertTrue(demo_7d["reconciliation"]["passed"])
        self.assertGreater(demo_7d["totals"]["total_tokens"], 0)

        # 2. Empty machine summary hides Sub2API Gateway [未检出] and empty card uses #e5e5ea neutral bar
        with tempfile.TemporaryDirectory() as empty_tmp:
            empty_base = Path(empty_tmp)
            empty_rep = collect_and_reconcile(
                period="all",
                antigravity_dir=empty_base / "no-ag",
                claude_dir=empty_base / "no-cc",
                codex_dir=empty_base / "no-cx",
            )
            self.assertEqual(empty_rep["totals"]["total_tokens"], 0)
            summary_txt = format_summary_text(empty_rep)
            self.assertNotIn("Sub2API Gateway", summary_txt)

            empty_html, _ = build_card_html(empty_rep)
            self.assertIn("background:#e5e5ea", empty_html)
            self.assertNotIn("flex:1;background:#0071e3", empty_html)

            # Pure-Claude card SVG must ONLY render Anthropic stroke (#d97757), NEVER Google blue (#0071e3) stroke
            cc_only_dir = empty_base / "cc_only" / "proj"
            cc_only_dir.mkdir(parents=True)
            (cc_only_dir / "s1.jsonl").write_text(
                json.dumps(
                    {
                        "timestamp": "2026-12-20T05:00:00Z",
                        "cwd": "/private/secret-workspace",
                        "message": {
                            "id": "m_only_claude",
                            "model": "claude-opus-5-5",
                            "usage": {"input_tokens": 5000, "output_tokens": 1000, "cache_read_input_tokens": 20000},
                        },
                    }
                )
                + "\n",
                encoding="utf-8",
            )
            claude_only_rep = collect_and_reconcile(
                period="all",
                antigravity_dir=empty_base / "no-ag",
                claude_dir=empty_base / "cc_only",
                codex_dir=empty_base / "no-cx",
            )
            cc_card_html, _ = build_card_html(claude_only_rep, privacy=False)
            self.assertIn('stroke="#d97757"', cc_card_html)
            self.assertNotIn('stroke="#0071e3"', cc_card_html)

            # Web server empty-machine detection + ?demo=1 preview toggle + ?privacy=1 server-side masking
            app = LedgerWebApp(
                report_builder=lambda p, demo=False: collect_and_reconcile(
                    period=p,
                    antigravity_dir=empty_base / "no-ag",
                    claude_dir=empty_base / "no-cc",
                    codex_dir=empty_base / "no-cx",
                    demo=demo,
                ),
                default_period="all",
            )
            srv = create_http_server("127.0.0.1", 0, app)
            port = srv.server_address[1]
            th = threading.Thread(target=srv.serve_forever, daemon=True)
            th.start()
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/ledger?period=all&demo=0", timeout=5) as r0:
                    d0 = json.loads(r0.read().decode("utf-8"))
                    self.assertEqual(d0["totals"]["total_tokens"], 0)
                    self.assertTrue(d0["local_all_empty"])

                with urllib.request.urlopen(
                    f"http://127.0.0.1:{port}/api/ledger?period=all&demo=1&privacy=1", timeout=5
                ) as r1:
                    d1 = json.loads(r1.read().decode("utf-8"))
                    self.assertTrue(d1["is_demo"])
                    self.assertTrue(d1["privacy_masked"])
                    self.assertGreater(d1["totals"]["total_tokens"], 30_000_000)
                    self.assertEqual(d1["workspaces"][0]["workspace"], "Workspace-01")
            finally:
                srv.shutdown()
                srv.server_close()

        # 3. CLI --demo summary succeeds cleanly
        buf = io.StringIO()
        with redirect_stdout(buf):
            rc = cli_main(["summary", "--demo"])
        self.assertEqual(rc, 0)
        self.assertIn("合成演示样本", buf.getvalue())
        self.assertNotIn("Sub2API Gateway", buf.getvalue())

    def test_ssh_remote_bundle_python39_compat_windows_chrome_and_install_sh(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            # 1. Verify ssh_fleet remote bundle executes cleanly under current Python (and /usr/bin/python3 if present)
            script = _build_remote_bundle(
                {
                    "host_label": "test-remote",
                    "tz_offset_minutes": 480,
                    "start_iso": None,
                    "end_iso": None,
                    "skip_sessions": [],
                    "paths": {
                        "antigravity_brain": str(base / "none-ag"),
                        "claude_projects": str(base / "none-cc"),
                        "codex_home": str(base / "none-cx"),
                    },
                }
            )
            interpreters = [sys.executable]
            if Path("/usr/bin/python3").exists():
                interpreters.append("/usr/bin/python3")
            for py_bin in interpreters:
                proc = subprocess.run(
                    [py_bin, "-"],
                    input=script,
                    text=True,
                    capture_output=True,
                    timeout=15,
                    check=True,
                )
                parsed = json.loads(proc.stdout)
                self.assertEqual(len(parsed), 3)

            # 2. Verify Windows Chrome / Edge path discovery via PROGRAMFILES / LOCALAPPDATA
            fake_pf = base / "ProgramFiles"
            fake_edge = fake_pf / "Microsoft" / "Edge" / "Application" / "msedge.exe"
            fake_edge.parent.mkdir(parents=True)
            fake_edge.write_text("#!/bin/sh\n", encoding="utf-8")
            os.chmod(fake_edge, 0o755)

            old_pf = os.environ.get("PROGRAMFILES")
            os.environ["PROGRAMFILES"] = str(fake_pf)
            try:
                found = find_chrome_binary(str(fake_edge))
                self.assertEqual(found, str(fake_edge))
            finally:
                if old_pf is None:
                    os.environ.pop("PROGRAMFILES", None)
                else:
                    os.environ["PROGRAMFILES"] = old_pf

            # 3. Verify install.sh inside isolated fake HOME sandbox
            repo_root = Path(__file__).resolve().parent.parent
            fake_home = base / "fake_home"
            fake_home.mkdir()
            env = dict(os.environ, HOME=str(fake_home))
            subprocess.run(
                ["bash", str(repo_root / "install.sh")],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
                check=True,
            )
            for sub_dir in (".agents/skills/ai-token-ledger/SKILL.md", ".claude/skills/ai-token-ledger/SKILL.md"):
                installed = fake_home / sub_dir
                self.assertTrue(installed.is_file())
                content = installed.read_text(encoding="utf-8")
                self.assertNotIn("<REPO_DIR>", content)
                self.assertIn(str(repo_root), content)


class TestPricingCliWebAndCard(unittest.TestCase):
    def test_pricing_fuzzy_matching_and_exchange_rate(self) -> None:
        engine = PricingEngine(usd_to_cny=Decimal("7.25"))
        r_ag = engine.resolve("gemini-4-carbon-medium")
        self.assertEqual(r_ag.vendor, "Google")
        self.assertEqual(r_ag.input_per_1m, Decimal("4.0"))

        r_cc = engine.resolve("claude-opus-5-5-medium")
        self.assertEqual(r_cc.vendor, "Anthropic")
        self.assertEqual(r_cc.input_per_1m, Decimal("4.0"))
        self.assertEqual(r_cc.cache_write_1h_per_1m, Decimal("8.0"))

        r_gpt = engine.resolve("gpt-6.3-astra-custom")
        self.assertEqual(r_gpt.vendor, "OpenAI")
        self.assertEqual(r_gpt.output_per_1m, Decimal("40.0"))

        _, costs = engine.price_tokens(
            "gemini-4-carbon-high",
            input_tokens=1_000_000,
            output_tokens=500_000,
            cache_read_tokens=10_000_000,
        )
        self.assertEqual(costs["total"], Decimal("16.0"))

    def test_end_to_end_cli_privacy_card_and_web_server(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            ag_dir = base / "ag" / "conv-01" / ".system_generated" / "logs"
            ag_dir.mkdir(parents=True)
            (ag_dir / "transcript.jsonl").write_text(
                json.dumps(
                    {
                        "step_index": 1,
                        "type": "PLANNER_RESPONSE",
                        "created_at": "2026-12-22T01:00:00Z",
                        "model": "gemini-4-neon-high",
                        "input_tokens": 20000,
                        "cache_read_tokens": 80000,
                        "output_tokens": 2000,
                    }
                )
                + "\n",
                encoding="utf-8",
            )

            cc_dir = base / "cc" / "proj-a"
            cc_dir.mkdir(parents=True)
            (cc_dir / "s1.jsonl").write_text(
                json.dumps(
                    {
                        "timestamp": "2026-12-22T01:10:00Z",
                        "cwd": "/private/secret/project-alpha",
                        "message": {
                            "id": "m1",
                            "model": "claude-sonnet-4-6",
                            "usage": {
                                "input_tokens": 10000,
                                "output_tokens": 1000,
                                "cache_creation_input_tokens": 2000,
                                "cache_read_input_tokens": 50000,
                            },
                        },
                    }
                )
                + "\n",
                encoding="utf-8",
            )

            cx_dir = base / "cx" / "sessions" / "2026"
            cx_dir.mkdir(parents=True)
            (cx_dir / "r1.jsonl").write_text(
                json.dumps(
                    {
                        "timestamp": "2026-12-22T01:20:00Z",
                        "type": "event_msg",
                        "payload": {
                            "model": "gpt-6.1-sol",
                            "type": "token_count",
                            "info": {
                                "total_token_usage": {
                                    "input_tokens": 30000,
                                    "cached_input_tokens": 25000,
                                    "output_tokens": 1000,
                                }
                            },
                        },
                    }
                )
                + "\n",
                encoding="utf-8",
            )

            report = collect_and_reconcile(
                period="all",
                antigravity_dir=base / "ag",
                claude_dir=base / "cc",
                codex_dir=base / "cx",
                privacy=False,
            )
            self.assertEqual(report["totals"]["total_tokens"], 102000 + 63000 + 31000)
            masked = apply_privacy_mask(report)
            self.assertEqual(masked["workspaces"][0]["workspace"], "Workspace-01")

            json_out = base / "out.json"
            rc = cli_main(
                [
                    "json",
                    "--period",
                    "all",
                    "--antigravity-dir",
                    str(base / "ag"),
                    "--claude-dir",
                    str(base / "cc"),
                    "--codex-dir",
                    str(base / "cx"),
                    "--privacy",
                    "--out",
                    str(json_out),
                ]
            )
            self.assertEqual(rc, 0)
            loaded = json.loads(json_out.read_text(encoding="utf-8"))
            self.assertNotIn("project-alpha", json.dumps(loaded))

            card_res = render_card(report, base / "card.html", html_only=True, privacy=True)
            self.assertEqual(card_res["mode"], "html")
            card_text = (base / "card.html").read_text(encoding="utf-8")
            self.assertIn("AI TOKEN LEDGER", card_text)
            self.assertNotIn("project-alpha", card_text)

            app = LedgerWebApp(report_builder=lambda p, demo=False: report, default_period="all")
            srv = create_http_server("127.0.0.1", 0, app)
            port = srv.server_address[1]
            t = threading.Thread(target=srv.serve_forever, daemon=True)
            t.start()
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/health", timeout=5) as r1:
                    self.assertEqual(r1.status, 200)
                    self.assertTrue(json.loads(r1.read().decode())["ok"])
                with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/ledger?period=all&privacy=1", timeout=5) as r2:
                    self.assertEqual(r2.status, 200)
                    api_data = json.loads(r2.read().decode())
                    self.assertEqual(api_data["totals"]["total_tokens"], 196000)
                    self.assertTrue(api_data["privacy_masked"])
            finally:
                srv.shutdown()
                srv.server_close()

    def test_cursor_vscdb_web_exports_wrapped_cards_roi_and_qr(self) -> None:
        from collectors.cursor_windsurf import collect_cursor_windsurf
        from collectors.web_exports import collect_web_exports
        from ledger.card_renderer import compute_roi_summary, compute_tier_badge
        from ledger.qrcode_gen import REPO_QR_URL, encode_qr_matrix

        # 1. QR matrix version 3 (29x29) deterministic check
        qr_mat = encode_qr_matrix(REPO_QR_URL)
        self.assertEqual(len(qr_mat), 29)
        self.assertEqual(len(qr_mat[0]), 29)

        # 2. Flagship demo dataset >1.4B tokens & >$5,000 USD with real flagship model names
        demo_rep = collect_and_reconcile(period="all", demo=True)
        self.assertGreater(demo_rep["totals"]["total_tokens"], 1_400_000_000)
        self.assertGreater(demo_rep["totals"]["cost_usd"], 5_000.0)
        demo_models = {m["model"] for m in demo_rep["models"]}
        self.assertIn("claude-opus-4-6", demo_models)
        self.assertIn("gemini-3.1-pro", demo_models)
        self.assertIn("gpt-5.4", demo_models)
        self.assertIn("o3-pro", demo_models)
        self.assertNotIn("gpt-6.3-astra", demo_models)
        self.assertNotIn("gpt-6.1-sol", demo_models)

        # ROI profit vs GPU Philanthropist stamp
        roi_win = compute_roi_summary(demo_rep, lang="en", sub_monthly_usd=200.0, sub_months=3.0)
        self.assertTrue(roi_win["is_profit"])
        self.assertIn("Subscription ROI", roi_win["headline"])
        roi_phil = compute_roi_summary(demo_rep, lang="zh", sub_monthly_usd=5000.0, sub_months=3.0)
        self.assertFalse(roi_phil["is_profit"])
        self.assertIn("硅谷显卡慈善股东", roi_phil["headline"])
        _, tier_zh = compute_tier_badge(demo_rep["totals"]["total_tokens"], "zh")
        self.assertIn("显卡焚化炉", tier_zh)

        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)

            # 3. Cursor state.vscdb (ItemTable + cursorDiskKV)
            gs_dir = base / "CursorUser" / "globalStorage"
            gs_dir.mkdir(parents=True)
            vscdb = gs_dir / "state.vscdb"
            conn = sqlite3.connect(str(vscdb))
            with conn:
                conn.execute("CREATE TABLE ItemTable (key TEXT UNIQUE, value BLOB)")
                conn.execute("CREATE TABLE cursorDiskKV (key TEXT UNIQUE, value BLOB)")
                chatdata = {
                    "tabs": [
                        {
                            "tabId": "tab-001",
                            "chatTitle": "Refactor SQLite",
                            "lastSendTime": "2026-12-10T10:00:00Z",
                            "bubbles": [
                                {"id": "b1", "type": "user", "text": "Please optimize SQLite FTS5 indexing speed."},
                                {"id": "b2", "type": "ai", "modelType": "claude-sonnet-4-6", "text": "Use WAL mode and batched transactions."},
                            ],
                        }
                    ]
                }
                conn.execute(
                    "INSERT INTO ItemTable VALUES (?, ?)",
                    ("workbench.panel.aichat.view.aichat.chatdata", json.dumps(chatdata)),
                )
                conn.execute(
                    "INSERT INTO cursorDiskKV VALUES (?, ?)",
                    ("composerData:comp-99", json.dumps({"name": "Composer Run", "model": "gpt-5.4", "createdAt": 1765400000000})),
                )
                conn.execute(
                    "INSERT INTO cursorDiskKV VALUES (?, ?)",
                    ("bubbleId:comp-99:bb-1", json.dumps({"type": 1, "text": "Build an obsidian card renderer", "createdAt": 1765400001000})),
                )
                conn.execute(
                    "INSERT INTO cursorDiskKV VALUES (?, ?)",
                    (
                        "bubbleId:comp-99:bb-2",
                        json.dumps(
                            {
                                "type": 2,
                                "text": "Done.",
                                "createdAt": 1765400005000,
                                "tokenCount": {"inputTokens": 400, "outputTokens": 120},
                            }
                        ),
                    ),
                )
            conn.close()

            cu_res = collect_cursor_windsurf(cursor_dir=base / "CursorUser", allow_default_home_probe=False)
            self.assertTrue(cu_res.available)
            self.assertEqual(len(cu_res.counted_sessions), 2)
            self.assertGreater(cu_res.diagnostics["estimated_tokens"], 0)
            self.assertEqual(cu_res.diagnostics["exact_tokens"], 520)

            # 4. ChatGPT, Claude Web, and DeepSeek official conversations.json exports
            chatgpt_json = base / "chatgpt_conversations.json"
            chatgpt_json.write_text(
                json.dumps(
                    [
                        {
                            "id": "cg-1",
                            "title": "ChatGPT Arch",
                            "create_time": 1765500000.0,
                            "default_model_slug": "gpt-5.4",
                            "mapping": {
                                "root": {"id": "root", "parent": None, "children": ["n1"], "message": None},
                                "n1": {
                                    "id": "n1",
                                    "parent": "root",
                                    "children": ["n2"],
                                    "message": {
                                        "id": "m1",
                                        "author": {"role": "user"},
                                        "create_time": 1765500001.0,
                                        "content": {"content_type": "text", "parts": ["Explain QR Reed-Solomon coding."]},
                                    },
                                },
                                "n2": {
                                    "id": "n2",
                                    "parent": "n1",
                                    "children": [],
                                    "message": {
                                        "id": "m2",
                                        "author": {"role": "assistant"},
                                        "create_time": 1765500005.0,
                                        "metadata": {"model_slug": "o3-pro"},
                                        "content": {"content_type": "text", "parts": ["Reed-Solomon operates over GF(256) with primitive polynomial 0x11D."]},
                                    },
                                },
                            },
                        }
                    ]
                ),
                encoding="utf-8",
            )

            claude_web_json = base / "claude_conversations.json"
            claude_web_json.write_text(
                json.dumps(
                    [
                        {
                            "uuid": "cl-1",
                            "name": "Claude Web Export",
                            "created_at": "2026-12-12T08:00:00Z",
                            "chat_messages": [
                                {"uuid": "cm1", "sender": "human", "text": "Review our bilingual UI layout."},
                                {"uuid": "cm2", "sender": "assistant", "text": "Typography and spacing follow Apple calm standards."},
                            ],
                        }
                    ]
                ),
                encoding="utf-8",
            )

            deepseek_json = base / "deepseek_conversations.json"
            deepseek_json.write_text(
                json.dumps(
                    [
                        {
                            "id": "ds-1",
                            "title": "DeepSeek R1 Math",
                            "inserted_at": "2026-12-14T15:00:00Z",
                            "mapping": {
                                "r0": {
                                    "id": "r0",
                                    "parent": None,
                                    "children": [],
                                    "message": {
                                        "id": "dsm1",
                                        "inserted_at": "2026-12-14T15:00:02Z",
                                        "fragments": [
                                            {"type": "REQUEST", "content": "Prove 4-bucket token conservation."},
                                            {"type": "THINK", "content": "Checking input + output + cache_write + cache_read."},
                                            {"type": "RESPONSE", "content": "Each event partitions tokens into four disjoint buckets."},
                                        ],
                                    },
                                }
                            },
                        }
                    ]
                ),
                encoding="utf-8",
            )

            web_res = collect_web_exports([chatgpt_json, claude_web_json, deepseek_json])
            self.assertTrue(web_res.available)
            self.assertEqual(len(web_res.counted_sessions), 3)

            combined = collect_and_reconcile(
                period="all",
                antigravity_dir=base / "empty_ag",
                claude_dir=base / "empty_cc",
                codex_dir=base / "empty_cx",
                cursor_dir=base / "CursorUser",
                import_json_paths=[chatgpt_json, claude_web_json, deepseek_json],
            )
            self.assertTrue(combined["reconciliation"]["passed"])
            self.assertGreater(combined["totals"]["estimated_tokens"], 0)
            self.assertEqual(combined["totals"]["exact_tokens"], 520)

            # 5. Both card styles render standalone HTML containing scannable QR SVG & repo link
            bg_html, bg_h = build_card_html(demo_rep, style="blackgold", lang="en")
            self.assertEqual(bg_h, 900)
            self.assertIn("github.com/Mukicheung/SymHost", bg_html)
            self.assertIn("<svg", bg_html)

            rc_html, rc_h = build_card_html(demo_rep, style="receipt", lang="zh")
            self.assertEqual(rc_h, 1440)
            self.assertIn("github.com/Mukicheung/SymHost", rc_html)
            self.assertIn("省钱暴击", rc_html)

            # 6. Web POST /api/import-json live merge
            app = LedgerWebApp(
                report_builder=lambda p, demo=False, extra_results=None: collect_and_reconcile(
                    period=p,
                    antigravity_dir=base / "empty_ag",
                    claude_dir=base / "empty_cc",
                    codex_dir=base / "empty_cx",
                    extra_results=extra_results,
                    demo=demo,
                ),
                default_period="all",
            )
            srv = create_http_server("127.0.0.1", 0, app)
            port = srv.server_address[1]
            th = threading.Thread(target=srv.serve_forever, daemon=True)
            th.start()
            try:
                req = urllib.request.Request(
                    f"http://127.0.0.1:{port}/api/import-json",
                    data=chatgpt_json.read_bytes(),
                    headers={"Content-Type": "application/json"},
                    method="POST",
                )
                with urllib.request.urlopen(req, timeout=5) as resp:
                    imp_res = json.loads(resp.read().decode("utf-8"))
                    self.assertTrue(imp_res["ok"])
                    self.assertEqual(imp_res["added_sessions"], 1)

                with urllib.request.urlopen(f"http://127.0.0.1:{port}/api/ledger?period=all", timeout=5) as r_after:
                    after_doc = json.loads(r_after.read().decode("utf-8"))
                    self.assertGreater(after_doc["totals"]["total_tokens"], 0)
                    self.assertIsNotNone(after_doc["web_import_summary"])
            finally:
                srv.shutdown()
                srv.server_close()


if __name__ == "__main__":
    unittest.main()
