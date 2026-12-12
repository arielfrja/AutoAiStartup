#!/usr/bin/env node
/* scripts/test/estimation-calibration-test.js — T1 PR-1 engine+CLI (fixture
 * board/events/store in temp dir; no repo state touched). */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const eng = require('../../src/engine/estimation-calibration.js');

const ROOT = path.join(__dirname, '..', '..');
let pass = 0;
const ok = (name, cond) => { assert.ok(cond, name); pass++; console.log(`  ✓ ${name}`); };

const closed = (id, type, agent, est, act) => ({ id, type, assignee: agent, state: 'CLOSED', estimate_h: est, actual_h: act });

console.log('[1] computeCalibration: exact-key factor (plan G-W-T example)');
{
  const s = eng.computeCalibration([
    closed('A', 'feature', 'dev-agent', 2, 3),
    closed('B', 'feature', 'dev-agent', 4, 4),
    closed('C', 'feature', 'dev-agent', 6, 9)
  ]);
  const e = s.keys['feature|dev-agent'];
  ok('sample_count=3 sums 12/16', e.sample_count === 3 && e.sum_estimate_h === 12 && e.sum_actual_h === 16);
  ok('factor 1.33 (2dp)', e.factor === 1.33);
  ok('adjustedEstimate applies exact factor', eng.adjustedEstimate(3, 'feature', 'dev-agent', s) === 3.99);
}

console.log('[2] n<3 gate + exclusion rules');
{
  const s = eng.computeCalibration([
    closed('A', 'bug', 'qa-agent', 2, 4),
    closed('B', 'bug', 'qa-agent', 2, 4),
    { id: 'C', type: 'bug', assignee: 'qa-agent', state: 'CLOSED', estimate_h: 2, actual_h: null },
    { id: 'D', type: 'bug', assignee: 'qa-agent', state: 'DEV_EXECUTION', estimate_h: 2, actual_h: 9 },
    { id: 'E', type: 'bug', assignee: 'qa-agent', state: 'CLOSED', estimate_h: null, actual_h: 9 }
  ]);
  ok('only fully-measured CLOSED tasks count (n=2)', s.global.sample_count === 2 && s.keys['bug|qa-agent'].factor === null);
  ok('factorFor null below gate → adjusted=raw', eng.factorFor(s, 'bug', 'qa-agent') === null && eng.adjustedEstimate(5, 'bug', 'qa-agent', s) === 5);
  ok('empty board → all-zero store', eng.computeCalibration([]).global.sample_count === 0);
}

console.log('[3] fallback chain type→agent→global→1.0 (Q3)');
{
  const tasks = [
    // exact feature|dev-agent n=2 (gated) but by_type feature reaches 3 via qa-agent
    closed('A', 'feature', 'dev-agent', 2, 2), closed('B', 'feature', 'dev-agent', 2, 2),
    closed('C', 'feature', 'qa-agent', 2, 8),
    // by_agent devops-agent reaches 3 via other types, type doc n=1
    closed('D', 'doc', 'devops-agent', 4, 2), closed('E', 'task', 'devops-agent', 4, 2), closed('F', 'bug', 'devops-agent', 4, 2),
    // global only for unseen type+agent: need global n>=3 (already 9)
    closed('G', 'zzzseen', 'nobody-agent', 1, 1)
  ];
  const s = eng.computeCalibration(tasks);
  const viaType = eng.factorForRecord(s, 'feature', 'dev-agent');
  ok('exact n=2 falls through to by_type (factor (2+2+8)/6=2)', viaType.source === 'type' && viaType.factor === 2);
  const viaAgent = eng.factorForRecord(s, 'doc', 'devops-agent');
  ok('by_agent fallback (sum 6/12=0.5)', viaAgent.source === 'agent' && viaAgent.factor === 0.5);
  const viaGlobal = eng.factorForRecord(s, 'unseen-type', 'unseen-agent');
  ok('global fallback', viaGlobal.source === 'global' && viaGlobal.factor !== null);
  const empty = eng.computeCalibration([]);
  ok('empty store → null → adjusted 1.0', eng.factorFor(empty, 'x', 'y') === null && eng.adjustedEstimate(7, 'x', 'y', empty) === 7);
}

console.log('[4] clamp bounds + rounding (Q4)');
{
  const hi = eng.computeCalibration([closed('A', 't', 'a', 1, 10), closed('B', 't', 'a', 1, 10), closed('C', 't', 'a', 1, 10)]);
  ok('factor 10 clamped to 4.0', hi.keys['t|a'].factor === 4);
  const lo = eng.computeCalibration([closed('A', 't', 'a', 10, 1), closed('B', 't', 'a', 10, 1), closed('C', 't', 'a', 10, 1)]);
  ok('factor 0.1 clamped to 0.25', lo.keys['t|a'].factor === 0.25);
  ok('clampFactor direct', eng.clampFactor(1.005) === 1.01 || eng.clampFactor(1.005) === 1);
}

console.log('[5] ledger derivation (Q1 wall-clock)');
{
  const evs = [
    { timestamp: '2026-01-01T10:00:00.000Z', payload: { taskId: 'T', from: 'BACKLOG', to: 'IN_PROGRESS' } },
    { timestamp: '2026-01-01T11:00:00.000Z', payload: { taskId: 'T', from: 'IN_PROGRESS', to: 'DEV_EXECUTION' } },
    { timestamp: '2026-01-01T12:30:00.000Z', payload: { taskId: 'T', from: 'DEV_EXECUTION', to: 'CLOSED' } },
    { timestamp: '2026-01-01T09:00:00.000Z', payload: { taskId: 'OTHER', from: null, to: 'IN_PROGRESS' } }
  ];
  ok('first IN_PROGRESS-family → CLOSED = 2.5h', eng.deriveActualFromEvents('T', evs) === 2.5);
  ok('missing CLOSED → null', eng.deriveActualFromEvents('T', evs.slice(0, 2)) === null);
  ok('missing start → null', eng.deriveActualFromEvents('NOPE', evs) === null);
}

console.log('[6] store normalization (v1 stub backward-compat)');
{
  const v1 = { schema_version: 1, calibration: {}, note: 'stub' };
  const s = eng.normalizeStore(v1);
  ok('v1 → v2 empties', s.schema_version === 2 && s.global.sample_count === 0 && s.clamp[0] === 0.25);
}

console.log('[7] CLI record-close + report + recompute (temp fixture project)');
{
  const tmp = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.cal-test-'));
  try {
    const board = { tasks: [
      { id: 'FIX-1', type: 'feature', assignee: 'dev-agent', state: 'CLOSED', estimate_h: 2, actual_h: null, closed_at: '2026-01-01T12:00:00.000Z' },
      { id: 'FIX-2', type: 'feature', assignee: 'dev-agent', state: 'CLOSED', estimate_h: 2, actual_h: null, closed_at: '2026-01-01T13:00:00.000Z' },
      { id: 'FIX-3', type: 'feature', assignee: 'dev-agent', state: 'CLOSED', estimate_h: 4, actual_h: null, closed_at: '2026-01-01T14:00:00.000Z' }
    ] };
    const boardPath = path.join(tmp, 'board.json');
    const storePath = path.join(tmp, 'estimation_calibration.json');
    const eventsDir = path.join(tmp, 'events');
    fs.mkdirSync(eventsDir, { recursive: true });
    fs.writeFileSync(boardPath, JSON.stringify(board, null, 1));
    const ev = (id, ts, to) => ({ eventId: id, eventType: 'TASK_STATUS_UPDATED', timestamp: ts, agentId: 'github-project-sync', payload: { taskId: 'FIX-1', from: null, to } });
    fs.writeFileSync(path.join(eventsDir, 'e1.json'), JSON.stringify(ev('a', '2026-01-01T10:00:00.000Z', 'IN_PROGRESS')));
    fs.writeFileSync(path.join(eventsDir, 'e2.json'), JSON.stringify(ev('b', '2026-01-01T12:00:00.000Z', 'CLOSED')));
    const cli = path.join(ROOT, 'scripts', 'estimation-calibrate.js');
    const run = (...args) => execFileSync('node', [cli, ...args, '--board', boardPath, '--store', storePath, '--events-dir', eventsDir], { encoding: 'utf8' });
    // dry-run writes nothing
    const dry = run('record-close', 'FIX-1', '--dry-run');
    ok('dry-run record-close derives 2h, writes nothing', dry.includes('actual_h=2') && JSON.parse(fs.readFileSync(boardPath, 'utf8')).tasks[0].actual_h === null && !fs.existsSync(storePath));
    const rec = run('record-close', 'FIX-1');
    ok('record-close stamps from ledger', rec.includes('actual_h=2') && JSON.parse(fs.readFileSync(boardPath, 'utf8')).tasks[0].actual_h === 2);
    const again = run('record-close', 'FIX-1');
    const after = JSON.parse(fs.readFileSync(boardPath, 'utf8'));
    const store = JSON.parse(fs.readFileSync(storePath, 'utf8'));
    ok('idempotent re-record (no-op, single sample)', again.includes('idempotent') && after.tasks[0].actual_h === 2 && store.global.sample_count === 1);
    run('record-close', 'FIX-2', '3'); run('record-close', 'FIX-3', '5');
    const rep = run('report');
    ok('report prints factor table with global n=3', rep.includes('feature|dev-agent') && rep.includes('Convergence: 3 measured'));
    const st = JSON.parse(fs.readFileSync(storePath, 'utf8'));
    ok('store after 3 closes: factor (2+3+5)/(2+2+4)=1.25', st.keys['feature|dev-agent'].factor === 1.25 && st.schema_version === 2);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

console.log('[8] ceremony hook seam: closed-in-ceremony ids, warn-only, exec_review wiring');
{
  const proj = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.cal-hook-'));
  try {
    fs.mkdirSync(path.join(proj, 'scripts'), { recursive: true });
    fs.mkdirSync(path.join(proj, '.agile_system', 'events'), { recursive: true });
    const calls = path.join(proj, 'calls.log');
    fs.writeFileSync(path.join(proj, 'scripts', 'estimation-calibrate.js'),
      '#!/usr/bin/env node\nconst fs=require("fs");\nfs.appendFileSync(process.env.STUB_CALLS, process.argv.slice(2).join(" ") + "\\n");\n' +
      'if (process.env.STUB_FAIL) process.exit(3);\nif (process.argv.includes("report")) console.log("REPORT-OUTPUT");\n');
    fs.writeFileSync(path.join(proj, '.agile_system', 'ceremony_state.json'),
      JSON.stringify({ status: 'IN_SESSION', started_at: '2026-12-11_1000' }));
    const ev = (id, ts, task, to) => fs.writeFileSync(path.join(proj, '.agile_system', 'events', id + '.json'),
      JSON.stringify({ eventType: 'TASK_STATUS_UPDATED', timestamp: ts, agentId: 'github-project-sync', payload: { taskId: task, from: null, to } }));
    ev('e1', '2026-12-11T10:05:00.000Z', 'T-A', 'DEV_EXECUTION');
    ev('e2', '2026-12-11T10:30:00.000Z', 'T-A', 'CLOSED');
    ev('e3', '2026-12-11T10:20:00.000Z', 'T-B', 'DEV_EXECUTION');
    ev('e4', '2026-12-11T09:00:00.000Z', 'T-C', 'CLOSED');
    const lib = path.join(ROOT, 'scripts', 'lib', 'estimation-hook.sh');
    const logf = path.join(proj, 'ceremony.log');
    const runHook = (cerem, extraEnv = {}) => execFileSync('bash', ['-c',
      `. "${lib}"; estimation_close_hook ${cerem} "${proj}" "${logf}"; echo HOOK_RC=$?`],
      { encoding: 'utf8', env: { ...process.env, STUB_CALLS: calls, ...extraEnv } });
    const out = runHook('micro_sync');
    const recorded = fs.readFileSync(calls, 'utf8');
    ok('hook returns 0', out.includes('HOOK_RC=0'));
    ok('only in-ceremony CLOSED id recorded (T-A)', recorded.includes('record-close T-A') && !recorded.includes('T-B') && !recorded.includes('T-C'));
    ok('micro_sync does not recompute/report', !recorded.includes('recompute'));
    fs.writeFileSync(calls, '');
    fs.writeFileSync(logf, '');
    const out2 = runHook('micro_sync', { STUB_FAIL: '1' });
    ok('stub failure is warn-only (rc 0 + WARN in log)', out2.includes('HOOK_RC=0') && fs.readFileSync(logf, 'utf8').includes('WARN record-close failed for T-A'));
    fs.writeFileSync(calls, '');
    runHook('exec_review');
    const rec2 = fs.readFileSync(calls, 'utf8');
    ok('exec_review calls recompute + report', rec2.includes('recompute') && rec2.includes('report'));
    ok('exec_review writes docs/qa/estimation_report.md', fs.readFileSync(path.join(proj, 'docs', 'qa', 'estimation_report.md'), 'utf8').includes('REPORT-OUTPUT'));
  } finally { fs.rmSync(proj, { recursive: true, force: true }); }
}

console.log('[9] shared ledger reader (TASK-C7-40): old-format fixtures + standalone fallback CLI');
{
  const ledger = require('../../scripts/lib/event-ledger.js');
  const cliMod = require('../estimation-calibrate.js');
  const tmp = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.cal-ledger-'));
  try {
    const eventsDir = path.join(tmp, 'events');
    fs.mkdirSync(eventsDir, { recursive: true });
    // Hand-written legacy-format files (pre-C7-40 writers): UUID8 names emitted
    // by the old async event-store / sync adapter shapes, plus junk siblings.
    const legacy = (name, eventId, ts, to) => fs.writeFileSync(path.join(eventsDir, name),
      JSON.stringify({ eventId, eventType: 'TASK_STATUS_UPDATED', timestamp: ts, agentId: 'github-project-sync', payload: { taskId: 'OLD-1', from: null, to } }, null, 2));
    legacy('2026-01-01T10-00-00-000Z-TASK_STATUS_UPDATED-aaaa0001.json', 'aaaa0001-1111-4111-8111-111111111111', '2026-01-01T10:00:00.000Z', 'DEV_EXECUTION');
    legacy('2026-01-01T13-30-00-000Z-TASK_STATUS_UPDATED-bbbb0002.json', 'bbbb0002-2222-4222-8222-222222222222', '2026-01-01T13:30:00.000Z', 'CLOSED');
    fs.writeFileSync(path.join(eventsDir, 'corrupt.json'), '{broken');
    fs.writeFileSync(path.join(eventsDir, 'note.txt'), 'not an event');
    const evs = ledger.loadEvents(eventsDir);
    ok('[C7-40] shared loadEvents reads legacy files, skips corrupt/non-json', evs.length === 2 && evs[0].eventId.startsWith('aaaa0001'));
    ok('[C7-40] deriveActualFromEvents over shared-loaded legacy ledger = 3.5h', eng.deriveActualFromEvents('OLD-1', evs) === 3.5);
    ok('[C7-40] estimation CLI delegates to the same shared module instance', cliMod._ledgerLib === ledger);
    ok('[C7-40] estimation CLI loadEvents == shared loadEvents', JSON.stringify(cliMod.loadEvents(eventsDir)) === JSON.stringify(evs));

    // Standalone CLI copy: scripts/estimation-calibrate.js + src/engine only
    // (no scripts/lib) -> fallback reader must still derive from the ledger.
    const proj = path.join(tmp, 'solo');
    fs.mkdirSync(path.join(proj, 'scripts'), { recursive: true });
    fs.mkdirSync(path.join(proj, 'src', 'engine'), { recursive: true });
    fs.copyFileSync(path.join(ROOT, 'scripts', 'estimation-calibrate.js'), path.join(proj, 'scripts', 'estimation-calibrate.js'));
    fs.copyFileSync(path.join(ROOT, 'src', 'engine', 'estimation-calibration.js'), path.join(proj, 'src', 'engine', 'estimation-calibration.js'));
    const soloEvents = path.join(proj, 'events');
    fs.mkdirSync(soloEvents, { recursive: true });
    for (const f of fs.readdirSync(eventsDir)) fs.copyFileSync(path.join(eventsDir, f), path.join(soloEvents, f));
    const boardPath = path.join(proj, 'board.json');
    const storePath = path.join(proj, 'estimation_calibration.json');
    fs.writeFileSync(boardPath, JSON.stringify({ tasks: [
      { id: 'OLD-1', type: 'task', assignee: 'dev-agent', state: 'CLOSED', estimate_h: 2, actual_h: null }
    ] }, null, 1));
    const out = execFileSync('node', [path.join(proj, 'scripts', 'estimation-calibrate.js'),
      'record-close', 'OLD-1', '--board', boardPath, '--store', storePath, '--events-dir', soloEvents], { encoding: 'utf8' });
    const soloBoard = JSON.parse(fs.readFileSync(boardPath, 'utf8'));
    ok('[C7-40] standalone fallback reader derives actual_h=3.5 from legacy ledger',
      out.includes('actual_h=3.5') && soloBoard.tasks[0].actual_h === 3.5);
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

console.log(`\nRESULT: PASS=${pass} FAIL=0`);
console.log('VERIFIED_PASS');
