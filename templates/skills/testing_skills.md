# Testing Skills

## Unit Tests (tests/unit/)
- Framework: project default (Jest / Vitest / Pytest)
- Naming: `<module>.test.<ext>` next to or mirroring `src/`
- Coverage gate: >= 80% for modules in active sprint
- Run: `npm test -- --selectProjects unit` (or equivalent)
- TDD: Red -> Green -> Refactor in DEV_EXECUTION state

## E2E Tests (tests/e2e/)
- Framework: Playwright
- Naming: `<flow>.spec.ts`
- Run on STAGING_DEPLOYMENT: `npx playwright test`
- Must satisfy the story's Given-When-Then acceptance criteria verbatim

## Sandbox Benchmarks (experiments/evaluations/)
- Logs only (NOT tests) — produced by the Research Scientist (Research Engineer) during RESEARCH_FEASIBILITY_SPIKE
- Capture: latency p50/p95/p99, accuracy / F1, RAM, compute cost
- Format: `experiments/evaluations/<spike_id>_run_<n>.json`
- Summarize in `docs/research/benchmarks/latest.md`

## Status Rules
- pass / fail / flaky — flaky counts as fail; investigate before CI passes

## Clone-CI Standing Gate
- QA duty (TASK-C7-24): QA runs `scripts/clone-ci-gate.sh` (fresh-clone full `scripts/test/` suite, depth-1 clone of `origin/main` or `--ref`) before approving framework PRs and at least weekly; a non-zero gate exit blocks sign-off and is filed as QA debt with repro, never silently waived.
