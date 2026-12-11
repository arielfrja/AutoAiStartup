#!/usr/bin/env node
/* scripts/test/workload-continuity-test.js — T3 workload continuity (fixture
 * board/SSOT/schedule in temp dir; pure compute + CLI spawn). */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { computeWorkload, horizonText } = require('../workload-continuity.js');

const ROOT = path.join(__dirname, '..', '..');
let pass = 0;
const ok = (name, cond) => { assert.ok(cond, name); pass++; console.log(`  ✓ ${name}`); };

const T = (id, agent, state) => ({ id, assignee: agent, state });

console.log('[1] starved/overloaded classification');
{
  const board = { tasks: [
    T('A1', 'dev-agent', 'SPRINT_BACKLOG_REFINEMENT'),
    T('A2', 'dev-agent', 'DEV_EXECUTION'),
    T('B1', 'qa-agent', 'DEV_EXECUTION'), T('B2', 'qa-agent', 'IN_PROGRESS'),
    T('B3', 'qa-agent', 'DEV_EXECUTION'), T('B4', 'qa-agent', 'DEV_EXECUTION'),
    T('C1', 'sm-agent', 'ROADMAP_BUILDING'),
    T('D1', 'ceo-agent', 'CLOSED')
  ] };
  const { rows, starved, overloaded } = computeWorkload(board, ['dev-agent', 'qa-agent', 'sm-agent', 'ceo-agent'], { maxActive: 3 });
  const by = Object.fromEntries(rows.map(r => [r.agent, r]));
  ok('dev ok (ready+active=2)', by['dev-agent'].verdict === 'ok' && by['dev-agent'].ready === 1 && by['dev-agent'].active === 1);
  ok('qa OVERLOADED (active 4 > 3)', by['qa-agent'].verdict === 'OVERLOADED' && by['qa-agent'].active === 4);
  ok('sm STARVED (upstream only counts separate)', by['sm-agent'].verdict === 'STARVED' && by['sm-agent'].upstream === 1);
  ok('ceo STARVED (only closed work)', by['ceo-agent'].verdict === 'STARVED');
  ok('lists consistent', starved.join() === 'ceo-agent,sm-agent' && overloaded.join() === 'qa-agent');
  ok('deterministic sorted order', rows.map(r => r.agent).join() === 'ceo-agent,dev-agent,qa-agent,sm-agent');
  ok('custom threshold lifts overload', computeWorkload(board, ['qa-agent'], { maxActive: 4 }).rows[0].verdict === 'ok');
}

console.log('[2] CLI: subset filtering, --all-catalog, JSON shape, strict, missing board');
{
  const tmp = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.wl-test-'));
  try {
    const proj = path.join(tmp, 'proj');
    fs.mkdirSync(path.join(proj, '.agile_system'), { recursive: true });
    fs.writeFileSync(path.join(proj, '.agile_system', 'board.json'), JSON.stringify({ tasks: [
      T('A1', 'dev-agent', 'SPRINT_BACKLOG_REFINEMENT'),
      T('B1', 'qa-agent', 'DEV_EXECUTION')
    ] }));
    fs.writeFileSync(path.join(proj, '.agile_system', 'github-project.json'), JSON.stringify({
      repo: 'acme/webapp',
      identity: { agent_apps: Object.fromEntries(['dev-agent', 'qa-agent', 'ceo-agent'].map(a => [a, {}])) }
    }));
    fs.writeFileSync(path.join(proj, '.agile_system', 'schedule.json'), JSON.stringify({
      active_agents: ['dev-agent', 'qa-agent'],
      cadence: { sprint_cycle: { every_hours_min: 6, every_hours_max: 12 } }
    }));
    const cli = path.join(ROOT, 'scripts', 'workload-continuity.js');
    const run = (...args) => { try { return { code: 0, out: execFileSync('node', [cli, '--project-root', proj, ...args], { encoding: 'utf8' }) }; }
      catch (e) { return { code: e.status || 1, out: String(e.stdout || '') + String(e.stderr || '') }; } };
    const def = run();
    ok('default: subset scope (ceo excluded)', def.code === 0 && def.out.includes('scope=active-subset(2)') && !def.out.includes('ceo-agent'));
    const all = run('--all-catalog');
    ok('--all-catalog includes ceo (starved)', all.out.includes('ceo-agent') && all.out.includes('STARVED'));
    const j = JSON.parse(run('--json', '--all-catalog').out);
    ok('JSON shape {roles,starved,overloaded,horizon}', j.roles.length === 3 && Array.isArray(j.starved) && 'horizon' in j && j.scope === 'full-catalog');
    ok('strict exits 2 when starved present', run('--all-catalog', '--strict').code === 2);
    ok('non-strict exits 0 despite starved (warn-only)', run('--all-catalog').code === 0);
    const missing = run('--project-root', path.join(tmp, 'nope'));
    ok('missing board exit 2', missing.code === 2);
    ok('horizon text from schedule', horizonText({ cadence: { sprint_cycle: { every_hours_min: 6, every_hours_max: 12 } } }).includes('6–12h'));
  } finally { fs.rmSync(tmp, { recursive: true, force: true }); }
}

console.log(`\nRESULT: PASS=${pass} FAIL=0`);
console.log('VERIFIED_PASS');
