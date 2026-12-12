# TASK-P1-01 — Append-Only Event Sourcing Engine

> **Status refresh 2026-12-12 (TASK-C7-41, audit R-8): DONE_WITH_RESIDUALS**
> Implemented in base PR #32 (audit §3: R2 projection, R3 file+test, R4 EEXIST-by-`wx` IMPLEMENTED). Residuals still open: (1) R1 filename deviation - UUID truncated to 8 chars in the filename (full UUID in file body), no filename-shape test; (2) R5 projection-as-SOT is OBSOLETE - superseded by specs.md §12.2/§12.3 (GitHub Issues + Projects v2 primary), `projectBoardState` has no production consumer. Open residual task: R-7 = TASK-C7-40 (in flight 2026-12-12) - single shared event-ledger writer/reader and UUID8 filename contract. O4 KR2 remains PENDING at the 2026-12-12 CEO ruling; its closure is the CEO's call after TASK-C7-40 lands.
> Source: `docs/strategy/p1-p2-completeness-audit-2026-12-12.md` (TASK-C7-26 audit; verdicts per rule there). O4 KR ruling 2026-12-12: KR1 COMPLETE, KR2/KR3 PENDING (CEO closes after residual tasks land).


- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P1-01
- **Priority:** HIGH (P1 — State & Branch Integration)
- **Status:** DONE_WITH_RESIDUALS (refreshed 2026-12-12, TASK-C7-41)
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