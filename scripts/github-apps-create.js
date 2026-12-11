#!/usr/bin/env node
/**
 * scripts/github-apps-create.js — per-agent GitHub App creation (canary-first).
 *
 * Research basis (docs.github.com REST Apps, checked 2026-12-11): there is NO
 * direct `POST /user/apps` creation endpoint — apps are created via the browser
 * form or the manifest flow (browser POST -> temporary code ->
 * POST /app-manifests/{code}/conversions, which returns id/client_id/pem).
 * This script therefore attempts, in order, for ONE named agent:
 *   1. Direct API POST https://api.github.com/user/apps (expected 404 — evidence)
 *   2. Manifest handshake: form POST to github.com/settings/apps/new carrying the
 *      manifest JSON; on redirect-with-code, POST the conversion endpoint with
 *      the device `gh` OAuth token (captured in-process via `gh auth token`,
 *      never printed/written/logged).
 * The returned private key (.pem) is written DIRECTLY from the HTTP response
 * body to the custody path (~/.config/autoai/github-apps/<agent>.pem, mode 600)
 * inside this process. Output prints ONLY: slug, HTTP status, app_id,
 * client_id, key_file_written (bool), and verbatim error messages on failure.
 * Key bytes, tokens and client secrets NEVER appear in stdout/stderr.
 *
 * SAFETY: dry-run is the default and only mode without BOTH --create AND
 * env AUTOAI_APPS_CREATE=1. One agent per invocation (canary-first); on any
 * 401/403/422/other refusal it stops and reports verbatim — no retries across
 * agents or endpoints beyond the two attempts above. Refuses to overwrite an
 * existing key file unless --overwrite-key.
 *
 * Zero external npm dependencies (node:https, node:child_process for gh token).
 */
'use strict';
const fs = require('fs');
const path = require('path');
const https = require('https');
const { execFileSync } = require('child_process');
const { slugFor, buildManifest } = require('./github-apps-manifest.js');

const ROOT = path.join(__dirname, '..');
const DEFAULT_APPS_DIR = path.join(process.env.HOME || '', '.config', 'autoai', 'github-apps');

function guardCreate({ create, env }) {
  if (!create) return 'dry-run (pass --create to attempt creation)';
  if (env !== '1') return 'AUTOAI_APPS_CREATE=1 env not set (double-gate)';
  return null;
}

function buildCreatePayload(agent, permissions) {
  const m = buildManifest(agent, permissions);
  return {
    name: m.name,
    url: m.url,
    hook_attributes: { url: '', active: false },
    public: false,
    default_permissions: { ...permissions },
    default_events: []
  };
}

function parseCodeFromLocation(location) {
  if (!location) return null;
  const m = String(location).match(/[?&]code=([^&]+)/);
  return m ? decodeURIComponent(m[1]) : null;
}

function writeKeyFile(appsDir, agent, pem, { overwrite = false } = {}) {
  fs.mkdirSync(appsDir, { recursive: true, mode: 0o700 });
  const file = path.join(appsDir, `${agent}.pem`);
  if (fs.existsSync(file) && !overwrite) {
    throw new Error(`key file already exists, refusing to overwrite: ${file}`);
  }
  fs.writeFileSync(file, pem, { mode: 0o600 });
  fs.chmodSync(file, 0o600);
  return file;
}

function request({ method, hostname = 'api.github.com', path: urlPath, headers = {}, body = null }) {
  return new Promise((resolve, reject) => {
    const req = https.request({ hostname, path: urlPath, method, headers }, res => {
      let data = '';
      res.on('data', c => { data += c; });
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body: data }));
    });
    req.on('error', reject);
    if (body) req.write(body);
    req.end();
  });
}

function ghTokenInProcess() {
  return execFileSync('gh', ['auth', 'token'], { encoding: 'utf8' }).trim();
}

async function attemptCreate({ agent, permissions, appsDir, overwriteKey, token }) {
  const payload = buildCreatePayload(agent, permissions);
  const slug = slugFor(agent);
  // Attempt 1: direct REST creation (expected 404 per docs — evidence, not a retry loop).
  const direct = await request({
    method: 'POST', path: '/user/apps',
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json', 'Content-Type': 'application/json', 'User-Agent': 'autoai-apps-create' },
    body: JSON.stringify(payload)
  });
  if (direct.status === 201) {
    const created = JSON.parse(direct.body);
    let keyWritten = false;
    if (created.pem) { writeKeyFile(appsDir, agent, created.pem, { overwrite: overwriteKey }); keyWritten = true; }
    return { path: 'direct-api', status: direct.status, slug: created.slug || slug, app_id: created.id, client_id: created.client_id, key_written: keyWritten };
  }
  if (direct.status !== 404) {
    return { path: 'direct-api', status: direct.status, error: firstErrorLine(direct.body) };
  }
  // Attempt 2: manifest handshake — form POST carrying manifest JSON.
  const form = new URLSearchParams({ manifest: JSON.stringify(payload) }).toString();
  const hand = await request({
    method: 'POST', hostname: 'github.com', path: '/settings/apps/new',
    headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'autoai-apps-create' },
    body: form
  });
  const code = parseCodeFromLocation(hand.headers.location);
  if (!code) {
    return {
      path: 'manifest-handshake', status: hand.status,
      error: `no code in redirect (location: ${redactLocation(hand.headers.location)}) — browser consent/sudo step likely required; body class: ${bodyClass(hand.body)}`
    };
  }
  const conv = await request({
    method: 'POST', path: `/app-manifests/${encodeURIComponent(code)}/conversions`,
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/vnd.github+json', 'User-Agent': 'autoai-apps-create' }
  });
  if (conv.status !== 201) {
    return { path: 'manifest-conversion', status: conv.status, error: firstErrorLine(conv.body) };
  }
  const created = JSON.parse(conv.body);
  let keyWritten = false;
  if (created.pem) { writeKeyFile(appsDir, agent, created.pem, { overwrite: overwriteKey }); keyWritten = true; }
  return { path: 'manifest-conversion', status: conv.status, slug: created.slug || slug, app_id: created.id, client_id: created.client_id, key_written: keyWritten };
}

function firstErrorLine(body) {
  try {
    const j = JSON.parse(body);
    return String(j.message || JSON.stringify(j)).slice(0, 300);
  } catch { return String(body || '').replace(/\s+/g, ' ').slice(0, 300); }
}
function redactLocation(loc) {
  if (!loc) return '(none)';
  return String(loc).replace(/([?&]code=)[^&]+/, '$1<redacted>');
}
function bodyClass(body) {
  const s = String(body || '');
  if (/Sign in|login/i.test(s.slice(0, 4000))) return 'login-page';
  if (/sudo|confirm/i.test(s.slice(0, 4000))) return 'sudo/confirm-page';
  return s ? 'other-html' : 'empty';
}

async function main(argv) {
  const opts = { create: false, appsDir: DEFAULT_APPS_DIR, overwriteKey: false };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--create') opts.create = true;
    else if (a === '--dry-run') opts.create = false;
    else if (a === '--agent') opts.agent = argv[++i];
    else if (a === '--apps-dir') opts.appsDir = path.resolve(argv[++i]);
    else if (a === '--overwrite-key') opts.overwriteKey = true;
    else if (a === '--matrix') opts.matrix = path.resolve(argv[++i]);
    else { console.error(`unknown arg: ${a}`); return 2; }
  }
  const matrix = JSON.parse(fs.readFileSync(opts.matrix || path.join(ROOT, 'templates', 'github-apps-matrix.json'), 'utf8'));
  if (!opts.agent) { console.error('[create] REFUSED: --agent required (canary-first: one agent per run)'); return 2; }
  if (!matrix.agents[opts.agent]) { console.error(`[create] REFUSED: unknown agent ${opts.agent}`); return 2; }
  const permissions = matrix.agents[opts.agent];
  const payload = buildCreatePayload(opts.agent, permissions);

  const guard = guardCreate({ create: opts.create, env: process.env.AUTOAI_APPS_CREATE || '' });
  if (guard) {
    console.log(`[dry-run] agent=${opts.agent} slug=${slugFor(opts.agent)} guard=${guard}`);
    console.log(`[dry-run] planned creation payload: ${JSON.stringify(payload)}`);
    console.log('[dry-run] no network calls made, no key written. Live: --create with AUTOAI_APPS_CREATE=1.');
    return 0;
  }

  let token;
  try { token = ghTokenInProcess(); }
  catch (e) { console.error('[create] REFUSED: could not obtain device gh token in-process'); return 2; }
  if (!token) { console.error('[create] REFUSED: empty gh token'); return 2; }

  try {
    const result = await attemptCreate({ agent: opts.agent, permissions, appsDir: opts.appsDir, overwriteKey: opts.overwriteKey, token });
    if (result.error) {
      console.error(`[create] FAILED agent=${opts.agent} via=${result.path} status=${result.status} error=${result.error}`);
      return 1;
    }
    console.log(`[create] OK agent=${opts.agent} via=${result.path} status=${result.status} slug=${result.slug} app_id=${result.app_id} client_id=${result.client_id} key_file_written=${result.key_written}`);
    return 0;
  } catch (e) {
    // Never surface token/key material: only the sanitized first line of the OS error.
    console.error(`[create] FAILED agent=${opts.agent} error=${String(e.message || e).split('\n')[0].slice(0, 300)}`);
    return 1;
  }
}

if (require.main === module) {
  main(process.argv).then(c => process.exit(c)).catch(e => { console.error(`[create] ERROR: ${String(e.message || e).slice(0, 200)}`); process.exit(1); });
}

module.exports = { guardCreate, buildCreatePayload, parseCodeFromLocation, writeKeyFile, redactLocation };
