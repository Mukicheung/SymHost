# Security & Privacy Model

## 1. Loopback-First Network Boundary

All services bind exclusively to `127.0.0.1` by default:
- PostgreSQL 17: `127.0.0.1:55432`
- FastAPI Backend: `127.0.0.1:8765`
- Next.js Frontend: `127.0.0.1:3000`

If you expose the frontend over HTTPS via a reverse proxy or tunnel, keep PostgreSQL and FastAPI loopback-only and add your HTTPS origin to `PALIMPSEST_ALLOWED_ORIGINS`.

## 2. Session Authentication & Offline Cache Isolation

- The local passphrase is generated with `0600` permissions at `data/secrets/session_token`.
- The Next.js route proxy (`/api/palimpsest/*`) never injects a static service token on behalf of unauthenticated clients.
- Login exchanges the passphrase for a random `HttpOnly`, `SameSite=Strict` cookie (`Secure` on HTTPS); only the SHA-256 digest of the session cookie is stored in PostgreSQL with a 30-day expiry and rate-limited login attempts.
- Browser offline caching is strictly opt-in, namespaced by the active session hash, and wiped together with Service Worker caches upon logout (`Clear-Site-Data: "cache", "storage"`).

## 3. Untrusted Transcript Ingestion & Redaction

- Source discovery excludes paths matching `auth`, `credential`, `secret`, `token`, `.lark-cli`, `node_modules`, and `.git`.
- Raw transcripts are treated as untrusted data. System prompt wrappers, hook payloads, subagent task briefs, and tool outputs are stripped or excluded from human diary evidence.
- Before any evidence leaves the database toward a diary writer provider, `palimpsest.diary.redaction` scrubs API keys (`sk-*`), Bearer tokens, Cookie headers, phone numbers, email addresses, street addresses, and local `$HOME` user paths.

## 4. No-Tools Writer Isolation & Hard Budgets

- External model providers are disabled by default (`PALIMPSEST_MODEL_PROVIDER_ENABLED=false`).
- Both `GeminiCliWriter` and `ClaudeCliWriter` run without tool execution permissions inside empty temporary directories, preventing prompt-injection payloads inside historical transcripts from reading files, invoking shell commands, or mutating the archive.
- Every prose paragraph must cite `evidence_ids` from the exact same-day payload sent in that request. Uncited or out-of-day claims are rejected before database commit.
- Persistent reservations enforce per-request (`48 KB`), daily, and monthly byte/call ceilings across restarts.
