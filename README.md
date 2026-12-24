<div align="center">

# SymHost

**Audit every token, share millisecond memory across Claude Code / Codex / Antigravity, and steer your local AI agents from anywhere — 100% local, zero dependencies.**

[**English**](./README.md) · [**简体中文**](./README.zh-CN.md) · [**Live Web Playground & 2026 Wrapped Card Studio**](https://mukicheung.github.io/SymHost/)

[![Python Stdlib](https://img.shields.io/badge/Python_3.9+-Zero_pip_/_Stdlib-0B0D12?style=flat-square&labelColor=161B26&color=3B82F6)](./ai-token-ledger/)
[![Node Stdlib](https://img.shields.io/badge/Node_18+-Zero_npm_/_Stdlib-0B0D12?style=flat-square&labelColor=161B26&color=10B981)](./agy-suite/)
[![iOS 26 Liquid Glass](https://img.shields.io/badge/SwiftUI-iOS_26_Liquid_Glass-0B0D12?style=flat-square&labelColor=161B26&color=6366F1)](./ai-town/)
[![Cross Platform](https://img.shields.io/badge/Platform-macOS_·_Windows_·_Linux-0B0D12?style=flat-square&labelColor=161B26&color=64748B)](#3-second-zero-clone-tryout)
[![MIT License](https://img.shields.io/badge/License-MIT-0B0D12?style=flat-square&labelColor=161B26&color=94A3B8)](./LICENSE)

<br />

<img src="./docs/assets/hero-symhost-live.webp" alt="SymHost Live — 24 Concurrent Subagents on Desktop 3-Pane Workbench & iOS 26 Liquid Glass Dynamic Island Approval" width="100%" />

</div>

---

## 3-Second Zero-Clone Tryout

Audit your local AI token footprint and generate your **2026 Compute Wrapped Card & Cyber Thermal Receipt** in one command — no `git clone`, no `pip install`, no API keys, and zero outbound uploads:

```bash
curl -fsSL https://raw.githubusercontent.com/Mukicheung/SymHost/main/run.py | python3 -
```

- **On mobile or away from your dev machine?** Open the zero-install **[Live Web Playground & 2026 Wrapped Card Studio](https://mukicheung.github.io/SymHost/)** to benchmark your compute tier in 15 seconds, drop in exported ChatGPT / Claude JSON archives locally in-browser, and test-drive the interactive **iOS 26 Liquid Glass & Dynamic Island Simulator**.
- **Ready for the full local cockpit?** Clone the suite and launch the interactive setup wizard (includes a built-in `--demo` dataset even on a brand-new machine):

```bash
# macOS / Linux / WSL2
git clone https://github.com/Mukicheung/SymHost.git && cd SymHost
./quickstart.sh
```

```powershell
# Windows PowerShell
git clone https://github.com/Mukicheung/SymHost.git; cd SymHost
powershell -ExecutionPolicy Bypass -File .\quickstart.ps1
```

---

## Why SymHost?

Serious builders now run **Claude Code**, **OpenAI Codex CLI**, **Google Antigravity**, and **Cursor** side by side. Yet day-to-day agent workflows still break across four fault lines:

- **Blind compute spend** — You pay $20 to $400/month across subscriptions and API keys without knowing your true pay-as-you-go API equivalent value, cache hit efficiency, or subscription payback multiplier.
- **Siloed agent amnesia** — An architectural breakthrough solved in Claude Code three weeks ago is invisible to Codex CLI or Antigravity today, buried inside gigabytes of noisy tool-call JSONL logs.
- **Tethered to the desk** — Long-running multi-agent builds stall on a single terminal confirmation while you step outside, forcing clumsy workarounds inside third-party chat bots.
- **Dependency rot** — Most self-hosted AI dashboards demand Docker containers, vector databases, and hundreds of fragile `node_modules` packages before showing a single screen.

**SymHost** solves all four with four loosely coupled, **stdlib-first** local pillars. Run just one script, or link the entire stack on your own hardware.

---

## Four Modular Pillars

### 1. Token Ledger & 2026 Wrapped Card (`ai-token-ledger/`)

**9-dimensional zero-drift token accounting, subscription ROI calculator, and retina shareable cards.**

<img src="./docs/assets/module-ledger-receipt.webp" alt="Token Ledger 100B+ Growth Curve & Subscription ROI Cyber Thermal Receipt" width="100%" />

- **Multi-Source Local Deduplication**: Scans local transcripts across **Claude Code**, **OpenAI Codex CLI**, **Google Antigravity**, and **Cursor**, plus optional **ChatGPT / Claude web JSON exports** and multi-host SSH fleets.
- **9D Zero-Drift Reconciliation**: Audits Input, Output, Cache Write, and Cache Read buckets against official per-model API pricing (`config/pricing.json`) with mathematical zero-cent discrepancy across daily, vendor, and model dimensions.
- **Subscription ROI & Wrapped Studio**: Benchmarks flat-rate plans (Max 20x / AI Ultra / Pro) against equivalent API spend, and exports **Black-Gold 2026 Wrapped Cards** or **Cyber Thermal Receipts** (with automatic local path redaction).
- **Zero `pip install`**: Pure Python 3.9+ standard library on macOS, Windows, and Linux.

```bash
cd ai-token-ledger
python3 token_ledger.py summary --period all          # Terminal audit (append --demo on clean machines)
python3 token_ledger.py web --port 8795               # Launch interactive daylight growth dashboard
python3 token_ledger.py card --period ytd --out wrapped-2026.png
```

---

### 2. Millisecond Cross-Agent Memory & Soul Mirror (`palimpsest/chat-recall/`)

**Single-file SQLite FTS5 memory engine that condenses 158,000+ raw turns into 218 MB on local NVMe.**

<img src="./docs/assets/module-memory-nvme.webp" alt="Palimpsest Chat-Recall — 98.5% Noise Compression into Local NVMe SQLite FTS5" width="100%" />

- **98.5% Context Noise Stripping**: Automatically strips verbose `tool_use` payloads, file dumps, and system wrappers — indexing only your authentic prompts and core assistant conclusions.
- **Millisecond CJK + English Hybrid FTS5**: Combines SQLite `unicode61` FTS5 with CJK Bigram indexing and exact substring verification for instant, zero-false-positive recall across English, Chinese, Japanese, and code identifiers.
- **Zero-Token Soul Mirror (`wrapped`)**: Run `recall.py wrapped` to compute your annual late-night coding rhythm, agent collaboration persona, and high-frequency engineering vocabulary locally with **0 LLM tokens spent**.
- **Plug-and-Play Agent Skill**: Mounts directly into Claude Code and Antigravity so every new session proactively recalls prior architectural decisions.

```bash
cd palimpsest/chat-recall
python3 recall.py sync                                # Incremental multi-agent transcript indexing
python3 recall.py search "cursor pagination cache"    # Sub-10ms cross-agent exact recall
python3 recall.py wrapped                             # Generate 0-token 2026 Soul Mirror persona report
./install.sh --schedule --install-skill --enable-proactive
```

<details>
<summary><strong>Optional Advanced Deployment: Full Citation-Backed AI Diary Web Platform (PostgreSQL 17)</strong></summary>

<br />

Over 95% of users only need the zero-dependency `palimpsest/chat-recall/` engine above. If you also want an automated daily first-person engineering journal with paragraph-level transcript citations and semantic vector retrieval, `palimpsest/` includes a full-stack **FastAPI + Next.js + PostgreSQL 17 (`pgvector`)** archive platform with lexical fallback. See [`palimpsest/README.md`](./palimpsest/README.md) for deployment instructions.

</details>

---

### 3. AGY Web 3-Pane Workbench (`agy-suite/`)

**Zero-npm 3-pane browser workbench, instant studio themes, and full-screen mobile PWA.**

<img src="./docs/assets/preview-agy-themes-clean.png" alt="AGY Web 3-Pane Workbench — Default Daylight, Obsidian Dark, and Warm Studio Themes with 24 Concurrent Subagents" width="100%" />

- **Full 3-Pane Concurrency in Any Browser**: Exposes workspace session switching (left), primary agent stream (center), and live subagent swarm + code review/terminal panels (right) over a zero-dependency Node.js 18+ reverse gateway (`:8889`).
- **Three Precision Themes**: Switch live via `Alt+Shift+T` between **Default Daylight**, **Obsidian Dark**, and **Warm Studio** — engineered via clean CSS semantic variables without destructive canvas or media inversion filters.
- **LAN Zero-Friction, WAN Hardened**: Seamless local loopback/LAN access paired with automatic brute-force rate limiting and high-entropy token authentication when exposed over tunnels.
- **Standalone Mobile PWA & macOS Non-Invasive Localization**: Install as a frameless full-screen PWA on Android/iOS with edge-swipe drawer gestures; includes an optional Swift menu-bar CDP UI localizer (`antigravity-zh/`) for macOS that preserves official `.app` code signatures and auto-updates.

```bash
cd agy-suite/agy-web
./setup.sh            # Windows: node ops.mjs init
node server.js        # Serves at http://127.0.0.1:8889
```

---

### 4. SymHost Cockpit (`ai-town/`)

**Native SwiftUI iOS 26 Liquid Glass handheld cockpit, Dynamic Island approvals, and multi-host fleet console.**

*(Note: Housed in the `ai-town/` directory for backward script compatibility, **SymHost Cockpit** is a native infrastructure & agent control cockpit — completely unrelated to pixel-art simulation games.)*

- **True Native iOS 26 Liquid Glass & Dynamic Island**: Built with SwiftUI for iOS 26+, featuring translucent Liquid Glass model/depth sliders, Live Activities, and **Dynamic Island interactive action approvals** so you can authorize or defer critical agent tasks with one thumb while away from your desk.
- **Multi-Host Fleet & Frame-Accurate Review (`:8880` / `:8886`)**: Zero-pip Python desktop daylight console + zero-npm Node.js 20+ sync gateway monitoring CPU/GPU/VRAM and token throughput across Mac, Linux, Windows, and NAS nodes, complete with a frame-accurate local video review bay.
- **No Mac or Xcode? Try It Live in Browser**: Windows/Linux builders — or anyone wanting an instant preview — can test the interactive **iOS 26 Liquid Glass & Dynamic Island Simulator** right inside the **[SymHost Web Playground](https://mukicheung.github.io/SymHost/)**. On macOS + Xcode 26+, deploy to your iPhone using a free personal Apple ID (`./configure.sh --bundle-id com.yourname.symhost -y && ./start.sh`).

---

## AI-Native Remix (`AGENTS.md`)

**SymHost is built to be reshaped by your own AI coding agents in minutes.**

<img src="./docs/assets/agents-drag-remix.webp" alt="Drag SymHost into your AI coding agent to remix themes and custom domain workflows" width="100%" />

Both the root repository and every module ship with a strict architectural contract in **[`AGENTS.md`](./AGENTS.md)**. Drag the folder into **Claude Code**, **Antigravity**, **Codex**, or **Cursor** and paste a single prompt to turn SymHost into your bespoke vertical cockpit:

1. **Swap the iOS Center Tab in 3 Steps**: Replace the default studio review tab in `AITownApp.swift` with an ArXiv paper triage reader, live portfolio monitor, or CI release deck — `PBXFileSystemSynchronizedRootGroup` picks up new Swift views automatically without touching `.pbxproj` files.
2. **Author Custom Workbench Themes**: Clone `obsidian-dark.css`, tune semantic tokens, and register the key in `VALID_THEMES` to wire up keyboard shortcuts and mobile drawers instantaneously.
3. **Plug In New Agent Logs**: Add a 40-line collector in `ai-token-ledger/collectors/` and `palimpsest/chat-recall/` while keeping 9D zero-drift unit tests green.

> **Copy-Paste Remix Prompt Example:**
> *"Read `AGENTS.md` at the repo root first. Replace the middle tab of the SymHost Cockpit iOS app (`ai-town/ios`) with a daily GitHub Trending & ArXiv digest board backed by a lightweight endpoint in `gateway/gate.mjs`, allow sending any paper directly to Tab 1 for deep agent breakdown, and verify with `xcodebuild`."*

---

## Selective Standalone Usage

You never have to run all four pillars. Pull a single directory with `npx degit` or grab pre-split archives from [GitHub Releases](https://github.com/Mukicheung/SymHost/releases/latest):

```bash
npx degit Mukicheung/SymHost/ai-token-ledger my-token-ledger
npx degit Mukicheung/SymHost/palimpsest/chat-recall my-agent-memory
```

- [`ai-token-ledger/`](./ai-token-ledger/) — Cross-vendor 9D token cost ledger, ROI calculator & 2026 Wrapped Card generator
- [`palimpsest/chat-recall/`](./palimpsest/chat-recall/) — Zero-dependency SQLite FTS5 cross-agent memory & 0-token Soul Mirror
- [`agy-suite/`](./agy-suite/) — Zero-npm 3-pane browser workbench, 3 studio themes, mobile PWA & macOS CDP localizer
- [`ai-town/`](./ai-town/) — SymHost Cockpit: native SwiftUI iOS 26 Liquid Glass client, Dynamic Island gateway & fleet console

<details>
<summary><strong>System Architecture & Local Port Topology (Click to expand)</strong></summary>

<br />

```mermaid
flowchart TD
    subgraph AGENTS["Local AI Engines (Swap or Run Concurrently)"]
        A1["Claude Code CLI"]
        A2["OpenAI Codex CLI / Cursor"]
        A3["Google Antigravity"]
    end

    subgraph DATA["Zero-Dependency Memory & Cost Audit Layer (Python 3.9+ Stdlib)"]
        M1["palimpsest/chat-recall · Noise-Stripped SQLite FTS5 + Soul Mirror"]
        T1["ai-token-ledger (:8795) · 9D Zero-Drift Ledger & Wrapped Card Studio"]
    end

    subgraph GATE["Zero-npm Local Gateway Layer (Node.js Built-ins)"]
        G1["agy-suite/agy-web (:8889) · 3-Pane Web Workbench & 3 Themes"]
        G2["SymHost Cockpit Gateway (:8886) + Fleet Console (:8880)"]
    end

    subgraph CLIENTS["Everywhere Surfaces"]
        C1["macOS / Windows / Linux Desktop Browsers"]
        C2["Native iOS 26 SwiftUI App (Liquid Glass + Dynamic Island)"]
        C3["Standalone Full-Screen Mobile PWA (iOS / Android)"]
    end

    AGENTS --> M1
    AGENTS --> T1
    M1 -.->|"Proactive Cross-Session Recall"| AGENTS
    AGENTS <--> G1
    AGENTS <--> G2
    T1 --> G2
    G1 <--> C1
    G1 <--> C3
    G2 <--> C2
    G2 <--> C1
```

</details>

---

## Community, Privacy & License

- **100% Local Data Sovereignty**: All transcripts, SQLite FTS5 indices, and token ledgers stay on your disk. Shareable cards redact filesystem paths automatically.
- **Contributing & Governance**: See [`CONTRIBUTING.md`](./CONTRIBUTING.md) and [`CODE_OF_CONDUCT.md`](./CODE_OF_CONDUCT.md). PRs adding new local agent collectors or Wrapped themes are warmly welcome.
- **License**: Released under the [MIT License](./LICENSE).

---

## Star History

<div align="center">

[![Star History Chart](https://api.star-history.com/svg?repos=Mukicheung/SymHost&type=Date)](https://star-history.com/#Mukicheung/SymHost&Date)

<br />

If **SymHost** helps you audit your AI compute ROI, recall a lost breakthrough across agents, or approve a build from your pocket, consider leaving a **Star** so more local-first builders can find it.

</div>
