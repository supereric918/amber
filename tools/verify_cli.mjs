#!/usr/bin/env node
// verify_cli.mjs — Administrator CLI to mark memories verified=true.
// Requires ADMIN_DATABASE_URL (memory_hub_admin role). Never exposed via MCP.
// Usage: ADMIN_DATABASE_URL=postgres://... node tools/verify_cli.mjs <id> [id...] --evidence "source or reason"

import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { Client } = require('pg');

const args = process.argv.slice(2);
if (args.includes('--help') || args.includes('-h')) {
  console.log('Usage: ADMIN_DATABASE_URL=postgres://... node tools/verify_cli.mjs <id> [id...] --evidence "source or reason"');
  process.exit(0);
}

const adminUrl = (process.env.ADMIN_DATABASE_URL || '').trim();
if (!adminUrl) {
  console.error('Error: ADMIN_DATABASE_URL is required (use the memory_hub_admin role).');
  process.exit(2);
}

const evIdx = args.indexOf('--evidence');
if (evIdx === -1 || !args.slice(evIdx + 1).join(' ').trim()) {
  console.error('Usage: node tools/verify_cli.mjs <id> [id...] --evidence "source or reason"');
  process.exit(2);
}

const evidence = args.slice(evIdx + 1).join(' ').trim();
const ids = args.slice(0, evIdx).map((v) => Number(v));
if (ids.length === 0 || ids.some((n) => !Number.isSafeInteger(n) || n <= 0)) {
  console.error('Error: provide one or more positive integer memory ids before --evidence.');
  process.exit(2);
}

const actor = (process.env.ADMIN_ID || 'admin-cli').trim() || 'admin-cli';
const db = new Client({ connectionString: adminUrl, connectionTimeoutMillis: 8000, statement_timeout: 20_000 });

try {
  await db.connect();
  await db.query('BEGIN');
  const r = await db.query(
    "UPDATE memories SET verified = true, updated_at = now() WHERE id = ANY($1::bigint[]) AND status = 'active' RETURNING id",
    [ids]
  );
  const affected = r.rows.map((x) => x.id);
  await db.query(
    'INSERT INTO audit_log (agent_id, action, target_id, detail) VALUES ($1,$2,$3,$4)',
    [actor, 'verify', null, JSON.stringify({ requested: ids, affected, evidence })]
  );
  await db.query('COMMIT');
  console.log(`verified=true: ${affected.length ? affected.map((id) => '#' + id).join(', ') : 'none matched active rows'} (audit recorded)`);
} catch (e) {
  try { await db.query('ROLLBACK'); } catch { /* ignore */ }
  console.error('Error:', e.message);
  process.exit(1);
} finally {
  await db.end().catch(() => {});
}
