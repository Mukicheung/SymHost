# Architecture Decision Records (ADRs)

## ADR-001 Dedicated Local PostgreSQL Instance

Decision: Run a dedicated PostgreSQL 17 cluster under `$PALIMPSEST_HOME/data/postgres` on loopback port `55432` with `LC_ALL=C`.

Rationale: Isolates personal archive storage, backups, and `pgvector` extensions from system-wide or unrelated development databases.

## ADR-002 Immutable Raw Snapshots Separate From Normalized Messages

Decision: Snapshot source JSONL files into `data/raw_archive` with SHA-256 digests and store normalized `messages` separately.

Rationale: Adapter and authorship rules evolve over time; keeping raw byte offsets and hashes immutable allows non-destructive provenance repair without altering historical evidence.

## ADR-003 External Prose Models Disabled By Default & Strictly No-Tools

Decision: Keep `PALIMPSEST_MODEL_PROVIDER_ENABLED=false` by default, and enforce zero-tool CLI sandboxes plus hard byte budgets whenever Gemini CLI or Claude CLI diary writing is enabled.

Rationale: Transcript archives contain untrusted text and sensitive context. Deterministic daily logs and extractive previews guarantee 100% offline usability, while bounded, redacted, tool-free writer calls eliminate prompt-injection tool execution risk.

## ADR-004 Same-Origin Cookie Session Over Client Token Storage

Decision: Authenticate browsers via an `HttpOnly`, `SameSite=Strict` session cookie mediated by Next.js same-origin proxy routes rather than storing API tokens in browser `localStorage`.

Rationale: Protects the local session token from XSS exposure and enables deterministic cache revocation on logout.

## ADR-005 Structural Authorship Over Transport Role

Decision: Classify agent task briefs, `isMeta` injections, subagent sidechains, and bridge wrappers as non-human even when recorded under `role="user"`.

Rationale: Modern coding agents multiplex orchestration prompts and tool results over `user` turns; filtering by structural identity prevents automated prompts from polluting personal diary grounding.

## ADR-006 Dual-Engine Recall (`chat-recall` SQLite FTS5 + Palimpsest PostgreSQL)

Decision: Pair a zero-dependency single-file SQLite FTS5 + CJK Bigram CLI (`chat-recall/recall.py`) alongside the full PostgreSQL + `pgvector` platform.

Rationale: Developers and AI agents frequently need sub-15ms keyword recall across live local transcripts without running a database server, while still benefiting from seamless incremental sync when the full Palimpsest archive is deployed.
