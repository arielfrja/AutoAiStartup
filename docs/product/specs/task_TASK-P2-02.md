# TASK-P2-02 — Multi-Tier Cognitive Escalation Router

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P2-02
- **Priority:** MEDIUM (P2 — Cognitive Optimization)
- **Status:** OPEN (READY 2026-08-09)
- **Assignee:** tech-lead-agent (owner) / dev-agent (implementer)
- **Domain:** cognitive optimization (Tech Lead)

## Objective
Route every task to the right cognitive tier for its role, and escalate
responsibility automatically when a model starts failing — ending at the Human
Decision Gate instead of looping forever.

## Design Pattern (intent — adapt to environment)
Role-Based Baseline + Failure-Triggered Escalation.

## Behavioral Rules
1. Maps roles to baseline tiers (`sm-agent` -> WEAK, `dev-agent` -> MEDIUM,
   `tech-lead` -> STRONG, `ceo-agent` -> VERY_STRONG).
2. On 2 consecutive failures: escalates the task to the `STRONG` tier.
3. On 4 consecutive failures: escalates the task to the `VERY_STRONG` tier.
4. On 5 consecutive failures: triggers Human Decision Gate 4 (Emergency
   Deadlock).

## Deliverable
`src/engine/escalation-router.js` plus unit tests covering baselines and
thresholds.

## Acceptance Criteria (must pass)
- `src/engine/escalation-router.js` exists.
- Unit tests verify role baselines and failure escalation thresholds.