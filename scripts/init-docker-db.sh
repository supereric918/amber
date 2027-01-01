#!/usr/bin/env bash
# init-docker-db.sh — Docker Compose entrypoint wrapper for pgvector/pgvector:pg17.
# Runs db/init.sql with EMBED_DIMS, sets role passwords via psql \getenv (never on argv),
# and optionally registers BOOTSTRAP_AGENTS into the agents table.
set -euo pipefail

SCHEMA_FILE="/docker-entrypoint-initdb.d/schema/init.sql"
DIMS="${EMBED_DIMS:-768}"

if ! [[ "$DIMS" =~ ^[1-9][0-9]*$ ]]; then
  echo "Error: EMBED_DIMS must be a positive integer, got: $DIMS" >&2
  exit 1
fi

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v "EMBED_DIMS=$DIMS" -f "$SCHEMA_FILE"

if [ -n "${APP_DB_PASSWORD:-}" ]; then
  APP_DB_PASSWORD="$APP_DB_PASSWORD" psql -v ON_ERROR_STOP=1 \
    --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\getenv app_pw APP_DB_PASSWORD
ALTER ROLE memory_hub_app WITH LOGIN PASSWORD :'app_pw';
SQL
fi

if [ -n "${ADMIN_DB_PASSWORD:-}" ]; then
  ADMIN_DB_PASSWORD="$ADMIN_DB_PASSWORD" psql -v ON_ERROR_STOP=1 \
    --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\getenv admin_pw ADMIN_DB_PASSWORD
ALTER ROLE memory_hub_admin WITH LOGIN PASSWORD :'admin_pw';
SQL
fi

if [ -n "${BOOTSTRAP_AGENTS:-}" ]; then
  IFS=',' read -r -a AGENT_LIST <<< "$BOOTSTRAP_AGENTS"
  for raw_id in "${AGENT_LIST[@]}"; do
    agent_id="$(printf '%s' "$raw_id" | tr -d '[:space:]')"
    [ -z "$agent_id" ] && continue
    if ! [[ "$agent_id" =~ ^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$ ]]; then
      echo "Error: invalid agent id in BOOTSTRAP_AGENTS: $agent_id" >&2
      exit 1
    fi
    BOOTSTRAP_AGENT_ID="$agent_id" psql -v ON_ERROR_STOP=1 \
      --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\getenv agent_id BOOTSTRAP_AGENT_ID
INSERT INTO agents (id, display_name, framework)
VALUES (:'agent_id', :'agent_id', 'mcp')
ON CONFLICT (id) DO NOTHING;
SQL
  done
fi
