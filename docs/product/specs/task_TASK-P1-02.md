# TASK-P1-02 — Tarjan DAG Cycle Detection Validator

> **Status refresh 2026-12-12 (TASK-C7-41, audit R-8): DONE (advisory ruling)**
> Implemented in base PR #32 (audit §4: R1 validateTaskDAG, R2 topologicalSort, R3 AC all IMPLEMENTED). R4 consumer-enforcement gap closed post-audit: R-2 = C7-34 (#114) absolutizes `$PROJECT` in ceremony-run (kills the relative-root silent skip); R-3 = C7-37 (#124) implements the CEO/tech-lead ruling - advisory pre-run guard: loud `[DAG_INVALID]` section + structured dispatch plan + DAG_INVALID audit event, skip-affected-only, `topologicalSort` dispatch order (first production consumer), dangling `depends_on` reported by the consumer. Recorded deviation: the literal Objective wording ('never executes cyclic graphs') is superseded by that advisory ruling - ceremonies continue, affected tasks are skipped.
> Source: `docs/strategy/p1-p2-completeness-audit-2026-12-12.md` (TASK-C7-26 audit; verdicts per rule there). O4 KR ruling 2026-12-12: KR1 COMPLETE, KR2/KR3 PENDING (CEO closes after residual tasks land).


- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P1-02
- **Priority:** HIGH (P1 — State & Branch Integration)
- **Status:** DONE (refreshed 2026-12-12, TASK-C7-41)
- **Assignee:** tech-lead-agent (owner) / dev-agent (implementer)
- **Domain:** delivery payload (Tech Lead)

## Objective
Guarantee the FSM DAG engine never executes cyclic dependency graphs by
validating task dependency order before any run.

## Design Pattern (intent — adapt to environment)
DFS Recursion Stack Cycle Detection + Topological Sorting.

## Behavioral Rules
1. `validateTaskDAG(tasks)`: Constructs an adjacency list from each task's
   `depends_on` arrays. Performs DFS tracking `visited` and a live
   `recursionStack`. Throws an explicit error detailing the cycle path if a cycle
   is detected. Returns `true` for a valid DAG.
2. `topologicalSort(tasks)`: Validates the graph, then returns task IDs in valid
   execution order (dependencies first).

## Deliverable
`src/engine/dag-validator.js` plus a headless validation test.

## Acceptance Criteria (must pass)
- `src/engine/dag-validator.js` exists.
- A valid DAG returns `true` and sorts correctly.
- A graph with a cycle (`A->B->C->A`) throws
  `[DAGValidator] Circular dependency detected`.