# TASK-P1-03 — Isolated Git Ref Snapshot Checkpointing

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P1-03
- **Priority:** HIGH (P1 — State & Branch Integration)
- **Status:** OPEN (READY 2026-08-09)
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