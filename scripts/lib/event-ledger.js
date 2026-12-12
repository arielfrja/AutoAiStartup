/**
 * scripts/lib/event-ledger.js — canonical append-only event ledger (TASK-C7-40, audit R-7).
 *
 * Single writer/reader for the `.agile_system/events/` ledger previously
 * duplicated across src/engine/event-store.js (async append + projection),
 * scripts/github-project-sync.js (sync append + status-ledger reader) and
 * scripts/estimation-calibrate.js (ledger reader). Consumers resolve this
 * module relative to their own location (`./lib/event-ledger.js` from
 * scripts/, `../../scripts/lib/event-ledger.js` from src/engine/):
 *   - wholesale installs (install.sh flat + nested-generic layouts, and
 *     check-updates targets via the scripts/lib propagation in
 *     scripts/check-updates.sh) always resolve it;
 *   - standalone single-file copies (no sibling lib/) fall back to
 *     contract-identical shims in the consumer — see the resolution matrix
 *     in the TASK-C7-40 PR body. Fallbacks exist only for that layout.
 *
 * UUID8 CONTRACT (frozen — existing ledgers must stay readable; see also
 * specs.md §3.5). NO format change from the legacy writers:
 *   - Directory: `<baseDir>/.agile_system/events/`
 *   - File name: `<sanitizedISO>-<EVENTTYPE>-<id8>.json`
 *       sanitizedISO = `new Date().toISOString()` with ':' and '.'
 *       replaced by '-' (trailing 'Z' retained, e.g.
 *       `2026-12-11T11-13-45-577Z-TASK_STATUS_UPDATED-11dd6ff9.json`)
 *       id8 = first 8 chars of the full UUID `eventId`
 *       EVENTTYPE is inserted verbatim (e.g. TASK_CREATED,
 *       TASK_STATUS_UPDATED, CEREMONY_CLOSED, DAG_INVALID)
 *   - Body (exact keys, JSON, 2-space indent):
 *       { eventId, eventType, timestamp, agentId, payload }
 *     `eventId` is the FULL UUID; `timestamp` is the unsanitized ISO time;
 *     `payload` is caller-shaped (sync adapter: {taskId, from, to}).
 *   - Creation: exclusive flag 'wx' — an existing file is NEVER
 *     overwritten; a collision (same millisecond + same id8) throws EEXIST
 *     and no second file appears. Callers treat append failure as
 *     warn-only (ceremony audit / sync adapter precedent).
 *   - Ordering: lexicographic file-name sort == chronological order
 *     (ISO prefix). Readers skip non-.json files and corrupt JSON files,
 *     and a missing events directory reads as an empty ledger.
 *
 * Zero external dependencies (Node built-ins only). Both a synchronous
 * API (sync adapter) and an async API (event-store) are provided; both
 * share buildEvent/eventFileName below, so there is exactly one
 * filename/body construction in the codebase.
 */
'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

/**
 * Resolve the events directory for a project base directory.
 * @param {string} [baseDir] - Project root (default: process.cwd()).
 * @returns {string} `<baseDir>/.agile_system/events`
 */
function resolveEventsDir(baseDir) {
  return path.join(baseDir || process.cwd(), '.agile_system', 'events');
}

/** Filesystem-safe timestamp: ':' and '.' -> '-' (trailing 'Z' kept). */
function sanitizeTimestamp(timestamp) {
  return String(timestamp).replace(/[:.]/g, '-');
}

/** Full UUID event id (crypto.randomUUID, UUID-shaped fallback). */
function generateEventId() {
  if (typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  const hex = crypto.randomBytes(16).toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

/** Contract file name: `<sanitizedISO>-<EVENTTYPE>-<id8>.json`. */
function eventFileName(timestamp, eventType, eventId) {
  return `${sanitizeTimestamp(timestamp)}-${eventType}-${String(eventId).slice(0, 8)}.json`;
}

/**
 * Build the ledger event object + contract file name.
 * options.timestamp / options.eventId exist for deterministic replay and
 * tests (collision injection); production callers leave them unset.
 */
function buildEvent(eventType, agentId, payload, options) {
  const opts = options || {};
  const timestamp = opts.timestamp || new Date().toISOString();
  const eventId = opts.eventId || generateEventId();
  const event = { eventId, eventType, timestamp, agentId, payload };
  return { event, fileName: eventFileName(timestamp, eventType, eventId) };
}

function eventsDirFromOptions(options) {
  if (options && options.eventsDir) return options.eventsDir;
  return resolveEventsDir(options && options.baseDir);
}

/**
 * Synchronous append (github-project-sync adapter path).
 * @param {object} [options] - {baseDir|eventsDir, timestamp?, eventId?}
 * @returns {object} The created event. Throws EEXIST on collision.
 */
function appendEventSync(eventType, agentId, payload, options) {
  const dir = eventsDirFromOptions(options);
  fs.mkdirSync(dir, { recursive: true });
  const { event, fileName } = buildEvent(eventType, agentId, payload, options);
  fs.writeFileSync(path.join(dir, fileName), JSON.stringify(event, null, 2), { flag: 'wx' });
  return event;
}

/** Async append (event-store / ceremony audit path). Throws EEXIST on collision. */
async function appendEvent(eventType, agentId, payload, options) {
  const dir = eventsDirFromOptions(options);
  await fs.promises.mkdir(dir, { recursive: true });
  const { event, fileName } = buildEvent(eventType, agentId, payload, options);
  await fs.promises.writeFile(path.join(dir, fileName), JSON.stringify(event, null, 2), { flag: 'wx' });
  return event;
}

/** Sync variant of the legacy sync-adapter append (agentId fixed). */
function appendTaskStatusEventSync(baseDir, taskId, from, to) {
  return appendEventSync('TASK_STATUS_UPDATED', 'github-project-sync', { taskId, from, to }, { baseDir });
}

/**
 * Read every parseable .json event in an events directory, sorted by
 * file name (chronological). Missing dir -> []; corrupt files and
 * non-.json entries are skipped (never fatal). Estimation-CLI semantics.
 */
function loadEvents(eventsDir) {
  let files = [];
  try { files = fs.readdirSync(eventsDir).sort(); } catch { return []; }
  const out = [];
  for (const f of files) {
    if (!f.endsWith('.json')) continue;
    try { out.push(JSON.parse(fs.readFileSync(path.join(eventsDir, f), 'utf8'))); } catch { /* skip corrupt */ }
  }
  return out;
}

/**
 * Last recorded `to` per taskId from TASK_STATUS_UPDATED events
 * (sync-adapter idempotency ledger; re-emitting the last `to` is a no-op).
 */
function loadStatusLedger(baseDir) {
  const ledger = {};
  for (const e of loadEvents(resolveEventsDir(baseDir))) {
    if (e && e.eventType === 'TASK_STATUS_UPDATED' && e.payload && e.payload.taskId) {
      ledger[e.payload.taskId] = e.payload.to;
    }
  }
  return ledger;
}

/** Ensure the events directory exists (async, legacy event-store semantics). */
async function ensureEventsDir(baseDir) {
  const dir = resolveEventsDir(baseDir);
  await fs.promises.mkdir(dir, { recursive: true });
  return dir;
}

/**
 * Project board state by replaying the ledger chronologically
 * (legacy event-store semantics, kept for its public API):
 * TASK_CREATED pushes payload; TASK_STATUS_UPDATED sets status from
 * payload.to (or legacy payload.newStatus) and previousStatus from
 * payload.from when present. Unknown/corrupt events are skipped.
 * @param {object} [options] - {baseDir}
 * @returns {Promise<{tasks: Array}>}
 */
async function projectBoardState(options) {
  const dir = await ensureEventsDir(options && options.baseDir);
  const state = { tasks: [] };
  for (const event of loadEvents(dir)) {
    if (!event || typeof event !== 'object') continue;
    const payload = event.payload || {};
    switch (event.eventType) {
      case 'TASK_CREATED':
        state.tasks.push({ ...payload });
        break;
      case 'TASK_STATUS_UPDATED': {
        const task = state.tasks.find(t => t.id === payload.taskId);
        if (task) {
          task.status = payload.to !== undefined ? payload.to : payload.newStatus;
          if (payload.from !== undefined) task.previousStatus = payload.from;
        }
        break;
      }
      default:
        break;
    }
  }
  return state;
}

module.exports = {
  resolveEventsDir,
  sanitizeTimestamp,
  generateEventId,
  eventFileName,
  buildEvent,
  appendEventSync,
  appendEvent,
  appendTaskStatusEventSync,
  loadEvents,
  loadStatusLedger,
  ensureEventsDir,
  projectBoardState
};
