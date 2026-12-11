#!/usr/bin/env node
/**
 * scripts/workload-continuity.js — per-role queue depth vs next sprint (T3).
 *
 * Spec: docs/product/specs/task_EPIC-1785776802709-02-T3-workload-continuity.md
 * Reads the board mirror (.agile_system/board.json, parity-kept with GitHub
 * Project #1 per specs §12.3), the instance SSOT (catalog + repo line), and
 * schedule.json (active_agents subset + sprint cadence horizon).
 *
 *   node scripts/workload-continuity.js [--project-root <path>] [--json]
 *                                       [--all-catalog] [--max-active <N>] [--strict]
 *
 * Exit codes: 0 ok (warn-only by default — starved roles are a measurement,
 * never a ceremony failure), 2 on schema errors (missing board) or, with
 * --strict, when any evaluated role is starved. No network, no writes.
 * Zero external npm dependencies.
 */
'use strict';
const fs = require('fs');
const path = require('path');

const READY_STATES = new Set(['SPRINT_BACKLOG_REFINEMENT']);
const ACTIVE_STATES = new Set(['IN_PROGRESS', 'DEV_EXECUTION']);
const UPSTREAM_STATES = new Set(['ROADMAP_BUILDING']);

function readJsonOr(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (e) { if (e.code === 'ENOENT') return fallback; throw e; }
}

function catalogFromSsot(ssot) {
  const apps = ssot && ssot.identity && ssot.identity.agent_apps;
  return apps ? Object.keys(apps) : [];
}

function computeWorkload(board, catalog, { maxActive = 3 } = {}) {
  const roles = new Map();
  for (const a of catalog) roles.set(a, { agent: a, ready: 0, active: 0, upstream: 0, total_open: 0 });
  for (const t of board.tasks || []) {
    const st = t.state || t.status;
    if (st === 'CLOSED') continue;
    const agent = t.assignee || t.assigned_agent;
    if (!agent) continue;
    if (!roles.has(agent)) roles.set(agent, { agent, ready: 0, active: 0, upstream: 0, total_open: 0 });
    const r = roles.get(agent);
    r.total_open += 1;
    if (READY_STATES.has(st)) r.ready += 1;
    else if (ACTIVE_STATES.has(st)) r.active += 1;
    else if (UPSTREAM_STATES.has(st)) r.upstream += 1;
  }
  const rows = [...roles.values()]
    .map(r => ({
      ...r,
      verdict: (r.ready + r.active === 0) ? 'STARVED' : (r.active > maxActive ? 'OVERLOADED' : 'ok')
    }))
    .sort((a, b) => a.agent.localeCompare(b.agent));
  return {
    rows,
    starved: rows.filter(r => r.verdict === 'STARVED').map(r => r.agent),
    overloaded: rows.filter(r => r.verdict === 'OVERLOADED').map(r => r.agent)
  };
}

function horizonText(schedule) {
  const sc = schedule && schedule.cadence && schedule.cadence.sprint_cycle;
  if (sc && typeof sc.every_hours_max === 'number') {
    return `next sprint_cycle within ${sc.every_hours_min ?? sc.every_hours_max}–${sc.every_hours_max}h (schedule.json cadence)`;
  }
  return 'next sprint_cycle (schedule cadence unspecified)';
}

function main(argv) {
  const opts = { maxActive: 3 };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--project-root') opts.root = path.resolve(argv[++i]);
    else if (a === '--json') opts.json = true;
    else if (a === '--all-catalog') opts.allCatalog = true;
    else if (a === '--strict') opts.strict = true;
    else if (a === '--max-active') opts.maxActive = Number(argv[++i]);
    else { console.error(`unknown arg: ${a}`); return 2; }
  }
  const root = opts.root || process.cwd();
  const boardPath = path.join(root, '.agile_system', 'board.json');
  const board = readJsonOr(boardPath, null);
  if (!board || !Array.isArray(board.tasks)) {
    console.error(`[workload] REFUSED: board not found/invalid: ${boardPath}`);
    return 2;
  }
  const ssot = readJsonOr(path.join(root, '.agile_system', 'github-project.json'), {});
  const schedule = readJsonOr(path.join(root, '.agile_system', 'schedule.json'), {});
  const catalog = catalogFromSsot(ssot);
  const activeSubset = Array.isArray(schedule.active_agents) && schedule.active_agents.length ? schedule.active_agents : null;
  const evaluated = opts.allCatalog || !activeSubset ? catalog : activeSubset;
  if (!evaluated.length) {
    console.error('[workload] REFUSED: no agents in catalog (SSOT identity.agent_apps empty) and no active_agents');
    return 2;
  }
  const subset = new Set(evaluated);
  const filteredBoard = { tasks: (board.tasks || []).filter(t => subset.has(t.assignee || t.assigned_agent)) };
  const { rows, starved, overloaded } = computeWorkload(filteredBoard, evaluated, { maxActive: opts.maxActive });
  const horizon = horizonText(schedule);
  const scope = opts.allCatalog || !activeSubset ? 'full-catalog' : `active-subset(${activeSubset.length})`;

  if (opts.json) {
    console.log(JSON.stringify({
      generated_from: `${boardPath} (mirror of GitHub Project; SSOT repo=${ssot.repo || '(unset)'})`,
      horizon,
      scope,
      max_active: opts.maxActive,
      roles: rows,
      starved,
      overloaded
    }, null, 2));
  } else {
    console.log(`Workload continuity — repo=${ssot.repo || '(unset)'} scope=${scope} horizon=${horizon} max_active=${opts.maxActive}`);
    console.log('AGENT'.padEnd(26) + 'READY'.padEnd(7) + 'ACTIVE'.padEnd(8) + 'UPSTR'.padEnd(7) + 'OPEN'.padEnd(6) + 'VERDICT');
    for (const r of rows) {
      console.log(r.agent.padEnd(26) + String(r.ready).padEnd(7) + String(r.active).padEnd(8) +
        String(r.upstream).padEnd(7) + String(r.total_open).padEnd(6) + r.verdict);
    }
    console.log(starved.length ? `STARVED (${starved.length}): ${starved.join(', ')} — fill from ROADMAP epics / break down / mine feedback before next sprint_cycle` : 'STARVED: none');
    if (overloaded.length) console.log(`OVERLOADED (${overloaded.length}): ${overloaded.join(', ')}`);
  }
  if (opts.strict && starved.length) {
    console.error(`[workload] STRICT: ${starved.length} starved role(s)`);
    return 2;
  }
  return 0;
}

if (require.main === module) process.exit(main(process.argv));

module.exports = { computeWorkload, catalogFromSsot, horizonText, READY_STATES, ACTIVE_STATES, UPSTREAM_STATES };
