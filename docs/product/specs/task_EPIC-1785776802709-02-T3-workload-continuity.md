# EPIC-1785776802709-02-T3 — Sprint Workload Continuity

- **Board task:** `EPIC-1785776802709-02-T3` · **Assignee:** sm-agent · **Priority:** high
- **Parent epic:** `EPIC-1785776802709-02` (estimation accuracy + parallel execution).
- **Delivery:** first live use of the T4 merge orchestrator (this PR is opened/merged by it).

## Problem

At every sprint_cycle, every agent role should have enough queued work to stay busy
until the next sprint_cycle. Today nothing measures per-role queue depth: roles starve
silently while others overload, and the sprint ceremony fills queues by feel.

## Design

**Source of truth:** the board mirror (`.agile_system/board.json`, kept in parity with
GitHub Project #1 by the sync adapter — specs §12.3). SSOT
(`.agile_system/github-project.json`) supplies the catalog identity line; `schedule.json`
supplies `active_agents` (subset-aware evaluation) and the sprint cadence horizon.

**State groups** (from board states in use):

| Group | States | Meaning |
|---|---|---|
| `ready` | `SPRINT_BACKLOG_REFINEMENT` | groomed, can start now |
| `active` | `IN_PROGRESS`, `DEV_EXECUTION` | currently being worked |
| `upstream` | `ROADMAP_BUILDING` | epic-level, not yet sprint-ready (continuity reserve) |
| (closed) | `CLOSED` | terminal — excluded from queue depth |

**Rules:**

- **STARVED**: `ready + active == 0` for an evaluated role → warn. Remediation order
  (SM duty, specs §2.15/§6.2): pull ready tasks from `ROADMAP_BUILDING` epics → break
  epics into sprint-ready tasks (PO assist) → mine `docs/feedback/inbox` + `insights.md`.
- **OVERLOADED**: `active > maxActive` (default 3, `--max-active N`) → warn.
- **Horizon:** next sprint_cycle per `schedule.json` cadence (6–12 h window; printed
  as the continuity horizon — queue depth is judged against "work until next sprint").
- **Evaluated roles:** `schedule.json` `active_agents` when non-empty (instance subset),
  else the full catalog (SSOT `identity.agent_apps` keys). `--all-catalog` overrides.
- **Exit codes:** default warn-only `0` (starved roles are a measurement, ceremony must
  not fail on them — same warn-only doctrine as the estimation hook); `--strict` exits
  `2` when any evaluated role is starved. Missing/invalid board or SSOT → exit `2`.

**Owner:** SM (delivery) computes and fills at sprint_cycle; AgentOps watches starvation
trend via the same command (specs wiring only — this PR adds the CLI + a guarded
ceremony-run call + SM duty lines; no specs §2/§5 changes).

**Output:** deterministic sorted table (agent, ready, active, upstream, verdict) or
`--json` `{generated_from, horizon, roles[], starved[], overloaded[]}`.

## Acceptance evidence

Fixture tests (`scripts/test/workload-continuity-test.js`): starved detection,
active-subset filtering vs `--all-catalog`, overload threshold (default + custom),
JSON shape, deterministic ordering, missing-board exit 2, strict exit codes.
Live dry-run on instance #0 is reported in the delivery PR/return (expected: most
roles starved today — that *is* the continuity problem statement).
