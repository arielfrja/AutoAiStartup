# TASK-P1-02 — Tarjan DAG Cycle Detection Validator

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P1-02
- **Priority:** HIGH (P1 — State & Branch Integration)
- **Status:** OPEN (READY 2026-08-09)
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