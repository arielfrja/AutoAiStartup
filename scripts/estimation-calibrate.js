#!/usr/bin/env node
/**
 * scripts/estimation-calibrate.js — estimation calibration CLI (T1 PR-1).
 *
 * Plan: docs/product/specs/task_EPIC-1785776802709-02-T1-plan.md §PR-1;
 * CEO decisions 2026-12-11 (Q1 ledger-derived wall-clock, Q2 no backfill,
 * Q3 fallback type→agent→global→1.0, Q4 clamp [0.25,4.0] 2dp).
 *
 * Modes (positional, also accepted as --flags):
 *   report                        print factor table (exec_review-ready)
 *   record-close <task-id> [h]    derive actual_h (ledger events, or explicit
 *                                 hours arg) + stamp board + recompute store;
 *                                 idempotent (already-recorded → no-op)
 *   recompute                     rebuild store from board (derived projection)
 * Options: --board <path> --store <path> --events-dir <path>
 *          --project-root <path> (defaults board/store/events under it)
 *          --dry-run (print plan, write NOTHING)
 *
 * Store/board writes are atomic (src/utils/atomic-io.js when resolvable,
 * tmp+rename fallback). No GitHub/network calls in this PR — sync transport
 * is PR-2. Pure engine: src/engine/estimation-calibration.js.
 */
'use strict';
const fs = require('fs');
const path = require('path');

const here = path.join(__dirname, '..');
const engine = require(path.join(here, 'src', 'engine', 'estimation-calibration.js'));

async function writeJsonAtomic(file, data) {
  try {
    const { writeJsonAtomic: atomic } = require(path.join(here, 'src', 'utils', 'atomic-io.js'));
    await atomic(file, data);
    return;
  } catch { /* fall through to tmp+rename */ }
  const tmp = `${file}.tmp.${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 1) + '\n');
  fs.renameSync(tmp, file);
}

function readJsonOr(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (e) { if (e.code === 'ENOENT') return fallback; throw e; }
}

// TASK-C7-40: ledger reads delegate to the canonical shared reader
// scripts/lib/event-ledger.js (UUID8 contract: module header + specs.md
// §3.5), resolved relative to this script — present in every wholesale
// layout (canonical repo, flat installs, nested-generic installs,
// check-updates targets with lib propagation). The inline reader below
// remains only for standalone single-file copies (atomic-io precedent in
// writeJsonAtomic above); it is contract-identical (sorted .json parse,
// corrupt skipped, missing dir -> []).
let ledgerLib = null;
try { ledgerLib = require(path.join(__dirname, 'lib', 'event-ledger.js')); } catch { ledgerLib = null; }

function loadEvents(eventsDir) {
  if (ledgerLib) return ledgerLib.loadEvents(eventsDir);
  let files = [];
  try { files = fs.readdirSync(eventsDir).sort(); } catch { return []; }
  const out = [];
  for (const f of files) {
    if (!f.endsWith('.json')) continue;
    try { out.push(JSON.parse(fs.readFileSync(path.join(eventsDir, f), 'utf8'))); } catch { /* skip corrupt */ }
  }
  return out;
}

function printReport(store) {
  const lines = [];
  lines.push('Estimation calibration (store v2, min_samples=' + store.min_samples + ', clamp=[' + store.clamp.join(', ') + '])');
  lines.push('KEY'.padEnd(34) + 'N'.padEnd(5) + 'SUM_EST'.padEnd(10) + 'SUM_ACT'.padEnd(10) + 'FACTOR');
  const row = (k, e) => lines.push(String(k).padEnd(34) + String(e.sample_count).padEnd(5) +
    String(e.sum_estimate_h).padEnd(10) + String(e.sum_actual_h).padEnd(10) + (e.factor === null ? 'null (n<3 → fallback)' : e.factor));
  for (const [k, e] of Object.entries(store.keys).sort()) row(k, e);
  lines.push('-- by_type --');
  for (const [k, e] of Object.entries(store.by_type).sort()) row(k, e);
  lines.push('-- by_agent --');
  for (const [k, e] of Object.entries(store.by_agent).sort()) row(k, e);
  lines.push('-- global --');
  row('global', store.global);
  const total = store.global.sample_count;
  lines.push(total === 0
    ? 'Convergence: no measured closes yet — all factors fall back to 1.0 (honest seed, Q2 no backfill).'
    : `Convergence: ${total} measured close(s); a key's factor activates at n>=${store.min_samples}, else fallback type→agent→global→1.0.`);
  return lines.join('\n');
}

async function main(argv) {
  let mode = null;
  let taskId = null;
  let explicitActual = null;
  let boardPath = null, storePath = null, eventsDir = null, projectRoot = process.cwd();
  let dryRun = false;
  const positional = [];
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === 'report' || a === '--report') mode = 'report';
    else if (a === 'recompute' || a === '--recompute') mode = 'recompute';
    else if (a === 'record-close' || a === '--record-close') mode = 'record-close';
    else if (a === '--board') boardPath = argv[++i];
    else if (a === '--store') storePath = argv[++i];
    else if (a === '--events-dir') eventsDir = argv[++i];
    else if (a === '--project-root') projectRoot = argv[++i];
    else if (a === '--dry-run') dryRun = true;
    else if (a.startsWith('--')) { console.error(`unknown arg: ${a}`); process.exit(2); }
    else positional.push(a);
  }
  if (!mode && positional[0]) mode = positional.shift();
  if (mode === 'record-close') {
    taskId = positional[0] || null;
    if (positional[1] !== undefined) explicitActual = Number(positional[1]);
  }
  if (!['report', 'recompute', 'record-close'].includes(mode)) {
    console.error('usage: estimation-calibrate.js <report|recompute|record-close <task-id> [actual_h]> [--board P] [--store P] [--events-dir P] [--project-root P] [--dry-run]');
    process.exit(2);
  }
  boardPath = boardPath || path.join(projectRoot, '.agile_system', 'board.json');
  storePath = storePath || path.join(projectRoot, '.agile_system', 'estimation_calibration.json');
  eventsDir = eventsDir || path.join(projectRoot, '.agile_system', 'events');

  const board = readJsonOr(boardPath, null);
  if (!board || !Array.isArray(board.tasks)) {
    console.error(`[calibrate] REFUSED: board not found/invalid: ${boardPath}`);
    process.exit(2);
  }

  if (mode === 'record-close') {
    if (!taskId) { console.error('[calibrate] REFUSED: record-close needs <task-id>'); process.exit(2); }
    const task = board.tasks.find(t => t.id === taskId);
    if (!task) { console.error(`[calibrate] REFUSED: task not found: ${taskId}`); process.exit(2); }
    if (task.actual_h !== null && task.actual_h !== undefined) {
      console.log(`[record-close] ${taskId} already recorded actual_h=${task.actual_h} (idempotent no-op)`);
      return 0;
    }
    if (task.state !== 'CLOSED') {
      console.error(`[calibrate] REFUSED: ${taskId} state=${task.state} (record-close requires CLOSED; no backfill per Q2)`);
      process.exit(2);
    }
    let actual = explicitActual;
    let source = 'explicit-arg';
    if (actual === null || actual === undefined) {
      actual = engine.deriveActualFromEvents(taskId, loadEvents(eventsDir));
      source = 'event-ledger';
    }
    if (actual === null || actual === undefined || !Number.isFinite(Number(actual))) {
      console.error(`[calibrate] REFUSED: cannot derive actual_h for ${taskId} (no IN_PROGRESS→CLOSED ledger pair in ${eventsDir}; pass explicit hours)`);
      process.exit(2);
    }
    actual = engine.round2(Number(actual));
    if (dryRun) {
      console.log(`[dry-run] record-close ${taskId}: would set actual_h=${actual} (source=${source}) and recompute store — nothing written`);
      return 0;
    }
    task.actual_h = actual;
    await writeJsonAtomic(boardPath, board);
    const store = engine.computeCalibration(board.tasks, new Date().toISOString());
    await writeJsonAtomic(storePath, store);
    console.log(`[record-close] ${taskId} actual_h=${actual} (source=${source}); store recomputed (global n=${store.global.sample_count})`);
    return 0;
  }

  const store = engine.computeCalibration(board.tasks, new Date().toISOString());
  if (mode === 'report') {
    console.log(printReport(store));
    return 0;
  }
  // recompute
  if (dryRun) {
    console.log('[dry-run] recompute would write store:');
    console.log(JSON.stringify(store, null, 1));
    return 0;
  }
  await writeJsonAtomic(storePath, store);
  console.log(`[recompute] store written: global n=${store.global.sample_count} sum_actual=${store.global.sum_actual_h} factor=${store.global.factor}`);
  return 0;
}

if (require.main === module) {
  main(process.argv).then(c => process.exit(c)).catch(e => { console.error(`[calibrate] ERROR: ${String(e.message || e).slice(0, 300)}`); process.exit(1); });
}

module.exports = { printReport, loadEvents, _ledgerLib: ledgerLib };
