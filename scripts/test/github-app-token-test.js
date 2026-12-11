#!/usr/bin/env node
/* scripts/test/github-app-token-test.js — per-agent GitHub Apps: JWT (fixture RSA
 * key only, never a real key), manifest determinism, matrix coverage/privilege.
 * Run: node scripts/test/github-app-token-test.js ; exits 0 + VERIFIED_PASS. */
'use strict';
const assert = require('assert');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { createJwt, verifyJwt, decodeJwt, resolveInventory, shouldResolveRepoBeforeMint } = require('../github-app-token.js');
const { execFileSync } = require('child_process');
const { slugFor, buildManifest, buildRegistrationUrl, selectAgents, buildEntries } =
  require('../github-apps-manifest.js');

const ROOT = path.join(__dirname, '..', '..');
const matrix = JSON.parse(fs.readFileSync(path.join(ROOT, 'templates/github-apps-matrix.json'), 'utf8'));

let pass = 0;
const ok = (name, cond) => { assert.ok(cond, name); pass++; console.log(`  ✓ ${name}`); };

console.log('[1] permission matrix covers all 14 agents, least-privilege invariants');
const AGENTS = ['ceo-agent','cmo-agent','cs-agent','chief-scientist-agent',
  'research-scientist-agent','po-agent','ux-agent','tech-lead-agent',
  'sm-agent','dev-agent','qa-agent','devops-agent','security-agent','agentops-agent'];
ok('exactly the 14 agents', AGENTS.every(a => matrix.agents[a]) && Object.keys(matrix.agents).length === 14);
ok('all permission values are read|write|none', Object.values(matrix.agents).every(p =>
  Object.values(p).every(v => v === 'read' || v === 'write' || v === 'none')));
ok('tech-lead contents=write (approvals COUNT — installation-level rule)',
  matrix.agents['tech-lead-agent'].contents === 'write' && matrix.agents['tech-lead-agent'].pull_requests === 'write');
ok('dev contents+PR write, workflows none (only none|write exist; devops-only gate)',
  matrix.agents['dev-agent'].contents === 'write' && matrix.agents['dev-agent'].workflows === 'none');
ok('no workflows:read anywhere (invalid value on GitHub)',
  Object.values(matrix.agents).every(p => p.workflows !== 'read'));
ok('manifest omits none-valued permissions',
  !('workflows' in buildEntries(matrix, ['dev-agent'])[0].manifest.default_permissions));
ok('devops workflows+actions write', matrix.agents['devops-agent'].workflows === 'write' && matrix.agents['devops-agent'].actions === 'write');
ok('cs issues write, contents read (no code write)', matrix.agents['cs-agent'].issues === 'write' && matrix.agents['cs-agent'].contents === 'read');
ok('executives/researchers/fleet read-mostly (no contents write)',
  ['ceo-agent','cmo-agent','cs-agent','chief-scientist-agent','research-scientist-agent','sm-agent','security-agent','agentops-agent']
    .every(a => matrix.agents[a].contents === 'read'));
ok('security Q6 least-privilege exactly (contents:read, issues:write, pull_requests:read, actions:read, checks:read)',
  JSON.stringify(matrix.agents['security-agent']) === JSON.stringify({contents:'read',issues:'write',pull_requests:'read',actions:'read',checks:'read'}));
ok('agentops least-privilege read-mostly + issues:write only (no writes to contents/PR/workflows)',
  matrix.agents['agentops-agent'].contents === 'read' && matrix.agents['agentops-agent'].issues === 'write' &&
  matrix.agents['agentops-agent'].pull_requests === 'read' && !('workflows' in matrix.agents['agentops-agent']));
ok('no projects permission anywhere (user Projects = O2 PAT transport, dual-transport)', 
  Object.values(matrix.agents).every(p => !('projects' in p) && !('organization_projects' in p)));

console.log('[2] selection: pilot trio default, --all, single agent');
ok('default = pilot trio', JSON.stringify(selectAgents(matrix)) === JSON.stringify(['dev-agent','tech-lead-agent','devops-agent']));
ok('--all = 14', selectAgents(matrix, { all: true }).length === AGENTS.length && AGENTS.length === 14);
ok('--agent single', selectAgents(matrix, { agent: 'qa-agent' })[0] === 'qa-agent');
assert.throws(() => selectAgents(matrix, { agent: 'nope-agent' }), /unknown agent/); pass++;
console.log('  ✓ unknown agent rejected');

console.log('[3] manifest + URL generation is deterministic');
const e1 = buildEntries(matrix, ['dev-agent']);
const e2 = buildEntries(matrix, ['dev-agent']);
ok('deterministic entries (deep-equal on regeneration)', JSON.stringify(e1) === JSON.stringify(e2));
ok('slug pattern autoai-<agent>', slugFor('dev-agent') === 'autoai-dev-agent' && e1[0].slug === 'autoai-dev-agent');
ok('manifest: webhooks inactive, no events (v1)', e1[0].manifest.hook_attributes.active === false && e1[0].manifest.default_events.length === 0);
ok('manifest: public=false (owner-only apps)', e1[0].manifest.public === false);
ok('manifest permissions match matrix (none-valued omitted)', JSON.stringify(e1[0].manifest.default_permissions) ===
  JSON.stringify(Object.fromEntries(Object.entries(matrix.agents['dev-agent']).filter(([, v]) => v !== 'none'))));
const url = buildRegistrationUrl('dev-agent', matrix.agents['dev-agent']);
ok('registration URL prefills name + permissions',
  url.startsWith('https://github.com/settings/apps/new?') && url.includes('name=autoai-dev-agent') && url.includes('contents=write') && url.includes('pull_requests=write'));

console.log('[4] JWT: fixture RSA keypair only — structure, claims, signature');
const pair = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const priv = pair.privateKey.export({ type: 'pkcs8', format: 'pem' });
const pub = pair.publicKey.export({ type: 'spki', format: 'pem' });
const now = 1700000000;
const { jwt, header, claims } = createJwt({ issuer: '12345', keyPem: priv, nowSec: now });
ok('3 segments, RS256 header', jwt.split('.').length === 3 && header.alg === 'RS256' && header.typ === 'JWT');
ok('claims: iss + iat(exp-60 skew) + exp ≤600s window', claims.iss === '12345' && claims.iat === now - 60 && claims.exp - claims.iat === 600);
ok('signature verifies with fixture public key', verifyJwt(jwt, pub) === true);
const tampered = jwt.slice(0, -2) + (jwt.endsWith('aa') ? 'bb' : 'aa');
ok('tampered signature rejected', verifyJwt(tampered, pub) === false);
const decoded = decodeJwt(jwt);
ok('decode round-trips header/claims', decoded.claims.iss === '12345' && decoded.header.alg === 'RS256');
const pair2 = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
ok('wrong key rejects', verifyJwt(jwt, pair2.publicKey.export({ type: 'spki', format: 'pem' })) === false);

console.log('[5] SSOT key resolution precedence + repo-lookup planning');
{
  const tmp = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.tok-test-'));
  try {
    const appsDir = path.join(tmp, 'apps'); fs.mkdirSync(appsDir, { recursive: true });
    fs.writeFileSync(path.join(appsDir, 'dev-agent.pem'), 'fixture-not-real');
    const cfgPath = path.join(tmp, 'github-project.json');
    fs.writeFileSync(cfgPath, JSON.stringify({ identity: { agent_apps: { 'dev-agent': {
      app_slug: 'autoai-dev-agent', app_id: 42, client_id: 'IvXXXX', key_env: 'AUTOAI_APP_KEY_DEV_AGENT',
      key_file: 'dev-agent.pem', installations: { 'acme/webapp': 777 }, permissions: {} } } } }));
    const saved = process.env.AUTOAI_APP_KEY_DEV_AGENT; delete process.env.AUTOAI_APP_KEY_DEV_AGENT;
    const viaSsot = resolveInventory({ agent: 'dev-agent', config: cfgPath, appsDir });
    ok('SSOT key_file resolves under apps dir', viaSsot.keyPath === path.join(appsDir, 'dev-agent.pem') && viaSsot.keySource === 'ssot');
    ok('SSOT supplies app_id + installation via repo', viaSsot.appId === 42 && resolveInventory({ agent: 'dev-agent', config: cfgPath, appsDir, repo: 'acme/webapp' }).installationId === 777);
    process.env.AUTOAI_APP_KEY_DEV_AGENT = '/env/path.pem';
    ok('env beats SSOT', resolveInventory({ agent: 'dev-agent', config: cfgPath, appsDir }).keyPath === '/env/path.pem');
    ok('flag beats env', resolveInventory({ agent: 'dev-agent', config: cfgPath, appsDir, key: '/flag.pem' }).keyPath === '/flag.pem');
    if (saved === undefined) delete process.env.AUTOAI_APP_KEY_DEV_AGENT; else process.env.AUTOAI_APP_KEY_DEV_AGENT = saved;
    ok('installation-id present → NO bare-JWT repo pre-lookup', shouldResolveRepoBeforeMint({ installationId: 777, repo: 'acme/webapp' }) === false);
    ok('no installation-id + repo → legacy pre-lookup', shouldResolveRepoBeforeMint({ installationId: null, repo: 'acme/webapp' }) === true);
    ok('no repo → no pre-lookup', shouldResolveRepoBeforeMint({ installationId: null, repo: null }) === false);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

console.log('[6] CLI dry-run stdout purity + --json shape (fixture key, no network)');
{
  const helper = path.join(ROOT, 'scripts', 'github-app-token.js');
  const out = execFileSync('node', [helper, '--agent', 'dev-agent', '--app-id', '42', '--fixture-key', '--dry-run'], { encoding: 'utf8' });
  ok('default dry-run stdout has no token material', !/(ghs_|gho_|ghp_|github_pat_)/.test(out) && out.includes('signature_valid=true'));
  const jout = execFileSync('node', [helper, '--agent', 'dev-agent', '--app-id', '42', '--fixture-key', '--dry-run', '--json'], { encoding: 'utf8' });
  const j = JSON.parse(jout);
  ok('--json dry-run shape {agent,app_slug,token:null,expires_at:null,key_source:fixture}',
    j.agent === 'dev-agent' && j.app_slug === 'autoai-dev-agent' && j.token === null && j.expires_at === null && j.key_source === 'fixture');
}

console.log(`\nRESULT: PASS=${pass} FAIL=0`);
console.log('VERIFIED_PASS');
