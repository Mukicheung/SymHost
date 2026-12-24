# Contributing to SymHost

Thank you for your interest in contributing to **SymHost** — the local-first AI cockpit, cross-agent memory engine, and token cost ledger.

English | [简体中文](#参与贡献指南)

---

## Core Engineering Principles

SymHost is designed to start in seconds on a clean machine without brittle dependency chains. Please keep these boundaries intact when submitting changes:

1. **Zero Third-Party Package Bloat in Core Pillars**
   - `ai-token-ledger/`, `palimpsest/chat-recall/`, and `ai-town/web-console/` + `fleet/` use **Python 3.9+ standard library only** (zero `pip install` required).
   - `agy-suite/agy-web/` and `ai-town/gateway/` use **Node.js 18+/20+ built-in modules only** (zero `npm install` runtime dependencies).
   - `ai-town/ios/` uses **native SwiftUI & iOS 26 APIs** with zero external CocoaPods or heavy SPM frameworks.
   - *(Exception: the optional full-stack diary archive in `palimpsest/backend` and `palimpsest/frontend` uses FastAPI, Next.js, and PostgreSQL 17.)*
2. **100% Local-First & Privacy-Safe**
   - Never add telemetry, cloud analytics, hardcoded personal hostnames/IPs, or outbound uploads of user transcripts.
   - Redact local filesystem paths by default when rendering shareable ledger cards or receipts.
3. **Loose Coupling**
   - Each of the four directories (`ai-token-ledger`, `palimpsest`, `agy-suite`, `ai-town`) must remain runnable standalone as well as via the top-level `run.py` / `quickstart.sh`.

## Development & Verification Checklist

Before opening a Pull Request, run the relevant verification commands for the module you touched:

- **Token Ledger (`ai-token-ledger/`)**:
  ```bash
  python3 -m unittest discover -s ai-token-ledger/tests -v
  python3 ai-token-ledger/token_ledger.py summary --demo
  ```
  Ensure all 9-dimensional zero-drift reconciliation assertions pass.

- **Cross-Agent Memory (`palimpsest/chat-recall/`)**:
  ```bash
  python3 palimpsest/chat-recall/recall.py stats
  ```
  Verify CJK + English mixed FTS5 queries return zero false positives and preserve clean user/assistant turns without raw tool-call noise.

- **AGY Web 3-Pane Workbench (`agy-suite/agy-web/`)**:
  ```bash
  cd agy-suite/agy-web && node --check server.js
  ```
  When adding or editing CSS themes under `public/themes/`, never apply global `filter: invert()` or hue-rotation filters to media, canvas, or code blocks.

- **SymHost Cockpit (`ai-town/`)**:
  ```bash
  node --check ai-town/gateway/gate.mjs
  # On macOS with Xcode 26+:
  xcodebuild -project ai-town/ios/AITown.xcodeproj -scheme AITown -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
  ```

## Adding Support for a New AI Agent or CLI

Check [AGENTS.md](./AGENTS.md) for step-by-step instructions on adding a new transcript collector to `palimpsest/chat-recall/recall.py` and `ai-token-ledger/collectors/` along with model pricing entries in `ai-token-ledger/config/pricing.json`.

---

## 参与贡献指南

欢迎为 **SymHost** 贡献代码、新客户端采集器、主题配色或文档改进。提交 PR 前请遵循以下核心约定：

- **坚守零依赖红线**：核心模块（`ai-token-ledger`、`palimpsest/chat-recall`、`agy-suite/agy-web`、`ai-town/gateway` 与 `web-console`）仅使用 Python 标准库或 Node.js 原生内置模块，请勿引入第三方 `pip` 或 `npm` 运行时依赖。
- **隐私与脱敏**：严禁硬编码个人机器 IP、密钥或私密路径，不添加任何云端遥测统计。
- **提交前自测**：修改账单模块请跑通 `python3 -m unittest discover -s ai-token-ledger/tests -v` 确保 9 维零差额平账校验通过；修改 iOS 客户端请确认 `xcodebuild` 模拟器无签名编译通过。
