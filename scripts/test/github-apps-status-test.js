#!/usr/bin/env node
/* scripts/test/github-apps-status-test.js — SSOT status viewer (fixture only —
 * temp fixture config built from the real matrix, real keys never touched). */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { scanSecrets, buildReport, formatTable } = require('../github-apps-status.js');

const ROOT = path.join(__dirname, '..', '..');
const matrix = JSON.parse(fs.readFileSync(path.join(ROOT, 'templates/github-apps-matrix.json'), 'utf8'));

let pass = 0;
const ok = (name, cond) => { assert.ok(cond, name); pass++; console.log(`  ✓ ${name}`); };

function fixture({ tweak } = {}) {
  const cfg = {
    _secrets_note: 'non-secret inventory only; never tokens or keys',
    repo: 'acme/webapp',
    project: { owner: 'acme', owner_type: 'organization', number: 7, title: 'WebApp board', fields: {} },
    transports: {
      current: 'O1-trial-personal',
      board_transport: { kind: 'O2-machine-pat', machine_username: null, token_env: 'GH_TOKEN', pat_expiry_date: null },
      agent_identity: 'per-agent-github-apps'
    },
    identity: {
      agent_apps: Object.fromEntries(Object.entries(matrix.agents).map(([a, perms]) => [a, {
        app_slug: `autoai-${a}`, app_id: null, client_id: null, status: 'not_registered',
        installations: { 'acme/webapp': null }, key_env: `AUTOAI_APP_KEY_${a.toUpperCase().replace(/-/g, '_')}`,
        key_file: `${a}.pem`, permissions: Object.fromEntries(Object.entries(perms).filter(([, v]) => v !== 'none'))
      }]))
    }
  };
  if (tweak) tweak(cfg);
  return cfg;
}
const noKeys = () => false;
const someKeys = entry => entry.key_file === 'dev-agent.pem';

console.log('[1] full fixture renders one row per matrix agent (14, dynamic-from-config), healthy');
const r1 = buildReport(fixture(), matrix, { keyProbe: noKeys });
ok('rows == matrix agent count (14)', r1.rows.length === Object.keys(matrix.agents).length && r1.rows.length === 14);
ok('no schema errors on clean fixture', r1.errors.length === 0);
ok('no drift/warnings on exact snapshot', r1.warnings.length === 0);
ok('board line: project + PENDING machine', r1.board.project === 'acme#7' && r1.board.machine_username === 'PENDING');
ok('token_env/_secrets_note pointers NOT flagged secret', !r1.errors.some(e => e.includes('token_env')));

console.log('[2] pilot status transitions reflected');
const r2 = buildReport(fixture({ tweak: c => {
  c.identity.agent_apps['dev-agent'].status = 'installed';
  c.identity.agent_apps['dev-agent'].app_id = 111;
  c.identity.agent_apps['dev-agent'].installations['acme/webapp'] = 222;
  c.identity.agent_apps['tech-lead-agent'].status = 'verified';
}}), matrix, { keyProbe: someKeys });
const dev = r2.rows.find(r => r.agent === 'dev-agent');
ok('dev row: installed + ids', dev.status === 'installed' && dev.app_id === '111' && dev.installation === '222');
ok('dev key flagged PRESENT via probe', dev.key_present === true);
ok('tech-lead row: verified, key missing flagged', r2.rows.find(r => r.agent === 'tech-lead-agent').status === 'verified' &&
  r2.rows.find(r => r.agent === 'tech-lead-agent').key_present === false);
ok('table renders one line per agent + board line', formatTable(r2).split('\n').length >= Object.keys(matrix.agents).length + 3);

console.log('[3] drift flagged');
const r3 = buildReport(fixture({ tweak: c => { c.identity.agent_apps['dev-agent'].permissions.contents = 'read'; } }), matrix, { keyProbe: noKeys });
ok('permission drift warning', r3.warnings.some(w => w.includes('drift dev-agent') && w.includes('contents')));
ok('drifted row marked', r3.rows.find(r => r.agent === 'dev-agent').drift === true);

console.log('[4] secret-like fields rejected (schema error)');
const r4 = buildReport(fixture({ tweak: c => { c.identity.agent_apps['dev-agent'].token = 'gh' + 'p_' + 'a'.repeat(36); } }), matrix, { keyProbe: noKeys });
ok('token field flagged', r4.errors.some(e => e.includes('secret-like')));
const r5 = buildReport(fixture({ tweak: c => { c.notes = [
  '-----BEGIN RSA',
  'PRIVATE KEY-----'
].join(' '); } }), matrix, { keyProbe: noKeys });
ok('PEM value flagged anywhere', r5.errors.some(e => e.includes('token/private-key-like')));
ok('scanSecrets allowlist: _secrets_note + token_env clean',
  scanSecrets({ _secrets_note: 'x', token_env: 'GH_TOKEN', key_env: 'AUTOAI_APP_KEY_DEV_AGENT' }).length === 0);

console.log('[5] missing agent + placeholder warnings');
const r6 = buildReport(fixture({ tweak: c => { delete c.identity.agent_apps['qa-agent']; c.repo = '{{TARGET_REPO_OWNER}}/{{TARGET_REPO_NAME}}'; } }), matrix, { keyProbe: noKeys });
ok('missing agent is schema error', r6.errors.some(e => e.includes('missing agent in SSOT: qa-agent')));
ok('placeholder repo warned', r6.warnings.some(w => w.includes('unresolved placeholder')));

console.log('[6] fixture file round-trip via temp dir (no repo pollution)');
const tmp = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.status-test-'));
try {
  fs.mkdirSync(path.join(tmp, '.agile_system'), { recursive: true });
  fs.writeFileSync(path.join(tmp, '.agile_system', 'github-project.json'), JSON.stringify(fixture()));
  const loaded = JSON.parse(fs.readFileSync(path.join(tmp, '.agile_system', 'github-project.json'), 'utf8'));
  ok('fixture SSOT parses, matrix agent count (14)', Object.keys(loaded.identity.agent_apps).length === Object.keys(matrix.agents).length && Object.keys(loaded.identity.agent_apps).length === 14);
} finally { fs.rmSync(tmp, { recursive: true, force: true }); }

console.log(`\nRESULT: PASS=${pass} FAIL=0`);
console.log('VERIFIED_PASS');
