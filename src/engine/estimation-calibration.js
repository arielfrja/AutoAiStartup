/**
 * src/engine/estimation-calibration.js — estimation calibration engine (T1 PR-1).
 *
 * Pure functions, zero dependencies (CommonJS, like sibling engine modules).
 * Spec: docs/product/specs/task_EPIC-1785776802709-02-T1-plan.md §2/§PR-1;
 * CEO decisions 2026-12-11: Q1 ledger-derived wall-clock actual_h, Q2 no
 * backfill (future closes only), Q3 fallback type→agent→global→1.0,
 * Q4 clamp [0.25, 4.0] + 2dp rounding.
 *
 * Calibration store v2 (derived projection, recomputed from the board —
 * never incrementally appended, so re-close/reopen cannot double-count):
 *   { schema_version:2, updated_at, min_samples:3, clamp:[0.25,4.0],
 *     keys:     { "<type>|<agent>": {sample_count,sum_estimate_h,sum_actual_h,factor} },
 *     by_type:  { "<type>": {...} },
 *     by_agent: { "<agent>": {...} },
 *     global:   {...} }
 * factor = clamp(sum_actual/sum_estimate, 2dp); null until sample_count >= 3.
 */
'use strict';

const MIN_SAMPLES = 3;
const CLAMP_MIN = 0.25;
const CLAMP_MAX = 4.0;
// States whose first TASK_STATUS_UPDATED entry starts the wall-clock (Q1).
// IN_DEVELOPMENT is the pre-canonicalization alias of DEV_EXECUTION.
const START_STATES = new Set(['IN_PROGRESS', 'IN_DEVELOPMENT', 'DEV_EXECUTION']);

function round2(n) {
  return Math.round((Number(n) + Number.EPSILON) * 100) / 100;
}

function clampFactor(raw) {
  if (!Number.isFinite(raw)) return null;
  return round2(Math.min(CLAMP_MAX, Math.max(CLAMP_MIN, raw)));
}

function emptyEntry() {
  return { sample_count: 0, sum_estimate_h: 0, sum_actual_h: 0, factor: null };
}

function emptyStore() {
  return {
    schema_version: 2,
    updated_at: null,
    min_samples: MIN_SAMPLES,
    clamp: [CLAMP_MIN, CLAMP_MAX],
    keys: {},
    by_type: {},
    by_agent: {},
    global: emptyEntry()
  };
}

// Backward-compatible read: v1 stub ({schema_version:1, calibration:{}}) and
// partial v2 docs normalize to a complete v2 store; unknown fields dropped.
function normalizeStore(raw) {
  const store = emptyStore();
  if (!raw || typeof raw !== 'object') return store;
  if (typeof raw.min_samples === 'number') store.min_samples = raw.min_samples;
  if (Array.isArray(raw.clamp) && raw.clamp.length === 2) store.clamp = raw.clamp.slice();
  const normEntry = e => (e && typeof e === 'object') ? {
    sample_count: Number(e.sample_count) || 0,
    sum_estimate_h: round2(Number(e.sum_estimate_h) || 0),
    sum_actual_h: round2(Number(e.sum_actual_h) || 0),
    factor: (e.factor === null || e.factor === undefined) ? null : Number(e.factor)
  } : emptyEntry();
  for (const section of ['keys', 'by_type', 'by_agent']) {
    if (raw[section] && typeof raw[section] === 'object') {
      for (const [k, v] of Object.entries(raw[section])) store[section][k] = normEntry(v);
    }
  }
  if (raw.global) store.global = normEntry(raw.global);
  store.updated_at = raw.updated_at || null;
  return store;
}

function finalizeEntry(entry) {
  entry.sum_estimate_h = round2(entry.sum_estimate_h);
  entry.sum_actual_h = round2(entry.sum_actual_h);
  entry.factor = entry.sample_count >= MIN_SAMPLES && entry.sum_estimate_h > 0
    ? clampFactor(entry.sum_actual_h / entry.sum_estimate_h)
    : null;
  return entry;
}

// Recompute the whole store from board tasks (derived projection — Q2: only
// CLOSED tasks with both estimate_h and actual_h measured count; no backfill).
function computeCalibration(tasks, nowIso) {
  const store = emptyStore();
  store.updated_at = nowIso || null;
  const bump = (section, key, est, act) => {
    const e = section[key] || (section[key] = emptyEntry());
    e.sample_count += 1;
    e.sum_estimate_h += est;
    e.sum_actual_h += act;
  };
  for (const t of tasks || []) {
    if (!t || t.state !== 'CLOSED') continue;
    const est = (t.estimate_h === null || t.estimate_h === undefined) ? NaN : Number(t.estimate_h);
    const act = (t.actual_h === null || t.actual_h === undefined) ? NaN : Number(t.actual_h);
    if (!Number.isFinite(est) || !Number.isFinite(act) || est <= 0 || act < 0) continue;
    const type = String(t.type || 'task');
    const agent = String(t.assignee || t.assigned_agent || '(unassigned)');
    bump(store.keys, `${type}|${agent}`, est, act);
    bump(store.by_type, type, est, act);
    bump(store.by_agent, agent, est, act);
    store.global.sample_count += 1;
    store.global.sum_estimate_h += est;
    store.global.sum_actual_h += act;
  }
  for (const section of [store.keys, store.by_type, store.by_agent]) {
    for (const e of Object.values(section)) finalizeEntry(e);
  }
  finalizeEntry(store.global);
  return store;
}

function eligibleFactor(entry, minSamples) {
  if (!entry || entry.factor === null || entry.factor === undefined) return null;
  if ((entry.sample_count || 0) < (minSamples || MIN_SAMPLES)) return null;
  return Number(entry.factor);
}

// Fallback chain (Q3): exact type|agent → by_type → by_agent → global → null.
function factorForRecord(store, type, agent) {
  const s = normalizeStore(store);
  const exact = eligibleFactor(s.keys[`${type}|${agent}`], s.min_samples);
  if (exact !== null) return { factor: exact, source: 'exact', sample_count: s.keys[`${type}|${agent}`].sample_count };
  const bt = eligibleFactor(s.by_type[type], s.min_samples);
  if (bt !== null) return { factor: bt, source: 'type', sample_count: s.by_type[type].sample_count };
  const ba = eligibleFactor(s.by_agent[agent], s.min_samples);
  if (ba !== null) return { factor: ba, source: 'agent', sample_count: s.by_agent[agent].sample_count };
  const gl = eligibleFactor(s.global, s.min_samples);
  if (gl !== null) return { factor: gl, source: 'global', sample_count: s.global.sample_count };
  return { factor: null, source: null, sample_count: 0 };
}

function factorFor(store, type, agent) {
  return factorForRecord(store, type, agent).factor;
}

function adjustedEstimate(rawEstimate, type, agent, store) {
  const raw = Number(rawEstimate);
  if (!Number.isFinite(raw)) return rawEstimate;
  const f = factorFor(store, type, agent);
  return round2(raw * (f === null ? 1.0 : f));
}

// Q1 derivation: wall-clock hours from the FIRST TASK_STATUS_UPDATED entry
// into an IN_PROGRESS-family state to the CLOSED transition, computed purely
// from ledger events [{timestamp, payload:{taskId,to}}] for one task.
// Returns null when either endpoint is absent (no manual stamp field exists).
function deriveActualFromEvents(taskId, events) {
  const mine = (events || [])
    .filter(e => e && e.payload && e.payload.taskId === taskId && e.timestamp)
    .sort((a, b) => String(a.timestamp).localeCompare(String(b.timestamp)));
  let start = null;
  let end = null;
  for (const e of mine) {
    if (start === null && START_STATES.has(e.payload.to)) start = e.timestamp;
    if (start !== null && e.payload.to === 'CLOSED') { end = e.timestamp; break; }
  }
  if (!start || !end) return null;
  const hours = (new Date(end).getTime() - new Date(start).getTime()) / 3600000;
  return Number.isFinite(hours) && hours >= 0 ? round2(hours) : null;
}

module.exports = {
  MIN_SAMPLES,
  CLAMP_MIN,
  CLAMP_MAX,
  START_STATES,
  round2,
  clampFactor,
  emptyStore,
  normalizeStore,
  computeCalibration,
  factorFor,
  factorForRecord,
  adjustedEstimate,
  deriveActualFromEvents
};
