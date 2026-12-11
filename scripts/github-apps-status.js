#!/usr/bin/env node
/**
 * scripts/github-apps-status.js — one-pane GitHub-integration status (SSOT viewer).
 *
 * Reads the instance SSOT `.agile_system/github-project.json` (specs §12.6) plus
 * the framework defaults `templates/github-apps-matrix.json`, and prints ONE table:
 * fleet agents from the matrix (14; status, slug, app_id, installation for this repo, key present?),
 * the board-transport line, drift warnings (SSOT permissions vs matrix defaults),
 * and unresolved placeholders. Key check is EXISTENCE ONLY (basename under
 * ~/.config/autoai/github-apps/ or the path named by key_env) — key bytes and
 * tokens are never read or printed.
 *
 * Exit codes: 0 = healthy (warnings allowed), 2 = schema error (SSOT missing/
 * malformed, missing agents, or secret-like fields detected).
 * No network. Dry-run always.
 *
 * Usage: node scripts/github-apps-status.js [--project-root <path>] [--json]
 *        [--apps-dir <path>]   (default apps dir: $AUTOAI_GITHUB_APPS_DIR or ~/.config/autoai/github-apps)
 */
'use strict';
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');
const SECRET_KEY_RE = /token|private|secret|pem_content/i;
const SECRET_ALLOWLIST = new Set(['token_env', 'key_env', '_secrets_note']);
const TOKEN_VALUE_RE = /ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|gho_[A-Za-z0-9]{20,}|ghs_[A-Za-z0-9]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY-----/;

function scanSecrets(value, at = '') {
  const hits = [];
  if (value && typeof value === 'object') {
    for (const [k, v] of Object.entries(value)) {
      const p = at ? `${at}.${k}` : k;
      if (SECRET_KEY_RE.test(k) && !SECRET_ALLOWLIST.has(k) && v !== null && v !== undefined && v !== '') {
        hits.push(`${p} (secret-like field name with non-null value)`);
      }
      hits.push(...scanSecrets(v, p));
    }
  } else if (typeof value === 'string' && TOKEN_VALUE_RE.test(value)) {
    hits.push(`${at} (token/private-key-like value)`);
  }
  return hits;
}

function defaultKeyProbe(configDir) {
  return (entry) => {
    const candidates = [];
    if (entry.key_env && process.env[entry.key_env]) candidates.push(process.env[entry.key_env]);
    if (entry.key_file) candidates.push(path.join(configDir, path.basename(entry.key_file)));
    return candidates.some(c => { try { return fs.existsSync(c); } catch { return false; } });
  };
}

function buildReport(ssot, matrix, opts = {}) {
  const errors = [];
  const warnings = [];
  const repo = ssot.repo || '';
  if (/\{\{.*\}\}/.test(repo) || /\{\{.*\}\}/.test(String((ssot.project || {}).owner || ''))) {
    warnings.push(`unresolved placeholder in repo/project owner: repo=${repo}`);
  }
  const secretHits = scanSecrets(ssot);
  for (const h of secretHits) errors.push(`secret-like content in SSOT: ${h}`);

  const apps = (ssot.identity && ssot.identity.agent_apps) || {};
  const expected = Object.keys(matrix.agents);
  for (const a of expected) if (!apps[a]) errors.push(`missing agent in SSOT: ${a}`);
  for (const a of Object.keys(apps)) if (!expected.includes(a)) warnings.push(`unknown agent in SSOT (not in matrix): ${a}`);

  const probe = opts.keyProbe || defaultKeyProbe(opts.appsDir || path.join(process.env.HOME || '', '.config/autoai/github-apps'));
  const rows = expected.map(agent => {
    const e = apps[agent] || {};
    const perms = e.permissions || {};
    const drift = [];
    for (const [k, v] of Object.entries(matrix.agents[agent])) {
      const expected = v === 'none' ? undefined : v; // none == absent in effective snapshot
      if (perms[k] !== expected) drift.push(`${k}: ssot=${perms[k] ?? '(absent)'} matrix=${v}`);
    }
    for (const k of Object.keys(perms)) if (!(k in matrix.agents[agent]) && k !== 'metadata') drift.push(`${k}: ssot-extra`);
    if (drift.length) warnings.push(`drift ${agent}: ${drift.join('; ')}`);
    return {
      agent,
      status: e.status || '(missing)',
      app_slug: e.app_slug || '(none)',
      app_id: (e.app_id === null || e.app_id === undefined) ? '—' : String(e.app_id),
      installation: (e.installations && e.installations[repo] !== null && e.installations[repo] !== undefined)
        ? String(e.installations[repo]) : '—',
      key_file: e.key_file || '(none)',
      key_present: apps[agent] ? probe(e) : false,
      drift: drift.length > 0
    };
  });

  const bt = (ssot.transports && ssot.transports.board_transport) || {};
  const board = {
    repo,
    project: `${(ssot.project || {}).owner || '?'}#${(ssot.project || {}).number ?? '(unset)'}`,
    project_title: (ssot.project || {}).title || '',
    current_transport: (ssot.transports && ssot.transports.current) || '(unset)',
    machine_username: bt.machine_username || 'PENDING',
    pat_expiry_date: bt.pat_expiry_date || 'PENDING',
    agent_identity: (ssot.transports && ssot.transports.agent_identity) || '(unset)'
  };
  return { repo, board, rows, warnings, errors };
}

function formatTable(report) {
  const lines = [];
  lines.push(`SSOT: repo=${report.repo}  board=${report.board.project} "${report.board.project_title}"`);
  lines.push(`Board transport: current=${report.board.current_transport} | O2 machine=${report.board.machine_username} pat_expires=${report.board.pat_expiry_date} | agent_identity=${report.board.agent_identity}`);
  const w = { agent: 24, status: 15, slug: 28, app: 10, inst: 13, key: 22 };
  const row = r => `${r.agent.padEnd(w.agent)} ${r.status.padEnd(w.status)} ${r.app_slug.padEnd(w.slug)} ${String(r.app_id).padEnd(w.app)} ${String(r.installation).padEnd(w.inst)} ${r.key_file.padEnd(w.key)} ${r.key_present ? 'PRESENT' : 'missing'}${r.drift ? ' DRIFT' : ''}`;
  lines.push(`${'AGENT'.padEnd(w.agent)} ${'STATUS'.padEnd(w.status)} ${'APP SLUG'.padEnd(w.slug)} ${'APP_ID'.padEnd(w.app)} ${'INSTALL'.padEnd(w.inst)} ${'KEY FILE'.padEnd(w.key)}`);
  for (const r of report.rows) lines.push(row(r));
  for (const warn of report.warnings) lines.push(`WARNING: ${warn}`);
  for (const err of report.errors) lines.push(`SCHEMA-ERROR: ${err}`);
  return lines.join('\n');
}

function main(argv) {
  let projectRoot = ROOT;
  let json = false;
  let appsDir = process.env.AUTOAI_GITHUB_APPS_DIR || path.join(process.env.HOME || '', '.config/autoai/github-apps');
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--project-root') projectRoot = path.resolve(argv[++i]);
    else if (a === '--json') json = true;
    else if (a === '--apps-dir') appsDir = path.resolve(argv[++i]);
    else { console.error(`unknown arg: ${a}`); return 2; }
  }
  const ssotPath = path.join(projectRoot, '.agile_system', 'github-project.json');
  const matrixPath = path.join(ROOT, 'templates', 'github-apps-matrix.json');
  if (!fs.existsSync(ssotPath)) { console.error(`[status] REFUSED: SSOT not found: ${ssotPath} (generate via /startup-init)`); return 2; }
  let ssot, matrix;
  try { ssot = JSON.parse(fs.readFileSync(ssotPath, 'utf8')); }
  catch (e) { console.error(`[status] REFUSED: SSOT malformed JSON: ${e.message}`); return 2; }
  try { matrix = JSON.parse(fs.readFileSync(matrixPath, 'utf8')); }
  catch (e) { console.error(`[status] REFUSED: matrix template unreadable: ${e.message}`); return 2; }
  const report = buildReport(ssot, matrix, { appsDir });
  if (json) console.log(JSON.stringify(report, null, 2));
  else console.log(formatTable(report));
  return report.errors.length ? 2 : 0;
}

if (require.main === module) process.exit(main(process.argv));

module.exports = { scanSecrets, buildReport, formatTable, defaultKeyProbe };
