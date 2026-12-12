# Quality Bars

Per-task quality bar is set by the PO in the story definition (`docs/product/specs/task_<id>.md`). Every task entering DEV_EXECUTION or QA_AUTOMATION must declare one.

## Bar Types
- `test_suite` — passing named unit/integration tests
- `screenshot` — a visual diff against a reference (UI work)
- `benchmark` — latency / throughput / accuracy threshold (R&D and perf work)
- `acceptance_criteria` — Given-When-Then story criteria met verbatim
- `feasibility_report` — VP R&D's Go/No-Go ruling on a spike (R&D tasks)

## Gauntlet Loops (function, not a seat)
The Gauntlet loop is an **AgentOps-owned function invoked by the Delivery Orchestrator (sm-agent)** — there is no critic agent/seat, and builders never invoke one directly.
- DEV_CRITIC_LOOP: Gauntlet function compares code vs the bar. PASS -> CODE_REVIEW. GAP -> back to DEV_EXECUTION with THE single biggest gap.
- QA_CRITIC_LOOP: Gauntlet function compares E2E result vs acceptance criteria. PASS -> PRODUCT_ACCEPTANCE. GAP -> back to QA_AUTOMATION.
- One gap per round. Never skip rounds. Loop until the bar wins (max 10 rounds per task; after 5 -> EMERGENCY_DEADLOCK human gate).
- Every invocation is recorded by AgentOps in `docs/agentops/gauntlet_log.md` (one append-only row: loop-id, PASS/GAP verdict, rounds, findings).
