#!/usr/bin/env node
/**
 * scripts/github-apps-manifest.js — per-agent GitHub App manifest/URL generator.
 *
 * Reads templates/github-apps-matrix.json (least-privilege permissions per agent,
 * specs.md §12.6 addendum / docs/strategy/github-apps-per-agent.md) and emits, per
 * agent: the App manifest JSON (for the manifest POST flow) and a registration URL
 * with URL parameters pre-filled (simpler PO-alone path: PO opens link, confirms
 * name + clicks Create, downloads private key from the app settings page).
 *
 * SAFETY: generation only. No network, no registration, no key handling. Dry-run
 * is the only mode (there is no live mode in this script).
 *
 * Usage:
 *   node scripts/github-apps-manifest.js [--agent dev-agent | --all]
 *                                        [--matrix <path>] [--format summary|json|manifest|url]
 *   default group = pilot trio (dev-agent, tech-lead-agent, devops-agent)
 *
 * Zero external npm dependencies.
 */
'use strict';
const fs = require('fs');
const path = require('path');

const ROOT = path.join(__dirname, '..');

function readJson(p) { return JSON.parse(fs.readFileSync(p, 'utf8')); }

function slugFor(agent) { return `autoai-${agent}`; }

function buildManifest(agent, permissions, opts = {}) {
  return {
    name: `AutoAi ${agent}`,
    url: opts.homepageUrl || 'https://github.com/arielfrja/AutoAiStartup',
    hook_attributes: { url: '', active: false },
    public: false,
    // "none" = permission not granted (e.g. workflows offers only none|write) — omit, don't send read.
    default_permissions: Object.fromEntries(Object.entries(permissions).filter(([, v]) => v !== 'none')),
    default_events: []
  };
}

// URL-parameter registration prefill (docs: "Registering a GitHub App using URL
// parameters") — GET link prefills the form; PO confirms name and creates.
function buildRegistrationUrl(agent, permissions, opts = {}) {
  const base = opts.owner
    ? `https://github.com/organizations/${opts.owner}/settings/apps/new`
    : 'https://github.com/settings/apps/new';
  const params = new URLSearchParams();
  params.set('name', slugFor(agent));
  params.set('description', `AutoAiStartup ${agent} identity (per-agent GitHub App, specs §12.6)`);
  params.set('homepage_url', opts.homepageUrl || 'https://github.com/arielfrja/AutoAiStartup');
  params.set('webhook_active', 'false');
  params.set('public', 'false');
  for (const [k, v] of Object.entries(permissions)) if (v !== 'none') params.set(k, v);
  return `${base}?${params.toString()}`;
}

function selectAgents(matrix, { agent = null, all = false } = {}) {
  if (agent) {
    if (!matrix.agents[agent]) throw new Error(`unknown agent: ${agent} (have: ${Object.keys(matrix.agents).join(', ')})`);
    return [agent];
  }
  if (all) return Object.keys(matrix.agents);
  return matrix.pilot_trio.slice();
}

function buildEntries(matrix, selection, opts = {}) {
  return selection.map(agent => ({
    agent,
    slug: slugFor(agent),
    permissions: matrix.agents[agent],
    manifest: buildManifest(agent, matrix.agents[agent], opts),
    registration_url: buildRegistrationUrl(agent, matrix.agents[agent], opts)
  }));
}

function main(argv) {
  let matrixPath = path.join(ROOT, 'templates', 'github-apps-matrix.json');
  let agent = null, all = false, format = 'summary';
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--matrix') matrixPath = path.resolve(argv[++i]);
    else if (a === '--agent') agent = argv[++i];
    else if (a === '--all') all = true;
    else if (a === '--format') format = argv[++i];
    else if (a === '--dry-run') { /* only mode */ }
    else { console.error(`unknown arg: ${a}`); process.exit(2); }
  }
  const matrix = readJson(matrixPath);
  let entries;
  try { entries = buildEntries(matrix, selectAgents(matrix, { agent, all })); }
  catch (e) { console.error(`[manifest] REFUSED: ${e.message}`); return 2; }

  if (format === 'json') {
    console.log(JSON.stringify(entries, null, 2));
  } else if (format === 'manifest') {
    for (const e of entries) console.log(`# ${e.agent}\n${JSON.stringify(e.manifest)}`);
  } else if (format === 'url') {
    for (const e of entries) console.log(`${e.agent}\t${e.registration_url}`);
  } else {
    console.log(`[dry-run] ${entries.length} app(s) — generation only, no registration performed`);
    for (const e of entries) {
      console.log(`\n== ${e.agent} (slug: ${e.slug}) permissions: ${JSON.stringify(e.permissions)}`);
      console.log(`   registration URL (PO opens, confirms name, Create GitHub App, then "Generate a private key"):`);
      console.log(`   ${e.registration_url}`);
    }
    console.log('\n[manifest-flow alternative] POST the manifest JSON to https://github.com/settings/apps/new (field "manifest"); exchange the returned code within 1h via POST /app-manifests/{code}/conversions to retrieve the .pem — see docs/strategy/github-apps-per-agent.md.');
  }
  return 0;
}

if (require.main === module) process.exit(main(process.argv));

module.exports = { slugFor, buildManifest, buildRegistrationUrl, selectAgents, buildEntries };
