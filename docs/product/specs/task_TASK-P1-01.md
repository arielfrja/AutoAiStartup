# TASK-P1-01 — Append-Only Event Sourcing Engine

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P1-01
- **Priority:** HIGH (P1 — State & Branch Integration)
- **Status:** OPEN (READY 2026-08-09)
- **Assignee:** tech-lead-agent (owner) / dev-agent (implementer)
- **Domain:** delivery payload (Tech Lead)

## Objective
Turn board mutations into an immutable, replayable event history so state can be
projected consistently and audited.

## Design Pattern (intent — adapt to environment)
Immutable Event Log + Dynamic Read Projection.

## Behavioral Rules
1. `appendEvent(eventType, agentId, payload)`: Writes an event file to
   `.agile_system/events/` named `YYYY-MM-DDTHH-mm-ss-sss-EVENTTYPE-UUID.json`
   using the exclusive creation flag (`wx`). Overwriting an existing event file
   must throw `EEXIST`.
2. `projectBoardState()`: Reads all `.json` files in the events directory, sorts
   them chronologically by filename, replays events (`TASK_CREATED`,
   `TASK_STATUS_UPDATED`) onto a state object, and returns the projected tasks array.

## Deliverable
`src/engine/event-store.js` plus a single-command headless test
`scripts/test/event-store-test.js`.

## Acceptance Criteria (must pass)
- `src/engine/event-store.js` exists.
- `scripts/test/event-store-test.js` passes and prints `VERIFIED_PASS`.
- Overwriting an existing event file throws an `EEXIST` error.