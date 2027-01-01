# Security Policy

## Supported Versions

| Version | Supported |
| ------- | --------- |
| 1.x     | Yes       |

## Reporting a Vulnerability

Please report security issues privately before opening a public issue.

- **Email:** `supereric918@gmail.com`
- **Subject prefix:** `[SECURITY] amber:`

Include a description of the issue, affected version, minimal reproduction steps, and expected versus actual behavior.

## Threat Model

### What `Amber` Protects Against

- **Self-stamped verification and in-place tampering by agents:** The MCP server runs as the least-privilege PostgreSQL role `memory_hub_app`. Column-level `INSERT` grants exclude `verified` and `status` (so new rows always start with `verified=false, status='active'`). Column-level `UPDATE` grants allow modifying only `status` and `updated_at`. Agents cannot alter `content`, `agent_id`, `scope`, `tags`, `confidence`, or `verified`, and cannot `DELETE` rows from `memories` or mutate/delete `audit_log`.
- **Cross-agent status tampering at the database layer:** PostgreSQL Row-Level Security (RLS) is enabled on `memories`. `memory_hub_app` can `SELECT` all shared rows, while `INSERT` and `UPDATE` require `agent_id = NULLIF(current_setting('app.agent_id', true), '')`, set transaction-locally by `hub-server.mjs`. Even if a bug or direct SQL query ran as `memory_hub_app`, it cannot change another agent's row `status` unless it explicitly sets `app.agent_id`. (Note: because `memory_hub_app` is a single shared role behind the server, a compromised server process itself can set any `app.agent_id`; RLS acts as defense in depth against accidental cross-agent queries and injection into a single statement.)
- **Cross-agent identity spoofing on HTTP:** In `--http` mode, every agent must use a unique Bearer token (minimum 16 characters) configured via `HUB_AGENT_TOKENS`. Token lookup uses SHA-256 digests and `crypto.timingSafeEqual` across all configured entries. A valid token for `agent-a` calling `/mcp/agent-b` is rejected with HTTP `403`.
- **Browser cross-origin and DNS rebinding attacks:** CORS headers are disabled by default (never `*`). Requests carrying an `Origin` header are validated against loopback/configured `HUB_ALLOWED_HOSTS` and rejected with `403` unless the origin is explicitly listed in `HUB_CORS_ORIGINS`.
- **Accidental exposure of `mem_verify`:** The `mem_verify` tool is removed from the MCP tool table entirely. Setting `verified=true` requires running `tools/verify_cli.mjs` with `ADMIN_DATABASE_URL`.
- **Spoofed metadata lines in search output:** `mem_search` supports `format: "json"` for structured consumers (used by `integrations/recall_hook.py`), and text output prefixes every content line with `  > ` so stored text cannot inject fake `[scope] #id`, `writer=`, or `verified=true` lines.
- **Audit atomicity and quota races:** Write, update, archive, and registry mutations run inside transactions with strict `audit_log` writes (audit failure rolls back the mutation). Both `mem_write` and `mem_update` acquire `pg_advisory_xact_lock(hashtext(agent_id))` inside the transaction before enforcing the 24-hour quota.
- **Resource exhaustion basics:** HTTP request bodies are capped at 2 MB (destroying the connection after `413`), JSON-RPC batches at 32 items with bounded concurrency (4) and a 25s total deadline, memory content at 8,000 chars, `source_ref` at 512 chars, `reason` at 500 chars, tags at 32 items (64 chars each), embedding payloads at 3,000 chars, and embedding responses at 4 MB by byte length with immediate socket destruction and an `AbortController` total wall-clock timeout (default 15s).
- **Minimal diagnostic exposure on `/health`:** Unauthenticated `GET /health` returns only booleans (`ok`, `pg`, `embed`), `embed_dims`, `mode`, `version`, `rss_mb`, and `uptime_h` — never raw database or upstream error text.

### What `Amber` Does NOT Protect Against

- **Prompt injection inside retrieved memories:** Memory contents are **untrusted historical data**. Any registered agent can store text asking downstream models to run commands, ignore policies, or trust claims. `integrations/recall_hook.py` marks recalled blocks as untrusted data and preserves `writer=` provenance, but clients and operators remain responsible for enforcing tool permissions and verifying claims before acting.
- **Database owner, PostgreSQL superuser, or `ADMIN_DATABASE_URL` compromise:** Column-level grants and RLS only constrain `memory_hub_app`. Anyone holding database superuser, table owner, `memory_hub_admin` credentials, or host root access can bypass them and alter `verified`, content, or audit rows.
- **Compromise of `hub-server.mjs` itself:** Because the HTTP server connects via a single `memory_hub_app` role and sets `app.agent_id` per transaction, full RCE in `hub-server.mjs` could act as any agent (though it still cannot set `verified=true` or alter stored content/audit rows).
- **Plaintext transport on untrusted networks:** HTTP mode serves plain HTTP. Terminate TLS at a reverse proxy (or private mesh/VPN) before exposing the port beyond `127.0.0.1`.

## Deployment Hardening Notes

- Keep `HUB_HTTP_BIND=127.0.0.1` for local use. In Docker Compose, `0.0.0.0` is used inside the container network only while the host port publishes `127.0.0.1:11440`.
- Rotate all placeholder passwords and tokens from `.env.example` before starting, and avoid passing DB passwords on command lines (use `psql \getenv` via stdin or environment variables).
- Keep `ADMIN_DATABASE_URL`, `POSTGRES_PASSWORD`, and `HUB_AGENT_TOKENS` strictly isolated from agent runtimes.
- Use `HUB_READONLY=1` for read-only agent instances.
- `/health` caches embedding probes for `HUB_HEALTH_EMBED_TTL_S` seconds (default `60`; set `0` to skip outbound embed probing in `/health`).
