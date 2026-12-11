#!/usr/bin/env node
/**
 * scripts/github-app-token.js — per-agent GitHub App installation-token minter.
 *
 * Given an agent's App inventory (app_id/client_id, private key path, installation
 * id for the target repo), mints an RS256 JWT (node:crypto only), exchanges it at
 * POST /app/installations/{id}/access_tokens, and prints the resulting
 * installation token to STDOUT ONLY (for `GH_TOKEN=$(node …) gh …` capture).
 * The private key and token are NEVER logged. Keys live OUTSIDE any repo
 * (default ~/.config/autoai/github-apps/<agent>.pem, chmod 600, PO-placed).
 *
 * Modes:
 *   --dry-run (default): NO network. Builds + signs a JWT and self-checks the
 *     signature. With a real --key it signs with that key (prints claims only,
 *     never the JWT). With --fixture-key it generates an ephemeral RSA keypair
 *     in memory (test mode), signs, verifies, prints claims + VALID. Without any
 *     key it prints claims + UNSIGNED (no signature possible).
 *   (live): requires --agent, resolvable app_id/client_id + installation id, and
 *     a key via --key or env AUTOAI_APP_KEY_<AGENT>. Refuses loudly otherwise.
 *
 * Inventory resolution: --app-id/--client-id/--installation-id flags win; else
 * --config <instance github-project.json> identity.agent_apps[<agent>] supplies
 * app_id/client_id/installations[<repo>]. Key precedence: --key > env
 * AUTOAI_APP_KEY_<AGENT> (or SSOT key_env) > SSOT key_file basename under the
 * custody apps dir (~/.config/autoai/github-apps/ or --apps-dir /
 * AUTOAI_GITHUB_APPS_DIR). Expiry surfacing: `[token] expires_at=…` always on
 * STDERR (capture-safe); --json additionally prints {token,expires_at,agent,
 * app_slug} JSON to stdout (opt-in; default stdout remains the pure token).
 * Repo narrowing: with --installation-id the bare-JWT GET /repos pre-step is
 * SKIPPED (401s) — mint installation-scoped, resolve id via
 * GET /installation/repositories, re-mint with repository_ids (refuses if the
 * repo is not in the installation). Without --installation-id the legacy
 * bare-JWT repo lookup path is kept.
 *
 * Zero external npm dependencies (node:crypto + node:https).
 */
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const https = require('https');

function b64url(input) {
  return Buffer.from(input).toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function createJwt({ issuer, keyPem, nowSec }) {
  const header = { alg: 'RS256', typ: 'JWT' };
  const iat = Math.floor(nowSec) - 60;           // clock-skew allowance (GitHub docs)
  const exp = iat + 600;                          // ≤10 min JWT lifetime
  const claims = { iat, exp, iss: String(issuer) };
  const signingInput = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(claims))}`;
  const signer = crypto.createSign('RSA-SHA256');
  signer.update(signingInput);
  const signature = b64url(signer.sign(keyPem));
  return { jwt: `${signingInput}.${signature}`, header, claims, signingInput, signature };
}

function verifyJwt(jwt, publicKeyPem) {
  const [h, p, s] = jwt.split('.');
  const verifier = crypto.createVerify('RSA-SHA256');
  verifier.update(`${h}.${p}`);
  return verifier.verify(publicKeyPem, Buffer.from(s.replace(/-/g, '+').replace(/_/g, '/'), 'base64'));
}

function decodeJwt(jwt) {
  const [h, p] = jwt.split('.');
  const dec = seg => JSON.parse(Buffer.from(seg.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8'));
  return { header: dec(h), claims: dec(p) };
}

function agentEnvKey(agent) {
  return `AUTOAI_APP_KEY_${agent.toUpperCase().replace(/-/g, '_')}`;
}

function appsDirDefault(opts = {}) {
  return opts.appsDir || process.env.AUTOAI_GITHUB_APPS_DIR ||
    path.join(process.env.HOME || '', '.config', 'autoai', 'github-apps');
}

// Key resolution precedence: --key flag > env AUTOAI_APP_KEY_<AGENT> (or SSOT
// key_env) > SSOT key_file basename under the custody apps dir.
function resolveInventory(opts) {
  const out = {
    appId: opts.appId || null,
    clientId: opts.clientId || null,
    installationId: opts.installationId || null,
    keyPath: opts.key || null,
    keySource: opts.key ? 'flag' : null,
    appSlug: null,
    appsDir: appsDirDefault(opts)
  };
  if (opts.config) {
    const cfg = JSON.parse(fs.readFileSync(opts.config, 'utf8'));
    const entry = cfg.identity && cfg.identity.agent_apps && cfg.identity.agent_apps[opts.agent];
    if (!entry) throw new Error(`agent "${opts.agent}" not in identity.agent_apps of ${opts.config}`);
    out.appId = out.appId || entry.app_id;
    out.clientId = out.clientId || entry.client_id;
    out.appSlug = entry.app_slug || null;
    if (opts.repo && entry.installations && entry.installations[opts.repo]) {
      out.installationId = out.installationId || entry.installations[opts.repo];
    }
    const envName = entry.key_env || agentEnvKey(opts.agent);
    out.keyEnv = envName;
    if (!out.keyPath && process.env[envName]) { out.keyPath = process.env[envName]; out.keySource = 'env'; }
    if (!out.keyPath && entry.key_file) {
      out.keyPath = path.join(out.appsDir, path.basename(entry.key_file));
      out.keySource = 'ssot';
    }
  }
  if (!out.keyPath && process.env[agentEnvKey(opts.agent)]) {
    out.keyPath = process.env[agentEnvKey(opts.agent)];
    out.keySource = 'env';
  }
  if (!out.appId && !out.clientId) throw new Error('no app_id/client_id (flags or --config identity.agent_apps)');
  return out;
}

// With an installation id we must NOT pre-resolve the repo via bare-JWT
// GET /repos (401 — probe-verified): mint installation-scoped first, then
// narrow by repository_ids from GET /installation/repositories.
function shouldResolveRepoBeforeMint({ installationId, repo }) {
  return !!repo && !installationId;
}

function httpsJson(method, urlPath, { headers = {}, body = null } = {}) {
  return new Promise((resolve, reject) => {
    const req = https.request({
      hostname: 'api.github.com', path: urlPath, method,
      headers: { Accept: 'application/vnd.github+json', 'User-Agent': 'autoai-github-app-token', ...headers }
    }, res => {
      let data = '';
      res.on('data', c => { data += c; });
      res.on('end', () => resolve({ status: res.statusCode, body: data ? JSON.parse(data) : {} }));
    });
    req.on('error', reject);
    if (body) req.write(JSON.stringify(body));
    req.end();
  });
}

async function mintLive({ jwt, installationId, repo, repoId, permissions }) {
  const payload = {};
  if (repoId) payload.repository_ids = [repoId];
  else if (repo) payload.repositories = [repo.split('/')[1]];
  if (permissions && Object.keys(permissions).length) payload.permissions = permissions;
  const res = await httpsJson('POST', `/app/installations/${installationId}/access_tokens`, {
    headers: { Authorization: `Bearer ${jwt}` },
    body: Object.keys(payload).length ? payload : null
  });
  if (res.status >= 300 || !res.body.token) {
    throw new Error(`mint failed HTTP ${res.status}: ${JSON.stringify(res.body).slice(0, 300)}`);
  }
  return res.body;
}

async function main(argv) {
  const opts = { dryRun: true, fixtureKey: false, permissions: {} };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--dry-run') opts.dryRun = true;
    else if (a === '--live') opts.dryRun = false;
    else if (a === '--fixture-key') opts.fixtureKey = true;
    else if (a === '--agent') opts.agent = argv[++i];
    else if (a === '--app-id') opts.appId = argv[++i];
    else if (a === '--client-id') opts.clientId = argv[++i];
    else if (a === '--installation-id') opts.installationId = argv[++i];
    else if (a === '--key') opts.key = argv[++i];
    else if (a === '--config') opts.config = argv[++i];
    else if (a === '--repo') opts.repo = argv[++i];
    else if (a === '--permission') { const [k, v] = argv[++i].split('='); opts.permissions[k] = v; }
    else if (a === '--apps-dir') opts.appsDir = argv[++i];
    else if (a === '--json') opts.json = true;
    else { console.error(`unknown arg: ${a}`); return 2; }
  }
  if (!opts.agent) { console.error('[token] REFUSED: --agent required (e.g. dev-agent)'); return 2; }

  let inv;
  try { inv = resolveInventory(opts); }
  catch (e) { console.error(`[token] REFUSED: ${e.message}`); return 2; }
  const issuer = inv.clientId || inv.appId;

  if (opts.dryRun) {
    const now = Date.now() / 1000;
    let keyPem = null, pubPem = null, mode = 'UNSIGNED';
    if (opts.fixtureKey) {
      const pair = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
      keyPem = pair.privateKey.export({ type: 'pkcs8', format: 'pem' });
      pubPem = pair.publicKey.export({ type: 'spki', format: 'pem' });
      mode = 'FIXTURE';
    } else if (inv.keyPath && fs.existsSync(inv.keyPath)) {
      keyPem = fs.readFileSync(inv.keyPath, 'utf8');
      mode = 'REAL-KEY (signature not printed)';
    }
    if (!keyPem) {
      const unsigned = createJwtUnsigned(issuer, now);
      if (opts.json) {
        console.log(JSON.stringify({ agent: opts.agent, app_slug: inv.appSlug || slugFromAgent(opts.agent), dry_run: true, token: null, expires_at: null, key_source: inv.keySource || 'none', header: unsigned.header, claims: unsigned.claims, signature_valid: false }));
      } else {
        console.log(`[dry-run] agent=${opts.agent} mode=${mode} key_source=${inv.keySource || 'none'} header=${JSON.stringify(unsigned.header)} claims=${JSON.stringify(unsigned.claims)}`);
        console.log('[dry-run] no key available — JWT NOT signed, no network calls made.');
      }
      return 0;
    }
    const { jwt, header, claims } = createJwt({ issuer, keyPem, nowSec: now });
    let valid = 'n/a';
    if (pubPem) valid = String(verifyJwt(jwt, pubPem));
    if (opts.json) {
      console.log(JSON.stringify({ agent: opts.agent, app_slug: inv.appSlug || slugFromAgent(opts.agent), dry_run: true, token: null, expires_at: null, key_source: opts.fixtureKey ? 'fixture' : (inv.keySource || 'none'), header, claims, signature_valid: valid === 'true' }));
    } else {
      console.log(`[dry-run] agent=${opts.agent} mode=${mode} key_source=${opts.fixtureKey ? 'fixture' : (inv.keySource || 'none')} header=${JSON.stringify(header)} claims=${JSON.stringify(claims)} signature_valid=${valid}`);
      console.log('[dry-run] JWT/token NOT printed. Live mint: remove --dry-run (requires --installation-id).');
    }
    return 0;
  }

  // Live path — PO-authorized pilot only; refuses unless fully configured.
  if (!inv.installationId) { console.error('[token] REFUSED: no installation id (flag or config installations[<repo>])'); return 2; }
  if (!inv.keyPath || !fs.existsSync(inv.keyPath)) {
    console.error(`[token] REFUSED: key file not found (${inv.keyPath || 'set --key or ' + agentEnvKey(opts.agent)}) — keys are PO-placed, never in-repo`);
    return 2;
  }
  const keyPem = fs.readFileSync(inv.keyPath, 'utf8');
  const { jwt } = createJwt({ issuer, keyPem, nowSec: Date.now() / 1000 });
  let minted;
  if (shouldResolveRepoBeforeMint(inv)) {
    // No installation id yet (legacy path): resolve repo id first (bare JWT).
    const r = await httpsJson('GET', `/repos/${opts.repo}`, { headers: { Authorization: `Bearer ${jwt}` } });
    if (r.status >= 300) { console.error(`[token] REFUSED: cannot resolve repo id for ${opts.repo} (HTTP ${r.status})`); return 2; }
    minted = await mintLive({ jwt, installationId: inv.installationId, repoId: r.body.id, permissions: opts.permissions });
  } else if (opts.repo) {
    // Installation id present: NEVER bare-JWT GET /repos (401). Mint
    // installation-scoped token, resolve the repo id from
    // GET /installation/repositories, then re-mint narrowed by repository_ids.
    const first = await mintLive({ jwt, installationId: inv.installationId, permissions: opts.permissions });
    const lr = await httpsJson('GET', '/installation/repositories', { headers: { Authorization: `Bearer ${first.token}` } });
    if (lr.status >= 300) { console.error(`[token] REFUSED: cannot list installation repositories (HTTP ${lr.status})`); return 2; }
    const match = (lr.body.repositories || []).find(r => r.full_name === opts.repo);
    if (!match) { console.error(`[token] REFUSED: repo ${opts.repo} is not in this installation (refusing to widen to installation-scope)`); return 2; }
    minted = await mintLive({ jwt, installationId: inv.installationId, repoId: match.id, permissions: opts.permissions });
  } else {
    minted = await mintLive({ jwt, installationId: inv.installationId, permissions: opts.permissions });
  }
  const slug = inv.appSlug || slugFromAgent(opts.agent);
  console.error(`[token] expires_at=${minted.expires_at || '(absent)'} agent=${opts.agent} app_slug=${slug} key_source=${inv.keySource || '?'}`);
  if (opts.json) {
    console.log(JSON.stringify({ token: minted.token, expires_at: minted.expires_at || null, agent: opts.agent, app_slug: slug }));
  } else {
    process.stdout.write(minted.token); // stdout ONLY — capture via $(…) into GH_TOKEN
  }
  return 0;
}

function slugFromAgent(agent) { return `autoai-${agent}`; }

function createJwtUnsigned(issuer, nowSec) {
  const header = { alg: 'RS256', typ: 'JWT' };
  const iat = Math.floor(nowSec) - 60;
  return { header, claims: { iat, exp: iat + 600, iss: String(issuer) } };
}

if (require.main === module) {
  main(process.argv).then(code => process.exit(code)).catch(e => { console.error(`[token] ERROR: ${e.message}`); process.exit(1); });
}

module.exports = { createJwt, verifyJwt, decodeJwt, resolveInventory, agentEnvKey, createJwtUnsigned, shouldResolveRepoBeforeMint, appsDirDefault };
