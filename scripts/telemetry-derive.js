#!/usr/bin/env node
/**
 * scripts/telemetry-derive.js — telemetry derivation job (AgentOps R2, TASK-C7-18).
 *
 * Spec: docs/agentops/weekly_eval_2026-12-12.md §8.3/R2. Derives
 * .agile_system/telemetry.json from authoritative local sources on ceremony
 * close (via scripts/lib/telemetry-hook.sh, warn-only) — never hand-invents
 * a metric. Quota block comes from scripts/quota-source.js (sibling; R1).
 *
 * Field mapping (existing schema keys preserved; extensions allowed):
 *   current.velocity          = all-time CLOSED board task count (the schema
 *                               has no time window; "velocity" is therefore
 *                               the cumulative closed count — see meta note)
 *   current.cycle_time        = median hours, first entry into an
 *                               IN_PROGRESS-family state (IN_PROGRESS /
 *                               IN_DEVELOPMENT / DEV_EXECUTION) -> first
 *                               CLOSED, per task, from the TASK_STATUS_UPDATED
 *                               ledger; only tasks currently CLOSED on the
 *                               board. null when no complete pair exists
 *                               (unknown, not zero-duration).
 *   current.bugs              = CLOSED board tasks with type "bug"
 *   current.deployments       = merged-PR count from `gh pr list --state
 *                               merged` (read-only, 8s timeout); offline /
 *                               gh absent -> previous value kept + meta note
 *   current.active_users      = no source on this device (pre-launch);
 *                               previous value kept, meta-noted
 *   current.retention_rate    = same (kept, meta-noted)
 *   current.mrr               = same (kept, meta-noted)
 *   current.okr_progress      = pointer from okrs.json:
 *                               {complete_krs, total_krs, by_objective:
 *                               {<id>:{complete,total}}} counting KRs whose
 *                               status is COMPLETE (file order preserved)
 *   current.research_spikes_run = board tasks with type matching /spike/i
 *   current.feasibility_go_rate = no source; previous value kept, meta-noted
 *   current.feedback_received = regular-file count in docs/feedback/inbox/
 *                               (the ingest log). Board FB-* tasks are a
 *                               cross-check recorded in meta, NOT summed —
 *                               ingest creates both for the same item.
 *   current.estimation_samples (extension) = estimation store global
 *                               sample_count, read-only (store never written)
 *   current.quota (extension) = quota-source.js block {source,
 *                               utilization|null, observed_at, detail, probes}
 *   current.quota_utilization (extension) = block.utilization mirrored for
 *                               legacy readers, EXCEPT source
 *                               github_api_rate_limit (GitHub quota only)
 *                               which mirrors as null there; the labelled
 *                               block still carries the GitHub ratio.
 *   current.invoke_ledger (extension, TASK-C7-46) = daily aggregates over
 *                               .agile_system/events/invoke-ledger.jsonl
 *                               (schema v1 per-invoke rows written by
 *                               ceremony-run.sh): total_spawns/total_wall_s/
 *                               reply_rate overall + per-day buckets
 *                               by_ceremony / by_trigger_reason /
 *                               by_ceremony_trigger_reason, cpu_s/tokens
 *                               sums with coverage counts (null when no row
 *                               carries a numeric value — never zero-filled),
 *                               write_failures counter-file value (null when
 *                               absent), and quota {source,status,
 *                               utilization|null,observed_at} mirrored from
 *                               the quota probe above (live-or-unavailable;
 *                               a stale snapshot is never current).
 *   sprints[]                 = preserved verbatim (no sprint ledger source
 *                               exists; inventing entries would be fabrication)
 *   derivation_meta           = {source, derived_at, notes[],
 *                               groups{board,cycle_time,feedback,okr,
 *                               estimation,deployments,quota,invoke_ledger,
 *                               untouched,sprints}}
 *                               provenance + detail per field group.
 * Unknown previous keys are preserved (deep clone start). Missing prev
 * telemetry -> schema defaults (0 / {} / []) then derivations apply.
 *
 * Idempotent: same inputs + same --now -> byte-identical parsed output
 * (all derived collections are built in sorted/file order). Atomic write
 * via src/utils/atomic-io.js when resolvable (tmp+rename fallback, the
 * estimation-calibrate.js pattern). --dry-run prints a diff plan and
 * writes NOTHING. Board missing/invalid -> exit 2, no write (refusal).
 * Other sources missing -> meta note + keep previous / null, never crash.
 *
 * CLI: node scripts/telemetry-derive.js [--project-root P] [--dry-run]
 *      [--no-gh] [--allow-github-quota] [--now ISO]
 * Exit: 0 derived (or dry-run planned); 2 refusal/bad args.
 * Always prints one summary line starting `[telemetry]` (ceremony log).
 * Zero external dependencies.
 */
'use strict';
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const START_STATES = new Set(['IN_PROGRESS', 'IN_DEVELOPMENT', 'DEV_EXECUTION']);

function round2(n) { return Math.round(n * 100) / 100; }

function readJsonOr(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (e) { if (e.code === 'ENOENT') return fallback; throw e; }
}

function sortedCountObject(map) {
  const out = {};
  for (const k of Array.from(map.keys()).sort()) out[k] = map.get(k);
  return out;
}

function computeBoardStats(tasks) {
  const byState = new Map(), byAssignee = new Map();
  let closed = 0, bugsClosed = 0, spikes = 0, fbTotal = 0, fbClosed = 0;
  for (const t of tasks) {
    if (!t || typeof t !== 'object') continue;
    const st = t.state || '(none)';
    byState.set(st, (byState.get(st) || 0) + 1);
    const asg = t.assignee || '(unassigned)';
    byAssignee.set(asg, (byAssignee.get(asg) || 0) + 1);
    if (st === 'CLOSED') {
      closed += 1;
      if (t.type === 'bug') bugsClosed += 1;
    }
    if (typeof t.type === 'string' && /spike/i.test(t.type)) spikes += 1;
    if (typeof t.id === 'string' && t.id.startsWith('FB-')) {
      fbTotal += 1;
      if (st === 'CLOSED') fbClosed += 1;
    }
  }
  return {
    total: tasks.filter((t) => t && typeof t === 'object').length,
    closed, open: tasks.filter((t) => t && typeof t === 'object').length - closed,
    by_state: sortedCountObject(byState),
    by_assignee: sortedCountObject(byAssignee),
    bugs_closed: bugsClosed,
    research_spikes_run: spikes,
    fb_board_tasks: fbTotal, fb_board_closed: fbClosed,
  };
}

/** Median hours over complete start->CLOSED ledger pairs for closed tasks. */
function computeCycleStats(events, closedIds) {
  const byTask = new Map();
  for (const e of events || []) {
    if (!e || !e.payload || !e.payload.taskId || !e.timestamp) continue;
    if (!closedIds.has(e.payload.taskId)) continue;
    if (!byTask.has(e.payload.taskId)) byTask.set(e.payload.taskId, []);
    byTask.get(e.payload.taskId).push(e);
  }
  const durations = [];
  for (const list of byTask.values()) {
    list.sort((a, b) => String(a.timestamp).localeCompare(String(b.timestamp)));
    let start = null, end = null;
    for (const e of list) {
      if (start === null && START_STATES.has(e.payload.to)) start = e.timestamp;
      if (start !== null && e.payload.to === 'CLOSED') { end = e.timestamp; break; }
    }
    if (!start || !end) continue;
    const hours = (new Date(end).getTime() - new Date(start).getTime()) / 3600000;
    if (Number.isFinite(hours) && hours >= 0) durations.push(hours);
  }
  durations.sort((a, b) => a - b);
  let median = null;
  if (durations.length) {
    const mid = Math.floor(durations.length / 2);
    median = durations.length % 2 ? durations[mid] : (durations[mid - 1] + durations[mid]) / 2;
    median = round2(median);
  }
  return { pairs: durations.length, median_hours: median, durations_hours: durations.map(round2) };
}

function computeOkrProgress(okrs) {
  const byObjective = {};
  let complete = 0, total = 0;
  for (const o of (okrs && okrs.objectives) || []) {
    const krs = Array.isArray(o.key_results) ? o.key_results : [];
    let c = 0;
    for (const kr of krs) { total += 1; if (kr && kr.status === 'COMPLETE') { c += 1; complete += 1; } }
    if (o && o.id) byObjective[String(o.id)] = { complete: c, total: krs.length };
  }
  return { complete_krs: complete, total_krs: total, by_objective: byObjective };
}

// TASK-C7-44: ledger reads delegate to the canonical shared reader
// scripts/lib/event-ledger.js (UUID8 contract: module header + specs.md
// §3.5), resolved relative to this script — present in every wholesale
// layout (canonical repo, flat installs, nested-generic installs,
// check-updates targets with lib propagation; same matrix as
// github-project-sync.js / estimation-calibrate.js TASK-C7-40). The
// inline reader below remains only for standalone single-file copies
// (atomic-io precedent in writeJsonAtomic below); it is
// contract-identical (sorted .json parse, corrupt skipped, missing
// dir -> []). Semantically the pre-C7-44 local reader was already
// line-identical to the shared loadEvents, so cycle_time derivation
// (per-task timestamp sort in computeCycleStats) is unchanged.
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

function countInboxFiles(inboxDir) {
  try {
    return fs.readdirSync(inboxDir, { withFileTypes: true }).filter((e) => e.isFile()).length;
  } catch { return null; }
}

function defaultGhDeploymentsRunner() {
  return execFileSync('gh', ['pr', 'list', '--state', 'merged', '--limit', '500', '--json', 'number'],
    { encoding: 'utf8', timeout: 8000, stdio: ['ignore', 'pipe', 'pipe'] });
}

function roundN(n, places) { const f = 10 ** places; return Math.round(n * f) / f; }
function replyRate(replies, spawns) { return spawns > 0 ? roundN(replies / spawns, 4) : null; }

/**
 * TASK-C7-46 invoke-ledger aggregation (pure; exported for unit tests).
 * Input rows are parsed invoke-ledger.jsonl schema-v1 objects (any others are
 * counted, never aggregated). Null cpu_s/tokens propagate as missing coverage:
 * sums stay null until >=1 row carries a numeric value. Deterministic: days
 * and every breakdown map are built in sorted-key order (idempotency).
 */
function computeInvokeLedgerStats(rows) {
  const newBucket = () => ({
    spawns: 0, wall_s: 0, replies: 0,
    rows_with_cpu_s: 0, cpu_s: 0, rows_with_tokens: 0, tokens: 0, results: {},
  });
  const finalize = (b) => ({
    spawns: b.spawns,
    wall_s: roundN(b.wall_s, 3),
    replies: b.replies,
    reply_rate: replyRate(b.replies, b.spawns),
    cpu_s: b.rows_with_cpu_s ? roundN(b.cpu_s, 3) : null,
    rows_with_cpu_s: b.rows_with_cpu_s,
    tokens: b.rows_with_tokens ? b.tokens : null,
    rows_with_tokens: b.rows_with_tokens,
    by_result: sortedCountObject(new Map(Object.entries(b.results))),
  });
  const addTo = (b, result, wall, cpu, tok, reply) => {
    b.spawns += 1; b.wall_s += wall; if (reply) b.replies += 1;
    if (cpu !== null) { b.rows_with_cpu_s += 1; b.cpu_s += cpu; }
    if (tok !== null) { b.rows_with_tokens += 1; b.tokens += tok; }
    b.results[result] = (b.results[result] || 0) + 1;
  };
  let skippedSchema = 0, skippedInvalid = 0;
  const total = newBucket();
  const daysMap = new Map();
  for (const row of rows || []) {
    if (!row || typeof row !== 'object') { skippedInvalid += 1; continue; }
    if (row.schema !== 1) { skippedSchema += 1; continue; }
    const tsMs = typeof row.ts === 'string' ? Date.parse(row.ts) : NaN;
    const wall = (typeof row.wall_s === 'number' && Number.isFinite(row.wall_s)) ? row.wall_s : null;
    if (!Number.isFinite(tsMs) || wall === null
      || typeof row.ceremony !== 'string' || !row.ceremony
      || typeof row.agent !== 'string' || !row.agent
      || typeof row.result !== 'string' || !row.result) { skippedInvalid += 1; continue; }
    const day = new Date(tsMs).toISOString().slice(0, 10);
    const trigger = (typeof row.trigger_reason === 'string' && row.trigger_reason) ? row.trigger_reason : 'unknown';
    const cpu = (typeof row.cpu_s === 'number' && Number.isFinite(row.cpu_s)) ? row.cpu_s : null;
    const tok = (typeof row.tokens === 'number' && Number.isFinite(row.tokens)) ? row.tokens : null;
    const reply = row.reply_present === true;
    if (!daysMap.has(day)) daysMap.set(day, { bucket: newBucket(), byCeremony: new Map(), byTrigger: new Map(), byComb: new Map() });
    const d = daysMap.get(day);
    addTo(total, row.result, wall, cpu, tok, reply);
    addTo(d.bucket, row.result, wall, cpu, tok, reply);
    for (const [map, key] of [[d.byCeremony, row.ceremony], [d.byTrigger, trigger], [d.byComb, row.ceremony + '|' + trigger]]) {
      if (!map.has(key)) map.set(key, newBucket());
      addTo(map.get(key), row.result, wall, cpu, tok, reply);
    }
  }
  const days = {};
  for (const day of [...daysMap.keys()].sort()) {
    const d = daysMap.get(day);
    const sub = (map) => {
      const o = {};
      for (const k of [...map.keys()].sort()) o[k] = finalize(map.get(k));
      return o;
    };
    days[day] = {
      ...finalize(d.bucket),
      by_ceremony: sub(d.byCeremony),
      by_trigger_reason: sub(d.byTrigger),
      by_ceremony_trigger_reason: sub(d.byComb),
    };
  }
  const dayKeys = Object.keys(days);
  return {
    total_spawns: total.spawns,
    total_wall_s: roundN(total.wall_s, 3),
    total_replies: total.replies,
    reply_rate: replyRate(total.replies, total.spawns),
    cpu_s: total.rows_with_cpu_s ? roundN(total.cpu_s, 3) : null,
    rows_with_cpu_s: total.rows_with_cpu_s,
    tokens: total.rows_with_tokens ? total.tokens : null,
    rows_with_tokens: total.rows_with_tokens,
    by_result: sortedCountObject(new Map(Object.entries(total.results))),
    days,
    latest_day: dayKeys.length ? dayKeys[dayKeys.length - 1] : null,
    skipped_schema: skippedSchema,
    skipped_invalid: skippedInvalid,
  };
}

/** Read a JSONL invoke ledger: missing file -> present:false; corrupt lines counted. */
function loadInvokeLedger(file) {
  let raw;
  try { raw = fs.readFileSync(file, 'utf8'); }
  catch (e) { return { rows: [], corrupt: 0, present: false, error: e.code === 'ENOENT' ? null : e.message }; }
  const rows = [];
  let corrupt = 0;
  for (const line of raw.split(/\r?\n/)) {
    const t = line.trim();
    if (!t) continue;
    try { rows.push(JSON.parse(t)); } catch { corrupt += 1; }
  }
  return { rows, corrupt, present: true, error: null };
}

/** Single-integer write-failure counter file -> int, or null when absent/invalid. */
function readLedgerWriteFailures(file) {
  try {
    const t = fs.readFileSync(file, 'utf8').trim();
    return /^\d+$/.test(t) ? parseInt(t, 10) : null;
  } catch { return null; }
}

function loadQuotaProbe(root, opts) {
  const sibling = path.join(__dirname, 'quota-source.js');
  try {
    const { probeQuota } = require(sibling);
    return probeQuota({ root, now: opts.now, allowGithub: opts.allowGithubQuota, env: opts.env });
  } catch (e) {
    return {
      source: 'unavailable', utilization: null, observed_at: new Date(opts.nowMs).toISOString(),
      detail: { note: 'quota-source.js sibling unavailable: ' + e.message }, probes: [],
    };
  }
}

/**
 * deriveTelemetry(opts) -> {telemetry, summary, plan[]}
 * opts: {root, now, allowGithubQuota, noGh, ghRunner (deployments), env}
 * Throws only on board refusal (err.code === 'BOARD_REFUSED').
 */
function deriveTelemetry(opts = {}) {
  const root = opts.root || process.cwd();
  const nowDate = opts.now ? new Date(opts.now) : new Date();
  const nowIso = nowDate.toISOString();
  const agile = path.join(root, '.agile_system');

  const boardPath = path.join(agile, 'board.json');
  const board = readJsonOr(boardPath, null);
  if (!board || !Array.isArray(board.tasks)) {
    const err = new Error(`board not found/invalid: ${boardPath}`);
    err.code = 'BOARD_REFUSED';
    throw err;
  }

  // previous telemetry (preserve unknown keys; corrupt -> start fresh + note)
  const prevNotes = [];
  let prev = null;
  try { prev = readJsonOr(path.join(agile, 'telemetry.json'), null); }
  catch (e) { prevNotes.push('previous telemetry.json unreadable (' + e.message + '); started from schema defaults'); }
  if (prev === null || typeof prev !== 'object') { prev = {}; }
  const prevCurrent = (prev.current && typeof prev.current === 'object') ? prev.current : {};

  const out = JSON.parse(JSON.stringify(prev));
  if (!Array.isArray(out.sprints)) out.sprints = [];
  const notes = [...prevNotes];
  const groups = {};

  // --- board group ---
  const boardStats = computeBoardStats(board.tasks);
  groups.board = {
    source: 'board.json', derived_at: nowIso,
    notes: ['velocity := all-time CLOSED count (schema has no window)'],
    total: boardStats.total, closed: boardStats.closed, open: boardStats.open,
    by_state: boardStats.by_state, by_assignee: boardStats.by_assignee,
    bugs_closed: boardStats.bugs_closed,
  };

  // --- cycle_time group ---
  const closedIds = new Set(board.tasks.filter((t) => t && t.state === 'CLOSED').map((t) => t.id));
  const cycle = computeCycleStats(loadEvents(path.join(agile, 'events')), closedIds);
  groups.cycle_time = {
    source: 'events/ TASK_STATUS_UPDATED ledger (first IN_PROGRESS-family -> first CLOSED)',
    derived_at: nowIso,
    notes: cycle.pairs ? [] : ['no complete start->CLOSED pair in ledger for closed tasks; cycle_time=null (unknown)'],
    pairs: cycle.pairs, durations_hours: cycle.durations_hours,
  };

  // --- feedback group ---
  const inboxCount = countInboxFiles(path.join(root, 'docs', 'feedback', 'inbox'));
  groups.feedback = {
    source: 'docs/feedback/inbox/ listing (FB-* board tasks cross-check only, not summed)',
    derived_at: nowIso,
    notes: inboxCount === null ? ['inbox dir absent; feedback_received kept from previous']
      : ['board FB-* tasks share the same ingest items; counted here only as cross-check'],
    inbox_files: inboxCount,
    fb_board_tasks: boardStats.fb_board_tasks, fb_board_closed: boardStats.fb_board_closed,
  };

  // --- okr group ---
  let okrs = null, okrErr = null;
  try { okrs = readJsonOr(path.join(agile, 'okrs.json'), null); } catch (e) { okrErr = e; }
  const okrProgress = okrs ? computeOkrProgress(okrs) : null;
  groups.okr = {
    source: 'okrs.json (status === "COMPLETE" KR counts)', derived_at: nowIso,
    notes: okrProgress ? [] : ['okrs.json absent/invalid' + (okrErr ? ': ' + okrErr.message : '') + '; okr_progress kept from previous'],
    complete_krs: okrProgress ? okrProgress.complete_krs : null,
    total_krs: okrProgress ? okrProgress.total_krs : null,
  };

  // --- estimation group (read-only) ---
  let store = null;
  try { store = readJsonOr(path.join(agile, 'estimation_calibration.json'), null); } catch { store = null; }
  const estSamples = store && store.global && typeof store.global.sample_count === 'number' ? store.global.sample_count : 0;
  groups.estimation = {
    source: 'estimation_calibration.json global.sample_count (read-only)', derived_at: nowIso,
    notes: store ? [] : ['store absent; estimation_samples=0'], samples: estSamples,
  };

  // --- deployments group (gh read-only; offline -> keep previous) ---
  let deployments = typeof prevCurrent.deployments === 'number' ? prevCurrent.deployments : 0;
  let depSource = 'kept previous (gh skipped/unavailable)', depNote = '';
  if (!opts.noGh) {
    try {
      const raw = (opts.ghRunner || defaultGhDeploymentsRunner)();
      const arr = typeof raw === 'string' ? JSON.parse(raw) : raw;
      if (Array.isArray(arr)) {
        deployments = arr.length;
        depSource = 'gh pr list --state merged (read-only)'; depNote = '';
      } else { depNote = 'gh output not an array; kept previous'; }
    } catch (e) { depNote = 'gh unavailable (' + String(e.message || e).slice(0, 120) + '); kept previous'; }
  } else { depNote = 'gh skipped (--no-gh); kept previous'; }
  groups.deployments = { source: depSource, derived_at: nowIso, notes: depNote ? [depNote] : [], count: deployments };

  // --- quota group (R1 probe) ---
  const quotaBlock = loadQuotaProbe(root, { now: nowDate, nowMs: nowDate.getTime(), allowGithubQuota: opts.allowGithubQuota, env: opts.env });
  groups.quota = {
    source: 'scripts/quota-source.js probe', derived_at: nowIso, notes: [],
    quota_source: quotaBlock.source, probes: quotaBlock.probes || [],
  };

  // --- invoke ledger group (TASK-C7-46; schema v1 per-invoke metrics) ---
  // Read-only derivation over ceremony-run.sh's JSONL rows. Missing/corrupt
  // input degrades to empty-file values + notes (never a crash, never
  // fabricated numbers); quota adjacency mirrors quotaBlock.utilization
  // only (null for stale_snapshot/unavailable — never stale-as-current).
  const ledgerFile = opts.invokeLedgerPath || path.join(agile, 'events', 'invoke-ledger.jsonl');
  const ledgerLoaded = loadInvokeLedger(ledgerFile);
  const invStats = computeInvokeLedgerStats(ledgerLoaded.rows);
  const writeFailures = readLedgerWriteFailures(
    opts.invokeLedgerFailuresPath || path.join(agile, 'invoke_ledger_write_failures'));
  const invNotes = [];
  if (!ledgerLoaded.present) {
    invNotes.push('invoke ledger absent; invoke metrics are empty-file values (reply_rate/cpu_s/tokens null, never zero-filled)');
  } else {
    if (ledgerLoaded.corrupt) invNotes.push(ledgerLoaded.corrupt + ' corrupt JSONL line(s) skipped');
    if (invStats.skipped_schema) invNotes.push(invStats.skipped_schema + ' row(s) with schema!==1 skipped');
    if (invStats.skipped_invalid) invNotes.push(invStats.skipped_invalid + ' invalid row(s) skipped (missing ts/ceremony/agent/result/wall_s)');
  }
  invNotes.push('quota thresholds unchanged (warn 0.80 / pause 0.95 per schedule.json policy; not redefined here)');
  groups.invoke_ledger = {
    source: 'events/invoke-ledger.jsonl (schema v1 per-invoke metrics; ceremony-run.sh writer)',
    derived_at: nowIso, notes: invNotes,
    file_present: ledgerLoaded.present, rows: ledgerLoaded.rows.length, corrupt_lines: ledgerLoaded.corrupt,
    skipped_schema: invStats.skipped_schema, skipped_invalid: invStats.skipped_invalid,
    total_spawns: invStats.total_spawns, total_wall_s: invStats.total_wall_s, reply_rate: invStats.reply_rate,
    rows_with_cpu_s: invStats.rows_with_cpu_s, rows_with_tokens: invStats.rows_with_tokens,
    write_failures: writeFailures,
  };

  // --- untouched / no-source fields ---
  groups.untouched = {
    source: 'no live source on this device (pre-launch)', derived_at: nowIso,
    notes: ['active_users/retention_rate/mrr/feasibility_go_rate have no authoritative source here; previous values kept (0 unless previously set)'],
    fields: ['active_users', 'retention_rate', 'mrr', 'feasibility_go_rate'],
  };
  groups.sprints = {
    source: 'preserved verbatim (no sprint ledger source)', derived_at: nowIso,
    notes: ['sprints[] entries are never invented by derivation'], count: out.sprints.length,
  };

  const cur = { ...prevCurrent };
  cur.velocity = boardStats.closed;
  cur.cycle_time = cycle.median_hours;
  cur.bugs = boardStats.bugs_closed;
  cur.deployments = deployments;
  if (typeof cur.active_users !== 'number') cur.active_users = 0;
  if (typeof cur.retention_rate !== 'number') cur.retention_rate = 0;
  if (typeof cur.mrr !== 'number') cur.mrr = 0;
  cur.okr_progress = okrProgress || prevCurrent.okr_progress || {};
  cur.research_spikes_run = boardStats.research_spikes_run;
  if (typeof cur.feasibility_go_rate !== 'number') cur.feasibility_go_rate = 0;
  cur.feedback_received = inboxCount === null
    ? (typeof prevCurrent.feedback_received === 'number' ? prevCurrent.feedback_received : 0)
    : inboxCount;
  cur.estimation_samples = estSamples;
  cur.quota = quotaBlock;
  cur.quota_utilization = quotaBlock.source === 'github_api_rate_limit' ? null : quotaBlock.utilization;
  cur.invoke_ledger = {
    source: 'events/invoke-ledger.jsonl (schema v1)',
    total_spawns: invStats.total_spawns,
    total_wall_s: invStats.total_wall_s,
    total_replies: invStats.total_replies,
    reply_rate: invStats.reply_rate,
    cpu_s: invStats.cpu_s,
    rows_with_cpu_s: invStats.rows_with_cpu_s,
    tokens: invStats.tokens,
    rows_with_tokens: invStats.rows_with_tokens,
    by_result: invStats.by_result,
    days: invStats.days,
    latest_day: invStats.latest_day,
    write_failures: writeFailures,
    quota: {
      source: quotaBlock.source,
      status: quotaBlock.utilization === null ? 'unavailable' : 'available',
      utilization: quotaBlock.utilization,
      observed_at: quotaBlock.observed_at,
      note: 'live-or-unavailable only; a stale snapshot value is never presented as current utilization',
    },
  };
  out.current = cur;

  for (const g of Object.values(groups)) notes.push(...(g.notes || []));
  out.derivation_meta = {
    source: 'scripts/telemetry-derive.js (TASK-C7-18 R2)',
    derived_at: nowIso,
    notes,
    groups,
  };

  const plan = Object.keys(cur).sort().map((k) => {
    const before = JSON.stringify(prevCurrent[k] === undefined ? null : prevCurrent[k]);
    const after = JSON.stringify(cur[k]);
    return `${k}: ${before} -> ${after}`;
  });
  const summary = `[telemetry] derived closed=${boardStats.closed} velocity=${cur.velocity} bugs=${cur.bugs} ` +
    `cycle_time=${cur.cycle_time === null ? 'null' : cur.cycle_time} feedback_received=${cur.feedback_received} ` +
    `okr=${okrProgress ? okrProgress.complete_krs + '/' + okrProgress.total_krs : 'kept'} ` +
    `estimation_samples=${estSamples} deployments=${deployments} quota=${quotaBlock.source}:${quotaBlock.utilization === null ? 'null' : quotaBlock.utilization} ` +
    `invoke_spawns=${invStats.total_spawns} invoke_wall_s=${invStats.total_wall_s} invoke_reply_rate=${invStats.reply_rate === null ? 'null' : invStats.reply_rate}`;
  return { telemetry: out, summary, plan, derived_at: nowIso };
}

async function writeJsonAtomic(file, data) {
  try {
    const { writeJsonAtomic: atomic } = require(path.join(__dirname, '..', 'src', 'utils', 'atomic-io.js'));
    await atomic(file, data);
    return;
  } catch { /* fall through to tmp+rename (estimation-calibrate pattern) */ }
  const tmp = `${file}.tmp.${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 1) + '\n');
  fs.renameSync(tmp, file);
}

async function main(argv) {
  let root = process.cwd(), dryRun = false, noGh = false, allowGithubQuota = false, now = null;
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--project-root') root = path.resolve(argv[++i]);
    else if (a === '--dry-run') dryRun = true;
    else if (a === '--no-gh') noGh = true;
    else if (a === '--allow-github-quota') allowGithubQuota = true;
    else if (a === '--now') now = argv[++i];
    else { console.error(`unknown arg: ${a}`); return 2; }
  }
  let result;
  try {
    result = deriveTelemetry({ root, now: now || undefined, noGh, allowGithubQuota });
  } catch (e) {
    if (e.code === 'BOARD_REFUSED') { console.error(`[telemetry] REFUSED: ${e.message}`); return 2; }
    console.error(`[telemetry] REFUSED: ${e.message}`);
    return 2;
  }
  if (dryRun) {
    console.log('[telemetry] dry-run plan (no writes):');
    for (const line of result.plan) console.log('  ' + line);
    console.log(result.summary.replace('[telemetry] derived', '[telemetry] would-derive'));
    return 0;
  }
  await writeJsonAtomic(path.join(root, '.agile_system', 'telemetry.json'), result.telemetry);
  console.log(result.summary);
  return 0;
}

if (require.main === module) {
  main(process.argv).then((c) => process.exit(c)).catch((e) => { console.error('[telemetry] FATAL: ' + e.message); process.exit(2); });
}

module.exports = { deriveTelemetry, computeBoardStats, computeCycleStats, computeOkrProgress, loadEvents, computeInvokeLedgerStats, loadInvokeLedger, readLedgerWriteFailures, _ledgerLib: ledgerLib, START_STATES };
