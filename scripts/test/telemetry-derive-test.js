#!/usr/bin/env node
/**
 * scripts/test/telemetry-derive-test.js — TASK-C7-18 R1+R2 verification.
 *
 * Covers: exact derived counts from fixture board/events/inbox/store/okrs;
 * cycle-time median from TASK_STATUS_UPDATED ledger pairs; idempotency
 * (same inputs + same --now -> identical output); dry-run writes nothing;
 * quota null-honesty (stale snapshot labelled, never a fabricated %;
 * fresh live_file wins; stale live_file falls through; github probe is
 * labelled GitHub-only); deployments gh injection + offline keep-previous;
 * ceremony telemetry-hook warn-only on derivation failure.
 * TASK-C7-44: ledger reads delegate to shared scripts/lib/event-ledger.js
 * (shared-path vs standalone-shim parity on identical fixture ledgers,
 * corrupt/non-.json tolerance, missing-dir empty ledger, standalone
 * single-file copy derivation).
 * Exit: 0 = all pass, 1 = any failure.
 */
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

function firstExisting(cands) {
  for (const c of cands) { try { if (fs.existsSync(c)) return c; } catch { /* next */ } }
  return cands[0];
}
const derivePath = firstExisting([
  path.join(__dirname, 'telemetry-derive.js'),
  path.join(__dirname, '..', 'telemetry-derive.js'),
  path.join(__dirname, '..', '..', 'scripts', 'telemetry-derive.js'),
]);
const quotaPath = firstExisting([
  path.join(__dirname, 'quota-source.js'),
  path.join(__dirname, '..', 'quota-source.js'),
  path.join(__dirname, '..', '..', 'scripts', 'quota-source.js'),
]);
const hookPath = firstExisting([
  path.join(__dirname, 'telemetry-hook.sh'),
  path.join(__dirname, '..', 'lib', 'telemetry-hook.sh'),
  path.join(__dirname, '..', '..', 'scripts', 'lib', 'telemetry-hook.sh'),
]);
const ledgerPath = firstExisting([
  path.join(__dirname, '..', 'lib', 'event-ledger.js'),
  path.join(__dirname, '..', '..', 'scripts', 'lib', 'event-ledger.js'),
  path.join(__dirname, 'lib', 'event-ledger.js'),
]);

const NOW = '2026-12-12T00:00:00.000Z';
let pass = 0, fail = 0;
function ok(name, cond) {
  if (cond) { pass += 1; console.log(`[PASS] ${name}`); }
  else { fail += 1; console.error(`[FAIL] ${name}`); }
}
function writeJson(root, rel, data) {
  const p = path.join(root, rel);
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, JSON.stringify(data, null, 2) + '\n');
  return p;
}
function runCli(args) {
  return spawnSync(process.execPath, [derivePath, ...args], { encoding: 'utf8' });
}
function eq(a, b) { return JSON.stringify(a) === JSON.stringify(b); }

// ---------------------------------------------------------------- fixture
const fix = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-derive-'));
const board = {
  columns: ['DEV_EXECUTION', 'SPRINT_BACKLOG_REFINEMENT', 'CLOSED'],
  tasks: [
    { id: 'T1', type: 'bug', state: 'CLOSED', assignee: 'dev-agent' },
    { id: 'T2', type: 'task', state: 'CLOSED', assignee: 'dev-agent' },
    { id: 'T3', type: 'bug', state: 'CLOSED', assignee: 'qa-agent' },
    { id: 'T4', type: 'feature', state: 'DEV_EXECUTION', assignee: 'dev-agent' },
    { id: 'T5', type: 'task', state: 'SPRINT_BACKLOG_REFINEMENT', assignee: 'po-agent' },
    { id: 'FB-1', type: 'bug', state: 'CLOSED', assignee: 'sm-agent' },
    { id: 'FB-2', type: 'bug', state: 'DEV_EXECUTION', assignee: 'dev-agent' },
  ],
};
writeJson(fix, '.agile_system/board.json', board);
writeJson(fix, '.agile_system/system_snapshot.json', { quota_utilization: 0.95, saved_at: '2026-08-04_1039', board_locked: false });
writeJson(fix, '.agile_system/okrs.json', {
  objectives: [
    { id: 'O1', key_results: [{ id: 'KR1', status: 'COMPLETE' }, { id: 'KR2', status: 'IN_PROGRESS' }] },
    { id: 'O2', key_results: [{ id: 'KR1', status: 'COMPLETE' }, { id: 'KR2', status: 'COMPLETE' }, { id: 'KR3', status: 'PENDING' }] },
  ],
});
const storePath = writeJson(fix, '.agile_system/estimation_calibration.json', { global: { sample_count: 7, sum_estimate_h: 10, sum_actual_h: 5, factor: 0.5 } });
const storeBytesBefore = fs.readFileSync(storePath, 'utf8');
writeJson(fix, '.agile_system/telemetry.json', {
  sprints: [{ id: 9, goal: 'keep-me' }],
  custom_prev_key: { keep: true },
  current: {
    velocity: 99, cycle_time: 99, bugs: 99, deployments: 5, active_users: 3,
    retention_rate: 0.5, mrr: 10, okr_progress: { stale: 1 }, research_spikes_run: 99,
    feasibility_go_rate: 0.25, feedback_received: 99,
  },
});
// events ledger: T1 2h, T2 6h, T3 4h, FB-1 close-only, OTHER-9 not on board
const ev = (taskId, to, ts) => ({ eventType: 'TASK_STATUS_UPDATED', timestamp: ts, payload: { taskId, to } });
const events = [
  ev('T1', 'IN_PROGRESS', '2026-01-01T00:00:00.000Z'), ev('T1', 'CLOSED', '2026-01-01T02:00:00.000Z'),
  ev('T2', 'DEV_EXECUTION', '2026-01-01T00:00:00.000Z'), ev('T2', 'CLOSED', '2026-01-01T06:00:00.000Z'),
  ev('T3', 'IN_PROGRESS', '2026-01-01T00:00:00.000Z'), ev('T3', 'CLOSED', '2026-01-01T04:00:00.000Z'),
  ev('FB-1', 'CLOSED', '2026-01-01T03:00:00.000Z'),
  ev('OTHER-9', 'IN_PROGRESS', '2026-01-01T00:00:00.000Z'), ev('OTHER-9', 'CLOSED', '2026-01-01T09:00:00.000Z'),
];
events.forEach((e, i) => writeJson(fix, `.agile_system/events/e${i}.json`, e));
const inboxDir = path.join(fix, 'docs', 'feedback', 'inbox');
fs.mkdirSync(inboxDir, { recursive: true });
for (const n of ['a.md', 'b.md', 'c.md']) fs.writeFileSync(path.join(inboxDir, n), 'x\n');

// ---------------------------------------------------------------- [1] exact derivation
console.log('[1] fixture derivation (exact counts)');
const r1 = runCli(['--project-root', fix, '--now', NOW, '--no-gh']);
ok('cli exit 0', r1.status === 0);
ok('summary line printed', (r1.stdout || '').includes('[telemetry] derived closed=4'));
const tel = JSON.parse(fs.readFileSync(path.join(fix, '.agile_system/telemetry.json'), 'utf8'));
const cur = tel.current;
ok('velocity == closed count (4)', cur.velocity === 4);
ok('bugs == closed bug tasks (3)', cur.bugs === 3);
ok('cycle_time == median ledger pair (4h)', cur.cycle_time === 4);
ok('feedback_received == inbox files (3, FB tasks not summed)', cur.feedback_received === 3);
ok('estimation_samples == store global (7)', cur.estimation_samples === 7);
ok('deployments kept previous under --no-gh (5)', cur.deployments === 5);
ok('active_users kept previous (3)', cur.active_users === 3);
ok('mrr kept previous (10)', cur.mrr === 10);
ok('okr_progress counts COMPLETE KRs (3/5)', cur.okr_progress.complete_krs === 3 && cur.okr_progress.total_krs === 5);
ok('okr by_objective exact', eq(cur.okr_progress.by_objective, { O1: { complete: 1, total: 2 }, O2: { complete: 2, total: 3 } }));
ok('research_spikes_run == 0 (no spike tasks)', cur.research_spikes_run === 0);
ok('sprints preserved verbatim', eq(tel.sprints, [{ id: 9, goal: 'keep-me' }]));
ok('unknown prev key preserved', eq(tel.custom_prev_key, { keep: true }));
ok('quota: stale-only labelled, utilization null (no fabricated %)',
  cur.quota.source === 'stale_snapshot' && cur.quota.utilization === null && cur.quota_utilization === null);
ok('quota: snapshot value kept labelled in detail', cur.quota.detail.snapshot_value === 0.95);
ok('derivation_meta provenance per group',
  tel.derivation_meta.source.includes('telemetry-derive.js')
  && tel.derivation_meta.groups.board.source === 'board.json'
  && tel.derivation_meta.groups.board.closed === 4
  && tel.derivation_meta.groups.feedback.inbox_files === 3
  && tel.derivation_meta.groups.feedback.fb_board_tasks === 2
  && tel.derivation_meta.groups.cycle_time.pairs === 3);
ok('board by_state exact', eq(tel.derivation_meta.groups.board.by_state, { CLOSED: 4, DEV_EXECUTION: 2, SPRINT_BACKLOG_REFINEMENT: 1 }));
ok('board by_assignee exact', eq(tel.derivation_meta.groups.board.by_assignee, { 'dev-agent': 4, 'po-agent': 1, 'qa-agent': 1, 'sm-agent': 1 }));
ok('estimation store untouched (read-only)', fs.readFileSync(storePath, 'utf8') === storeBytesBefore);

// ---------------------------------------------------------------- [2] idempotency
console.log('[2] idempotency');
const r2 = runCli(['--project-root', fix, '--now', NOW, '--no-gh']);
const tel2 = JSON.parse(fs.readFileSync(path.join(fix, '.agile_system/telemetry.json'), 'utf8'));
ok('re-run exit 0', r2.status === 0);
ok('same inputs + same --now -> identical output', eq(tel2, tel));

// ---------------------------------------------------------------- [3] dry-run
console.log('[3] dry-run writes nothing');
const bytesBefore = fs.readFileSync(path.join(fix, '.agile_system/telemetry.json'), 'utf8');
const r3 = runCli(['--project-root', fix, '--now', NOW, '--no-gh', '--dry-run']);
ok('dry-run exit 0', r3.status === 0);
ok('dry-run prints diff plan', (r3.stdout || '').includes('dry-run') && (r3.stdout || '').includes('velocity:'));
ok('dry-run leaves file bytes unchanged', fs.readFileSync(path.join(fix, '.agile_system/telemetry.json'), 'utf8') === bytesBefore);

// ---------------------------------------------------------------- [4] quota-source units
console.log('[4] quota-source honesty');
const qs = require(quotaPath);
const qStale = qs.probeQuota({ root: fix, env: {}, now: NOW });
ok('stale-only fixture -> stale_snapshot + null', qStale.source === 'stale_snapshot' && qStale.utilization === null);
ok('stale observed_at from snapshot saved_at', qStale.observed_at === '2026-08-04T10:39:00.000Z');
writeJson(fix, '.agile_system/quota_source.json', { utilization: 0.42, observed_at: '2026-12-11T20:00:00.000Z' });
const qLive = qs.probeQuota({ root: fix, env: {}, now: NOW });
ok('fresh live_file wins with real utilization', qLive.source === 'live_file' && qLive.utilization === 0.42);
writeJson(fix, '.agile_system/quota_source.json', { utilization: 0.42, observed_at: '2026-12-01T00:00:00.000Z' });
const qLiveStale = qs.probeQuota({ root: fix, env: {}, now: NOW });
ok('stale live_file falls through (no fabricated %)', qLiveStale.source === 'stale_snapshot' && qLiveStale.utilization === null);
fs.rmSync(path.join(fix, '.agile_system/quota_source.json'));
const emptyRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'quota-empty-'));
const qNone = qs.probeQuota({ root: emptyRoot, env: {}, now: NOW });
ok('no source at all -> unavailable + null', qNone.source === 'unavailable' && qNone.utilization === null);
const probes = [];
const qGh = qs.probeGithubRateLimit(() => JSON.stringify({ resources: { core: { limit: 5000, used: 1000, remaining: 4000 } } }), probes);
ok('github probe labelled GitHub-only with ratio', qGh.source === 'github_api_rate_limit' && qGh.utilization === 0.2
  && /GitHub API core quota ONLY/.test(qGh.detail.scope));
const qGhBlock = qs.probeQuota({ root: emptyRoot, env: {}, now: NOW, allowGithub: true, ghRunner: () => JSON.stringify({ resources: { core: { limit: 5000, used: 2500, remaining: 2500 } } }) });
ok('opt-in github block via probeQuota', qGhBlock.source === 'github_api_rate_limit' && qGhBlock.utilization === 0.5);

// ---------------------------------------------------------------- [5] null cycle + injected deployments (unit)
console.log('[5] module-level edges');
const derive = require(derivePath);
const fix2 = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-min-'));
writeJson(fix2, '.agile_system/board.json', { tasks: [{ id: 'X1', type: 'task', state: 'CLOSED', assignee: 'dev-agent' }] });
const d2 = derive.deriveTelemetry({ root: fix2, now: NOW, noGh: true });
ok('no ledger pairs -> cycle_time null (unknown, not 0)', d2.telemetry.current.cycle_time === null);
ok('missing okrs/store/inbox -> defaults + notes, no crash',
  eq(d2.telemetry.current.okr_progress, {}) && d2.telemetry.current.estimation_samples === 0);
const dGh = derive.deriveTelemetry({ root: fix, now: NOW, ghRunner: () => '[{"number":1},{"number":2},{"number":3}]' });
ok('injected gh runner -> deployments=3 labelled', dGh.telemetry.current.deployments === 3
  && /gh pr list/.test(dGh.telemetry.derivation_meta.groups.deployments.source));
const dGhFail = derive.deriveTelemetry({ root: fix, now: NOW, ghRunner: () => { throw new Error('offline'); } });
ok('gh failure -> previous deployments kept + noted', dGhFail.telemetry.current.deployments === 5
  && dGhFail.telemetry.derivation_meta.groups.deployments.notes.join(' ').includes('kept previous'));

// ---------------------------------------------------------------- [6] ceremony hook warn-only
console.log('[6] telemetry-hook warn-only');
const hookProj = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-hook-'));
fs.mkdirSync(path.join(hookProj, 'scripts'), { recursive: true });
fs.writeFileSync(path.join(hookProj, 'scripts', 'telemetry-derive.js'), 'process.exit(1);\n');
const hookLog = path.join(hookProj, 'ceremony.log');
fs.writeFileSync(hookLog, '');
const hookRun = spawnSync('bash', ['-c', `. '${hookPath}'; telemetry_close_hook micro_sync '${hookProj}' '${hookLog}'; echo HOOK_EXIT=$?`], { encoding: 'utf8' });
ok('hook returns 0 on derivation failure', hookRun.status === 0 && (hookRun.stdout || '').includes('HOOK_EXIT=0'));
ok('hook appends WARN to ceremony log', fs.readFileSync(hookLog, 'utf8').includes('[telemetry] WARN'));
const hookProj2 = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-hook2-'));
const hookLog2 = path.join(hookProj2, 'ceremony.log');
const hookRun2 = spawnSync('bash', ['-c', `. '${hookPath}'; telemetry_close_hook exec_review '${hookProj2}' '${hookLog2}'; echo HOOK_EXIT=$?`], { encoding: 'utf8' });
ok('hook returns 0 silently when derive script missing', hookRun2.status === 0 && (hookRun2.stdout || '').includes('HOOK_EXIT=0'));

// ---------------------------------------------------------------- [7] TASK-C7-44 shared event-ledger migration
console.log('[7] shared event-ledger (TASK-C7-44): parity, standalone fallback, corrupt tolerance');
{
  const ledger = require(ledgerPath);
  const c744Dirs = [];
  const mkProj = () => {
    const proj = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-c744-'));
    c744Dirs.push(proj);
    writeJson(proj, '.agile_system/board.json', board);
    writeJson(proj, '.agile_system/system_snapshot.json', { quota_utilization: 0.95, saved_at: '2026-08-04_1039', board_locked: false });
    writeJson(proj, '.agile_system/okrs.json', {
      objectives: [
        { id: 'O1', key_results: [{ id: 'KR1', status: 'COMPLETE' }, { id: 'KR2', status: 'IN_PROGRESS' }] },
        { id: 'O2', key_results: [{ id: 'KR1', status: 'COMPLETE' }, { id: 'KR2', status: 'COMPLETE' }, { id: 'KR3', status: 'PENDING' }] },
      ],
    });
    writeJson(proj, '.agile_system/estimation_calibration.json', { global: { sample_count: 7, sum_estimate_h: 10, sum_actual_h: 5, factor: 0.5 } });
    writeJson(proj, '.agile_system/telemetry.json', {
      sprints: [{ id: 9, goal: 'keep-me' }],
      custom_prev_key: { keep: true },
      current: {
        velocity: 99, cycle_time: 99, bugs: 99, deployments: 5, active_users: 3,
        retention_rate: 0.5, mrr: 10, okr_progress: { stale: 1 }, research_spikes_run: 99,
        feasibility_go_rate: 0.25, feedback_received: 99,
      },
    });
    // Hand-written legacy ledger (pre-C7-40 shapes, as in [1]) + junk siblings.
    events.forEach((e, i) => writeJson(proj, `.agile_system/events/e${i}.json`, e));
    fs.writeFileSync(path.join(proj, '.agile_system', 'events', 'corrupt.json'), '{broken json');
    fs.writeFileSync(path.join(proj, '.agile_system', 'events', 'note.txt'), 'not an event');
    fs.writeFileSync(path.join(proj, '.agile_system', 'events', 'null.json'), 'null');
    // Shared-module-written UUID8 events (duplicate T1 pair, deterministic ids):
    // both the shared reader and the standalone shim must read these.
    ledger.appendEventSync('TASK_STATUS_UPDATED', 'github-project-sync',
      { taskId: 'T1', from: null, to: 'IN_PROGRESS' },
      { baseDir: proj, timestamp: '2026-01-01T00:00:00.000Z', eventId: 'c7440001-1111-4111-8111-111111111111' });
    ledger.appendEventSync('TASK_STATUS_UPDATED', 'github-project-sync',
      { taskId: 'T1', from: 'IN_PROGRESS', to: 'CLOSED' },
      { baseDir: proj, timestamp: '2026-01-01T02:00:00.000Z', eventId: 'c7440002-2222-4222-8222-222222222222' });
    const inbox = path.join(proj, 'docs', 'feedback', 'inbox');
    fs.mkdirSync(inbox, { recursive: true });
    for (const n of ['a.md', 'b.md', 'c.md']) fs.writeFileSync(path.join(inbox, n), 'x\n');
    return proj;
  };
  try {
    const projShared = mkProj();
    const projShim = mkProj();
    const projAlone = mkProj();
    const eventsDir = path.join(projShared, '.agile_system', 'events');

    // Shared-path delegation + reader identity on the same ledger dir.
    ok('[C7-44] canonical derive delegates to shared event-ledger module', derive._ledgerLib === ledger);
    const sharedEvents = ledger.loadEvents(eventsDir);
    ok('[C7-44] derive.loadEvents == shared loadEvents (incl. shared-written UUID8 + legacy hand-written)',
      eq(derive.loadEvents(eventsDir), sharedEvents));
    ok('[C7-44] corrupt .json skipped, non-.json skipped, parseable null kept (12 of 14 files)',
      sharedEvents.length === 12 && sharedEvents.includes(null));
    const t1Shared = sharedEvents.filter((e) => e && e.eventId && String(e.eventId).startsWith('c7440001'));
    ok('[C7-44] shared-written UUID8 event readable (filename/body contract files present)',
      t1Shared.length === 1 && fs.existsSync(path.join(eventsDir, '2026-01-01T00-00-00-000Z-TASK_STATUS_UPDATED-c7440001.json')));

    // Deterministic ordering + missing-dir semantics (both readers).
    const ordDir = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-c744-ord-'));
    c744Dirs.push(ordDir);
    for (const [name, marker] of [['c.json', 'C'], ['a.json', 'A'], ['b.json', 'B']]) {
      fs.writeFileSync(path.join(ordDir, name), JSON.stringify({ marker }));
    }
    fs.writeFileSync(path.join(ordDir, 'x.json'), '{broken');
    fs.writeFileSync(path.join(ordDir, 'y.txt'), 'junk');
    const ordMarkers = derive.loadEvents(ordDir).map((e) => e.marker);
    ok('[C7-44] deterministic filename ordering, corrupt/non-json skipped', eq(ordMarkers, ['A', 'B', 'C'])
      && eq(ledger.loadEvents(ordDir).map((e) => e.marker), ['A', 'B', 'C']));
    ok('[C7-44] missing events dir -> empty ledger (shared reader)',
      eq(ledger.loadEvents(path.join(ordDir, 'nope')), []) && eq(derive.loadEvents(path.join(ordDir, 'nope')), []));

    // Shared-path derived telemetry (in-process canonical module).
    const derivedShared = derive.deriveTelemetry({ root: projShared, now: NOW, noGh: true }).telemetry;
    ok('[C7-44] shared-path cycle_time unchanged (median 4h, 3 pairs)',
      derivedShared.current.cycle_time === 4 && derivedShared.derivation_meta.groups.cycle_time.pairs === 3);

    // Standalone shim copy: telemetry-derive.js + its pre-existing
    // quota-source.js sibling, but NO lib/event-ledger.js beside it.
    // (quota-source is copied so the quota block — an orthogonal
    // pre-existing sibling fallback — is identical on both paths and
    // the parity assertion below can be byte-object exact; a strict
    // alone-copy run follows separately.)
    const soloScripts = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-c744-solo-'));
    c744Dirs.push(soloScripts);
    fs.copyFileSync(derivePath, path.join(soloScripts, 'telemetry-derive.js'));
    fs.copyFileSync(quotaPath, path.join(soloScripts, 'quota-source.js'));
    ok('[C7-44] standalone copy has no resolvable lib/event-ledger.js',
      !fs.existsSync(path.join(soloScripts, 'lib', 'event-ledger.js')));
    const soloMod = require(path.join(soloScripts, 'telemetry-derive.js'));
    ok('[C7-44] standalone module _ledgerLib is null (shim path taken)', soloMod._ledgerLib === null);
    ok('[C7-44] shim loadEvents == shared loadEvents on same ledger (both directions readable)',
      eq(soloMod.loadEvents(eventsDir), sharedEvents));
    ok('[C7-44] shim missing-dir -> []', eq(soloMod.loadEvents(path.join(ordDir, 'nope')), []));

    const shimRun = spawnSync(process.execPath,
      [path.join(soloScripts, 'telemetry-derive.js'), '--project-root', projShim, '--now', NOW, '--no-gh'],
      { encoding: 'utf8' });
    ok('[C7-44] standalone shim CLI exit 0', shimRun.status === 0);
    const derivedShim = JSON.parse(fs.readFileSync(path.join(projShim, '.agile_system', 'telemetry.json'), 'utf8'));
    ok('[C7-44] shared-path vs shim-path: identical derived telemetry object on identical fixture ledger',
      eq(derivedShim, derivedShared));

    // Strict alone copy: ONLY telemetry-derive.js in its temp dir
    // (no lib/, no quota-source sibling) must still derive correctly;
    // quota falls back to its pre-existing labelled-unavailable block.
    const aloneDir = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-c744-alone-'));
    c744Dirs.push(aloneDir);
    const aloneScript = path.join(aloneDir, 'telemetry-derive.js');
    fs.copyFileSync(derivePath, aloneScript);
    const aloneRun = spawnSync(process.execPath,
      [aloneScript, '--project-root', projAlone, '--now', NOW, '--no-gh'], { encoding: 'utf8' });
    ok('[C7-44] strict alone-copy CLI exit 0', aloneRun.status === 0);
    const derivedAlone = JSON.parse(fs.readFileSync(path.join(projAlone, '.agile_system', 'telemetry.json'), 'utf8'));
    ok('[C7-44] strict alone copy derives ledger/board fields correctly',
      derivedAlone.current.velocity === 4 && derivedAlone.current.bugs === 3
      && derivedAlone.current.cycle_time === 4 && derivedAlone.current.feedback_received === 3
      && derivedAlone.current.okr_progress.complete_krs === 3
      && derivedAlone.current.quota.source === 'unavailable' && derivedAlone.current.quota.utilization === null);
  } finally {
    for (const d of c744Dirs) { try { fs.rmSync(d, { recursive: true, force: true }); } catch { /* best effort */ } }
  }
}

// ---------------------------------------------------------------- [10] TASK-C7-46 invoke ledger daily derivation
console.log('[10] invoke-ledger derivation (TASK-C7-46): daily aggregates, trigger split, null propagation');
{
  // Pure-unit aggregation over fixture rows (schema v1 shape, verbatim fields).
  const row = (o) => ({
    schema: 1, ts: '2026-12-11T10:00:00.000Z', invoke_id: 'run-x:inv-1', ceremony_run_id: 'run-x',
    ceremony: 'micro_sync', phase: 'turn', agent: 'dev-agent', attempt: 1,
    trigger_reason: 'guard_finding:active-participant', model_tier: 'opencode/deepseek-v4.1-flash-free',
    wall_s: 1, cpu_s: null, tokens: null, result: 'reply', reply_present: true, ...o,
  });
  const unitRows = [
    row({ wall_s: 1.5, tokens: 120 }),
    row({ attempt: 2, wall_s: 0.5, result: 'no_reply', reply_present: false }),
    row({ ceremony: 'exec_review', trigger_reason: 'exec', wall_s: 2, cpu_s: 0.25, tokens: 80 }),
    row({ ts: '2026-12-12T09:00:00.000Z', trigger_reason: 'floor_6h', wall_s: 3, result: 'timeout', reply_present: false }),
    row({ ts: '2026-12-12T10:00:00.000Z', trigger_reason: 'shadow_would_skip', wall_s: 1 }),
    row({ schema: 2 }),
    { schema: 1, ceremony: 'micro_sync', agent: 'dev-agent', result: 'reply', wall_s: 1 }, // no ts -> invalid
  ];
  const st = derive.computeInvokeLedgerStats(unitRows);
  ok('[C7-46] unit: total_spawns=5 (schema2+invalid excluded)', st.total_spawns === 5);
  ok('[C7-46] unit: skipped counts (schema=1, invalid=1)', st.skipped_schema === 1 && st.skipped_invalid === 1);
  ok('[C7-46] unit: total_wall_s=8 replies=3 reply_rate=0.6', st.total_wall_s === 8 && st.total_replies === 3 && st.reply_rate === 0.6);
  ok('[C7-46] unit: cpu sum=0.25 with coverage 1 (nulls not zero-filled)', st.cpu_s === 0.25 && st.rows_with_cpu_s === 1);
  ok('[C7-46] unit: tokens sum=200 with coverage 2', st.tokens === 200 && st.rows_with_tokens === 2);
  ok('[C7-46] unit: by_result exact', eq(st.by_result, { no_reply: 1, reply: 3, timeout: 1 }));
  const day11 = st.days['2026-12-11'];
  ok('[C7-46] unit: day1 spawns=3 wall=4 replies=2 rate=0.6667',
    day11.spawns === 3 && day11.wall_s === 4 && day11.replies === 2 && day11.reply_rate === 0.6667);
  ok('[C7-46] unit: day1 by_ceremony split (micro 2/0.5, exec 1/1)',
    day11.by_ceremony.micro_sync.spawns === 2 && day11.by_ceremony.micro_sync.reply_rate === 0.5
    && day11.by_ceremony.exec_review.spawns === 1 && day11.by_ceremony.exec_review.reply_rate === 1);
  ok('[C7-46] unit: day1 by_trigger_reason guard_finding class',
    day11.by_trigger_reason['guard_finding:active-participant'].spawns === 2
    && day11.by_trigger_reason.exec.spawns === 1);
  ok('[C7-46] unit: day1 combined ceremony|trigger key',
    day11.by_ceremony_trigger_reason['micro_sync|guard_finding:active-participant'].wall_s === 2);
  const day12 = st.days['2026-12-12'];
  ok('[C7-46] unit: day2 floor_6h + shadow_would_skip buckets',
    day12.by_trigger_reason.floor_6h.spawns === 1 && day12.by_trigger_reason.floor_6h.reply_rate === 0
    && day12.by_trigger_reason.shadow_would_skip.reply_rate === 1);
  ok('[C7-46] unit: day2 null cpu/tokens propagate (sums null, rates intact)',
    day12.cpu_s === null && day12.tokens === null && day12.rows_with_cpu_s === 0 && day12.rows_with_tokens === 0
    && day12.spawns === 2 && day12.reply_rate === 0.5);
  ok('[C7-46] unit: latest_day + empty-input null honesty',
    st.latest_day === '2026-12-12'
    && derive.computeInvokeLedgerStats([]).reply_rate === null
    && derive.computeInvokeLedgerStats([]).cpu_s === null
    && derive.computeInvokeLedgerStats([]).tokens === null
    && derive.computeInvokeLedgerStats([]).latest_day === null);

  // Integration: fixture project root with the ledger file + counter + a STALE
  // quota snapshot (0.95 @2026-08-04 must never surface as current).
  const fix10 = fs.mkdtempSync(path.join(os.tmpdir(), 'telemetry-c746-'));
  try {
    writeJson(fix10, '.agile_system/board.json', { tasks: [{ id: 'X1', type: 'task', state: 'CLOSED', assignee: 'dev-agent' }] });
    writeJson(fix10, '.agile_system/system_snapshot.json', { quota_utilization: 0.95, saved_at: '2026-08-04_1039' });
    const ledgerDir = path.join(fix10, '.agile_system', 'events');
    fs.mkdirSync(ledgerDir, { recursive: true });
    const lines = unitRows.slice(0, 5).map((r) => JSON.stringify(r));
    lines.push(JSON.stringify(unitRows[5])); // schema 2
    lines.push('{broken json'); // corrupt line
    lines.push(JSON.stringify(unitRows[6])); // invalid (no ts)
    fs.writeFileSync(path.join(ledgerDir, 'invoke-ledger.jsonl'), lines.join('\n') + '\n');
    fs.writeFileSync(path.join(fix10, '.agile_system', 'invoke_ledger_write_failures'), '7\n');
    const d10 = derive.deriveTelemetry({ root: fix10, now: NOW, noGh: true });
    const inv = d10.telemetry.current.invoke_ledger;
    ok('[C7-46] integration: current.invoke_ledger totals (5 spawns, wall 8, rate 0.6)',
      inv.total_spawns === 5 && inv.total_wall_s === 8 && inv.reply_rate === 0.6);
    ok('[C7-46] integration: days bucketed 2026-12-11/12 with trigger split',
      inv.days['2026-12-11'].spawns === 3 && inv.days['2026-12-12'].spawns === 2
      && inv.days['2026-12-12'].by_trigger_reason.floor_6h.spawns === 1);
    ok('[C7-46] integration: write_failures counter read (7)', inv.write_failures === 7);
    ok('[C7-46] integration: quota stale never current (source stale_snapshot, utilization null, status unavailable)',
      inv.quota.source === 'stale_snapshot' && inv.quota.utilization === null && inv.quota.status === 'unavailable'
      && inv.quota.observed_at === '2026-08-04T10:39:00.000Z');
    const g10 = d10.telemetry.derivation_meta.groups.invoke_ledger;
    ok('[C7-46] integration: derivation_meta group provenance + skip counts',
      g10.file_present === true && g10.rows === 7 && g10.corrupt_lines === 1
      && g10.skipped_schema === 1 && g10.skipped_invalid === 1 && g10.write_failures === 7);
    ok('[C7-46] integration: summary line carries invoke aggregates',
      d10.summary.includes('invoke_spawns=5') && d10.summary.includes('invoke_wall_s=8') && d10.summary.includes('invoke_reply_rate=0.6'));
    // Idempotent: same inputs + same --now -> identical invoke_ledger object.
    const d10b = derive.deriveTelemetry({ root: fix10, now: NOW, noGh: true });
    ok('[C7-46] integration: idempotent re-derivation', eq(d10b.telemetry.current.invoke_ledger, inv));
    // Absent counter file -> write_failures null (not 0).
    fs.rmSync(path.join(fix10, '.agile_system', 'invoke_ledger_write_failures'));
    const d10c = derive.deriveTelemetry({ root: fix10, now: NOW, noGh: true });
    ok('[C7-46] integration: absent counter -> write_failures null',
      d10c.telemetry.current.invoke_ledger.write_failures === null);
    // CLI dry-run still writes nothing and plans the new key (write once first).
    const cliReal = runCli(['--project-root', fix10, '--now', NOW, '--no-gh']);
    ok('[C7-46] integration: CLI real run exit 0 + writes invoke_ledger',
      cliReal.status === 0
      && JSON.parse(fs.readFileSync(path.join(fix10, '.agile_system', 'telemetry.json'), 'utf8')).current.invoke_ledger.total_spawns === 5);
    const before10 = fs.readFileSync(path.join(fix10, '.agile_system', 'telemetry.json'), 'utf8');
    const cli10 = runCli(['--project-root', fix10, '--now', NOW, '--no-gh', '--dry-run']);
    ok('[C7-46] integration: CLI dry-run exit 0 + plan mentions invoke_ledger + no write',
      cli10.status === 0 && (cli10.stdout || '').includes('invoke_ledger:')
      && fs.readFileSync(path.join(fix10, '.agile_system', 'telemetry.json'), 'utf8') === before10);
  } finally {
    try { fs.rmSync(fix10, { recursive: true, force: true }); } catch { /* best effort */ }
  }
}

// ---------------------------------------------------------------- cleanup + verdict
for (const d of [fix, fix2, emptyRoot, hookProj, hookProj2]) {
  try { fs.rmSync(d, { recursive: true, force: true }); } catch { /* best effort */ }
}
console.log(`\npass=${pass} fail=${fail}`);
process.exit(fail ? 1 : 0);
