#!/usr/bin/env node
// mock-embed.mjs — Deterministic OpenAI-compatible /v1/embeddings server for tests and CI.
// No external dependencies or model weights required.

import crypto from 'node:crypto';
import http from 'node:http';
import { pathToFileURL } from 'node:url';

function textToUnitVector(text, dims) {
  const vec = new Float64Array(dims);
  const s = String(text || '').toLowerCase().trim();
  const tokens = s.match(/[a-z0-9_.\-]+|[\u4e00-\u9fff]{1,2}/g) || [s || 'empty'];
  for (const tok of tokens) {
    const hash = crypto.createHash('sha256').update(tok, 'utf8').digest();
    for (let i = 0; i < 4; i++) {
      const idx = hash.readUInt16BE(i * 2) % dims;
      const sign = (hash[8 + i] & 1) === 0 ? 1 : -1;
      vec[idx] += sign;
    }
  }
  let norm = 0;
  for (let i = 0; i < dims; i++) norm += vec[i] * vec[i];
  norm = Math.sqrt(norm) || 1;
  const out = new Array(dims);
  for (let i = 0; i < dims; i++) out[i] = Number((vec[i] / norm).toFixed(6));
  return out;
}

export function startMockEmbed({ host = '127.0.0.1', port = 0, dims = 768, requireBearer = null } = {}) {
  const requests = [];
  let currentDims = dims;

  const server = http.createServer(async (req, res) => {
    if (req.method === 'GET' && req.url === '/health') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ok: true, dims: currentDims }));
      return;
    }

    if (req.method !== 'POST' || !req.url.startsWith('/v1/embeddings')) {
      res.writeHead(404, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: 'not found' }));
      return;
    }

    if (requireBearer && req.headers.authorization !== `Bearer ${requireBearer}`) {
      res.writeHead(401, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: 'unauthorized' }));
      return;
    }

    const chunks = [];
    for await (const c of req) chunks.push(c);
    let body;
    try {
      body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    } catch {
      res.writeHead(400, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: 'bad json' }));
      return;
    }

    requests.push({ auth: req.headers.authorization || null, model: body.model || null, input: body.input });
    const inputs = Array.isArray(body.input) ? body.input : [String(body.input || '')];
    const data = inputs.map((text, index) => ({
      object: 'embedding',
      index,
      embedding: textToUnitVector(text, currentDims),
    }));

    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ object: 'list', model: body.model || 'mock-embed', data }));
  });

  return new Promise((resolve, reject) => {
    server.on('error', reject);
    server.listen(port, host, () => {
      const addr = server.address();
      resolve({
        url: `http://${host === '0.0.0.0' ? '127.0.0.1' : host}:${addr.port}/v1/embeddings`,
        port: addr.port,
        requests,
        setDims(next) { currentDims = next; },
        close() {
          return new Promise((res) => server.close(() => res()));
        },
      });
    });
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const host = process.env.MOCK_EMBED_HOST || '127.0.0.1';
  const port = Number(process.env.MOCK_EMBED_PORT || 11435);
  const dims = Number(process.env.MOCK_EMBED_DIMS || 768);
  const srv = await startMockEmbed({ host, port, dims });
  console.error(`[mock-embed] listening on ${srv.url} (dims=${dims})`);
  process.on('SIGTERM', () => srv.close().then(() => process.exit(0)));
  process.on('SIGINT', () => srv.close().then(() => process.exit(0)));
}
