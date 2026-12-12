#!/usr/bin/env node
/**
 * scripts/test/gauntlet-log-test.js — TASK-C7-19 verification for
 * docs/agentops/gauntlet_log.md (the Gauntlet invocation log seeded from
 * Weekly Eval R5).
 *
 * The log is a counting contract for weekly evals, so its table format is
 * asserted mechanically: exact header columns, a separator row, and one
 * well-formed data row per invocation (YYYY-MM-DD date, GAUNTLET-YYYYMMDD-NN
 * id, unique ids, positive integer rounds, verdict in {PASS, GAP}, integer
 * findings consistent with the one-gap rule: PASS -> 0, GAP -> 1).
 *
 * Exit: 0 = all pass, 1 = any failure. Zero external dependencies.
 */
'use strict';
const fs = require('fs');
const path = require('path');

const EXPECTED_COLUMNS = [
  'Date', 'Loop ID', 'Trigger (task/PR)', 'Critic agent-role',
  'Rounds', 'Verdict', 'Findings', 'Artifacts',
];

function firstExisting(cands) {
  for (const c of cands) { try { if (fs.existsSync(c)) return c; } catch { /* next */ } }
  return cands[0];
}
const logPath = firstExisting([
  path.join(__dirname, '..', '..', 'docs', 'agentops', 'gauntlet_log.md'),
  path.join(process.cwd(), 'docs', 'agentops', 'gauntlet_log.md'),
]);

let pass = 0, fail = 0;
function ok(name, cond) {
  if (cond) { pass += 1; console.log(`[PASS] ${name}`); }
  else { fail += 1; console.error(`[FAIL] ${name}`); }
}
function eq(a, b) { return JSON.stringify(a) === JSON.stringify(b); }
function cells(line) {
  return line.split('|').map((s) => s.trim()).filter((s, i, arr) => !(s === '' && (i === 0 || i === arr.length - 1)));
}

ok(`gauntlet_log.md exists (${logPath})`, fs.existsSync(logPath));
if (fs.existsSync(logPath)) {
  const lines = fs.readFileSync(logPath, 'utf8').split(/\r?\n/);
  const headerIdx = lines.findIndex((l) => l.trim().startsWith('|') && l.includes('Loop ID'));
  ok('invocation table header found', headerIdx >= 0);
  if (headerIdx >= 0) {
    const header = cells(lines[headerIdx]);
    ok('header columns exact (date, loop-id, trigger, critic role, rounds, verdict, findings, artifacts)',
      eq(header, EXPECTED_COLUMNS));
    const sep = (lines[headerIdx + 1] || '').trim();
    ok('separator row present', /^\|[\s:|-]+\|$/.test(sep) && sep.includes('---'));

    const rows = [];
    for (let i = headerIdx + 2; i < lines.length; i++) {
      const l = lines[i].trim();
      if (!l.startsWith('|')) { if (rows.length) break; else continue; }
      if (/^\|[\s:|-]+\|$/.test(l)) continue;
      rows.push(cells(l));
    }
    ok(`at least one invocation row (rows=${rows.length})`, rows.length >= 1);
    const ids = new Set();
    rows.forEach((r, idx) => {
      const n = idx + 1;
      ok(`row ${n}: 8 cells`, r.length === 8);
      if (r.length !== 8) return;
      const [date, loopId, trigger, critic, rounds, verdict, findings] = r;
      ok(`row ${n}: date YYYY-MM-DD (${date})`, /^\d{4}-\d{2}-\d{2}$/.test(date));
      ok(`row ${n}: loop-id GAUNTLET-YYYYMMDD-NN (${loopId})`, /^GAUNTLET-\d{8}-\d{2}$/.test(loopId));
      ok(`row ${n}: loop-id unique`, !ids.has(loopId));
      ids.add(loopId);
      ok(`row ${n}: trigger non-empty`, trigger.length > 0);
      ok(`row ${n}: critic is agentops-agent, not a seat (${critic})`, critic === 'agentops-agent');
      ok(`row ${n}: rounds positive integer (${rounds})`, /^[1-9]\d*$/.test(rounds));
      ok(`row ${n}: verdict PASS|GAP (${verdict})`, verdict === 'PASS' || verdict === 'GAP');
      ok(`row ${n}: findings integer consistent with verdict (${findings}/${verdict})`,
        /^\d+$/.test(findings)
        && (verdict === 'PASS' ? Number(findings) === 0 : Number(findings) === 1));
      ok(`row ${n}: artifacts non-empty`, r[7].length > 0);
    });
  }
}

console.log(`\npass=${pass} fail=${fail}`);
process.exit(fail ? 1 : 0);
