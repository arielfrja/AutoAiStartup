#!/usr/bin/env node
/**
 * scripts/control-tower-server-hardened.js
 *
 * TASK-P0-02 — Hardened Control Tower Server & Auth Gatekeeper
 * Spec: docs/product/specs/task_TASK-P0-02.md
 *
 * Design Pattern: Bearer Token Gatekeeper + CORS Origin Matching + Input
 * Sanitization, layered on src/utils/atomic-io.js (readJsonSafe / writeJsonAtomic)
 * for every board/telemetry read and write.
 *
 * Routes (superset of the original static control-tower-server.js):
 *   GET  /api/board            -> board JSON (atomic read)
 *   GET  /api/telemetry        -> telemetry JSON (atomic read)
 *   GET  /api/ceremony-state   -> ceremony state JSON (atomic read)
 *   GET  /api/events           -> SSE stream (telemetry events + 15s heartbeat)
 *   GET  /api/session-token    -> dashboard token flow (same-origin local UI):
 *                                returns the Bearer token the served dashboard
 *                                presents on /api/mutate/* calls. Gated by the
 *                                same Origin allowlist as every /api route
 *                                (evil origin -> 403 before this handler runs);
 *                                the server binds 127.0.0.1 only, so the token
 *                                stays on-machine. `no-store` response.
 *  POST/PUT/DELETE /api/mutate/* -> Bearer-token protected (401) plus Origin
 *                                allowlist (403); task-status handler sanitizes
 *                                input, persists via atomic write, broadcasts
 *                                to SSE clients.
 *   OPTIONS /api/*             -> CORS preflight (204 allowed / 403 evil origin)
 *   <static paths> (non-/api)   -> original file-serving behavior preserved.
 *
 * Auth: STARTUP_API_KEY env (fallback dev token + visible warning).
 * CORS : ALLOWED_ORIGIN env (default http://localhost:8080).
 *
 * Zero external npm dependencies — Node built-ins only. Runnable exactly like
 * the original: node scripts/control-tower-server-hardened.js [ROOT] [PORT]
 * (PORT also honored via env). Exports createServer() for isolated testing.
 */

'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { readJsonSafe, writeJsonAtomic } = require('../src/utils/atomic-io.js');
const { appendEvent } = require('../src/engine/event-store.js');

// ---------------------------------------------------------------------------
// Environment / defaults (resolution identical to the original server)
// ---------------------------------------------------------------------------
const ROOT = process.argv[2] || process.cwd();
const PORT = parseInt(process.env.PORT || process.argv[3] || '8080', 10);
const DEV_TOKEN = 'dev-local-token';
const STARTUP_API_KEY = process.env.STARTUP_API_KEY || DEV_TOKEN;
const DEV_TOKEN_FALLBACK = !process.env.STARTUP_API_KEY;
const ALLOWED_ORIGIN = process.env.ALLOWED_ORIGIN || 'http://localhost:8080';
const HEARTBEAT_MS = 15000;

const MIME = {
  '.html': 'text/html', '.js': 'application/javascript', '.mjs': 'application/javascript',
  '.css': 'text/css', '.json': 'application/json', '.md': 'text/markdown',
  '.svg': 'image/svg+xml', '.png': 'image/png', '.jpg': 'image/jpeg', '.webp': 'image/webp'
};

// ---------------------------------------------------------------------------
// Sanitization (basic XSS guard: strip angle brackets from user strings)
// ---------------------------------------------------------------------------
function sanitizeString(value) {
  return String(value).replace(/[<>]/g, '').trim();
}

function sanitizeValue(value) {
  if (typeof value === 'string') return sanitizeString(value);
  if (Array.isArray(value)) return value.map(sanitizeValue);
  if (value && typeof value === 'object') {
    const out = {};
    for (const key of Object.keys(value)) out[key] = sanitizeValue(value[key]);
    return out;
  }
  return value;
}

// ---------------------------------------------------------------------------
// Security primitives
// ---------------------------------------------------------------------------
function isAllowedToken(given, expected) {
  if (!given || !expected) return false;
  try {
    const a = Buffer.from(String(given));
    const b = Buffer.from(String(expected));
    if (a.length !== b.length) return false;
    return crypto.timingSafeEqual(a, b);
  } catch {
    return false;
  }
}

/** No Origin header (non-browser client) is always allowed; otherwise exact match. */
function isAllowedOrigin(origin, allowed) {
  if (!origin) return true;
  return origin === (allowed || ALLOWED_ORIGIN);
}

function parseBearer(req) {
  const header = req.headers['authorization'] || '';
  const m = /^Bearer\s+(.+)$/i.exec(header.trim());
  return m ? m[1] : null;
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 1e6) {
        reject(Object.assign(new Error('Request body too large'), { code: 413 }));
        req.destroy();
      }
    });
    req.on('end', () => resolve(data));
    req.on('error', reject);
  });
}

// ---------------------------------------------------------------------------
// Response helpers
// ---------------------------------------------------------------------------
function sendJson(res, code, obj, extraHeaders) {
  const headers = Object.assign(
    { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
    extraHeaders || {}
  );
  res.writeHead(code, headers);
  res.end(JSON.stringify(obj));
}

function sendText(res, code, text) {
  res.writeHead(code, { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' });
  res.end(text);
}

function corsHeaders(req, allowedOrigin) {
  return {
    'Access-Control-Allow-Origin': isAllowedOrigin(req.headers.origin, allowedOrigin) ? allowedOrigin : 'null',
    'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Access-Control-Max-Age': '86400'
  };
}

// ---------------------------------------------------------------------------
// SSE plumbing
// ---------------------------------------------------------------------------
const sseClients = new Set();
let heartbeatTimer = null;

function sseEvent(event, payload) {
  return `event: ${event}\ndata: ${JSON.stringify(payload)}\n\n`;
}

function broadcastTelemetry(telemetryFile) {
  readJsonSafe(telemetryFile, {})
    .then((telemetry) => {
      const frame = sseEvent('telemetry', telemetry);
      for (const client of sseClients) {
        try { client.write(frame); } catch { /* client gone */ }
      }
    })
    .catch(() => {});
}

// ---------------------------------------------------------------------------
// API handlers
// ---------------------------------------------------------------------------
async function handleTaskStatus(req, res, cfg) {
  const raw = await readBody(req);
  let payload = {};
  if (raw) {
    try { payload = JSON.parse(raw); }
    catch { return sendJson(res, 400, { error: 'Invalid JSON body' }); }
  }
  const clean = sanitizeValue(payload) || {};
  const taskId = clean.taskId || clean.task_id;
  const status = clean.status || clean.state;
  if (!taskId || !status) {
    return sendJson(res, 400, { error: 'taskId and status are required' });
  }

  const board = await readJsonSafe(cfg.boardFile, { tasks: [], columns: [] });
  if (!Array.isArray(board.tasks)) board.tasks = [];
  const task = board.tasks.find((t) => t.id === taskId || t.task_id === taskId);
  if (!task) return sendJson(res, 404, { error: 'Task not found: ' + taskId });

  if (Array.isArray(board.columns) && board.columns.length && !board.columns.includes(status)) {
    return sendJson(res, 400, { error: 'Invalid status: ' + status });
  }

  const from = task.state;
  task.state = status;
  task.updated_at = new Date().toISOString();
  await writeJsonAtomic(cfg.boardFile, board);
  // P1-01 optional event-sourcing hook: audit side-channel only. An event write
  // failure must NEVER block the ceremony/task flow, hence best-effort try/catch.
  if (from !== status) {
    try {
      await appendEvent('TASK_STATUS_UPDATED', 'control-tower', { taskId, from, to: status }, { baseDir: cfg.root });
    } catch (evErr) {
      console.warn(`[event-store] audit event skipped (${evErr.message}) — board write stands`);
    }
  }
  broadcastTelemetry(cfg.telemetryFile);
  return sendJson(res, 200, { ok: true, task });
}

async function handleApiRequest(req, res, urlPath, cfg) {
  const origin = req.headers.origin || null;

  // CORS preflight
  if (req.method === 'OPTIONS') {
    if (!isAllowedOrigin(origin, cfg.allowedOrigin)) {
      return sendJson(res, 403, { error: 'Forbidden origin' });
    }
    res.writeHead(204, corsHeaders(req, cfg.allowedOrigin));
    return res.end();
  }

  // Cross-origin gate for every API route: untrusted Origin -> 403.
  if (!isAllowedOrigin(origin, cfg.allowedOrigin)) {
    return sendJson(res, 403, { error: 'Forbidden origin' });
  }

  try {
    if (urlPath === '/api/board') {
      const board = await readJsonSafe(cfg.boardFile, { tasks: [], columns: [] });
      return sendJson(res, 200, board);
    }
    if (urlPath === '/api/telemetry') {
      const telemetry = await readJsonSafe(cfg.telemetryFile, {});
      return sendJson(res, 200, telemetry);
    }
    if (urlPath === '/api/ceremony-state') {
      const state = await readJsonSafe(cfg.ceremonyStateFile, {});
      return sendJson(res, 200, state);
    }
    if (urlPath === '/api/session-token') {
      // Dashboard token flow (TASK-C7-11): the retiring dashboard had no way to
      // acquire the Bearer token its mutate calls require. This endpoint hands
      // the token to the same-origin local UI only — requests already passed
      // the Origin gate above (evil origin -> 403), and the server binds
      // 127.0.0.1, so no network exposure is added. Token is never persisted
      // by the UI (in-memory only).
      if (req.method !== 'GET') {
        return sendJson(res, 405, { error: 'Method not allowed: ' + req.method + ' ' + urlPath });
      }
      return sendJson(res, 200, { token: cfg.apiKey, devTokenFallback: cfg.apiKey === DEV_TOKEN });
    }
    if (urlPath === '/api/events') {
      res.writeHead(200, {
        'Content-Type': 'text/event-stream; charset=utf-8',
        'Cache-Control': 'no-cache, no-transform',
        'Connection': 'keep-alive',
        'X-Accel-Buffering': 'no',
        ...corsHeaders(req, cfg.allowedOrigin)
      });
      res.write(': connected\n\n');
      readJsonSafe(cfg.telemetryFile, {}).then((t) => {
        try { res.write(sseEvent('telemetry', t)); } catch { /* closed */ }
      }).catch(() => {});
      sseClients.add(res);
      req.on('close', () => sseClients.delete(res));
      return undefined;
    }
    if (urlPath === '/api/mutate' || urlPath.startsWith('/api/mutate/')) {
      const token = parseBearer(req);
      if (!isAllowedToken(token, cfg.apiKey)) {
        return sendJson(res, 401, { error: 'Unauthorized: invalid or missing API token' });
      }
      if (urlPath === '/api/mutate/task-status') {
        return handleTaskStatus(req, res, cfg);
      }
      return sendJson(res, 501, { error: 'Not implemented: ' + urlPath });
    }
    return sendJson(res, 404, { error: 'Not found: ' + urlPath });
  } catch (err) {
    return sendJson(res, 500, { error: 'Internal error: ' + err.message });
  }
}

// ---------------------------------------------------------------------------
// Server factory
// ---------------------------------------------------------------------------
function createServer(opts) {
  const root = (opts && opts.root) || ROOT;
  const cfg = {
    root,
    apiKey: (opts && opts.apiKey) || STARTUP_API_KEY,
    allowedOrigin: (opts && opts.allowedOrigin) || ALLOWED_ORIGIN,
    boardFile: (opts && opts.boardFile) || path.join(root, '.agile_system', 'board.json'),
    telemetryFile: (opts && opts.telemetryFile) || path.join(root, '.agile_system', 'telemetry.json'),
    ceremonyStateFile: (opts && opts.ceremonyStateFile) || path.join(root, '.agile_system', 'ceremony_state.json')
  };

  const server = http.createServer((req, res) => {
    let urlPath;
    try {
      urlPath = decodeURIComponent((req.url || '/').split('?')[0]);
    } catch {
      return sendText(res, 400, 'Bad request');
    }

    if (urlPath.startsWith('/api/')) {
      return handleApiRequest(req, res, urlPath, cfg);
    }

    // ---- non-API: original static file server behavior ---------------------
    if (urlPath === '/meetings.json') {
      const mdir = path.join(cfg.root, 'docs', 'meetings');
      fs.readdir(mdir, (err, files) => {
        if (err) { sendJson(res, 404, { meetings: [] }); return; }
        const items = (files || [])
          .filter((f) => f.endsWith('.md') && !f.startsWith('_'))
          .sort().reverse()
          .map((f) => ({ name: f, path: '/docs/meetings/' + encodeURIComponent(f) }));
        sendJson(res, 200, { meetings: items });
      });
      return undefined;
    }

    // State aliases served through atomic-io (exclusive persistence path).
    const stateAlias = {
      '/board.json': cfg.boardFile,
      '/telemetry.json': cfg.telemetryFile,
      '/ceremony_state.json': cfg.ceremonyStateFile
    }[urlPath];
    if (stateAlias) {
      readJsonSafe(stateAlias, {}).then((data) => sendJson(res, 200, data)).catch(() => sendJson(res, 404, {}));
      return undefined;
    }

    const resolved = urlPath === '/' ? 'index.html' : urlPath.replace(/^\/+/, '');
    const filePath = path.resolve(cfg.root, resolved);
    if (filePath !== cfg.root && !filePath.startsWith(cfg.root + path.sep)) {
      return sendText(res, 403, 'Forbidden');
    }
    fs.stat(filePath, (err, st) => {
      if (!err && st.isDirectory()) {
        fs.readFile(path.join(filePath, 'index.html'), (err2, data) => {
          if (err2) return sendText(res, 404, 'Not found: ' + urlPath);
          res.writeHead(200, { 'Content-Type': MIME['.html'] || 'text/html' });
          res.end(data);
        });
        return;
      }
      fs.readFile(filePath, (err3, data) => {
        if (err3) return sendText(res, 404, 'Not found: ' + urlPath);
        res.writeHead(200, { 'Content-Type': MIME[path.extname(filePath)] || 'application/octet-stream' });
        res.end(data);
      });
    });
    return undefined;
  });

  server.on('listening', () => {
    if (heartbeatTimer) clearInterval(heartbeatTimer);
    heartbeatTimer = setInterval(() => {
      for (const client of sseClients) {
        try { client.write(': ping\n\n'); } catch { /* client gone */ }
      }
    }, HEARTBEAT_MS);
    if (heartbeatTimer.unref) heartbeatTimer.unref();
  });
  server.on('close', () => {
    if (heartbeatTimer) { clearInterval(heartbeatTimer); heartbeatTimer = null; }
  });

  return server;
}

// ---------------------------------------------------------------------------
// Entry point (identical invocation style to the original server)
// ---------------------------------------------------------------------------
function main() {
  if (DEV_TOKEN_FALLBACK) {
    console.warn('\n[SECURITY WARNING] STARTUP_API_KEY is NOT set — using INSECURE dev token "' + DEV_TOKEN + '".');
    console.warn('Set STARTUP_API_KEY in the environment before any shared/production use.\n');
  }
  const server = createServer();
  server.on('error', (e) => {
    if (e.code === 'EADDRINUSE') { console.log('already-running'); process.exit(0); }
    console.error('Server error:', e.message);
    process.exit(1);
  });
  server.listen(PORT, '127.0.0.1', () => {
    console.log('Serving ' + ROOT + ' at http://localhost:' + PORT + '/dashboard');
    console.log('API   : /api/board | /api/telemetry | /api/events | /api/mutate/*');
    console.log('CORS  : ALLOWED_ORIGIN=' + ALLOWED_ORIGIN + '  Auth: ' + (DEV_TOKEN_FALLBACK ? 'DEV-TOKEN (INSECURE)' : 'STARTUP_API_KEY'));
  });
  const shutdown = () => server.close(() => process.exit(0));
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
  return server;
}

module.exports = {
  createServer,
  sanitizeString,
  sanitizeValue,
  isAllowedToken,
  isAllowedOrigin,
  sseEvent,
  ROOT,
  PORT,
  STARTUP_API_KEY,
  ALLOWED_ORIGIN,
  DEV_TOKEN_FALLBACK,
  HEARTBEAT_MS
};

// Start only when invoked directly (so `require()` stays side-effect free for tests).
if (require.main === module) {
  main();
}