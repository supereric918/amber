# Third-Party Notices

This repository contains code written for `Amber` (`AGPL-3.0-or-later`, with optional commercial license terms in [`COMMERCIAL-LICENSE.md`](COMMERCIAL-LICENSE.md)).

## Model Weights

**This repository and its Docker image do not bundle any model weights.** You must supply your own OpenAI-compatible embedding endpoint or pull models directly via a runtime such as Ollama under each model's own license.

## Runtime npm Dependencies

All runtime packages are installed from npm via `package-lock.json`:

| Package | Version | License |
| --- | --- | --- |
| `pg` | `8.23.1` | MIT |
| `pg-cloudflare` | `1.4.1` | MIT |
| `pg-connection-string` | `2.14.1` | MIT |
| `pg-int8` | `1.0.1` | ISC |
| `pg-pool` | `3.14.0` | MIT |
| `pg-protocol` | `1.16.1` | MIT |
| `pg-types` | `2.2.0` | MIT |
| `pgpass` | `1.0.5` | MIT |
| `postgres-array` | `2.0.0` | MIT |
| `postgres-bytea` | `1.0.1` | MIT |
| `postgres-date` | `1.0.7` | MIT |
| `postgres-interval` | `1.2.0` | MIT |
| `split2` | `4.2.0` | ISC |
| `xtend` | `4.0.2` | MIT |

## Optional External Software (Not Bundled)

Referenced in `docker-compose.yml` and documentation:

- **PostgreSQL** (`pgvector/pgvector:pg17` base) — PostgreSQL License
- **pgvector** — PostgreSQL License
- **pg_trgm** (PostgreSQL contrib extension) — PostgreSQL License
- **Ollama** (optional Compose profile `ollama`) — MIT License
- **nomic-embed-text** (example 768-dimension model pulled by the user from Ollama) — Apache-2.0 License
