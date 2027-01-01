#!/usr/bin/env node
// archive_cli.mjs — Administrator CLI to soft-archive memories (any writer).
// Requires ADMIN_DATABASE_URL (memory_hub_admin role). Preserves rows for history/audit.
// Usage: ADMIN_DATABASE_URL=postgres://... node tools/archive_cli.mjs <id> [id...] --reason "archive reason"

import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { Client } = require('pg');

const args = process.argv.slice(2);
if (args.includes('--help') || args.includes('-h')) {
  console.log('Usage: ADMIN_DATABASE_URL=postgres://... node tools/archive_cli.mjs <id> [id...] --reason "archive reason"');
  process.exit(0);
}

const adminUrl = (process.env.ADMIN_DATABASE_URL || '').trim();
if (!adminUrl) {
  console.error('Error: ADMIN_DATABASE_URL is required (use the memory_hub_admin role).');
  process.exit(2);
}

const rIdx = args.indexOf('--reason');
const reason = rIdx !== -1 ? args.slice(rIdx + 1).join(' ').trim() || null : null;
const rawIds = rIdx === -1 ? args : args.slice(0, rIdx);
const ids = rawIds.map((v) => Number(v));
if (ids.length === 0 || ids.some((n) => !Number.isSafeInteger(n) || n <= 0)) {
  console.error('Error: provide one or more positive integer memory ids.');
  process.exit(2);
}

const actor = (process.env.ADMIN_ID || 'admin-cli').trim() || 'admin-cli';
const db = new Client({ connectionString: adminUrl, connectionTimeoutMillis: 8000, statement_timeout: 20_000 });

try {
  await db.connect();
  await db.query('BEGIN');
  const out = [];
  for (const id of ids) {
    const own = await db.query('SELECT agent_id FROM memories WHERE id = $1', [id]);
    if (!own.rowCount) {
      out.push(`#${id} not found`);
      continue;
    }
    const r = await db.query(
      "UPDATE memories SET status = 'archived', updated_at = now() WHERE id = $1 AND status <> 'archived' RETURNING id",
      [id]
    );
    if (!r.rowCount) {
      out.push(`#${id} already archived`);
      continue;
    }
    await db.query(
      'INSERT INTO audit_log (agent_id, action, target_id, detail) VALUES ($1,$2,$3,$4)',
      [actor, 'archive', id, JSON.stringify({ writer: own.rows[0].agent_id, reason })]
    );
    out.push(`#${id} archived (writer=${own.rows[0].agent_id})`);
  }
  await db.query('COMMIT');
  console.log(out.join(' | '));
} catch (e) {
  try { await db.query('ROLLBACK'); } catch { /* ignore */ }
  console.error('Error:', e.message);
  process.exit(1);
} finally {
  await db.end().catch(() => {});
}
