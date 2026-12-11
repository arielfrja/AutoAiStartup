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
 * @module event-store
 */

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const EVENTS_DIR = path.join(process.cwd(), '.agile_system', 'events');

/**
 * Resolve the events directory for a given project base directory.
 * Backwards-compatible: when no baseDir is supplied, falls back to
 * process.cwd() (the original behavior).
 * @param {string} [baseDir] - Optional project root (e.g. from --project).
 * @returns {string} Absolute events directory path
 */
function resolveEventsDir(baseDir) {
  return path.join(baseDir || process.cwd(), '.agile_system', 'events');
}

/**
 * Ensure the events directory exists (under baseDir or cwd).
 * @param {string} [baseDir] - Optional project root override.
 * @returns {Promise<string>} The events directory path
 */
async function ensureEventsDir(baseDir) {
  const dir = resolveEventsDir(baseDir);
  await fs.promises.mkdir(dir, { recursive: true });
  return dir;
}

/**
 * Generate a safe filename from an ISO timestamp (replace colons/dots with hyphens).
 * @param {string} timestamp - ISO 8601 timestamp
 * @returns {string} Filesystem-safe timestamp string
 */
function sanitizeTimestamp(timestamp) {
  return timestamp.replace(/[:.]/g, '-');
}

/**
 * Generate a unique event ID. Uses crypto.randomUUID() if available,
 * falls back to a random hex string.
 * @returns {string} A unique event identifier
 */
function generateEventId() {
  if (typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  // Fallback for older Node.js versions
  const hex = crypto.randomBytes(16).toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-4${hex.slice(13, 16)}-a${hex.slice(17, 20)}-${hex.slice(20, 32)}`;
}

/**
 * Append an immutable event to the event store.
 *
 * Writes the event to a file named with a chronological timestamp prefix
 * using the exclusive creation flag 'wx' to guarantee that historical
 * events can never be modified or overwritten.
 *
 * @param {string} eventType - The type of event (e.g., 'TASK_CREATED', 'TASK_STATUS_UPDATED')
 * @param {string} agentId - The agent that generated the event
 * @param {object} payload - The event data payload
 * @param {object} [options] - Optional integration options
 * @param {string} [options.baseDir] - Project root; events land in <baseDir>/.agile_system/events
 * @returns {Promise<object>} The created event object
 * @throws {Error} If the event file cannot be written (e.g., EEXIST for duplicates)
 */
async function appendEvent(eventType, agentId, payload, options) {
  const eventsDir = await ensureEventsDir(options && options.baseDir);

  const timestamp = new Date().toISOString();
  const eventId = generateEventId();
  const safeTimestamp = sanitizeTimestamp(timestamp);
  const eventIdShort = eventId.slice(0, 8);

  // Format: YYYY-MM-DDTHH-mm-ss-sss-EVENTTYPE-UUID8.json
  const fileName = `${safeTimestamp}-${eventType}-${eventIdShort}.json`;
  const filePath = path.join(eventsDir, fileName);

  const event = {
    eventId,
    eventType,
    timestamp,
    agentId,
    payload
  };

  // Use 'wx' flag for exclusive creation — fails if file already exists
  await fs.promises.writeFile(filePath, JSON.stringify(event, null, 2), { flag: 'wx' });

  return event;
}

/**
 * Project the current board state by replaying all events in chronological order.
 *
 * Reads all JSON event files, sorts them alphabetically (chronological order),
 * and replays them sequentially onto an empty state object.
 *
 * Supported event types:
 * - TASK_CREATED: Adds a new task from the payload
 * - TASK_STATUS_UPDATED: Updates status of an existing task (payload.to, or legacy payload.newStatus)
 *
 * @param {object} [options] - Optional integration options
 * @param {string} [options.baseDir] - Project root; events read from <baseDir>/.agile_system/events
 * @returns {Promise<object>} The projected state object: { tasks: Array }
 */
async function projectBoardState(options) {
  const eventsDir = await ensureEventsDir(options && options.baseDir);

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
      // Skip malformed event files
      continue;
    }

    switch (event.eventType) {
      case 'TASK_CREATED':
        state.tasks.push({ ...event.payload });
        break;

      case 'TASK_STATUS_UPDATED':
        const task = state.tasks.find(t => t.id === event.payload.taskId);
        if (task) {
          // Runner integration payload: {taskId, from, to}; legacy payload: {taskId, newStatus}
          task.status = event.payload.to !== undefined ? event.payload.to : event.payload.newStatus;
          if (event.payload.from !== undefined) task.previousStatus = event.payload.from;
        }
        break;

      // Additional event types can be handled here in the future
      // case 'OKR_PROGRESS_UPDATED': ...
      default:
        // Unknown event types are silently skipped for forward compatibility
        break;
    }
  }

  return state;
}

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

module.exports = { appendEvent, projectBoardState, resolveEventsDir };

// CLI only when invoked directly (require() stays side-effect free for tests).
if (require.main === module) {
  mainCli(process.argv);
}