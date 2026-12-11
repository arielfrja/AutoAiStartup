# TASK-P2-01 — AST Code Skeletonizer & Context Pruner

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P2-01
- **Priority:** MEDIUM (P2 — Cognitive Optimization)
- **Status:** OPEN (READY 2026-08-09)
- **Assignee:** tech-lead-agent (owner) / dev-agent (implementer)
- **Domain:** cognitive payload (Tech Lead)

## Objective
Cut token cost of code injection into agent context by deriving structural
skeletons that keep every signature while dropping implementation bodies.

## Design Pattern (intent — adapt to environment)
AST Structural Signature Extraction.

## Behavioral Rules
1. `generateCodeSkeleton(sourceCode)`: Extracts function/class declarations,
   imports, exports, and top-level comments while stripping method
   implementation bodies.
2. `estimateTokenSavings(original, skeleton)`: Returns character counts and
   percentage savings.

## Deliverable
`src/util/ast-pruner.js` plus a headless verification that asserts the token
reduction threshold.

## Acceptance Criteria (must pass)
- `src/utils/ast-pruner.js` exists.
- A sample class file processed by `generateCodeSkeleton` achieves >30% token
  reduction while retaining all function signatures.