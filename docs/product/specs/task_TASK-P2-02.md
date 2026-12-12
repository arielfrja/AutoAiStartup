# TASK-P2-02 — Multi-Tier Cognitive Escalation Router

> **Status refresh 2026-12-12 (TASK-C7-42, audit R-9 CEO ruling): DONE — advisory tier tagging**
> Implemented in base PR #32, extended to roster-14 tiers (audit §7: R1 baselines, R3 >=4 VERY_STRONG, R5 AC+tests IMPLEMENTED; shipped role id is `tech-lead-agent`, superseding the spec's `tech-lead` prose). Post-audit closures: R2 downgrade bug fixed by R-4 = C7-35 (#112) - `resolveModelTier` is now monotone `max(baseline, threshold tier)` with high-baseline (ceo/security) tests; R4 Gate-4 warn-only fixed by R-5 = C7-38 (#126) - `gate4Halt` decision consumed by ceremony-run invoke_agent: subsystem halt + Gate-4 entry in `docs/strategy/user_intervention_needed.md`, ceremony continues. Residual R6 = R-9 = TASK-C7-42 CLOSED 2026-12-12 by binding CEO ruling: AMEND to advisory tagging — tiers are NOT bound to runner model selection (see ruling note under Objective). O4 KR3 remains PENDING at the 2026-12-12 CEO ruling; closure is the CEO's call after TASK-C7-42 lands.
> Source: `docs/strategy/p1-p2-completeness-audit-2026-12-12.md` (TASK-C7-26 audit; verdicts per rule there). O4 KR ruling 2026-12-12: KR1 COMPLETE, KR2/KR3 PENDING (CEO closes after residual tasks land).


- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P2-02
- **Priority:** MEDIUM (P2 — Cognitive Optimization)
- **Status:** DONE (advisory ruling 2026-12-12, TASK-C7-42; R-9 residual closed by Objective amendment)
- **Assignee:** tech-lead-agent (owner) / dev-agent (implementer)
- **Domain:** cognitive optimization (Tech Lead)

## Objective
Tag every task with the appropriate advisory cognitive tier for its role, and
escalate that tier tag automatically as consecutive failures accumulate —
ending at Human Decision Gate 4 (subsystem halt) instead of looping forever.
Tier labels are advisory escalation-severity tags consumed by ceremony-run
for retry/halt/log decisions; they do NOT select a runner/provider model
(model choice is ops config, not escalation policy).

> **CEO ruling 2026-12-12 (TASK-C7-42 / R-9, binding): AMEND to advisory
> tagging — do NOT bind tiers to runner model selection.** Rationale: tier
> labels already drive real behavior (monotone escalation, TASK-C7-35;
> Gate-4 halt, TASK-C7-38); binding to provider model routes is fragile
> (TASK-C7-16: free route renamed under us, dead `--pure` flag) and routes
> are ops config, not escalation policy. This supersedes the prior Objective
> wording (route every task to the right cognitive tier / escalate
> responsibility when a model starts failing). The Acceptance Criteria below
> never required model binding (they assert tier labels only), so no AC
> conflict arises; an explicit advisory AC line pins the contract.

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
- Advisory contract: tier labels are severity tags for retry/halt/log decisions and MUST NOT be presented as binding runner model selection (no consumer maps tiers to provider models).