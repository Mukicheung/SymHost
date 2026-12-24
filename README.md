# SymHost

**A local-first personal AI compute system synced across every screen — live agent session handoff across a 3-pane web workbench, multi-host fleet console, native iOS 26 Liquid Glass & Dynamic Island client, and mobile PWA, backed by millisecond local SQLite FTS5 memory.**

[English](./README.md) · [简体中文](./README.zh-CN.md)

![SymHost Live — 3-Pane Web Workbench, Multi-Host Console, and Native iOS 26 Client](./docs/assets/hero-symhost-live.webp)

## Quickstart

Requires Python 3.9+ and Node.js 20+ standard libraries only (zero `pip install` or `npm install` runtime dependencies; all sessions and indices remain 100% on local disk).

```bash
# macOS / Linux / WSL2
git clone https://github.com/Mukicheung/SymHost.git && cd SymHost && ./quickstart.sh
```

```powershell
# Windows PowerShell
git clone https://github.com/Mukicheung/SymHost.git; cd SymHost; powershell -ExecutionPolicy Bypass -File .\quickstart.ps1
```

## Core Architecture

### 1. [`ai-town/`](./ai-town/) · Multi-Host Compute Console & iOS 26 Sync Client (`SymHost Cockpit`)

- **Desktop Multi-Host Console (`:8880`)**: Pure Python stdlib hardware, port, and service telemetry across local or multi-machine / NAS topologies (`ai-town/config/hosts.json`, zero-config localhost probe out of the box).
- **Bidirectional Session & Frame-Accurate Review Gateway (`:8886`)**: Zero-`npm` Node.js gateway bridging live desktop agent streams, frame-accurate local video review, built-in local task queue, and pluggable `:8805` cross-host dispatch protocol ([`ai-town/docs/DISPATCH-HUB-API.md`](./ai-town/docs/DISPATCH-HUB-API.md)).
- **Native SwiftUI iOS 26 Client (`ai-town/ios/`)**: Native Liquid Glass controls, Live Activities, and Dynamic Island action approvals. Supports free personal Apple ID signing on Xcode 26+ with an offline demo mode.

```bash
cd ai-town
./configure.sh --bundle-id com.yourname.symhost -y && ./start.sh
```

![SymHost Cockpit Multi-Host Desktop Console](./docs/assets/preview-ai-town-console-clean.png)

![SymHost Cockpit Native iOS 26 Liquid Glass Client](./docs/assets/preview-ios-clean.png)

### 2. [`agy-suite/`](./agy-suite/) · Desktop & Mobile PWA 3-Pane Workbench (`AGY Web`)

- **3-Pane Concurrency (`:8889`)**: Zero-`npm` Node.js 18+ reverse gateway exposing workspace sessions (left), primary task stream and code diffs (center), and 20+ concurrent subagents (right) in one browser view.
- **Live Themes, Standalone PWA & macOS Localization**: Instant `Alt+Shift+T` switching across Default Light, Obsidian Dark, and Warm Studio themes; passwordless LAN with hardened WAN token auth; full-screen mobile PWA with edge drawers; optional non-invasive macOS Swift menu-bar CDP localizer (`agy-suite/antigravity-zh/`) that preserves `.app` signatures.

```bash
cd agy-suite/agy-web
./setup.sh && node server.js   # Windows: node .\ops.mjs setup --non-interactive && node .\server.js
```

![AGY Web 3-Pane Workbench Themes](./docs/assets/preview-agy-themes-clean.png)

### 3. [`palimpsest/`](./palimpsest/) · Millisecond Cross-Agent Local Memory (`chat-recall`)

- **Noise-Stripped SQLite FTS5 + CJK Bigram Engine**: Single-file Python stdlib engine (`palimpsest/chat-recall/recall.py`) that strips raw tool-call JSON payloads and indexes user prompts and assistant conclusions across Claude Code, OpenAI Codex CLI, and Google Antigravity for sub-10ms local recall.
- **Cross-Session Skill Mount**: Registers directly as a local retrieval skill so new sessions recall historical engineering decisions across tools.

```bash
cd palimpsest/chat-recall
python3 recall.py sync && python3 recall.py search "query"
./install.sh --schedule --install-skill
```

<details>
<summary>Optional: PostgreSQL 17 Citation-Backed Daily AI Engineering Journal</summary>

`palimpsest/` also includes an optional FastAPI + Next.js + PostgreSQL 17 (`pgvector`) archive web app for automated daily engineering logs with paragraph-level transcript citations and lexical fallback. See [`palimpsest/README.md`](./palimpsest/README.md).
</details>

### 4. [`ai-token-ledger/`](./ai-token-ledger/) · Local Compute Throughput Meter

Pure Python 3.9+ stdlib utility that deduplicates local multi-agent transcripts across Input, Output, Cache Write, and Cache Read buckets against official model pricing (`config/pricing.json`) with zero-drift reconciliation across CLI and a local `:8795` trend view:

```bash
python3 ai-token-ledger/token_ledger.py summary --period all
python3 ai-token-ledger/token_ledger.py web --port 8795
```

## Full-Terminal Sync Topology

```mermaid
flowchart TD
    subgraph SURFACES["Synced Client Surfaces"]
        S1["Desktop Browsers (macOS / Windows / Linux)"]
        S2["Native iOS 26 SwiftUI Client (Liquid Glass & Dynamic Island)"]
        S3["Full-Screen Mobile PWA (iOS / Android)"]
    end

    subgraph GATEWAYS["Zero-npm Local Gateways & Control Plane"]
        G1["ai-town/gateway (:8886) · Live Session Sync, Task Queue & Review Bay"]
        G2["ai-town/web-console (:8880) · Multi-Host Fleet Console & :8805 Dispatch Protocol"]
        G3["agy-suite/agy-web (:8889) · 3-Pane Concurrent Workbench & 3 Themes"]
    end

    subgraph RUNTIMES["Local & Multi-Host Agent Runtimes"]
        R1["Google Antigravity"]
        R2["Claude Code CLI"]
        R3["OpenAI Codex CLI"]
    end

    subgraph STORAGE["Zero-pip Shared Local State (Python 3.9+ Stdlib)"]
        D1["palimpsest/chat-recall · SQLite FTS5 + CJK Bigram Shared Memory"]
        D2["ai-token-ledger (:8795) · 4-Bucket Deduplicated Throughput Meter"]
    end

    S1 <--> G3
    S3 <--> G3
    S1 <--> G1
    S1 <--> G2
    S2 <--> G1
    G1 <--> G2
    G3 <--> R1
    G1 <--> R1
    G2 <--> R2
    G2 <--> R3
    R1 --> D1
    R2 --> D1
    R3 --> D1
    D1 -.->|"Cross-Agent Context Recall"| RUNTIMES
    RUNTIMES --> D2
```

## Adapt With Your Own AI (`AGENTS.md`)

Both the repository root and each module ship with an architectural contract in [`AGENTS.md`](./AGENTS.md) covering module boundaries, zero-`.pbxproj` iOS tab customization, CSS theme variables, and collector interfaces. Drop the repository into your own AI coding agent to reshape any surface for your local hardware topology, or pull individual modules standalone via `npx degit Mukicheung/SymHost/<module>`.

## License

Released under the [MIT License](./LICENSE). Contribution guidelines: [`CONTRIBUTING.md`](./CONTRIBUTING.md).
