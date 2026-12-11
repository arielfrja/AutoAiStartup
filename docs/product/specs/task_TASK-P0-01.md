# TASK-P0-01 — Atomic File I/O & Mutex Locking

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P0-01
- **Priority:** HIGH (P0 — Immediate Stabilization)
- **Status:** OPEN (READY 2026-08-09)
- **Assignee:** tech-lead-agent (owner) / dev-agent (implementer)
- **Domain:** delivery payload (Tech Lead)

## Objective
Give the board and other JSON-backed state files corruption-proof writes:
atomic replace via temp+rename, guarded by directory-based mutex locking.

## Design Pattern (intent — adapt to environment)
Write-to-Temp-and-Rename with Directory-Based Mutex Locking.

## Behavioral Rules
1. `readJsonSafe(filePath, fallback)`: Attempts directory lock acquisition
   (`fs.mkdirSync`), reads and parses JSON, releases lock in `finally`. Returns
   `fallback` if file is missing or parse fails.
2. `writeJsonAtomic(filePath, data)`: Acquires directory lock, writes to a temp
   file (`filePath.tmp.<random>`), validates JSON syntax of the written temp file,
   atomically renames temp file to the target path (`fs.renameSync`), releases lock.
3. Lock retry loop: 5 attempts max, exponential backoff starting at 200ms.
4. Zero external npm dependencies — use runtime built-in filesystem modules only.

## Deliverable
`src/utils/atomic-io.js` exporting `readJsonSafe` and `writeJsonAtomic`, plus a
single-command headless test `scripts/test/atomic-io-test.js`.

## Acceptance Criteria (must pass)
- `src/utils/atomic-io.js` exists and exports `readJsonSafe` and `writeJsonAtomic`.
- `scripts/test/atomic-io-test.js` passes with 10 concurrent writers writing to a
  single file without corruption or JSON syntax error.
- Test command exits with status code `0` and prints `✅ [VERIFIED_PASS]`.