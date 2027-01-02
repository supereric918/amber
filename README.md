<div align="center">

**English** &nbsp;|&nbsp; **[👉 简体中文文档 (Chinese)](README.zh-CN.md)**

# Amber

**Preserve your agents' memory like amber—shared, verifiable, and built to last.**

*A multi-agent shared memory & registry MCP server backed by PostgreSQL 17, `pgvector`, and `pg_trgm`: DB-enforced tamper resistance, append-only version chains, bilingual RRF hybrid search, and a pre-prompt recall hook.*

[![CI](https://github.com/supereric918/amber/actions/workflows/ci.yml/badge.svg)](https://github.com/supereric918/amber/actions/workflows/ci.yml)
[![PostgreSQL 17 + pgvector](https://img.shields.io/badge/PostgreSQL-17%20%2B%20pgvector-336791?logo=postgresql&logoColor=white)](db/init.sql)
[![License: AGPL-3.0 + Commercial](https://img.shields.io/badge/license-AGPL--3.0%20%2B%20Commercial-0ea5e9)](COMMERCIAL-LICENSE.md)
[![Tests: 62 + 11](https://img.shields.io/badge/tests-62%20core%20%2B%2011%20hook-22c55e)](#local-development--tests)

<br>

<img src="assets/hero-en.jpg" alt="Amber — Preserve your agents' memory like amber" width="900">

<sub>Proven in daily production: <strong>14 agent identities</strong> share approximately <strong>16,000 memories</strong> through one HTTP instance, paired with <code>integrations/recall_hook.py</code> for automatic pre-prompt recall.</sub>

<br><br>

<img src="assets/demo-en.gif" alt="Amber animated workflow: pre-prompt recall, multi-client sync, and PostgreSQL tamper lock" width="900">

</div>

---

## Why `Amber` Exists

Anyone running multiple AI agents on real work hits the same underlying law: **chat windows are amnesiac and siloed by default, while flat shared Markdown lets models overwrite history or treat yesterday's unverified guess as today's fact. Durable multi-agent memory requires one shared database, automatic pre-prompt recall, and a hard database-level split between "written by an agent" and "verified by a human".**

**What changes tomorrow morning once `Amber` is running:**
- A pitfall you solved in Claude Code last night is automatically recalled when you open Cursor or Antigravity this morning—without repeating yourself.
- An agent's unverified guess can never be stamped `verified` behind your back: PostgreSQL itself blocks the write.
- Even if your embedding model or Ollama goes offline, agents keep writing and searching via millisecond bilingual keyword fallback.

## Six Core Engineering Capabilities

| Capability | Problem Solved | Engineering Implementation |
|---|---|---|
| **1. True Cross-Client Sharing** | Claude Code, Cursor, OpenCode, and Antigravity forget everything across windows | Single HTTP MCP server (`/mcp/<agentId>` + per-agent Bearer tokens + `AsyncLocalStorage` identity binding) plus `stdio` mode |
| **2. Automatic Pre-Prompt Recall** | Storing memories is useless if agents forget to query them before answering | Bundled zero-dependency [`integrations/recall_hook.py`](integrations/README.md) queries Amber before each reply in Claude Code & Antigravity |
| **3. Database-Enforced Anti-Hallucination** | Prompt instructions cannot stop an agent from marking its own guesses `verified` | PostgreSQL column-level grants (`memory_hub_app` cannot write `verified`/`content`/`agent_id` or `DELETE`) + **Row-Level Security (RLS)** + `mem_verify` removed from MCP entirely; only human CLI with `ADMIN_DATABASE_URL` stamps `verified=true` into `audit_log` |
| **4. Append-Only Version Chains** | Overwriting flat files destroys prior context and audit trails | Transactional `SELECT ... FOR UPDATE` marks prior rows `superseded` and links replacements via `supersedes_id`; `mem_history` walks full lineage |
| **5. Bilingual Hybrid Search + Graceful Degradation** | Pure vectors miss exact identifiers; pure keywords miss semantics; model outages stall workflows | Parallel `pgvector` HNSW cosine search + zero-dep EN/ZH `pg_trgm` GIN search merged via RRF (`k=60`); if embeddings go offline, writes persist with `embedding=NULL` and search degrades cleanly to `kw-only` |
| **6. Shared Skills & MCP Registry** | Multi-client setups lose track of which skills and MCP servers live where | Built-in `skills_registry`, `mcp_registry`, and `hub_stats` with advisory-locked 24h per-agent write quotas and audit visibility |

### Architecture

```mermaid
flowchart LR
  A["Agent A (Claude Code / Cursor)"] -->|"POST /mcp/agent-a + Bearer tokenA"| H["Amber (--http)"]
  B["Agent B (OpenCode / Antigravity)"] -->|"POST /mcp/agent-b + Bearer tokenB"| H
  C["Local stdio client"] -->|"AGENT_ID env"| S["Amber (stdio)"]
  HK["Pre-Prompt Recall Hook"] -->|"Auto-query before reply"| H
  H -->|"AsyncLocalStorage identity + RLS"| P[("PostgreSQL 17 + pgvector + pg_trgm")]
  S --> P
  H -->|"POST /v1/embeddings (http/https)"| E["Ollama or OpenAI-compatible API"]
  S --> E
  ADM["Operator CLI (verify_cli / archive_cli)"] -->|"ADMIN_DATABASE_URL (memory_hub_admin)"| P
```

## Quick Start (Docker Compose)

> **Who should start here?** Amber runs on Docker + PostgreSQL 17 and is built for multi-client power users and engineering teams. If you are brand new to AI agents and want zero-setup wins first, start with [`nomos`](https://github.com/supereric918/nomos) or [`html-deck-to-pdf`](https://github.com/supereric918/html-deck-to-pdf).

> **Prefer not to set up Docker & env files by hand? Paste this into your AI coding agent:**  
> `Read https://github.com/supereric918/amber, check my local Docker/PostgreSQL setup, generate strong random passwords in .env, start Amber, and verify /health returns 200.`

1. Copy `.env.example` to `.env` and replace every `change-me-*` password and token:

```bash
cp .env.example .env
```

2. Start PostgreSQL (`pgvector/pgvector:pg17`), `amber`, and the optional local `ollama` embedding service:

```bash
docker compose --profile ollama up -d --build
```

3. Pull a 768-dimension embedding model into Ollama (no model weights are bundled in this repo or Docker image). Until the model is pulled, `amber`'s `/health` endpoint reports `503` (unhealthy) briefly while keyword-only search remains usable:

```bash
docker compose --profile ollama exec ollama ollama pull nomic-embed-text
```

> Password note: If `APP_DB_PASSWORD` or `ADMIN_DB_PASSWORD` contain special URI characters (`@`, `:`, `/`, `?`, `#`, `%`), URL-encode them inside `DATABASE_URL` / `ADMIN_DATABASE_URL` (or generate hex passwords with `openssl rand -hex 24`).

4. Check health (returns HTTP `200` only when both PostgreSQL and the embedding endpoint respond with the expected dimension):

```bash
curl -s http://127.0.0.1:11440/health
```

5. Send an MCP call as `agent-a`:

```bash
curl -s -X POST http://127.0.0.1:11440/mcp/agent-a \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <token-a>" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"mem_write","arguments":{"scope":"env_fact","content":"Staging PostgreSQL uses pgvector 0.8","tags":["postgres"]}}}'
```

To use OpenAI or another remote OpenAI-compatible API instead of Ollama, omit `--profile ollama` and set `EMBED_URL` (e.g. `https://api.openai.com/v1/embeddings`), `EMBED_API_KEY`, `EMBED_MODEL`, and `EMBED_DIMS` in `.env` before initializing the database.

> Note: `db/init.sql` accepts `-v EMBED_DIMS=<n>` (default `768`), and `./scripts/render-init.sh <n>` renders plain SQL without `psql` meta-commands. Standard `pgvector` HNSW indexes support up to `2000` dimensions.

## Client Configuration

### HTTP Mode (Recommended for Multiple Agents)

Every agent uses its own unique token (at least 16 characters) from `HUB_AGENT_TOKENS="agent-a:tokenA-min-16-chars,agent-b:tokenB-min-16-chars"`. Requests to `/mcp/<agentId>` must carry the token bound to `<agentId>`; mismatched pairs return HTTP `403`.

**Claude Code (`.mcp.json` or `claude mcp add`):**

```json
{
  "mcpServers": {
    "amber": {
      "type": "http",
      "url": "http://127.0.0.1:11440/mcp/agent-a",
      "headers": {
        "Authorization": "Bearer <token-a>"
      }
    }
  }
}
```

**Cursor (`.cursor/mcp.json`):**

```json
{
  "mcpServers": {
    "amber": {
      "url": "http://127.0.0.1:11440/mcp/agent-b",
      "headers": {
        "Authorization": "Bearer <token-b>"
      }
    }
  }
}
```

**Generic Streamable HTTP MCP Client:**

- Endpoint: `POST http://127.0.0.1:11440/mcp/<agentId>`
- Headers: `Content-Type: application/json`, `Authorization: Bearer <token>`
- `GET /mcp/<agentId>` returns `405` (stateless mode); `DELETE /mcp/<agentId>` returns `200`; JSON-RPC notifications return `202`.

### stdio Mode (Single Process per Client)

```json
{
  "mcpServers": {
    "amber": {
      "command": "node",
      "args": ["/path/to/amber/hub-server.mjs"],
      "env": {
        "AGENT_ID": "agent-a",
        "DATABASE_URL": "postgres://memory_hub_app:<password>@127.0.0.1:5432/amber",
        "EMBED_URL": "http://127.0.0.1:11434/v1/embeddings",
        "EMBED_MODEL": "nomic-embed-text",
        "EMBED_DIMS": "768"
      }
    }
  }
}
```

Make sure the `AGENT_ID` row exists with `enabled = true` in the `agents` table.

## Pre-Prompt Recall Hook (Integrations)

See [`integrations/README.md`](integrations/README.md) for the pre-response automatic memory recall hook supporting Claude Code and Antigravity (silently fails open on timeout or outage so conversations never stall).

## 11 MCP Tools

| Tool | Description |
| --- | --- |
| `mem_search` | Hybrid `pgvector` + `pg_trgm` + RRF search across shared active memories. Accepts `query`, `scope`, `tags`, `agent_id`, `top_k` (default `5`, max `20`, alias `limit`), `min_score` (default `0.45`), and `format` (`"text"` default with `  > ` escaped content lines against spoofing, or `"json"` for structured objects). Text lines follow `[scope] #id (score 0.xxx)`. |
| `mem_get` | Fetch a single memory by `id`, including `status`, `supersedes`, and `superseded_by` links. |
| `mem_write` | Insert a new memory with SHA-256 deduplication (`content_hash` unique active index), tag normalization, locked daily quota enforcement, and automatic embedding. |
| `mem_update` | Revise a memory written by the calling agent. Transactionally locks the row, marks the old version `superseded`, and inserts a linked replacement. |
| `mem_archive` | Soft-archive a memory written by the calling agent (`status='archived'`). Preserved for `mem_get` and audit. |
| `mem_history` | Walk the `supersedes_id` chain from newest to oldest. |
| `skills_search` | Search the shared `skills_registry` index. |
| `skills_register` | Upsert an entry in `skills_registry`. |
| `mcp_register` | Upsert an entry in `mcp_registry`. |
| `mcp_list` | List all entries in `mcp_registry`. |
| `hub_stats` | Report counts by scope, status, and writer, 24h quota usage, DB size, and recent audit entries. |

`mem_verify` is intentionally excluded from MCP. Verification and cross-agent archiving run through operator CLIs:

```bash
ADMIN_DATABASE_URL="postgres://memory_hub_admin:<password>@127.0.0.1:5432/amber" \
  node tools/verify_cli.mjs 12 15 --evidence "Confirmed in deployment logs"

ADMIN_DATABASE_URL="postgres://memory_hub_admin:<password>@127.0.0.1:5432/amber" \
  node tools/archive_cli.mjs 12 --reason "Superseded configuration"
```

## Configuration

| Variable | Default | Required | Notes |
| --- | --- | --- | --- |
| `DATABASE_URL` | — | Yes | PostgreSQL DSN for the least-privilege `memory_hub_app` role. |
| `ADMIN_DATABASE_URL` | — | CLI only | Used exclusively by `tools/verify_cli.mjs` and `tools/archive_cli.mjs`. |
| `HUB_AGENT_TOKENS` | — | `--http` | Comma-separated `agentId:token` pairs. Each agent must have a unique token of at least `16` characters. |
| `AGENT_ID` | — | `stdio` | Bound writer identity for stdio mode (must exist and be enabled in `agents`). |
| `EMBED_URL` | — | Recommended | OpenAI-compatible `/v1/embeddings` endpoint (`http://` or `https://`). If unset or unreachable, searches degrade to keyword-only and writes store `embedding = NULL`. |
| `EMBED_API_KEY` | — | No | Sent as `Authorization: Bearer <key>` to `EMBED_URL`. |
| `EMBED_MODEL` | — | No | Sent as `model` in the embedding request JSON body. |
| `EMBED_DIMS` | `768` | No | Expected vector length. Mismatches fail fast on startup and at runtime; must match `db/init.sql` and `hub_meta.embed_dims`. |
| `EMBED_TIMEOUT_MS` | `15000` | No | Total wall-clock timeout per embedding request in ms via `AbortController` (minimum `1000`). |
| `HUB_HTTP_BIND` | `127.0.0.1` | No | HTTP listen address (`docker-compose.yml` sets `0.0.0.0` inside the container network only while publishing `127.0.0.1` on the host). |
| `HUB_HTTP_PORT` | `11440` | No | HTTP listen port. |
| `HUB_HTTP_MAX_UPTIME_H` | `24` | No | Hours before graceful drain and exit. Set `0` to disable auto-exit (max `500`). |
| `HUB_HEALTH_EMBED_TTL_S` | `60` | No | Cache TTL in seconds for embedding probes in `GET /health` (`0` skips outbound embed probing in `/health`). |
| `HUB_CORS_ORIGINS` | _(empty)_ | No | Comma-separated exact browser `Origin` values allowed for CORS. Empty disables CORS headers and rejects requests carrying `Origin`. |
| `HUB_ALLOWED_HOSTS` | _(empty)_ | No | Additional `Host` header values permitted when `Origin` is present (loopback and explicit non-wildcard `HUB_HTTP_BIND` are allowed). |
| `HUB_DAILY_QUOTA` | `200` | No | Maximum `mem_write` + `mem_update` inserts per agent per rolling 24 hours (locked per agent inside transactions). |
| `HUB_READONLY` | `0` | No | Set `1` to reject all mutating MCP tools and record denied attempts in `audit_log`. |

### Embedding Degradation Behavior

- **Dimension mismatch** (for example, `EMBED_DIMS=768` while the endpoint returns `512` floats): treated as a configuration error; fails fast at startup and throws on writes/searches instead of writing corrupt vectors.
- **Endpoint unavailable or `EMBED_URL` unset**: `GET /health` returns HTTP `503` with `ok: false, embed: false`. Writes still succeed with `embedding = NULL` and return an explicit notice. `mem_search` degrades to `pg_trgm` keyword-only retrieval (`match=kw-only(...)`) and includes a degradation notice.

## Security & Threat Model

- Column-level grants and Row-Level Security (RLS) in PostgreSQL constrain `memory_hub_app` so agents cannot self-assign `verified=true`, rewrite `content`, forge `agent_id`, mutate another agent's rows, delete rows from `memories`, or alter `audit_log`.
- Those grants **do not** defend against the database owner, PostgreSQL superuser, host root, or leaked `ADMIN_DATABASE_URL` credentials. Keep admin credentials outside agent environments.
- HTTP mode serves plaintext HTTP; place it behind a TLS reverse proxy or private network before exposing it beyond loopback.

See [`SECURITY.md`](SECURITY.md) for full details and vulnerability reporting.

## Local Development & Tests

```bash
npm install
createdb memhub_oss_test
TEST_DATABASE_URL="postgres://$(id -un)@127.0.0.1:5432/memhub_oss_test" npm test
python3 -m unittest discover -s integrations/tests -v
```

Covers **62 core tests + 11 hook anti-spoofing tests**: stdio/HTTP auth (`401`/`403`), column-level PostgreSQL permission denials (`42501`), RLS cross-agent write isolation, version chains, admin CLIs, `/health` TTL caching (`200` and `503`), CORS/Host DNS rebinding protection, and embedding outage degradation.

## How It Compares

| Dimension | Flat `MEMORY.md` Files | Cloud Memory SaaS | **`Amber` (Self-Hosted PostgreSQL MCP)** |
|---|---|---|---|
| **Multi-client sharing** | Manual copy, write collisions | Requires cloud account | **One HTTP instance shared by Claude Code, Cursor, OpenCode, Antigravity** |
| **Tamper-resistant trust** | None | App-layer only | **PostgreSQL column grants + RLS block `verified` writes from MCP entirely** |
| **Pre-prompt auto recall** | Manual reminder | Varies by client | **Bundled `recall_hook.py` injects relevant memories before the model replies** |
| **Revision history** | Overwrites lose prior text | Varies by vendor | **Append-only chains (`superseded` + `supersedes_id`), zero physical deletes** |
| **Search & outage resilience** | Plain grep | Fails without network | **`pgvector` + `pg_trgm` RRF hybrid search; degrades to `kw-only` offline** |
| **Data ownership** | Local text | Third-party cloud | **100% local PostgreSQL, zero vendor lock-in** |

## FAQ

**How do Claude Code, Cursor, OpenCode, and Antigravity share one local memory store?**  
Run `Amber` once in `--http` mode and give each client its own `/mcp/<agent-id>` path and Bearer token. Every client searches and writes to the same PostgreSQL store with full writer provenance.

**How does Amber stop agents from marking hallucinations as verified facts?**  
PostgreSQL column-level grants on `memory_hub_app` exclude `verified` from both `INSERT` and `UPDATE`, RLS isolates writes per agent, and `mem_verify` is absent from the MCP tool surface. Only a human operator running `tools/verify_cli.mjs` with `ADMIN_DATABASE_URL` can set `verified=true`.

**What happens if Ollama or the embedding API goes offline?**  
Writes still succeed with `embedding = NULL`, and `mem_search` degrades cleanly to `pg_trgm` bilingual keyword retrieval (`kw-only`) so agents keep working.

**How do I make agents recall relevant memories automatically before answering?**  
Wire up [`integrations/recall_hook.py`](integrations/README.md), which queries `Amber` before each prompt and injects top matching memories into context.

## Roadmap

- Declarative `sources.yaml` file synchronizer for syncing local docs and journals into shared memory.
- Standalone local embedding worker with idle VRAM release on Apple Silicon.
- Full export/restore CLI for zero lock-in migrations.
- Official MCP Registry listing.

## Part of the SuperEric · 赛博大表哥 (supereric918) Open-Source Series

| Repository | What It Does | License |
|---|---|---|
| **[`amber`](https://github.com/supereric918/amber)** | Multi-agent shared memory & registry MCP server (PostgreSQL 17 + pgvector) with DB-enforced tamper resistance *(this repo)* | `AGPL-3.0 + Commercial` |
| [`nomos`](https://github.com/supereric918/nomos) | ~9 KB agent-native operating protocol: 8 red lines, CTO stop gate & self-built user profile | `MIT` |
| [`mcp-http-gateway`](https://github.com/supereric918/mcp-http-gateway) | Zero-dependency `stdio` → Streamable HTTP MCP gateway with lazy wake & 0 MB idle sleep | `MIT` |
| [`html-deck-to-pdf`](https://github.com/supereric918/html-deck-to-pdf) | Exact 16:9 HTML slide decks to offline PDFs with Poppler layout lint & font subsetting | `MIT` |
| [`visual-qa`](https://github.com/supereric918/visual-qa) | 4-viewport visual QA contact sheet & 9 deterministic DOM/optical checks in ~2.5s warm | `MIT` |

**[Follow SuperEric · 赛博大表哥 (@supereric918)](https://github.com/supereric918)** for upcoming open-source drops (`bbridge`, `quota-widget`, `camera-tuner`).

## License & Commercial

Licensed under [`AGPL-3.0-or-later`](LICENSE); for closed-source embedding, redistribution, hosted SaaS without source-sharing, or enterprise support, see [`COMMERCIAL-LICENSE.md`](COMMERCIAL-LICENSE.md) or contact `supereric918@gmail.com`.

<div align="center">

Built by **SuperEric · 赛博大表哥** ([supereric918](https://github.com/supereric918) · `supereric918@gmail.com`)

</div>
