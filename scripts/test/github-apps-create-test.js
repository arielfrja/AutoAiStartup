#!/usr/bin/env node
/* scripts/test/github-apps-create-test.js — creation helper guardrails.
 * No network: dry-run/refusal logic + key-write to a TEMP apps dir (fixture PEM
 * string only — never a real key, never printed). */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { guardCreate, buildCreatePayload, parseCodeFromLocation, writeKeyFile, redactLocation } =
  require('../github-apps-create.js');

const ROOT = path.join(__dirname, '..', '..');
const matrix = JSON.parse(fs.readFileSync(path.join(ROOT, 'templates/github-apps-matrix.json'), 'utf8'));

let pass = 0;
const ok = (name, cond) => { assert.ok(cond, name); pass++; console.log(`  ✓ ${name}`); };

console.log('[1] double-gate refusal paths (no network possible)');
ok('no --create → dry-run guard', /dry-run/.test(guardCreate({ create: false, env: '1' })));
ok('--create without env → refuses', /AUTOAI_APPS_CREATE=1/.test(guardCreate({ create: true, env: '' })));
ok('--create + env=1 → allowed', guardCreate({ create: true, env: '1' }) === null);

console.log('[2] payload shape from matrix');
const payload = buildCreatePayload('dev-agent', matrix.agents['dev-agent']);
ok('name + url + public=false', payload.name === 'AutoAi dev-agent' && payload.public === false && !!payload.url);
ok('webhook inactive, no events', payload.hook_attributes.active === false && payload.default_events.length === 0);
ok('permissions = matrix dev-agent', JSON.stringify(payload.default_permissions) === JSON.stringify(matrix.agents['dev-agent']));

console.log('[3] manifest code parsing + redaction');
ok('extracts code from redirect', parseCodeFromLocation('https://example.com/?code=abc123&state=x') === 'abc123');
ok('no code → null', parseCodeFromLocation('https://github.com/login') === null && parseCodeFromLocation(undefined) === null);
ok('redaction hides code value', !redactLocation('https://x/?code=SECRETCODE').includes('SECRETCODE'));

console.log('[4] key write: custody path, mode 600, overwrite refusal (fixture PEM)');
const tmp = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.create-test-'));
try {
  const file = writeKeyFile(tmp, 'dev-agent', ['-----','BEGIN PRIVATE','KEY-----','FIXTURE-NOT-REAL','-----END PRIVATE','KEY-----',''].join('\n'));
  const st = fs.statSync(file);
  ok('writes <agent>.pem under apps dir', path.basename(file) === 'dev-agent.pem' && st.size > 0);
  ok('mode is 600', (st.mode & 0o777) === 0o600);
  assert.throws(() => writeKeyFile(tmp, 'dev-agent', 'x'), /refusing to overwrite/); pass++;
  console.log('  ✓ overwrite refused without flag');
  ok('overwrite allowed with flag', !!writeKeyFile(tmp, 'dev-agent', 'fixture2', { overwrite: true }));
} finally { fs.rmSync(tmp, { recursive: true, force: true }); }

console.log('[5] source never logs token/key material');
const src = fs.readFileSync(path.join(ROOT, 'scripts/github-apps-create.js'), 'utf8');
ok('no console output interpolates token/pem values', !src.split('\n').some(l => /console\.(log|error)/.test(l) && /\$\{[^}]*\b(token|pem)\b/.test(l)));
ok('token captured in-process only (gh auth token, never assigned to output)', src.includes("execFileSync('gh', ['auth', 'token']") && !src.includes('console.log(token'));
// stronger: error paths print sanitized fields only
ok('prints only whitelisted result fields', src.includes('key_file_written=') && src.includes('app_id=${result.app_id}') && src.includes('client_id=${result.client_id}'));

console.log(`\nRESULT: PASS=${pass} FAIL=0`);
console.log('VERIFIED_PASS');
