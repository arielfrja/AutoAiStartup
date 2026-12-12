#!/usr/bin/env node
/**
 * experiments/prototypes/estimation-simulation/simulate.js — TASK-C7-04.
 *
 * Estimation activation simulation: synthetic CLOSED-task histories fed
 * through the REAL calibration engine (src/engine/estimation-calibration.js,
 * merged PR #34) to answer, from today's honest empty store (spec Q2: no
 * backfill, future closes only):
 *
 *   1. How many measured closes until calibration factors activate at each
 *      fallback level (global / by_type / by_agent / exact type|agent) under
 *      the engine's min_samples=3 gate?
 *   2. How accurate is each level's factor vs its ground-truth population
 *      target under realistic lognormal estimation noise (sigma 0.3 / 0.6)?
 *   3. What fraction of (adjusted) estimates land within +/-25% of actual?
 *
 * Spec: docs/product/specs/task_EPIC-1785776802709-02-T1-plan.md
 *   - activation/fallback design §2, CEO decisions 2026-12-11 (Q2 no backfill,
 *     Q3 fallback exact -> type -> agent -> global -> 1.0, Q4 clamp [0.25,4]).
 * Report: docs/research/feasibility_reports/estimation-simulation-2026-12-12.md
 *
 * Generation model (per synthetic task, ONE deterministic stream per seed):
 *   type      ~ empirical board type distribution        (marginal, see below)
 *   agent     ~ empirical board assignee distribution    (marginal, independent of type)
 *   actual_h  ~ empirical board estimate_h values        (scale of a task's true size)
 *   f_true    = TYPE_FACTOR[type] * AGENT_FACTOR[agent]  (fixed scenario table below)
 *   noise     = exp(N(-sigma^2/2, sigma))                (lognormal, mean 1)
 *   estimate_h = actual_h / f_true * noise
 * f_true is the exact-key ground truth: a task whose estimators understate
 * work by factor f records estimate = actual/f on average (noise mean 1).
 * RNG draw order per sample is fixed (type, agent, actual, normal) so the
 * sigma=0.3 and sigma=0.6 streams for a seed share underlying normal draws.
 *
 * Population targets per fallback level (large-N limit of the engine's
 * ratio-of-sums factor, sums over samples of that level; actual independent
 * of type/agent/noise, E[noise]=1):
 *   E[estimate | level] = E[actual] * E[1/f_true | level]
 *   F_exact(t,a) = f_t * f_a
 *   F_type(t)    = f_t * H_agent,  H_agent = 1 / E_agent[1/f_a]
 *   F_agent(a)   = f_a * H_type,   H_type  = 1 / E_type[1/f_t]
 *   F_global     = H_type * H_agent
 * Factor error per level = |engine_factor - F_level| / F_level (active keys
 * only, n >= min_samples), pooled over seeds/keys; median reported.
 *
 * Distributions: precedence --board <path> > <repo>/.agile_system/board.json
 * (auto-discovered; present only in the framework tree) > embedded defaults
 * below (derived 2026-12-12 from the framework board, 50 tasks). Type and
 * agent are sampled from their MARGINALS independently; the exact-key
 * universe is therefore every type x agent combination of the marginals
 * (6 x 13 = 78 keys). Real assignment is correlated, so the sample-weighted
 * coverage metrics (fraction of tasks whose key is active) are the primary
 * "will a real task get an exact factor?" measure; the unweighted key
 * fraction is reported alongside.
 *
 * Zero dependencies, CommonJS, seeded RNG (mulberry32 + Box-Muller):
 * results.json contains no timestamps and is byte-identical across runs
 * with the same distribution/options.
 *
 * Usage:
 *   node simulate.js                 # auto board if present, else embedded
 *   node simulate.js --board <path-to-board.json>
 *   node simulate.js --out <path>    # default: results.json beside this file
 *   node simulate.js --seeds <n>     # seeds per sigma (default 20)
 *   node simulate.js --self-test     # determinism + sigma=0 recovery checks
 */
'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

let engine;
try {
  engine = require(path.join(__dirname, '..', '..', '..', 'src', 'engine', 'estimation-calibration.js'));
} catch (err) {
  console.error(`error: cannot load real engine src/engine/estimation-calibration.js (${err.message})`);
  process.exit(2);
}
const { computeCalibration, factorFor, factorForRecord, adjustedEstimate } = engine;

// ---------------------------------------------------------------- constants
const BASE_SEED = 20261212;
const N_VALUES = [0, 3, 6, 12, 24, 48, 96, 192];
const SIGMAS = [0.3, 0.6];
const MAX_N = N_VALUES[N_VALUES.length - 1];
const DEFAULT_SEEDS = 20;

// Fixed documented scenario table (ground truth; see README/report).
// Products span 0.49 (bug|ceo) .. 3.08 (epic|chief-scientist): inside the
// engine clamp [0.25, 4.0], so sigma=0 recovery is not clamp-distorted.
const TYPE_FACTOR = {
  task: 1.30, feature: 1.80, bug: 0.70, epic: 2.20, documentation: 0.90, devops: 1.20
};
const AGENT_FACTOR = {
  'dev-agent': 1.10, 'tech-lead-agent': 0.90, 'devops-agent': 1.00, 'sm-agent': 0.80,
  'po-agent': 0.85, 'agentops-agent': 1.00, 'security-agent': 1.20, 'qa-agent': 0.75,
  'ceo-agent': 0.70, 'ux-agent': 1.25, 'cso-agent': 1.15,
  'chief-scientist-agent': 1.40, 'research-scientist-agent': 1.35
};

// Embedded defaults derived 2026-12-12 from the framework-tree live board
// (.agile_system/board.json, 50 tasks: type/assignee counts, 31 estimate_h).
const EMBEDDED = {
  source: 'embedded defaults derived 2026-12-12 from framework-tree .agile_system/board.json (50 tasks)',
  task_count: 50,
  type_counts: { task: 35, feature: 7, bug: 4, epic: 2, documentation: 1, devops: 1 },
  agent_counts: {
    'dev-agent': 11, 'tech-lead-agent': 9, 'devops-agent': 7, 'sm-agent': 4,
    'po-agent': 4, 'agentops-agent': 4, 'security-agent': 3, 'qa-agent': 2,
    'ceo-agent': 2, 'ux-agent': 1, 'cso-agent': 1, 'chief-scientist-agent': 1,
    'research-scientist-agent': 1
  },
  estimate_h_counts: { '0.5': 4, '1': 2, '2': 6, '3': 11, '4': 6, '5': 1, '6': 1 }
};

// ------------------------------------------------------------------- RNG
// mulberry32: small deterministic PRNG (public-domain algorithm).
function mulberry32(seed) {
  let a = seed >>> 0;
  return function next() {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Box-Muller normal generator with spare caching (deterministic given rng).
function makeNormal(rng) {
  let spare = null;
  return function normal() {
    if (spare !== null) { const v = spare; spare = null; return v; }
    let u = 0;
    while (u <= 0) u = rng();
    const v = rng();
    const r = Math.sqrt(-2 * Math.log(u));
    const theta = 2 * Math.PI * v;
    spare = r * Math.sin(theta);
    return r * Math.cos(theta);
  };
}

// ---------------------------------------------------------------- helpers
function sortedEntries(counts) {
  return Object.keys(counts).sort().map(k => [k, counts[k]]);
}

function weightedPick(rng, entries) {
  let total = 0;
  for (const [, w] of entries) total += w;
  let x = rng() * total;
  for (const [k, w] of entries) {
    x -= w;
    if (x < 0) return k;
  }
  return entries[entries.length - 1][0];
}

function median(arr) {
  if (!arr.length) return null;
  const s = arr.slice().sort((a, b) => a - b);
  const m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

function mean(arr) {
  if (!arr.length) return null;
  return arr.reduce((a, b) => a + b, 0) / arr.length;
}

// Round only for display in results.json (keeps file stable & readable).
function r4(n) { return n === null || n === undefined ? null : Math.round(n * 10000) / 10000; }

function factorOf(table, key) {
  return Object.prototype.hasOwnProperty.call(table, key) ? table[key] : 1.0;
}

// ------------------------------------------------------- distribution source
function distributionFromBoard(board, sourceLabel) {
  const tasks = Array.isArray(board && board.tasks) ? board.tasks : [];
  const typeCounts = {};
  const agentCounts = {};
  const estimateCounts = {};
  for (const t of tasks) {
    if (!t || typeof t !== 'object') continue;
    const type = String(t.type || 'task');
    const agent = String(t.assignee || t.assigned_agent || '(unassigned)');
    typeCounts[type] = (typeCounts[type] || 0) + 1;
    agentCounts[agent] = (agentCounts[agent] || 0) + 1;
    const est = Number(t.estimate_h);
    if (Number.isFinite(est) && est > 0) {
      const k = String(est);
      estimateCounts[k] = (estimateCounts[k] || 0) + 1;
    }
  }
  return {
    source: sourceLabel,
    task_count: tasks.length,
    type_counts: typeCounts,
    agent_counts: agentCounts,
    // Fall back to embedded estimate scale when the board carries no estimates.
    estimate_h_counts: Object.keys(estimateCounts).length ? estimateCounts : EMBEDDED.estimate_h_counts
  };
}

function resolveDistribution(boardArg) {
  const repoRoot = path.join(__dirname, '..', '..', '..');
  if (boardArg) {
    const p = path.resolve(boardArg);
    let board;
    try { board = JSON.parse(fs.readFileSync(p, 'utf8')); }
    catch (err) { console.error(`error: cannot read --board ${p}: ${err.message}`); process.exit(2); }
    // Basename only in provenance: results.json must not embed machine paths.
    return distributionFromBoard(board, `--board ${path.basename(p)}`);
  }
  const autoPath = path.join(repoRoot, '.agile_system', 'board.json');
  if (fs.existsSync(autoPath)) {
    try {
      const board = JSON.parse(fs.readFileSync(autoPath, 'utf8'));
      return distributionFromBoard(board, 'auto-discovered .agile_system/board.json');
    } catch (_) { /* fall through to embedded defaults */ }
  }
  return {
    source: EMBEDDED.source,
    task_count: EMBEDDED.task_count,
    type_counts: { ...EMBEDDED.type_counts },
    agent_counts: { ...EMBEDDED.agent_counts },
    estimate_h_counts: { ...EMBEDDED.estimate_h_counts }
  };
}

function distributionEntries(dist) {
  return {
    types: sortedEntries(dist.type_counts),
    agents: sortedEntries(dist.agent_counts),
    // Numeric estimate values, sorted numerically for deterministic picks.
    estimates: Object.keys(dist.estimate_h_counts)
      .map(k => [Number(k), dist.estimate_h_counts[k]]).sort((a, b) => a[0] - b[0])
  };
}

// Population targets per fallback level (derivation in header).
function computeTargets(dist, entries) {
  const totalOf = ents => ents.reduce((s, [, w]) => s + w, 0);
  const typeTotal = totalOf(entries.types);
  const agentTotal = totalOf(entries.agents);
  let invTypeMean = 0;
  for (const [t, w] of entries.types) invTypeMean += (w / typeTotal) / factorOf(TYPE_FACTOR, t);
  let invAgentMean = 0;
  for (const [a, w] of entries.agents) invAgentMean += (w / agentTotal) / factorOf(AGENT_FACTOR, a);
  const hType = 1 / invTypeMean;
  const hAgent = 1 / invAgentMean;
  const byType = {};
  for (const [t] of entries.types) byType[t] = r4(factorOf(TYPE_FACTOR, t) * hAgent);
  const byAgent = {};
  for (const [a] of entries.agents) byAgent[a] = r4(factorOf(AGENT_FACTOR, a) * hType);
  return { byType, byAgent, global: r4(hType * hAgent), hType: r4(hType), hAgent: r4(hAgent) };
}

// ------------------------------------------------------------------ generation
function generateStream(seed, sigma, entries, maxN) {
  const rng = mulberry32(seed);
  const normal = makeNormal(rng);
  const samples = [];
  for (let i = 0; i < maxN; i++) {
    const type = weightedPick(rng, entries.types);
    const agent = weightedPick(rng, entries.agents);
    const actual = Number(weightedPick(rng, entries.estimates));
    const z = normal(); // always drawn: streams stay aligned across sigma
    const noise = sigma === 0 ? 1 : Math.exp(z * sigma - 0.5 * sigma * sigma);
    const fTrue = factorOf(TYPE_FACTOR, type) * factorOf(AGENT_FACTOR, agent);
    const estimate = (actual / fTrue) * noise;
    samples.push({
      id: `SIM-${i}`, type, assignee: agent, state: 'CLOSED',
      estimate_h: estimate, actual_h: actual, _true_factor: fTrue
    });
  }
  return samples;
}

// ------------------------------------------------------------- evaluation
function evaluatePrefix(prefix, dist, entries, targets) {
  const store = computeCalibration(prefix); // REAL engine, no reimplementation
  const n = prefix.length;
  const types = entries.types.map(([k]) => k);
  const agents = entries.agents.map(([k]) => k);

  const typeActive = types.filter(t => store.by_type[t] && store.by_type[t].factor !== null).length;
  const agentActive = agents.filter(a => store.by_agent[a] && store.by_agent[a].factor !== null).length;
  let exactActive = 0;
  for (const t of types) for (const a of agents) {
    const e = store.keys[`${t}|${a}`];
    if (e && e.factor !== null) exactActive++;
  }

  const errorsPct = { exact: [], type: [], agent: [], global: [], exactNGe12: [] };
  for (const [key, e] of Object.entries(store.keys)) {
    if (e.factor === null) continue;
    const [t, a] = key.split('|');
    const target = factorOf(TYPE_FACTOR, t) * factorOf(AGENT_FACTOR, a);
    const err = Math.abs(e.factor - target) / target * 100;
    errorsPct.exact.push(err);
    // Mature-key subset: separates convergence of well-sampled keys from the
    // pooled median, which rare keys (n just >= 3) keep noisy at large N.
    if (e.sample_count >= 12) errorsPct.exactNGe12.push(err);
  }
  for (const t of types) {
    const e = store.by_type[t];
    if (e && e.factor !== null) errorsPct.type.push(Math.abs(e.factor - targets.byType[t]) / targets.byType[t] * 100);
  }
  for (const a of agents) {
    const e = store.by_agent[a];
    if (e && e.factor !== null) errorsPct.agent.push(Math.abs(e.factor - targets.byAgent[a]) / targets.byAgent[a] * 100);
  }
  if (store.global.factor !== null) {
    errorsPct.global.push(Math.abs(store.global.factor - targets.global) / targets.global * 100);
  }

  let covExact = 0, covTypeOrExact = 0, covAgentOrExact = 0, covAny = 0;
  const sourceCounts = { exact: 0, type: 0, agent: 0, global: 0, none: 0 };
  let within25 = 0, rawWithin25 = 0;
  for (const s of prefix) {
    const f = factorFor(store, s.type, s.assignee); // REAL engine
    const rec = factorForRecord(store, s.type, s.assignee); // REAL engine (source)
    const source = rec.source || 'none';
    sourceCounts[source] = (sourceCounts[source] || 0) + 1;
    if (f !== null) covAny++;
    if (source === 'exact') covExact++;
    if (source === 'exact' || source === 'type') covTypeOrExact++;
    if (source === 'exact' || source === 'agent') covAgentOrExact++;
    const adj = adjustedEstimate(s.estimate_h, s.type, s.assignee, store); // REAL engine
    if (Math.abs(adj - s.actual_h) / s.actual_h <= 0.25) within25++;
    if (Math.abs(s.estimate_h - s.actual_h) / s.actual_h <= 0.25) rawWithin25++;
  }

  return {
    n,
    activation: {
      global: store.global.factor !== null ? 1 : 0,
      by_type_frac: types.length ? typeActive / types.length : 0,
      by_agent_frac: agents.length ? agentActive / agents.length : 0,
      exact_frac: (types.length * agents.length) ? exactActive / (types.length * agents.length) : 0,
      by_type_active: typeActive, by_agent_active: agentActive, exact_active: exactActive,
      type_keys_total: types.length, agent_keys_total: agents.length,
      exact_keys_total: types.length * agents.length
    },
    errorsPct,
    coverageCounts: { exact: covExact, type_or_exact: covTypeOrExact, agent_or_exact: covAgentOrExact, any: covAny },
    sourceCounts,
    within25, rawWithin25
  };
}

function runSweep(dist, entries, targets, opts) {
  const seeds = opts.seeds;
  // acc[sigma][N] -> pooled accumulators
  const acc = new Map();
  const keyOf = (sigma, n) => `${sigma}|${n}`;
  for (const sigma of SIGMAS) for (const n of N_VALUES) {
    acc.set(keyOf(sigma, n), {
      sigma, N: n, perSeedActivation: [], errorsPct: { exact: [], type: [], agent: [], global: [], exactNGe12: [] },
      coverageCounts: { exact: 0, type_or_exact: 0, agent_or_exact: 0, any: 0 },
      sourceCounts: { exact: 0, type: 0, agent: 0, global: 0, none: 0 },
      within25: 0, rawWithin25: 0, samplesTotal: 0
    });
  }
  for (const sigma of SIGMAS) {
    for (let sIdx = 0; sIdx < seeds; sIdx++) {
      const seed = BASE_SEED + sIdx; // same seed across sigmas: paired streams
      const stream = generateStream(seed, sigma, entries, MAX_N);
      for (const n of N_VALUES) {
        const ev = evaluatePrefix(stream.slice(0, n), dist, entries, targets);
        const cell = acc.get(keyOf(sigma, n));
        cell.perSeedActivation.push(ev.activation);
        for (const lvl of ['exact', 'type', 'agent', 'global', 'exactNGe12']) cell.errorsPct[lvl].push(...ev.errorsPct[lvl]);
        for (const k of Object.keys(cell.coverageCounts)) cell.coverageCounts[k] += ev.coverageCounts[k];
        for (const k of Object.keys(cell.sourceCounts)) cell.sourceCounts[k] += ev.sourceCounts[k];
        cell.within25 += ev.within25; cell.rawWithin25 += ev.rawWithin25;
        cell.samplesTotal += ev.n;
      }
    }
  }

  const cells = [];
  for (const sigma of SIGMAS) for (const n of N_VALUES) {
    const c = acc.get(keyOf(sigma, n));
    const actMean = field => r4(mean(c.perSeedActivation.map(a => a[field])));
    const errSummary = arr => ({
      median_pct: arr.length ? r4(median(arr)) : null,
      mean_pct: arr.length ? r4(mean(arr)) : null,
      n_key_instances: arr.length
    });
    const tot = c.samplesTotal;
    const share = obj => {
      const out = {};
      for (const k of Object.keys(obj)) out[k] = tot ? r4(obj[k] / tot) : null;
      return out;
    };
    cells.push({
      sigma, N: n, seeds,
      activation_frac: {
        global: actMean('global'), by_type: actMean('by_type_frac'),
        by_agent: actMean('by_agent_frac'), exact: actMean('exact_frac')
      },
      coverage_frac: tot ? {
        exact: r4(c.coverageCounts.exact / tot),
        exact_or_type: r4(c.coverageCounts.type_or_exact / tot),
        exact_or_agent: r4(c.coverageCounts.agent_or_exact / tot),
        any_factor: r4(c.coverageCounts.any / tot)
      } : { exact: null, exact_or_type: null, exact_or_agent: null, any_factor: null },
      fallback_source_share: share(c.sourceCounts),
      factor_error_pct: {
        exact: errSummary(c.errorsPct.exact), type: errSummary(c.errorsPct.type),
        agent: errSummary(c.errorsPct.agent), global: errSummary(c.errorsPct.global),
        exact_n_ge_12: errSummary(c.errorsPct.exactNGe12)
      },
      adjusted_within_25pct: tot ? r4(c.within25 / tot * 100) : null,
      raw_within_25pct: tot ? r4(c.rawWithin25 / tot * 100) : null,
      samples_total: tot
    });
  }
  return cells;
}

function burnIn(cells) {
  // First swept N (measured closes) where the cross-seed mean reaches a level.
  const first = (sigma, pred) => {
    const hit = cells.filter(c => c.sigma === sigma).sort((a, b) => a.N - b.N).find(pred);
    return hit ? hit.N : null;
  };
  const out = {};
  for (const sigma of SIGMAS) {
    const s = String(sigma);
    out[`sigma_${s}`] = {
      any_factor_global_active_all_seeds: first(sigma, c => c.activation_frac.global === 1),
      by_type_active_frac_ge_50pct: first(sigma, c => c.activation_frac.by_type >= 0.5),
      by_agent_active_frac_ge_50pct: first(sigma, c => c.activation_frac.by_agent >= 0.5),
      exact_active_frac_ge_50pct_all_pairs: first(sigma, c => c.activation_frac.exact >= 0.5),
      exact_coverage_ge_50pct: first(sigma, c => c.coverage_frac.exact !== null && c.coverage_frac.exact >= 0.5),
      exact_coverage_ge_90pct: first(sigma, c => c.coverage_frac.exact !== null && c.coverage_frac.exact >= 0.9),
      any_factor_coverage_ge_90pct: first(sigma, c => c.coverage_frac.any_factor !== null && c.coverage_frac.any_factor >= 0.9)
    };
  }
  return out;
}

// ------------------------------------------------------------------ self-test
function selfTest(dist, entries, targets, opts) {
  let pass = 0;
  const ok = (name, cond, extra) => {
    if (!cond) { console.error(`  FAIL ${name}${extra ? ` (${extra})` : ''}`); process.exit(1); }
    pass++; console.log(`  ✓ ${name}${extra ? ` (${extra})` : ''}`);
  };

  console.log('[1] determinism: seeded sweep run twice -> identical JSON');
  const cellsA = runSweep(dist, entries, targets, opts);
  const cellsB = runSweep(dist, entries, targets, opts);
  const jsonA = JSON.stringify(cellsA);
  const jsonB = JSON.stringify(cellsB);
  const hash = crypto.createHash('sha256').update(jsonA).digest('hex');
  ok('two seeded runs byte-identical', jsonA === jsonB, `sha256=${hash.slice(0, 16)}…`);

  console.log('[2] sigma=0 noiseless recovery: exact factors vs ground truth (<1% given n>=3/key)');
  const stream = generateStream(BASE_SEED, 0, entries, MAX_N);
  const store = computeCalibration(stream);
  let checked = 0, maxErr = 0, worstKey = '';
  for (const [key, e] of Object.entries(store.keys)) {
    if (e.sample_count < engine.MIN_SAMPLES || e.factor === null) continue;
    const [t, a] = key.split('|');
    const truth = factorOf(TYPE_FACTOR, t) * factorOf(AGENT_FACTOR, a);
    const err = Math.abs(e.factor - truth) / truth * 100;
    if (err > maxErr) { maxErr = err; worstKey = key; }
    checked++;
  }
  ok(`exact keys checked with n>=${engine.MIN_SAMPLES}: ${checked} > 0`, checked > 0);
  ok(`max exact-factor error < 1% (worst ${worstKey})`, maxErr < 1, `max_err_pct=${r4(maxErr)}`);

  console.log('[3] sigma=0 fallback levels vs realised-composition targets (<1%)');
  // Realised target for a level = sum_actual / sum(actual_i / f_true_i) over
  // the samples in that level (at sigma=0 the engine ratio must equal it,
  // up to the engine's 2dp sum/factor rounding).
  const realised = (pred) => {
    let sa = 0, se = 0;
    for (const s of stream) if (pred(s)) { sa += s.actual_h; se += s.actual_h / s._true_factor; }
    return se > 0 ? sa / se : null;
  };
  let lvlChecked = 0, lvlMax = 0;
  for (const t of entries.types.map(([k]) => k)) {
    const e = store.by_type[t];
    if (!e || e.factor === null) continue;
    const rt = realised(s => s.type === t);
    lvlMax = Math.max(lvlMax, Math.abs(e.factor - rt) / rt * 100); lvlChecked++;
  }
  for (const a of entries.agents.map(([k]) => k)) {
    const e = store.by_agent[a];
    if (!e || e.factor === null) continue;
    const rt = realised(s => s.assignee === a);
    lvlMax = Math.max(lvlMax, Math.abs(e.factor - rt) / rt * 100); lvlChecked++;
  }
  { const rt = realised(() => true); lvlMax = Math.max(lvlMax, Math.abs(store.global.factor - rt) / rt * 100); lvlChecked++; }
  ok(`fallback level keys checked: ${lvlChecked} > 0, max err < 1%`, lvlChecked > 0 && lvlMax < 1, `max_err_pct=${r4(lvlMax)}`);

  console.log(`\nSELF-TEST: PASS=${pass} FAIL=0`);
  console.log('VERIFIED_PASS');
}

// ------------------------------------------------------------------------ main
function printSummary(cells) {
  const fmt = (v, d = 2) => (v === null || v === undefined ? '  n/a' : Number(v).toFixed(d));
  console.log('sigma    N |  act: global  type agent exact | cov: exact any | adj<=25% raw<=25% | medErr%: exact type agent global');
  for (const c of cells) {
    console.log(
      `${String(c.sigma).padEnd(4)} ${String(c.N).padStart(5)} |` +
      ` ${fmt(c.activation_frac.global)} ${fmt(c.activation_frac.by_type)} ${fmt(c.activation_frac.by_agent)} ${fmt(c.activation_frac.exact)} |` +
      ` ${fmt(c.coverage_frac.exact)} ${fmt(c.coverage_frac.any_factor)} |` +
      ` ${fmt(c.adjusted_within_25pct, 1)} ${fmt(c.raw_within_25pct, 1)} |` +
      ` ${fmt(c.factor_error_pct.exact.median_pct, 1)} ${fmt(c.factor_error_pct.type.median_pct, 1)} ${fmt(c.factor_error_pct.agent.median_pct, 1)} ${fmt(c.factor_error_pct.global.median_pct, 1)}`
    );
  }
}

function main(argv) {
  let boardArg = null, outArg = null, seeds = DEFAULT_SEEDS, self = false;
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--board') boardArg = argv[++i];
    else if (a === '--out') outArg = argv[++i];
    else if (a === '--seeds') seeds = Number(argv[++i]);
    else if (a === '--self-test') self = true;
    else if (a === '--help' || a === '-h') {
      console.log('usage: node simulate.js [--board <path>] [--out <path>] [--seeds <n>] [--self-test]');
      return 0;
    } else { console.error(`error: unknown argument '${a}' (try --help)`); return 2; }
  }
  if (!Number.isInteger(seeds) || seeds < 1) { console.error('error: --seeds must be a positive integer'); return 2; }

  const dist = resolveDistribution(boardArg);
  const entries = distributionEntries(dist);
  const targets = computeTargets(dist, entries);
  const opts = { seeds };

  if (self) { selfTest(dist, entries, targets, opts); return 0; }

  const cells = runSweep(dist, entries, targets, opts);
  const results = {
    schema_version: 1,
    task: 'TASK-C7-04',
    title: 'Estimation activation simulation: synthetic samples through calibration engine',
    engine: {
      path: 'src/engine/estimation-calibration.js',
      min_samples: engine.MIN_SAMPLES, clamp: [engine.CLAMP_MIN, engine.CLAMP_MAX],
      note: 'computeCalibration/factorFor/factorForRecord/adjustedEstimate used as-is; no reimplementation'
    },
    distribution: {
      source: dist.source, task_count: dist.task_count,
      type_counts: dist.type_counts, agent_counts: dist.agent_counts,
      estimate_h_counts: dist.estimate_h_counts
    },
    scenario: {
      type_factor: TYPE_FACTOR, agent_factor: AGENT_FACTOR,
      exact_true_factor: 'type_factor * agent_factor',
      population_targets: { by_type: targets.byType, by_agent: targets.byAgent, global: targets.global },
      harmonics: { h_type: targets.hType, h_agent: targets.hAgent }
    },
    sweep: {
      n_values: N_VALUES, sigmas: SIGMAS, seeds_per_sigma: seeds, base_seed: BASE_SEED, max_n: MAX_N,
      noise: 'lognormal exp(N(-sigma^2/2, sigma)) (mean 1); estimate_h = actual_h / true_factor * noise',
      adjusted_within_25pct: 'in-sample: adjustedEstimate(estimate_h) within +/-25% of the same sample actual_h',
      factor_error_pct: 'median |engine_factor - population_target| / population_target * 100 over active keys, pooled over seeds'
    },
    burn_in_first_N: burnIn(cells),
    cells
  };
  const outPath = outArg ? path.resolve(outArg) : path.join(__dirname, 'results.json');
  const json = JSON.stringify(results, null, 2) + '\n';
  fs.writeFileSync(outPath, json);
  printSummary(cells);
  console.log(`\nWrote ${outPath} (${json.length} bytes, sha256=${crypto.createHash('sha256').update(json).digest('hex').slice(0, 16)}…)`);
  return 0;
}

process.exit(main(process.argv.slice(2)));
