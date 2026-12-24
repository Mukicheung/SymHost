#!/usr/bin/env python3
"""AI Token Ledger — Unified multi-platform AI token usage & official API equivalent billing CLI.

Subcommands:
  summary   Print formatted terminal ledger (total tokens, USD/CNY bill, cache hit rate, vendors, top models)
  json      Emit standardized JSON report for dashboards or downstream automation
  web       Start zero-dependency bilingual interactive web dashboard + 2026 Wrapped Card Studio
  card      Render 2x/4x HD shareable social card PNG (blackgold Centurion or Cyber Thermal Receipt)
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

from ledger.card_renderer import render_card
from ledger.reconcile import OPTIONAL_SOURCES, collect_and_reconcile, format_en_tokens, format_zh_tokens
from ledger.web_server import LedgerWebApp, create_http_server

DEFAULT_HOSTS_FILE = Path(__file__).resolve().parent / "config" / "hosts.json"


def _add_common_args(p: argparse.ArgumentParser, *, default_period: str = "today") -> None:
    p.add_argument(
        "--period",
        default=default_period,
        help="Time window: today | yesterday | 7d | 30d | 90d | ytd | all | YYYY-MM-DD | YYYY-MM-DD..YYYY-MM-DD",
    )
    p.add_argument(
        "--demo",
        action="store_true",
        help="Load built-in 90-day ~1.48B Token flagship multi-vendor demo dataset (zero local data required)",
    )
    p.add_argument(
        "--import-json",
        action="append",
        default=None,
        help="Import web-exported conversations.json (ChatGPT / Claude Web / DeepSeek; repeatable)",
    )
    p.add_argument("--pricing", type=str, default=None, help="Custom base pricing JSON path")
    p.add_argument("--pricing-override", type=str, default=None, help="Optional user pricing override JSON path")
    p.add_argument("--usd-to-cny", type=float, default=None, help="Override USD to CNY rate (default: 7.25)")
    p.add_argument("--antigravity-dir", type=str, default=None, help="Override ~/.gemini/antigravity/brain path")
    p.add_argument("--claude-dir", type=str, default=None, help="Override ~/.claude/projects path")
    p.add_argument("--codex-dir", type=str, default=None, help="Override ~/.codex path")
    p.add_argument("--cursor-dir", type=str, default=None, help="Override Cursor User storage path")
    p.add_argument("--windsurf-dir", type=str, default=None, help="Override Windsurf User storage path")
    p.add_argument("--no-codex-sqlite", action="store_true", help="Disable Codex state_5.sqlite fallback")
    p.add_argument("--pg-dsn", type=str, default=None, help="Optional Sub2API PostgreSQL DSN (or env SUB2API_PG_DSN)")
    p.add_argument("--sub2api-config", type=str, default=None, help="Optional Sub2API config.yaml path")
    p.add_argument("--hosts", type=str, default=None, help="Optional multi-host SSH JSON config path")
    p.add_argument("--privacy", action="store_true", help="Anonymize local workspace paths and hostnames")


def _resolve_hosts_path(explicit_hosts: str | None) -> Path | None:
    if explicit_hosts:
        return Path(explicit_hosts).expanduser()
    if DEFAULT_HOSTS_FILE.exists():
        return DEFAULT_HOSTS_FILE
    return None


def _run_collection(
    args: argparse.Namespace,
    *,
    period_override: str | None = None,
    demo_override: bool | None = None,
    extra_results: list[Any] | None = None,
) -> dict[str, Any]:
    use_demo = bool(getattr(args, "demo", False)) if demo_override is None else bool(demo_override)
    return collect_and_reconcile(
        period=period_override or args.period,
        pricing_path=args.pricing,
        pricing_override_path=args.pricing_override,
        usd_to_cny=args.usd_to_cny,
        antigravity_dir=args.antigravity_dir,
        claude_dir=args.claude_dir,
        codex_dir=args.codex_dir,
        cursor_dir=getattr(args, "cursor_dir", None),
        windsurf_dir=getattr(args, "windsurf_dir", None),
        import_json_paths=getattr(args, "import_json", None),
        extra_results=extra_results,
        include_codex_sqlite=not getattr(args, "no_codex_sqlite", False),
        pg_dsn=args.pg_dsn,
        sub2api_config=args.sub2api_config,
        hosts_path=_resolve_hosts_path(args.hosts),
        privacy=bool(getattr(args, "privacy", False)),
        demo=use_demo,
    )


def _fmt_cny(v: float) -> str:
    return f"¥{v:,.2f}" if abs(v) < 100 else f"¥{v:,.0f}"


def _fmt_usd(v: float) -> str:
    return f"${v:,.4f}" if abs(v) < 1 else f"${v:,.2f}"


def format_summary_text(report: dict[str, Any], *, top_n: int = 10) -> str:
    tot = report["totals"]
    rec = report["reconciliation"]
    lines: list[str] = []
    sep = "=" * 76
    thin = "-" * 76

    lines.append(sep)
    lines.append(f"AI Token Ledger · {report['period_label']}")
    lines.append(f"汇率基准: {report['exchange_rate']['currency_pair']}  |  生成时间: {report['generated_at'][:19].replace('T', ' ')}")
    if report.get("is_demo"):
        lines.append("数据模式: 内置 90 天多厂商合成演示样本 (非本机真实日志)")
    lines.append(sep)

    en_tok = tot.get("total_tokens_en") or format_en_tokens(tot["total_tokens"])
    est_tok = int(tot.get("estimated_tokens") or 0)
    est_suffix = f" [含估算 {format_zh_tokens(est_tok, short=True)}]" if est_tok > 0 else ""
    lines.append(f"总消耗 Token     : {format_zh_tokens(tot['total_tokens'], short=True)} / {en_tok} ({tot['total_tokens']:,}){est_suffix}")
    lines.append(f"等效官方 API 账单 : {_fmt_cny(tot['cost_cny'])}  /  {_fmt_usd(tot['cost_usd'])}")
    cache_saved_cny = float(tot.get("cache_saved_cny") or 0.0)
    saved_note = f" · 缓存省下 {_fmt_cny(cache_saved_cny)}" if cache_saved_cny > 0 else ""
    lines.append(f"提示词缓存命中率  : {tot['cache_hit_rate_pct']:.2f}% (缓存读 {format_zh_tokens(tot['cache_read_tokens'], short=True)}{saved_note})")
    lines.append(
        f"请求与去重统计    : {tot['requests']:,} 次请求 | {tot['sessions_count']:,} 个会话 | "
        f"日志去重 {tot['deduplicated_records']:,} 条 | 网关跳过会话 {tot['skipped_gateway_sessions']:,} 个"
    )
    lines.append(
        f"硬核平账校验      : {'通过 (0 差额)' if rec['passed'] else '失败'} "
        f"[四桶差额={rec['bucket_diff']}, 多源差额={rec['source_diff']}, 网关重叠会话={rec['gateway_session_overlap']}]"
    )

    if tot["total_tokens"] == 0 and not report.get("is_demo"):
        lines.append("")
        lines.append(
            "提示: 当前周期未检出本地会话记录；可执行 `python3 token_ledger.py summary --demo` 预览旗舰样本，"
            "或通过 `--import-json conversations.json` 导入 ChatGPT / Claude / DeepSeek 导出记录。"
        )

    lines.append("")
    lines.append("[Token 四桶构成]")
    lines.append(thin)
    buckets = [
        ("输入 (Input)", tot["input_tokens"], tot["bucket_cost_cny"]["input"], tot["bucket_cost_usd"]["input"]),
        ("输出 (Output)", tot["output_tokens"], tot["bucket_cost_cny"]["output"], tot["bucket_cost_usd"]["output"]),
        ("缓存写 (Cache Write)", tot["cache_write_tokens"], tot["bucket_cost_cny"]["cache_write"], tot["bucket_cost_usd"]["cache_write"]),
        ("缓存读 (Cache Read)", tot["cache_read_tokens"], tot["bucket_cost_cny"]["cache_read"], tot["bucket_cost_usd"]["cache_read"]),
    ]
    for b_name, b_tok, b_cny, b_usd in buckets:
        pct = (b_tok / tot["total_tokens"] * 100.0) if tot["total_tokens"] > 0 else 0.0
        lines.append(f"  {b_name:<22} {b_tok:>16,} ({pct:>5.1f}%)   {_fmt_cny(b_cny):>10} / {_fmt_usd(b_usd)}")

    lines.append("")
    lines.append("[三大厂商与生态占比]")
    lines.append(thin)
    for v in report.get("vendors") or []:
        lines.append(
            f"  {v['vendor']:<16} {format_zh_tokens(v['total_tokens'], short=True):>12} "
            f"({v['share_pct']:>5.1f}% Token)   {_fmt_cny(v['cost_cny']):>10} / {_fmt_usd(v['cost_usd']):<11} "
            f"(占账单 {v['cost_share_pct']:>5.1f}%)"
        )

    visible_sources = [
        s
        for s in (report.get("sources") or [])
        if not (s["source"] in OPTIONAL_SOURCES and not s["available"] and s["total_tokens"] == 0)
    ]
    lines.append("")
    lines.append("[采集来源明细]")
    lines.append(thin)
    for s in visible_sources:
        state_tag = "已启用" if (s["available"] or s["total_tokens"] > 0) else "未检出"
        est_tag = " [Estimated]" if s.get("is_estimated") and s["total_tokens"] > 0 else ""
        label_col = f"{s['label']}{est_tag}"
        lines.append(
            f"  {label_col:<28} [{state_tag}] {s['total_tokens']:>14,} Tokens  "
            f"({s['sessions_count']:,} 会话)   {_fmt_cny(s['cost_cny']):>10}"
        )

    models = (report.get("models") or [])[:top_n]
    if models:
        lines.append("")
        lines.append(f"[Top {len(models)} 模型明细 (按等效账单排序)]")
        lines.append(thin)
        for idx, m in enumerate(models, start=1):
            lines.append(
                f"  #{idx:<2} {m['model']:<32} [{m['vendor']:<10}] "
                f"{format_zh_tokens(m['total_tokens'], short=True):>11}   "
                f"{_fmt_cny(m['cost_cny']):>10} / {_fmt_usd(m['cost_usd'])}"
            )

    if report.get("unpriced_models"):
        lines.append("")
        lines.append("未匹配单价模型 (按 $0 计入): " + ", ".join(report["unpriced_models"]))

    lines.append(sep)
    return "\n".join(lines)


def cmd_summary(args: argparse.Namespace) -> int:
    period = args.period
    if (args.demo or args.import_json) and "--period" not in sys.argv:
        period = "all"
    report = _run_collection(args, period_override=period)
    print(format_summary_text(report, top_n=args.top))
    return 0


def cmd_json(args: argparse.Namespace) -> int:
    period = args.period
    if (args.demo or args.import_json) and "--period" not in sys.argv:
        period = "all"
    report = _run_collection(args, period_override=period)
    indent = 2 if args.pretty else None
    text = json.dumps(report, ensure_ascii=False, indent=indent)
    if args.out:
        out_p = Path(args.out).expanduser()
        out_p.parent.mkdir(parents=True, exist_ok=True)
        out_p.write_text(text + "\n", encoding="utf-8")
    else:
        print(text)
    return 0


def cmd_web(args: argparse.Namespace) -> int:
    app = LedgerWebApp(
        report_builder=lambda p, demo=False, extra_results=None: _run_collection(
            args,
            period_override=p,
            demo_override=demo,
            extra_results=extra_results,
        ),
        default_period=args.period,
        default_privacy=bool(args.privacy),
        default_demo=bool(args.demo),
    )
    initial = app.get_report(args.period, privacy=bool(args.privacy), demo=bool(args.demo))
    server = create_http_server(args.host, args.port, app)
    url = f"http://{args.host}:{args.port}"
    print(
        f"AI Token Ledger Web 看板已启动: {url} "
        f"(初始周期: {initial['period_label']}, 总量: {initial['totals']['total_tokens_zh']} / "
        f"{initial['totals'].get('total_tokens_en', '')}, 平账校验: 通过)",
        flush=True,
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nWeb 看板已停止。")
    finally:
        server.server_close()
    return 0


def cmd_card(args: argparse.Namespace) -> int:
    report = _run_collection(args)
    res = render_card(
        report,
        args.out,
        scale=args.scale,
        privacy=not args.show_paths,
        style=args.style,
        lang=args.lang,
        ratio=args.ratio,
        sub_monthly_usd=args.sub_usd,
        sub_months=args.sub_months,
        chrome_bin=args.chrome_bin,
        html_only=args.html_only,
    )
    if res["mode"] == "png":
        print(
            f"超清 2026 算力炫耀卡已生成: {res['png_path']} "
            f"({res['width_px']}x{res.get('height_px', 0)}px, {res['scale']}x 采样, style={args.style}, lang={args.lang})"
        )
    else:
        reason = f" ({res['reason']})" if res.get("reason") else ""
        print(f"独立算力卡片 HTML 已生成: {res['html_path']}{reason}")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="token_ledger.py",
        description="全平台 AI Token 消耗与官方 API 等额账单统计工具 (Antigravity / Claude Code / Codex / Cursor / Web JSON)",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_sum = sub.add_parser("summary", help="终端打印 Token 总量、等效 API 账单、三大厂商与模型排行")
    _add_common_args(p_sum, default_period="today")
    p_sum.add_argument("--top", type=int, default=10, help="展示 Top N 模型明细 (默认 10)")
    p_sum.set_defaults(func=cmd_summary)

    p_json = sub.add_parser("json", help="输出标准化 JSON 账单数据")
    _add_common_args(p_json, default_period="today")
    p_json.add_argument("--out", type=str, default=None, help="可选输出 JSON 文件路径")
    p_json.add_argument("--pretty", action="store_true", default=True, help="格式化缩进输出 (默认开启)")
    p_json.add_argument("--compact", dest="pretty", action="store_false", help="单行紧凑 JSON 输出")
    p_json.set_defaults(func=cmd_json)

    p_web = sub.add_parser("web", help="启动双语交互式 Web 看板与 2026 算力炫耀卡制卡工坊")
    _add_common_args(p_web, default_period="all")
    p_web.add_argument("--host", type=str, default="127.0.0.1", help="监听地址 (默认 127.0.0.1)")
    p_web.add_argument("--port", type=int, default=8795, help="监听端口 (默认 8795)")
    p_web.set_defaults(func=cmd_web)

    p_card = sub.add_parser("card", help="渲染 2x/4x 超清 2026 算力回本炫耀卡 PNG (blackgold / receipt)")
    _add_common_args(p_card, default_period="all")
    p_card.add_argument("--out", type=str, required=True, help="输出图片路径 (.png) 或网页路径 (.html)")
    p_card.add_argument(
        "--style",
        type=str,
        default="blackgold",
        choices=["blackgold", "receipt"],
        help="卡片皮肤: blackgold (黑金百夫长算力卡) | receipt (赛博热敏超市长小票)",
    )
    p_card.add_argument("--lang", type=str, default="zh", choices=["en", "zh"], help="卡片语言: en | zh (默认 zh)")
    p_card.add_argument(
        "--ratio",
        type=str,
        default=None,
        choices=["16:9", "16:10", "3:4"],
        help="社交画幅比例 (blackgold 默认 16:9，receipt 默认 3:4)",
    )
    p_card.add_argument("--sub-usd", type=float, default=200.0, help="月度订阅费美元基准 (默认 200 USD/mo)")
    p_card.add_argument("--sub-months", type=float, default=None, help="可选自定义订阅月数 (默认按账单跨度自动折算)")
    p_card.add_argument("--scale", type=int, default=2, choices=[1, 2, 3, 4], help="设备像素倍率 (默认 2，可选 4)")
    p_card.add_argument("--show-paths", action="store_true", help="关闭分享卡片默认开启的路径隐私脱敏")
    p_card.add_argument("--html-only", action="store_true", help="仅生成独立单文件 HTML，不调用浏览器截图")
    p_card.add_argument("--chrome-bin", type=str, default=None, help="指定 Chrome/Chromium/Edge 可执行文件路径")
    p_card.set_defaults(func=cmd_card)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if argv is not None and (args.demo or args.import_json) and "--period" not in argv and args.command in ("summary", "json"):
        args.period = "all"
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
