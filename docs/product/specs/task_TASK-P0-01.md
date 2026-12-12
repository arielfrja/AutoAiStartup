# TASK-P0-01 — Atomic File I/O & Mutex Locking

> **Status refresh 2026-12-12 (TASK-C7-41, audit R-8): DONE**
> Implemented in base PR #32 and hardened/wired by C7-11 (#78: atomic fsync + control-tower + sync adapter). Audit §8: tmp+fsync+rename, dir-fsync best-effort, lock 5x200ms backoff (`src/utils/atomic-io.js`); `atomic-io-test.js` + `control-tower-atomic-test.js` re-run PASS by the C7-26 auditor. This is part of O4 KR1 (Phase 0), ruled COMPLETE by the CEO on 2026-12-12. No residuals open.
> Source: `docs/strategy/p1-p2-completeness-audit-2026-12-12.md` (TASK-C7-26 audit; verdicts per rule there). O4 KR ruling 2026-12-12: KR1 COMPLETE, KR2/KR3 PENDING (CEO closes after residual tasks land).


- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P0-01
- **Priority:** HIGH (P0 — Immediate Stabilization)
- **Status:** DONE (refreshed 2026-12-12, TASK-C7-41)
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