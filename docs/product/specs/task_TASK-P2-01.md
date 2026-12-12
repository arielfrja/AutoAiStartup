# TASK-P2-01 — AST Code Skeletonizer & Context Pruner

> **Status refresh 2026-12-12 (TASK-C7-41, audit R-8): DONE**
> Implemented in base PR #32 at `src/utils/ast-pruner.js` (audit §6: R2 savings, R3 AC IMPLEMENTED). R1/R5 closed post-audit by R-6 = C7-39 (#122): single-line method bodies now stripped (collapsed to `signature { }`) and the literal AC is machine-checked by test §[6] (sample class fixture, >30% byte reduction + all signatures retained). R4 doc typo fixed in this refresh: Deliverable path corrected from the singular `src/util/` form to `src/utils/ast-pruner.js` (docs-only; no code/import ever used the singular path - grep-verified 2026-12-12). Known accepted limitation (documented in-code, audit §6 R1a): regex/brace-counting skeletonizer, not a Tree-Sitter AST parser. Uptake remains manual-CLI (`scripts/context-skeleton.sh`, audit §6 R1c) by design.
> Source: `docs/strategy/p1-p2-completeness-audit-2026-12-12.md` (TASK-C7-26 audit; verdicts per rule there). O4 KR ruling 2026-12-12: KR1 COMPLETE, KR2/KR3 PENDING (CEO closes after residual tasks land).


- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P2-01
- **Priority:** MEDIUM (P2 — Cognitive Optimization)
- **Status:** DONE (refreshed 2026-12-12, TASK-C7-41)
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
`src/utils/ast-pruner.js` plus a headless verification that asserts the token
reduction threshold.

## Acceptance Criteria (must pass)
- `src/utils/ast-pruner.js` exists.
- A sample class file processed by `generateCodeSkeleton` achieves >30% token
  reduction while retaining all function signatures.