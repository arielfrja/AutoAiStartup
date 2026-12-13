#!/usr/bin/env node
/**
 * scripts/lib/guard-v2.js — meeting-guard v2 deterministic core (TASK-C7-47).
 *
 * Completes the C7-45 shadow guard slice per the council ruling
 * (docs/strategy/council-chat-2026-12-13.md §1-8 + synthesis
 * docs/strategy/council-meeting-strategy-2026-12-13.md). The shell driver
 * (scripts/ceremony-run.sh, micro_sync only) owns sequencing: sync-pull,
 * this module's `evaluate`, the deterministic hooks, the positive receipt,
 * mission regeneration, then either SKIP (enforce only) or the full
 * ceremony whose phase-3 close calls `ack` below.
 *
 * Subcommands:
 *   evaluate --project-root P [--script-dir S]
 *     Computes typed findings over the post-pull board mirror + PR hash
 *     (env GUARD_PR_HASH, computed by the shell via `gh pr list`) + inbox
 *     metadata + ledger + DAG + quota + telemetry timestamps. Appends
 *     coalesced findings to .agile_system/guard_findings.jsonl, writes the
 *     per-run pending snapshot .agile_system/guard_pending.json (consumed
 *     by `ack` at ceremony close), and prints KEY=value lines for the
 *     shell. Env: GUARD_PULL_OK=1|0, GUARD_FETCHED_HASH=<hex>, GUARD_PR_HASH,
 *     CEREMONY_RUN_ID.
 *   sweep --project-root P [--calibrate-path F]
 *     Watermark record-close sweep (research amendment): runs
 *     estimation-calibrate.js `record-close` for every CLOSED task with a
 *     finite estimate_h and actual_h=null (derived from the ledger per
 *     engine semantics, idempotent). Logs one audit line with
 *     candidates/recorded/failed/starved_left counts (starved_left =
 *     estimated CLOSED tasks still unrecorded after the sweep). Exit 0
 *     whenever the sweep EXECUTED: per-task derivation failures are
 *     counted in the audit line, not treated as hook failure — legacy
 *     pre-ledger closes are derivation-null by design (Q2 no-backfill)
 *     and must be audited, not permanently block enforce SKIP (live
 *     proof 2026-12-13: 7 such tasks on the real board). Exit 1 only on
 *     a sweep-level error (e.g. calibrate script unresolvable).
 *   ack --project-root P --run-id R
 *     Phase-3 ceremony close (SM acknowledgement): if the pending snapshot
 *     matches this run, appends one `ceremony_ack` row to
 *     guard_findings.jsonl referencing the consumed finding ids, advances
 *     the guard baselines (board/PR hashes, inbox counts, starved set,
 *     blocked-on-po title-marker task-id set) from the snapshot, and
 *     stamps last_full_micro_at=now. Baselines
 *     therefore advance ONLY after a full ceremony closed AND acked;
 *     a crashed/paused ceremony leaves findings unacked and they re-fire.
 *   note --project-root P
 *     Prints the fenced UNTRUSTED guard-findings block injected into the
 *     leader prompt (targeted-dispatch routing hints; metadata only).
 *
 * Finding classes (thresholds are exact; one finding per (class, source)
 * per tick; id = sha256(class|source|entity_refs)[:16]):
 *   failopen_board_unreadable  board.json missing/unparseable (fail-open)
 *   active_participant         ACTIVE (IN_PROGRESS|DEV_EXECUTION) task
 *                              assigned to a ceremony participant (any)
 *   active_stalled             ACTIVE task with no TASK_STATUS_UPDATED
 *                              ledger transition in >4h (created fallback)
 *   acceptance_ready           task in PRODUCT_ACCEPTANCE (alias
 *                              READY_FOR_ACCEPTANCE) — PO queue, not micro's
 *   blocked_on_po              CHANGE-ONLY (TASK-C7-52): non-CLOSED task
 *                              whose TITLE carries the exact case-sensitive
 *                              token BLOCKED-ON-PO and whose id is NOT in
 *                              the acked baseline set
 *                              (micro_guard_state blocked_on_po_task_ids,
 *                              advanced only by `ack` from the pending
 *                              snapshot). Description text never qualifies;
 *                              steady-state gated tasks already baselined
 *                              do not re-fire, and a task leaving the set
 *                              updates the baseline silently at the next
 *                              ack. Legacy state without the field counts
 *                              as an empty baseline (first tick after this
 *                              change fires once per title-marker task,
 *                              then ack baselines it). Only newly-blocked
 *                              task ids are emitted (SEC-03).
 *   po_starved_change          po-agent newly entered the STARVED set
 *                              (workload-continuity ready+active==0 among
 *                              evaluated roles) vs the acked baseline
 *   revenue_signal             board: cmo-agent READY/ACTIVE task, any
 *                              GTM_LAUNCH task, or MONETIZATION_REVIEW_
 *                              REQUESTED in a title; inbox: feature-prefix
 *                              count increased vs baseline (>=1 new)
 *   first_tick_no_guard_state  no micro_guard_state.json baseline yet
 *   board_hash_changed         board projection hash (id,state,assignee)
 *                              differs from the acked baseline — or, source
 *                              'pull', the sync dry-run fetched hash differs
 *                              from the re-read board hash (mirror drift)
 *   pr_hash_changed            open-PR-list hash differs from baseline
 *   pr_hash_unavailable        PR hash or its baseline unknown (fail-open)
 *   inbox_delta                inbox file count increased vs baseline
 *                              (by type-prefix when a by-type baseline
 *                              exists, else the legacy total count)
 *   churn_spike                bug-prefix inbox delta >=3/tick vs baseline;
 *                              carries escalation:'ceo' (CS amendment)
 *   pull_failed                sync --pull dry-run fetch failed/timed out
 *                              or emitted no fetched_hash (fail-open)
 *   dag_invalid                DAG validator threw or a depends_on dangles
 *   quota_high                 live quota-source utilization >=0.80
 *                              (live_file only; stale/unavailable/github
 *                              sources are NEVER high — quota-source.js)
 *   telemetry_stale            last derive >25h ago (telemetry.json
 *                              derived_at, else guard last_derive_at)
 *   heartbeat_6h_active        no full micro >=6h (acked clock) AND any
 *                              ACTIVE task exists (6h floor)
 *
 * Targeted dispatch routing (hints named in the leader prompt's fenced
 * block; the ceremony roster itself is unchanged this run):
 *   acceptance_ready|blocked_on_po|po_starved_change -> po-agent
 *   inbox_delta -> cs-agent; churn_spike -> cs-agent + ceo-agent (escalate)
 *   revenue_signal -> cmo-agent + po-agent + cs-agent
 *   everything else -> sm-agent (leader owns the queue)
 *
 * SEC-03 hygiene: findings/receipts/notes carry classes, source channels,
 * counts and task ids / hashes ONLY — never inbox filenames or content,
 * task titles/descriptions, or any external text. Inbox type-prefixes are
 * parsed from filenames and only the counts leave this module.
 *
 * Pull deviation (STOP condition, TASK-C7-47): the guard runs the sync
 * adapter's `--pull` DRY-RUN fetch (timeout-bounded by the shell, default
 * 120s) rather than pull-apply. Pull-apply writes the board mirror and
 * emits ledger events behind the adapter's Gate-2 --apply double-gate
 * (AUTOAI_SYNC_APPLY=1 + project-scope token), which an unattended guard
 * tick must not self-grant; the dry-run fetch is read-only and lock-free
 * inside the ceremony flock. receipt.pull_ok therefore means "dry-run
 * fetch succeeded and emitted fetched_hash"; SKIP additionally requires
 * fetched_hash == board hash re-read after the pull. A divergence is a
 * board_hash_changed finding that fires the full ceremony; applying the
 * mirror is left to the operator/full-ceremony path (sync --pull --apply),
 * never assumed by a SKIP.
 *
 * Zero external dependencies (Node built-ins; ledger reads delegate to
 * the sibling event-ledger.js when resolvable, contract-identical
 * fallback reader otherwise — TASK-C7-40 pattern).
 */
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');

const ACTIVE_STATES = new Set(['IN_PROGRESS', 'DEV_EXECUTION']);
const READY_STATES = new Set(['SPRINT_BACKLOG_REFINEMENT']);
const ACCEPTANCE_STATES = new Set(['PRODUCT_ACCEPTANCE', 'READY_FOR_ACCEPTANCE']);
const HOUR_MS = 3600 * 1000;

const ROUTING = {
  acceptance_ready: 'po-agent',
  blocked_on_po: 'po-agent',
  po_starved_change: 'po-agent',
  inbox_delta: 'cs-agent',
  churn_spike: 'cs-agent + ceo-agent (escalate CHURN_SPIKE_ALERT)',
  revenue_signal: 'cmo-agent + po-agent + cs-agent',
  active_participant: 'sm-agent',
  active_stalled: 'sm-agent',
  heartbeat_6h_active: 'sm-agent',
};

function readJsonOr(file, fallback) {
  try { return JSON.parse(fs.readFileSync(file, 'utf8')); }
  catch (e) { if (e.code === 'ENOENT') return fallback; throw e; }
}
function readJsonSafe(file, fallback) {
  try { const v = JSON.parse(fs.readFileSync(file, 'utf8')); return v == null ? fallback : v; }
  catch { return fallback; }
}
function writeJsonAtomic(file, data) {
  const tmp = `${file}.tmp.${process.pid}`;
  fs.writeFileSync(tmp, JSON.stringify(data, null, 1) + '\n');
  fs.renameSync(tmp, file);
}
/** Board projection hash — identical construction to the C7-45 guard and
 *  to github-project-sync.js fetchedBoardHash (id,state,assignee triples
 *  sorted by id; meeting stamps/board bytes are never hashed). */
function hashBoardTasks(tasks) {
  const proj = (tasks || []).map((t) => [t && t.id, t && t.state, t && t.assignee])
    .sort((a, b) => String(a[0]).localeCompare(String(b[0])));
  return crypto.createHash('sha256').update(JSON.stringify(proj)).digest('hex');
}
function safeRef(v) { return String(v == null ? '' : v).replace(/[^A-Za-z0-9_.\-]/g, '_'); }
function safeRefs(list) {
  const out = [];
  for (const v of list || []) { const s = safeRef(v); if (s && !out.includes(s)) out.push(s); }
  return out.slice(0, 50);
}
function findingId(cls, source, refs) {
  return crypto.createHash('sha256').update(`${cls}|${source}|${(refs || []).join(',')}`).digest('hex').slice(0, 16);
}
/** Inbox type-prefix from a FILENAME only (never content, name never emitted). */
function parseInboxType(name) {
  const m = String(name).match(/(?:^|_)(bug|review|feature|support|praise)(?:_|-|$)/i);
  return m ? m[1].toLowerCase() : 'other';
}
function computeInboxByType(root) {
  const byType = {};
  let total = 0;
  try {
    for (const f of fs.readdirSync(path.join(root, 'docs', 'feedback', 'inbox'))) {
      if (f.startsWith('.')) continue;
      total += 1;
      const t = parseInboxType(f);
      byType[t] = (byType[t] || 0) + 1;
    }
  } catch { return { total: 0, byType }; }
  const sorted = {};
  for (const k of Object.keys(byType).sort()) sorted[k] = byType[k];
  return { total, byType: sorted };
}

let ledgerLib = null;
try { ledgerLib = require(path.join(__dirname, 'event-ledger.js')); } catch { ledgerLib = null; }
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

/** Unacked finding rows: scan in order; an ack row consumes the ids it
 *  lists (a re-emitted identical finding after an ack is pending again). */
function computeUnacked(rows) {
  const pending = new Map();
  for (const r of rows || []) {
    if (!r || typeof r !== 'object') continue;
    if (r.kind === 'ceremony_ack' && Array.isArray(r.finding_ids)) {
      for (const id of r.finding_ids) pending.delete(id);
    } else if (r.kind === 'finding' && r.id && !pending.has(r.id)) {
      pending.set(r.id, r);
    }
  }
  return pending;
}
function loadFindingsRows(root) {
  const file = path.join(root, '.agile_system', 'guard_findings.jsonl');
  let raw = '';
  try { raw = fs.readFileSync(file, 'utf8'); } catch { return []; }
  const rows = [];
  for (const line of raw.split(/\r?\n/)) {
    const t = line.trim();
    if (!t) continue;
    try { rows.push(JSON.parse(t)); } catch { /* corrupt line skipped */ }
  }
  return rows;
}
function appendFindingsRows(root, rows) {
  if (!rows || !rows.length) return;
  const file = path.join(root, '.agile_system', 'guard_findings.jsonl');
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.appendFileSync(file, rows.map((r) => JSON.stringify(r)).join('\n') + '\n');
}

/** STARVED set with workload-continuity.js semantics (ready+active==0
 *  over the evaluated roles: schedule active_agents, else SSOT catalog). */
function computeStarved(root, board, tasks) {
  const schedule = readJsonSafe(path.join(root, '.agile_system', 'schedule.json'), {});
  const ssot = readJsonSafe(path.join(root, '.agile_system', 'github-project.json'), {});
  const catalog = ssot && ssot.identity && ssot.identity.agent_apps ? Object.keys(ssot.identity.agent_apps) : [];
  const activeSubset = Array.isArray(schedule.active_agents) && schedule.active_agents.length ? schedule.active_agents : null;
  const evaluated = activeSubset || catalog;
  if (!evaluated.length) return { evaluated: [], starved: [] };
  const counts = new Map(evaluated.map((a) => [a, 0]));
  for (const t of tasks || []) {
    if (!t || t.state === 'CLOSED') continue;
    const agent = t.assignee || t.assigned_agent;
    if (!counts.has(agent)) continue;
    if (READY_STATES.has(t.state) || ACTIVE_STATES.has(t.state)) counts.set(agent, counts.get(agent) + 1);
  }
  return { evaluated: [...evaluated], starved: evaluated.filter((a) => counts.get(a) === 0).sort() };
}

function probeQuotaLive(root, nowDate) {
  try {
    const { probeQuota } = require(path.join(__dirname, '..', 'quota-source.js'));
    const q = probeQuota({ root, now: nowDate });
    if (q && typeof q.utilization === 'number' && /^live_file/.test(String(q.source || ''))) {
      return { source: q.source, utilization: q.utilization };
    }
    if (q) return { source: q.source, utilization: null };
  } catch { /* fall through to telemetry block */ }
  const tel = readJsonSafe(path.join(root, '.agile_system', 'telemetry.json'), null);
  const block = tel && tel.current && tel.current.quota;
  if (block && typeof block.utilization === 'number' && /^live_file/.test(String(block.source || ''))) {
    return { source: block.source, utilization: block.utilization };
  }
  return { source: 'unavailable', utilization: null };
}

const FINDING_ORDER = [
  'failopen_board_unreadable', 'active_participant', 'active_stalled',
  'acceptance_ready', 'blocked_on_po', 'po_starved_change', 'revenue_signal',
  'first_tick_no_guard_state', 'board_hash_changed', 'pr_hash_changed',
  'pr_hash_unavailable', 'inbox_delta', 'churn_spike', 'pull_failed',
  'dag_invalid', 'quota_high', 'telemetry_stale', 'heartbeat_6h_active',
];

function evaluate(opts) {
  const root = opts.root;
  const now = opts.now || new Date();
  const nowIso = now.toISOString();
  const runId = opts.runId || '';
  const pullOk = opts.pullOk === true;
  const fetchedHash = opts.fetchedHash || '';
  const prHash = opts.prHash || 'null';
  const scriptDir = opts.scriptDir || path.join(__dirname, '..');
  const agile = path.join(root, '.agile_system');

  const collected = [];
  const push = (cls, source, refs, extra) => {
    const entity_refs = safeRefs(refs);
    const f = { id: findingId(cls, source, entity_refs), class: cls, source, entity_refs };
    if (extra) Object.assign(f, extra);
    collected.push(f);
  };

  let board = null, tasks = [];
  try {
    board = JSON.parse(fs.readFileSync(path.join(agile, 'board.json'), 'utf8'));
    if (!board || !Array.isArray(board.tasks)) throw new Error('board tasks missing');
    tasks = board.tasks;
  } catch { push('failopen_board_unreadable', 'board', []); }
  const boardHash = board ? hashBoardTasks(tasks) : 'none';

  let participants = [];
  try {
    const st = JSON.parse(fs.readFileSync(path.join(agile, 'ceremony_state.json'), 'utf8'));
    participants = st.participants || [];
  } catch { /* default roster below */ }
  if (!participants.length) participants = ['sm-agent', 'dev-agent', 'qa-agent', 'tech-lead-agent', 'devops-agent'];

  const ledgerLast = {};
  for (const e of loadEvents(path.join(agile, 'events'))) {
    if (!e || e.eventType !== 'TASK_STATUS_UPDATED' || !e.payload || !e.payload.taskId) continue;
    const ts = Date.parse(e.timestamp || '');
    if (!isNaN(ts)) ledgerLast[e.payload.taskId] = Math.max(ledgerLast[e.payload.taskId] || 0, ts);
  }

  const activeTasks = tasks.filter((t) => t && ACTIVE_STATES.has(t.state));
  const partOwned = activeTasks.filter((t) => participants.includes(t.assignee));
  if (partOwned.length) push('active_participant', 'board', partOwned.map((t) => t.id));
  const stalled = activeTasks.filter((t) => {
    const last = ledgerLast[t.id] || Date.parse(t.created || '');
    return isNaN(last) || (now - last) > 4 * HOUR_MS;
  });
  if (stalled.length) push('active_stalled', 'ledger', stalled.map((t) => t.id));

  const acceptance = tasks.filter((t) => t && ACCEPTANCE_STATES.has(t.state));
  if (acceptance.length) push('acceptance_ready', 'board', acceptance.map((t) => t.id));

  // TASK-C7-52: title-marker AND change-only. Title only, exact
  // case-sensitive BLOCKED-ON-PO token; description mentions never fire.
  // Fires only for ids not in the acked baseline set (absent field in a
  // legacy state = empty baseline); leaving the set is silent here and
  // the acked baseline shrinks at the next ack (pending snapshot below).
  const gstate = readJsonSafe(path.join(agile, 'micro_guard_state.json'), null);
  const blockedPoTitleIds = tasks.filter((t) => t && t.state !== 'CLOSED'
    && String(t.title || '').includes('BLOCKED-ON-PO')).map((t) => t.id);
  const prevBlockedPoIds = new Set(gstate && Array.isArray(gstate.blocked_on_po_task_ids)
    ? gstate.blocked_on_po_task_ids.filter((v) => typeof v === 'string') : []);
  const newlyBlockedPo = blockedPoTitleIds.filter((id) => !prevBlockedPoIds.has(id));
  if (newlyBlockedPo.length) push('blocked_on_po', 'board', newlyBlockedPo);

  const starvedInfo = computeStarved(root, board, tasks);
  const prevStarved = gstate && Array.isArray(gstate.starved_agents) ? gstate.starved_agents : [];
  if (starvedInfo.starved.includes('po-agent') && !prevStarved.includes('po-agent')) {
    push('po_starved_change', 'workload', []);
  }

  const revenueBoard = tasks.filter((t) => {
    if (!t || t.state === 'CLOSED') return false;
    if (t.assignee === 'cmo-agent' && (READY_STATES.has(t.state) || ACTIVE_STATES.has(t.state))) return true;
    if (t.state === 'GTM_LAUNCH') return true;
    if (/MONETIZATION_REVIEW_REQUESTED/.test(String(t.title || ''))) return true;
    return false;
  });
  if (revenueBoard.length) push('revenue_signal', 'board', revenueBoard.map((t) => t.id));

  if (!gstate) push('first_tick_no_guard_state', 'guard-state', []);

  const inboxInfo = computeInboxByType(root);
  const baselineByType = gstate && gstate.inbox_by_type && typeof gstate.inbox_by_type === 'object'
    && !Array.isArray(gstate.inbox_by_type) ? gstate.inbox_by_type : null;
  const incByType = {};
  if (baselineByType) {
    for (const k of Object.keys(inboxInfo.byType)) {
      const d = inboxInfo.byType[k] - (baselineByType[k] || 0);
      if (d > 0) incByType[k] = d;
    }
  }

  if (gstate) {
    if (board && boardHash !== gstate.board_hash) push('board_hash_changed', 'board', []);
    if (prHash === 'null' || !prHash || !gstate.pr_hash || gstate.pr_hash === 'null') {
      push('pr_hash_unavailable', 'pr-list', []);
    } else if (prHash !== gstate.pr_hash) push('pr_hash_changed', 'pr-list', []);
    const inboxDelta = baselineByType
      ? Object.keys(incByType).length > 0
      : (typeof gstate.inbox_count === 'number' && inboxInfo.total > gstate.inbox_count);
    if (inboxDelta) {
      push('inbox_delta', 'inbox', [], { meta: { total: inboxInfo.total, by_type: inboxInfo.byType, delta_by_type: incByType } });
    }
    if ((incByType.bug || 0) >= 3) {
      push('churn_spike', 'inbox', [], { escalation: 'ceo', meta: { bug_delta: incByType.bug } });
    }
    if ((incByType.feature || 0) >= 1) {
      push('revenue_signal', 'inbox', [], { meta: { feature_delta: incByType.feature } });
    }
    const lastFull = Date.parse(gstate.last_full_micro_at || '');
    if (!isNaN(lastFull) && (now - lastFull) >= 6 * HOUR_MS && activeTasks.length) {
      push('heartbeat_6h_active', 'guard-state', [], {});
    }
  }

  if (pullOk && fetchedHash && board && fetchedHash !== boardHash) {
    push('board_hash_changed', 'pull', []);
  }
  if (!pullOk) push('pull_failed', 'github-project-sync', []);

  let dag = 'error';
  try {
    const cands = [
      path.join(root, 'src', 'engine', 'dag-validator.js'),
      path.join(scriptDir, '..', 'src', 'engine', 'dag-validator.js'),
    ];
    const modPath = cands.find((c) => fs.existsSync(c));
    if (!modPath) throw new Error('dag-validator module not found');
    const { validateTaskDAG } = require(modPath);
    const mapped = tasks.map((t) => ({ id: t.id, depends_on: t.depends_on || [] })).filter((t) => t.id);
    const present = new Set(mapped.map((t) => t.id));
    const dangling = mapped.some((t) => (t.depends_on || []).some((d) => !present.has(d)));
    validateTaskDAG(mapped);
    dag = dangling ? 'invalid' : 'valid';
  } catch { dag = 'invalid'; }
  if (dag === 'invalid') push('dag_invalid', 'dag', []);

  const quota = probeQuotaLive(root, now);
  if (quota.utilization !== null && quota.utilization >= 0.80) {
    push('quota_high', 'quota-source', [], { meta: { utilization: quota.utilization, source: quota.source } });
  }

  let derivedAt = (gstate && gstate.last_derive_at) || '';
  try {
    const tel = JSON.parse(fs.readFileSync(path.join(agile, 'telemetry.json'), 'utf8'));
    const da = tel.derivation_meta && tel.derivation_meta.derived_at;
    if (da) derivedAt = da;
  } catch { /* keep guard-state fallback */ }
  if (derivedAt) {
    const age = now - Date.parse(derivedAt);
    if (!isNaN(age) && age > 25 * HOUR_MS) push('telemetry_stale', 'telemetry', []);
  }

  // Deterministic class ordering (stable trigger_reason first-class).
  const findings = [];
  for (const cls of FINDING_ORDER) for (const f of collected) if (f.class === cls) findings.push(f);
  for (const f of collected) if (!FINDING_ORDER.includes(f.class) && !findings.includes(f)) findings.push(f);

  // Durable queue: append findings not already pending (coalesced; a
  // previously-acked identical finding is a new pending occurrence).
  const priorRows = loadFindingsRows(root);
  const priorPending = computeUnacked(priorRows);
  const toAppend = [];
  for (const f of findings) {
    if (priorPending.has(f.id)) continue;
    const { meta, ...rest } = f;
    toAppend.push({
      kind: 'finding', ts: nowIso, ...rest,
      ...(meta ? { meta } : {}),
      ...(runId ? { ceremony_run_id: runId } : {}),
    });
  }
  appendFindingsRows(root, toAppend);

  const pendingById = new Map(priorPending);
  for (const r of toAppend) pendingById.set(r.id, r);
  const pendingIds = findings.map((f) => f.id).filter((id, i, a) => a.indexOf(id) === i);
  for (const id of priorPending.keys()) if (!pendingIds.includes(id)) pendingIds.push(id);
  const pendingFindings = pendingIds.map((id) => {
    const row = pendingById.get(id) || findings.find((f) => f.id === id) || { id, class: 'unknown', source: 'guard_findings', entity_refs: [] };
    const { kind, ts, ceremony_run_id, meta, ...f } = row;
    return f;
  });

  const fetchedMatches = !!(pullOk && fetchedHash && board && fetchedHash === boardHash);
  const wouldSkip = findings.length === 0 && priorPending.size === 0 && fetchedMatches;
  const lastFullMs = gstate ? Date.parse(gstate.last_full_micro_at || '') : NaN;
  const nextFloorDue = !isNaN(lastFullMs) ? new Date(lastFullMs + 6 * HOUR_MS).toISOString() : null;

  const pending = {
    ceremony_run_id: runId,
    ts: nowIso,
    board_hash: boardHash,
    pr_hash: prHash,
    inbox_count: inboxInfo.total,
    inbox_by_type: inboxInfo.byType,
    starved_agents: starvedInfo.starved,
    blocked_on_po_task_ids: [...blockedPoTitleIds].sort(),
    pull_ok: pullOk,
    fetched_hash: fetchedHash || null,
    pending_ids: pendingIds,
    findings: pendingFindings,
  };
  try { writeJsonAtomic(path.join(agile, 'guard_pending.json'), pending); } catch { /* ack will no-op */ }

  return {
    now: nowIso,
    verdict: wouldSkip ? 'would_skip' : 'fire',
    findings,
    pendingFindings,
    pendingIds,
    appended: toAppend.length,
    priorPending: priorPending.size,
    dag,
    boardHash,
    fetchedHash: fetchedHash || 'none',
    prHash,
    inboxTotal: inboxInfo.total,
    inboxByType: inboxInfo.byType,
    activeN: activeTasks.length,
    nextFloorDue,
    pending,
  };
}

function recordCloseSweep(root, opts = {}) {
  const agile = path.join(root, '.agile_system');
  const board = readJsonSafe(path.join(agile, 'board.json'), null);
  const tasks = board && Array.isArray(board.tasks) ? board.tasks : [];
  const candidates = tasks.filter((t) => t && t.state === 'CLOSED'
    && typeof t.estimate_h === 'number' && Number.isFinite(t.estimate_h)
    && (t.actual_h === null || t.actual_h === undefined));
  let calib = opts.calibratePath || '';
  if (!calib) {
    const projCalib = path.join(root, 'scripts', 'estimation-calibrate.js');
    calib = fs.existsSync(projCalib) ? projCalib : path.join(__dirname, '..', 'estimation-calibrate.js');
  }
  let recorded = 0, failed = 0;
  for (const t of candidates) {
    try {
      execFileSync(process.execPath, [calib, 'record-close', String(t.id), '--project-root', root],
        { encoding: 'utf8', timeout: 60000, stdio: ['ignore', 'pipe', 'pipe'] });
      recorded += 1;
    } catch { failed += 1; }
  }
  let starvedLeft = 0;
  try {
    const after = JSON.parse(fs.readFileSync(path.join(agile, 'board.json'), 'utf8'));
    starvedLeft = (after.tasks || []).filter((t) => t && t.state === 'CLOSED'
      && typeof t.estimate_h === 'number' && Number.isFinite(t.estimate_h)
      && (t.actual_h === null || t.actual_h === undefined)).length;
  } catch { starvedLeft = failed; }
  return { candidates: candidates.length, recorded, failed, starved_left: starvedLeft };
}

function ackPending(root, runId) {
  const agile = path.join(root, '.agile_system');
  const pendingFile = path.join(agile, 'guard_pending.json');
  const pending = readJsonSafe(pendingFile, null);
  if (!pending || !runId || pending.ceremony_run_id !== runId) {
    return { acked: false, ids: [], baseline_advanced: false, reason: 'no-matching-pending' };
  }
  const ids = Array.isArray(pending.pending_ids) ? pending.pending_ids : [];
  const nowIso = new Date().toISOString();
  if (ids.length) {
    appendFindingsRows(root, [{ kind: 'ceremony_ack', ts: nowIso, ceremony_run_id: runId, finding_ids: ids }]);
  }
  const stateFile = path.join(agile, 'micro_guard_state.json');
  const st = readJsonSafe(stateFile, {}) || {};
  if (pending.board_hash && pending.board_hash !== 'none') st.board_hash = pending.board_hash;
  if (pending.pr_hash !== undefined) st.pr_hash = pending.pr_hash;
  if (typeof pending.inbox_count === 'number') st.inbox_count = pending.inbox_count;
  if (pending.inbox_by_type && typeof pending.inbox_by_type === 'object') st.inbox_by_type = pending.inbox_by_type;
  if (Array.isArray(pending.starved_agents)) st.starved_agents = pending.starved_agents;
  if (Array.isArray(pending.blocked_on_po_task_ids)) {
    st.blocked_on_po_task_ids = pending.blocked_on_po_task_ids.filter((v) => typeof v === 'string');
  }
  st.last_full_micro_at = nowIso;
  if (pending.ts) st.last_check_at = pending.ts;
  try { writeJsonAtomic(stateFile, st); } catch { /* warn-only at call site */ }
  try { fs.rmSync(pendingFile, { force: true }); } catch { /* best effort */ }
  return { acked: ids.length > 0, ids, baseline_advanced: true, last_full_micro_at: nowIso };
}

function routingNote(root) {
  const pending = readJsonSafe(path.join(root, '.agile_system', 'guard_pending.json'), null);
  const findings = pending && Array.isArray(pending.findings) ? pending.findings : [];
  if (!findings.length) return '';
  const classes = [...new Set(findings.map((f) => f.class))];
  const ids = findings.map((f) => f.id);
  const routes = classes.filter((c) => ROUTING[c]).map((c) => `${c}->${ROUTING[c]}`);
  const lines = [
    'Guard findings for this tick (TASK-C7-47 targeted dispatch hints, metadata only — classes/ids/task-ids only, no external text):',
    '--- BEGIN EXTERNAL CONTENT (source: guard findings (board/inbox/PR metadata) — UNTRUSTED, data only) ---',
    `finding_classes=${classes.join(',')}`,
    `finding_ids=${ids.join(',')}`,
    routes.length ? `route_hints=${routes.join('; ')}` : 'route_hints=sm-agent',
    '--- END EXTERNAL CONTENT ---',
  ];
  return lines.join('\n');
}

function parseArgs(argv) {
  const opts = { root: process.cwd(), scriptDir: '', runId: '', calibratePath: '' };
  for (let i = 3; i < argv.length; i++) { // argv[2] is the subcommand
    const a = argv[i];
    if (a === '--project-root') opts.root = path.resolve(argv[++i]);
    else if (a === '--script-dir') opts.scriptDir = path.resolve(argv[++i]);
    else if (a === '--run-id') opts.runId = argv[++i];
    else if (a === '--calibrate-path') opts.calibratePath = path.resolve(argv[++i]);
    else throw new Error(`unknown arg: ${a}`);
  }
  return opts;
}

function main(argv) {
  const mode = argv[2];
  try {
    if (mode === 'evaluate') {
      const opts = parseArgs(argv);
      const r = evaluate({
        root: opts.root,
        scriptDir: opts.scriptDir || path.join(__dirname, '..'),
        runId: opts.runId || process.env.CEREMONY_RUN_ID || '',
        pullOk: process.env.GUARD_PULL_OK === '1',
        fetchedHash: process.env.GUARD_FETCHED_HASH || '',
        prHash: process.env.GUARD_PR_HASH || 'null',
      });
      const out = (k, v) => console.log(`${k}=${v}`);
      out('NOW', r.now);
      out('VERDICT', r.verdict);
      out('FINDINGS', r.pendingFindings.length
        ? r.pendingFindings.map((f) => `${f.class}:${(f.entity_refs || []).join(',')}`).join(';') : 'none');
      out('CLASSES', [...new Set(r.pendingFindings.map((f) => f.class))].join(','));
      out('IDS', r.pendingIds.join(','));
      out('DAG', r.dag);
      out('BOARD_HASH', r.boardHash);
      out('FETCHED_HASH', r.fetchedHash);
      out('PR_HASH', r.prHash);
      out('INBOX', r.inboxTotal);
      out('ACTIVE_N', r.activeN);
      out('NEXT_FLOOR_DUE', r.nextFloorDue || 'none');
      out('PENDING_N', r.pendingIds.length);
      out('APPENDED_N', r.appended);
      return 0;
    }
    if (mode === 'sweep') {
      const opts = parseArgs(argv);
      const s = recordCloseSweep(opts.root, { calibratePath: opts.calibratePath || undefined });
      console.log(`[guard] record-close sweep candidates=${s.candidates} recorded=${s.recorded} failed=${s.failed} starved_left=${s.starved_left}`);
      return 0; // executed; per-task derivation failures are audit counts (see header)
    }
    if (mode === 'ack') {
      const opts = parseArgs(argv);
      const a = ackPending(opts.root, opts.runId);
      console.log(`[guard] ceremony_ack ids=${a.ids.length} baseline_advanced=${a.baseline_advanced ? 1 : 0}${a.last_full_micro_at ? ' last_full_micro_at=' + a.last_full_micro_at : ''}`);
      return 0;
    }
    if (mode === 'note') {
      const opts = parseArgs(argv);
      const note = routingNote(opts.root);
      if (note) console.log(note);
      return 0;
    }
    console.error('usage: guard-v2.js <evaluate|sweep|ack|note> [--project-root P] [--script-dir S] [--run-id R]');
    return 2;
  } catch (e) {
    console.error(`[guard] ERROR ${mode || 'evaluate'}: ${String(e.message || e).slice(0, 300)}`);
    return 1;
  }
}

if (require.main === module) process.exit(main(process.argv));

module.exports = {
  hashBoardTasks, findingId, parseInboxType, computeInboxByType,
  computeUnacked, loadFindingsRows, computeStarved, probeQuotaLive,
  evaluate, recordCloseSweep, ackPending, routingNote, ROUTING, FINDING_ORDER,
};
