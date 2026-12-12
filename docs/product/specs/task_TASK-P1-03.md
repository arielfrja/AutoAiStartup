# TASK-P1-03 — Isolated Git Ref Snapshot Checkpointing

> **Status refresh 2026-12-12 (TASK-C7-41, audit R-8): DONE (checkpoint-only ruling)**
> Implemented in base PR #32 (audit §5: R1 plumbing snapshot, R2 HEAD untouched, R3 `.backup` fallback IMPLEMENTED). R4 (ABSENT committed validation at audit time) closed post-audit by R-1 = C7-36 (#113): `scripts/test/git-snapshot-test.js` committed (ref creation, HEAD/branch/log unchanged, both fallback triggers). R5 closed by ruling: checkpoint-only - no `restoreSnapshot` export exists by design, pinned machine-checked by the C7-36 test §[0]; the Objective's 'rollback' wording is superseded by that ruling (a restore feature would need a follow-up spec with restore semantics).
> Source: `docs/strategy/p1-p2-completeness-audit-2026-12-12.md` (TASK-C7-26 audit; verdicts per rule there). O4 KR ruling 2026-12-12: KR1 COMPLETE, KR2/KR3 PENDING (CEO closes after residual tasks land).


- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P1-03
- **Priority:** HIGH (P1 — State & Branch Integration)
- **Status:** DONE (refreshed 2026-12-12, TASK-C7-41; checkpoint-only ruling)
- **Assignee:** devops-agent (owner) / dev-agent (implementer)
- **Domain:** delivery payload (DevOps)

## Objective
Give the company checkpoint/rollback capability without ever moving the active
branch pointer, so every ceremony can be reverted safely.

## Design Pattern (intent — adapt to environment)
Git Plumbing Reference Isolation (`refs/auto-snapshots/`).

## Behavioral Rules
1. `createIsolatedSnapshot(label)`: Stages changes (`git add -A`), writes a tree
   (`git write-tree`), creates a commit object pointing at HEAD as parent
   (`git commit-tree`), and updates reference
   `refs/auto-snapshots/snapshot-<label>-<timestamp>`.
2. Does NOT move the current branch pointer (HEAD remains untouched).
3. Fallback: creates a local timestamped folder in `.backup/` when Git is
   unavailable.

## Deliverable
`src/recovery/git-snapshot.js` plus a headless validation.

## Acceptance Criteria (must pass)
- `src/recovery/git-snapshot.js` exists.
- Snapshot creates a reference under `refs/auto-snapshots/`.
- `git log --oneline` shows the active branch history remains clean.