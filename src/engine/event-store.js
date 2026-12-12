/**
 * Append-Only Event Sourcing Engine
 *
 * Eliminates Semantic Drift by storing state as an immutable sequence of
 * historical events rather than overwriting flat JSON files.
 *
 * Design Pattern: Event Sourcing & Dynamic Projection
 * - Events are written with exclusive creation flags ('wx') for immutability
 * - State is projected by replaying all events in chronological order
 * - Zero external dependencies (Node.js built-in modules only)
 *
 * TASK-C7-40: the canonical ledger implementation now lives in
 * scripts/lib/event-ledger.js (UUID8 contract documented there and in
 * specs.md §3.5). This module delegates to it when resolvable
 * (`../../scripts/lib/event-ledger.js` relative to this file — true in
 * the canonical repo and in check-updates targets that received the
 * scripts/lib propagation), keeping the legacy public API
 * (appendEvent / projectBoardState / resolveEventsDir) unchanged.
 * When unresolvable (standalone copy of just this file, e.g. a minimal
 * project carrying only src/engine/event-store.js), the inline fallback
 * below implements the identical contract — it exists only for that
 * layout; wholesale layouts always execute the shared module.
 *
 * @module event-store
 */

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

let ledger = null;
try { ledger = require(path.join(__dirname, '..', '..', 'scripts', 'lib', 'event-ledger.js')); } catch { ledger = null; }

// --- Fallback implementation (standalone-copy layout only; identical
// --- UUID8 contract: sanitized-ISO + EVENTTYPE + id8 filename, body
// --- {eventId,eventType,timestamp,agentId,payload}, 'wx' create) -----
function fallbackResolveEventsDir(baseDir) {
  return path.join(baseDir || process.cwd(), '.agile_system', 'events');
}

async function fallbackEnsureEventsDir(baseDir) {
  const dir = fallbackResolveEventsDir(baseDir);
  await fs.promises.mkdir(dir, { recursive: true });
  return dir;
}

function fallbackGenerateEventId() {
  if (typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  const hex = crypto.randomBytes(16).toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

async function fallbackAppendEvent(eventType, agentId, payload, options) {
  const eventsDir = await fallbackEnsureEventsDir(options && options.baseDir);
  const timestamp = new Date().toISOString();
  const eventId = fallbackGenerateEventId();
  const safeTimestamp = timestamp.replace(/[:.]/g, '-');
  const fileName = `${safeTimestamp}-${eventType}-${eventId.slice(0, 8)}.json`;
  const event = { eventId, eventType, timestamp, agentId, payload };
  await fs.promises.writeFile(path.join(eventsDir, fileName), JSON.stringify(event, null, 2), { flag: 'wx' });
  return event;
}

async function fallbackProjectBoardState(options) {
  const eventsDir = await fallbackEnsureEventsDir(options && options.baseDir);
  const files = (await fs.promises.readdir(eventsDir))
    .filter(f => f.endsWith('.json'))
    .sort();
  const state = { tasks: [] };
  for (const file of files) {
    const filePath = path.join(eventsDir, file);
    const raw = await fs.promises.readFile(filePath, 'utf-8');
    let event;
    try {
      event = JSON.parse(raw);
    } catch {
      continue;
    }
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

// --- Public API: delegate to the shared ledger when resolvable --------
const appendEvent = ledger ? ledger.appendEvent : fallbackAppendEvent;
const projectBoardState = ledger ? ledger.projectBoardState : fallbackProjectBoardState;
const resolveEventsDir = ledger ? ledger.resolveEventsDir : fallbackResolveEventsDir;

// ---------------------------------------------------------------------------
// CLI entry: node src/engine/event-store.js [--project <root>]
// Replays the event log for <root> (default: cwd) and prints the projected
// board state as JSON. Zero side effects — read-only projection.
// ---------------------------------------------------------------------------
function mainCli(argv) {
  const args = argv.slice(2);
  let baseDir = null;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--project') {
      baseDir = args[i + 1];
      i++;
    } else if (args[i].startsWith('--project=')) {
      baseDir = args[i].slice('--project='.length);
    } else if (args[i] === '--help' || args[i] === '-h') {
      console.log('Usage: node src/engine/event-store.js [--project <root>]');
      console.log('  Replays immutable events from <root>/.agile_system/events and prints');
      console.log('  the projected board state as JSON (TASK_CREATED / TASK_STATUS_UPDATED).');
      process.exit(0);
    }
  }
  if (baseDir) baseDir = path.resolve(baseDir);
  projectBoardState({ baseDir })
    .then(state => {
      console.log(JSON.stringify(state, null, 2));
    })
    .catch(err => {
      console.error(`[event-store] projection failed: ${err.message}`);
      process.exit(1);
    });
}

module.exports = { appendEvent, projectBoardState, resolveEventsDir, _ledger: ledger };

// CLI only when invoked directly (require() stays side-effect free for tests).
if (require.main === module) {
  mainCli(process.argv);
}
