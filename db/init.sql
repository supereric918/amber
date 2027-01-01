-- Amber initialization schema (v1.0.0)
-- Consolidated empty-database bootstrap: 6 tables, sequences, pgvector + pg_trgm indexes,
-- least-privilege dual roles (memory_hub_app, memory_hub_admin), and row-level ownership.
--
-- Usage:
--   psql "$SUPERUSER_DATABASE_URL" -f db/init.sql
--   psql "$SUPERUSER_DATABASE_URL" -v EMBED_DIMS=1536 -f db/init.sql
--   (Avoid passing passwords via -v on CLI; use psql \getenv via stdin as in scripts/init-docker-db.sh.)
--
-- For SQL clients that do not support psql meta-commands, generate plain SQL with:
--   ./scripts/render-init.sh 768 > init-768.sql

\set ON_ERROR_STOP on

\if :{?EMBED_DIMS}
\else
\set EMBED_DIMS 768
\endif

-- Hardening for PostgreSQL <= 14 (default on PostgreSQL 15+).
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

-- ============ Extensions ============
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pg_trgm;

-- ============ agents ============
CREATE TABLE IF NOT EXISTS agents (
  id           text PRIMARY KEY,
  display_name text NOT NULL,
  framework    text NOT NULL,
  soul_path    text,
  enabled      boolean NOT NULL DEFAULT true,
  created_at   timestamptz NOT NULL DEFAULT now()
);

-- ============ memories ============
CREATE TABLE IF NOT EXISTS memories (
  id            bigserial PRIMARY KEY,
  scope         text NOT NULL CHECK (scope IN ('user_profile','env_fact','project_knowledge','lesson')),
  agent_id      text NOT NULL REFERENCES agents(id),
  content       text NOT NULL,
  content_hash  text NOT NULL,
  tags          text[] NOT NULL DEFAULT '{}',
  embedding     vector(:EMBED_DIMS),
  confidence    numeric(3,2) NOT NULL DEFAULT 0.80 CHECK (confidence >= 0 AND confidence <= 1),
  verified      boolean NOT NULL DEFAULT false,
  status        text NOT NULL DEFAULT 'active' CHECK (status IN ('active','superseded','archived')),
  supersedes_id bigint REFERENCES memories(id),
  source_ref    text,
  import_batch  uuid,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
);

-- Enforce deduplication among active entries while allowing archived/superseded history.
CREATE UNIQUE INDEX IF NOT EXISTS idx_mem_hash_active ON memories (content_hash) WHERE status = 'active';
-- pgvector HNSW index (pgvector supports up to 2000 dimensions for standard vector columns).
CREATE INDEX IF NOT EXISTS idx_mem_hnsw ON memories USING hnsw (embedding vector_cosine_ops);
-- pg_trgm GIN index for hybrid keyword retrieval via ILIKE.
CREATE INDEX IF NOT EXISTS idx_mem_content_trgm ON memories USING gin (content gin_trgm_ops);
CREATE INDEX IF NOT EXISTS idx_mem_tags ON memories USING gin (tags);
CREATE INDEX IF NOT EXISTS idx_mem_scope_status ON memories (scope, status);
CREATE INDEX IF NOT EXISTS idx_mem_agent ON memories (agent_id);
CREATE INDEX IF NOT EXISTS idx_mem_supersedes ON memories (supersedes_id);
CREATE INDEX IF NOT EXISTS idx_mem_import_batch ON memories (import_batch) WHERE import_batch IS NOT NULL;

COMMENT ON TABLE memories IS 'Shared append-only memory table. Rows transition between active, superseded, and archived without physical deletion.';

-- ============ skills_registry ============
CREATE TABLE IF NOT EXISTS skills_registry (
  name             text PRIMARY KEY,
  category         text,
  path             text NOT NULL,
  origin           text,
  version          text,
  description      text,
  used_by          text[] NOT NULL DEFAULT '{}',
  last_verified_at timestamptz,
  health           text NOT NULL DEFAULT 'unknown' CHECK (health IN ('ok','broken','unknown')),
  updated_at       timestamptz NOT NULL DEFAULT now()
);

-- ============ mcp_registry ============
CREATE TABLE IF NOT EXISTS mcp_registry (
  name      text PRIMARY KEY,
  transport text CHECK (transport IN ('stdio','http','sse') OR transport IS NULL),
  endpoint  text,
  auth_type text,
  notes     text,
  used_by   text[] NOT NULL DEFAULT '{}',
  status    text NOT NULL DEFAULT 'unknown' CHECK (status IN ('ok','down','parked','unknown')),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ============ audit_log ============
CREATE TABLE IF NOT EXISTS audit_log (
  id        bigserial PRIMARY KEY,
  ts        timestamptz NOT NULL DEFAULT now(),
  agent_id  text,
  action    text NOT NULL,
  target_id bigint,
  detail    jsonb
);

CREATE INDEX IF NOT EXISTS idx_audit_ts ON audit_log (ts DESC);

-- ============ hub_meta ============
CREATE TABLE IF NOT EXISTS hub_meta (
  key        text PRIMARY KEY,
  value      text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO hub_meta (key, value) VALUES
  ('schema_version', '1.0.0'),
  ('embed_dims', :'EMBED_DIMS'),
  ('purpose', 'amber multi-agent shared memory store')
ON CONFLICT (key) DO UPDATE SET
  value = EXCLUDED.value,
  updated_at = now();

-- ============ Dual Roles & Least-Privilege Grants ============
-- memory_hub_app:   runtime role used by hub-server.mjs. Cannot set `verified`,
--                   cannot alter stored content/provenance, cannot DELETE rows,
--                   and (via RLS) can only INSERT/UPDATE rows matching app.agent_id.
-- memory_hub_admin: administrative CLI role used by verify_cli.mjs and archive_cli.mjs.
--                   Can verify/archive memories and manage agents; still no DELETE on
--                   memories or audit_log.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'memory_hub_app') THEN
    CREATE ROLE memory_hub_app LOGIN;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'memory_hub_admin') THEN
    CREATE ROLE memory_hub_admin LOGIN;
  END IF;
END $$;

REVOKE ALL ON TABLE agents, memories, skills_registry, mcp_registry, audit_log, hub_meta
  FROM PUBLIC, memory_hub_app, memory_hub_admin;

GRANT USAGE ON SCHEMA public TO memory_hub_app, memory_hub_admin;

-- memories (app role): column-level INSERT excludes `verified` and `status` (defaults: false, 'active');
-- column-level UPDATE permits only lifecycle transitions (`status`, `updated_at`).
GRANT SELECT ON memories TO memory_hub_app;
GRANT INSERT (scope, agent_id, content, content_hash, tags, embedding,
              confidence, supersedes_id, source_ref, import_batch)
  ON memories TO memory_hub_app;
GRANT UPDATE (status, updated_at) ON memories TO memory_hub_app;

-- Row-Level Security on memories: shared reads; app role writes/status transitions scoped to app.agent_id.
ALTER TABLE memories ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS mem_app_select ON memories;
CREATE POLICY mem_app_select ON memories
  FOR SELECT TO memory_hub_app
  USING (true);

DROP POLICY IF EXISTS mem_app_insert ON memories;
CREATE POLICY mem_app_insert ON memories
  FOR INSERT TO memory_hub_app
  WITH CHECK (agent_id = NULLIF(current_setting('app.agent_id', true), ''));

DROP POLICY IF EXISTS mem_app_update ON memories;
CREATE POLICY mem_app_update ON memories
  FOR UPDATE TO memory_hub_app
  USING (agent_id = NULLIF(current_setting('app.agent_id', true), ''))
  WITH CHECK (agent_id = NULLIF(current_setting('app.agent_id', true), ''));

DROP POLICY IF EXISTS mem_admin_all ON memories;
CREATE POLICY mem_admin_all ON memories
  FOR ALL TO memory_hub_admin
  USING (true)
  WITH CHECK (true);

-- agents (app role): read-only; registering or disabling agents requires admin role.
GRANT SELECT ON agents TO memory_hub_app;

-- registries (app role): upsert support.
GRANT SELECT, INSERT, UPDATE ON skills_registry TO memory_hub_app;
GRANT SELECT, INSERT, UPDATE ON mcp_registry TO memory_hub_app;

-- audit_log (app role): append-only.
GRANT SELECT, INSERT ON audit_log TO memory_hub_app;

-- hub_meta (app role): read-only.
GRANT SELECT ON hub_meta TO memory_hub_app;

-- admin role: can verify/archive memories, manage agents, append audit entries; no DELETE.
GRANT SELECT, INSERT, UPDATE ON memories TO memory_hub_admin;
GRANT SELECT, INSERT, UPDATE ON agents TO memory_hub_admin;
GRANT SELECT, INSERT, UPDATE ON skills_registry TO memory_hub_admin;
GRANT SELECT, INSERT, UPDATE ON mcp_registry TO memory_hub_admin;
GRANT SELECT, INSERT ON audit_log TO memory_hub_admin;
GRANT SELECT, INSERT, UPDATE ON hub_meta TO memory_hub_admin;

-- Sequences for bigserial columns.
GRANT USAGE, SELECT ON SEQUENCE memories_id_seq, audit_log_id_seq TO memory_hub_app, memory_hub_admin;

\echo 'amber schema initialized (EMBED_DIMS=' :EMBED_DIMS ')'
