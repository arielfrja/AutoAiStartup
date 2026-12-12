#!/usr/bin/env node
/**
 * scripts/quota-source.js — live quota source probe (AgentOps R1, TASK-C7-18).
 *
 * Spec: docs/agentops/weekly_eval_2026-12-12.md §8.1/R1 +
 *       templates/skills/quota_manager.md (warn 0.80 / pause 0.95 in
 *       .agile_system/schedule.json; AgentOps forecasts, SM executes pause).
 *
 * Why this exists: telemetry quota used to be a stale 2026-08-04 snapshot
 * (system_snapshot.json quota_utilization=0.95) presented as if current.
 * A stale value at exactly the pause threshold is worse than null: there
 * is no live LLM/provider quota meter on this device, so the honest
 * output when no live source answers is utilization=null with an
 * explicit source label — never a fabricated or stale percentage.
 *
 * Probe order (first hit wins; every probe is recorded for provenance):
 *   1. live_file        $AUTOAI_QUOTA_SOURCE_FILE, else
 *                       <root>/.agile_system/quota_source.json
 *                       Shape: {utilization: 0..1, observed_at: ISO8601,
 *                       source?: string}. Used only when observed_at is
 *                       within --max-age-hours (default 12h). This is the
 *                       integration point a provider-side meter / SM feed
 *                       writes; nothing on this device writes it today.
 *   2. github_api_rate_limit (OPT-IN ONLY: --allow-github or
 *                       AUTOAI_QUOTA_ALLOW_GITHUB=1)
 *                       `gh api rate_limit` core usage. This is GitHub API
 *                       quota ONLY — NOT LLM/provider quota. It is probed
 *                       only on explicit opt-in so its number can never be
 *                       misread as the 80%/95% LLM thresholds. The source
 *                       label and detail.scope say so verbatim.
 *   3. stale_snapshot   <root>/.agile_system/system_snapshot.json
 *                       DECISION (documented per TASK-C7-18): the snapshot
 *                       value is NEVER presented as utilization — a pause
 *                       artifact is not a meter, whatever its age. The
 *                       block reports source='stale_snapshot',
 *                       utilization=null, observed_at=snapshot saved_at,
 *                       and keeps the old value under detail.snapshot_value
 *                       labelled stale. Consumers must treat null as
 *                       "quota unknown", not 0.
 *   4. unavailable      nothing answered: utilization=null, observed_at=now.
 *
 * Researched but deliberately NOT probed:
 *   - opencode session/token data (~/.local/share/opencode/opencode.db,
 *     XDG_DATA_HOME/opencode/opencode.db): token counts exist locally but
 *     there is no utilization denominator (no provider quota limit is
 *     configured anywhere on this device — opencode.json/opencode.jsonc
 *     carry no provider quota endpoint), and opening the live WAL db
 *     read-only from a ceremony-close hook risks exactly the SQLite
 *     contention that caused ceremony "(no reply)" failures (TASK-C7-16).
 *     Token totals are not quota utilization.
 *   - Provider/subscription HTTP endpoints: none discoverable from
 *     ~/.config/opencode config without credentials; this script never
 *     reads auth files and never prints tokens (gh output is reduced to
 *     numeric limit/used/remaining fields only).
 *
 * Output block: {source, utilization|null, observed_at, detail, probes[]}
 * CLI: node scripts/quota-source.js [--project-root P] [--allow-github]
 *      [--max-age-hours H] [--now ISO]
 * Exit: 0 whenever a probe completes (null utilization is an honest
 * result, not an error); 2 on bad args. Zero external dependencies.
 */
'use strict';
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const DEFAULT_MAX_AGE_MS = 12 * 60 * 60 * 1000;

function parseTime(v) {
  if (typeof v !== 'string' || !v.trim()) return null;
  const s = v.trim();
  // system_snapshot saved_at shape: 2026-08-04_1039 (local, minute precision)
  const m = s.match(/^(\d{4})-(\d{2})-(\d{2})_(\d{2})(\d{2})$/);
  const d = m ? new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5])) : new Date(s);
  return Number.isNaN(d.getTime()) ? null : d;
}

function readJsonOr(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (e) { if (e.code === 'ENOENT') return fallback; throw e; }
}

function probeLiveFile(file, nowMs, maxAgeMs, probes) {
  let data = null;
  try { data = readJsonOr(file, null); }
  catch (e) {
    probes.push({ source: 'live_file', ok: false, reason: 'unreadable: ' + e.message });
    return null;
  }
  if (!data || typeof data !== 'object') {
    probes.push({ source: 'live_file', ok: false, reason: 'absent' });
    return null;
  }
  const u = data.utilization;
  if (typeof u !== 'number' || !Number.isFinite(u) || u < 0 || u > 1) {
    probes.push({ source: 'live_file', ok: false, reason: 'utilization missing/not in [0,1]' });
    return null;
  }
  const observed = parseTime(data.observed_at);
  if (!observed) {
    probes.push({ source: 'live_file', ok: false, reason: 'observed_at missing/unparseable' });
    return null;
  }
  if (nowMs - observed.getTime() > maxAgeMs) {
    probes.push({ source: 'live_file', ok: false, reason: 'stale', observed_at: observed.toISOString() });
    return null;
  }
  probes.push({ source: 'live_file', ok: true, observed_at: observed.toISOString() });
  const label = typeof data.source === 'string' && data.source.trim() ? data.source.trim().slice(0, 80) : 'live_file';
  return {
    source: label === 'live_file' ? 'live_file' : 'live_file:' + label,
    utilization: u,
    observed_at: observed.toISOString(),
    detail: { file: path.basename(file), max_age_hours: maxAgeMs / 3600000, note: 'fresh live quota feed within max-age' },
  };
}

function probeGithubRateLimit(runner, probes) {
  let parsed = null;
  try {
    const out = runner();
    parsed = typeof out === 'string' ? JSON.parse(out) : out;
  } catch (e) {
    probes.push({ source: 'github_api_rate_limit', ok: false, reason: 'gh probe failed: ' + String(e.message || e).slice(0, 160) });
    return null;
  }
  const core = parsed && parsed.resources && parsed.resources.core;
  const limit = core && core.limit, used = core && core.used, remaining = core && core.remaining;
  if (![limit, used, remaining].every((n) => typeof n === 'number' && Number.isFinite(n)) || limit <= 0) {
    probes.push({ source: 'github_api_rate_limit', ok: false, reason: 'core limit/used/remaining missing' });
    return null;
  }
  probes.push({ source: 'github_api_rate_limit', ok: true });
  return {
    source: 'github_api_rate_limit',
    utilization: used / limit,
    observed_at: null, // filled by caller with probe time
    detail: {
      scope: 'GitHub API core quota ONLY — NOT LLM/provider quota; do not compare against 80%/95% LLM thresholds',
      limit, used, remaining,
    },
  };
}

function defaultGhRunner() {
  return execFileSync('gh', ['api', 'rate_limit'], { encoding: 'utf8', timeout: 10000, stdio: ['ignore', 'pipe', 'pipe'] });
}

/**
 * probeQuota(opts) -> {source, utilization, observed_at, detail, probes}
 * opts: {root, env, now (Date|ms|ISO), maxAgeMs, allowGithub, ghRunner}
 */
function probeQuota(opts = {}) {
  const root = opts.root || process.cwd();
  const env = opts.env || process.env;
  const now = opts.now ? (opts.now instanceof Date ? opts.now : new Date(opts.now)) : new Date();
  const nowMs = now.getTime();
  const maxAgeMs = typeof opts.maxAgeMs === 'number' ? opts.maxAgeMs : DEFAULT_MAX_AGE_MS;
  const allowGithub = opts.allowGithub !== undefined ? !!opts.allowGithub : env.AUTOAI_QUOTA_ALLOW_GITHUB === '1';
  const probes = [];

  // 1. live_file
  const liveFile = env.AUTOAI_QUOTA_SOURCE_FILE
    ? path.resolve(env.AUTOAI_QUOTA_SOURCE_FILE)
    : path.join(root, '.agile_system', 'quota_source.json');
  const live = probeLiveFile(liveFile, nowMs, maxAgeMs, probes);
  if (live) return { ...live, probes };

  // 2. github_api_rate_limit (opt-in, GitHub quota only)
  if (allowGithub) {
    const gh = probeGithubRateLimit(opts.ghRunner || defaultGhRunner, probes);
    if (gh) return { ...gh, observed_at: now.toISOString(), probes };
  } else {
    probes.push({ source: 'github_api_rate_limit', ok: false, reason: 'opt-in only (GitHub API quota, not LLM quota); pass --allow-github' });
  }

  // 3. stale_snapshot — labelled, value never presented as utilization
  const snapPath = path.join(root, '.agile_system', 'system_snapshot.json');
  let snap = null;
  try { snap = readJsonOr(snapPath, null); }
  catch (e) { probes.push({ source: 'stale_snapshot', ok: false, reason: 'unreadable: ' + e.message }); }
  if (snap && typeof snap === 'object') {
    const observed = parseTime(snap.saved_at);
    probes.push({ source: 'stale_snapshot', ok: true, observed_at: observed ? observed.toISOString() : String(snap.saved_at || '') });
    return {
      source: 'stale_snapshot',
      utilization: null,
      observed_at: observed ? observed.toISOString() : now.toISOString(),
      detail: {
        snapshot_value: typeof snap.quota_utilization === 'number' ? snap.quota_utilization : null,
        snapshot_saved_at: snap.saved_at || null,
        note: 'stale snapshot only — value NOT presented as current utilization (no live source answered)',
      },
      probes,
    };
  }
  probes.push({ source: 'stale_snapshot', ok: false, reason: 'absent' });

  // 4. unavailable — honest null
  return {
    source: 'unavailable',
    utilization: null,
    observed_at: now.toISOString(),
    detail: { note: 'no live quota source accessible on this device (see header for researched candidates)' },
    probes,
  };
}

function main(argv) {
  let root = process.cwd();
  let allowGithub = false;
  let maxAgeMs = DEFAULT_MAX_AGE_MS;
  let now = null;
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--project-root') root = path.resolve(argv[++i]);
    else if (a === '--allow-github') allowGithub = true;
    else if (a === '--max-age-hours') maxAgeMs = Number(argv[++i]) * 3600000;
    else if (a === '--now') now = argv[++i];
    else { console.error(`unknown arg: ${a}`); return 2; }
  }
  const block = probeQuota({ root, allowGithub, maxAgeMs, now: now || undefined });
  console.log(JSON.stringify(block, null, 2));
  return 0;
}

if (require.main === module) process.exit(main(process.argv));

module.exports = { probeQuota, probeGithubRateLimit, parseTime, DEFAULT_MAX_AGE_MS };
