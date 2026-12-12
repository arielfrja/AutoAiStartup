/**
 * src/engine/escalation-router.js
 *
 * Multi-Tier Cognitive Escalation Router
 *
 * Advisory tier tagging (CEO ruling TASK-C7-42/R-9, 2026-12-12):
 * resolves an escalation-severity tier label from agent role +
 * consecutive failure count. Tier labels are consumed by ceremony-run
 * for retry / halt / log decisions (monotone escalation since
 * TASK-C7-35; Gate-4 subsystem halt since TASK-C7-38) — they are
 * explicitly NOT bound to runner/provider model selection. Model
 * choice is ops config, not escalation policy (provider routes are
 * fragile: TASK-C7-16 free route renamed under us, dead --pure flag).
 *
 * Design Pattern: Role-Based + Failure-Escalation Tagging
 * - Prevents epistemic retry loops by escalating the tier tag (and,
 *   at >=5 failures, halting via gate4Halt / Human Decision Gate 4)
 * - Saves tokens indirectly: the tag gates retries instead of
 *   blindly re-invoking at the same severity
 *
 * Zero external dependencies — pure JavaScript.
 */

/**
 * Model tier definitions.
 * These are abstract advisory labels — escalation severity tags.
 * No runner/provider model selection reads them (CEO ruling
 * TASK-C7-42/R-9, 2026-12-12): model choice is ops config,
 * independent of escalation policy. Consumers (ceremony-run's
 * invoke_agent retry loop) use the resolved tag + gate4Halt for
 * log/retry/halt decisions only.
 *
 * @enum {string}
 */
const MODEL_TIERS = {
    /** Fast, low-cost — for simple tasks, ceremony orchestration, logging */
    WEAK: 'tier-weak-model',
    /** Standard — for implementation, testing, documentation */
    MEDIUM: 'tier-medium-model',
    /** Strong — for architecture, code review, complex reasoning */
    STRONG: 'tier-strong-model',
    /** Very strong — for executive strategy, security analysis, high-risk decisions */
    VERY_STRONG: 'tier-very-strong-model'
};

/**
 * Default role-to-tier mapping.
 * Maps agent roles to their baseline tier tag.
 *
 * @type {Object<string, string>}
 */
const ROLE_TIER_MAP = {
    // Layer 1: Executive — highest tier for strategic thinking
    'ceo-agent': MODEL_TIERS.VERY_STRONG,
    'cmo-agent': MODEL_TIERS.STRONG,
    'cs-agent': MODEL_TIERS.WEAK,

    // Layer 2: R&D — high tier for research
    'chief-scientist-agent': MODEL_TIERS.VERY_STRONG,
    'research-scientist-agent': MODEL_TIERS.STRONG,

    // Layer 3: Product & Architecture
    'po-agent': MODEL_TIERS.MEDIUM,
    'ux-agent': MODEL_TIERS.MEDIUM,
    'tech-lead-agent': MODEL_TIERS.STRONG,

    // Layer 4: Delivery (sm-agent = Delivery Orchestrator, WEAK tier by design)
    'sm-agent': MODEL_TIERS.WEAK,
    'dev-agent': MODEL_TIERS.MEDIUM,
    'qa-agent': MODEL_TIERS.MEDIUM,
    'devops-agent': MODEL_TIERS.MEDIUM,

    // Layer 5: Fleet & Security — security analysis needs the top tier;
    // AgentOps fleet reasoning is strong-tier. (Gauntlet loop = AgentOps-owned
    // function invoked by SM; there is no critic seat to tier.)
    'security-agent': MODEL_TIERS.VERY_STRONG,
    'agentops-agent': MODEL_TIERS.STRONG
};

/**
 * Tier ordering for monotonic escalation (TASK-C7-35): weakest → strongest,
 * in MODEL_TIERS definition order above. The resolved tier is always
 * max(baseline, threshold-tier) under this ordering, so repeated failures
 * can never downgrade a role whose baseline is already higher (e.g. a
 * VERY_STRONG-baseline ceo-agent stays VERY_STRONG at the STRONG threshold).
 */
const TIER_ORDER = [
    MODEL_TIERS.WEAK,
    MODEL_TIERS.MEDIUM,
    MODEL_TIERS.STRONG,
    MODEL_TIERS.VERY_STRONG
];

/**
 * Return whichever of two tier labels is higher under TIER_ORDER.
 * Unknown labels rank below WEAK (defensive; callers pass known tiers).
 */
function higherTier(a, b) {
    const rank = (tier) => Math.max(TIER_ORDER.indexOf(tier), 0);
    return rank(a) >= rank(b) ? a : b;
}

/**
 * Escalation thresholds:
 *   - failureCount >= ESCALATE_TO_STRONG: Escalate from WEAK/MEDIUM to STRONG
 *   - failureCount >= ESCALATE_TO_VERY_STRONG: Escalate from STRONG to VERY_STRONG
 *   - failureCount >= MAX_RETRIES_BEFORE_HUMAN: Trigger Human Decision Gate 4
 * Threshold tiers are floors, never ceilings: the result is
 * max(role baseline, threshold tier) — monotonic in failureCount.
 */
const ESCALATE_TO_STRONG = 2;
const ESCALATE_TO_VERY_STRONG = 4;
const MAX_RETRIES_BEFORE_HUMAN = 5;

/**
 * Resolve the appropriate advisory tier tag for a given task.
 *
 * @param {string} agentRole - The agent role ID (e.g., 'dev-agent')
 * @param {number} [failureCount=0] - Number of consecutive failures
 * @returns {string} The resolved tier tag constant
 */
function resolveModelTier(agentRole, failureCount = 0) {
    // Role baseline — the floor the result may never drop below.
    const baseline = ROLE_TIER_MAP[agentRole] || MODEL_TIERS.WEAK;

    // Emergency deadlock — human escalation gate
    if (failureCount >= MAX_RETRIES_BEFORE_HUMAN) {
        console.warn(
            `[EscalationRouter] Task failed ${failureCount} times. ` +
            `Triggering Human Decision Gate 4 (Emergency Deadlock).`
        );
        return higherTier(baseline, MODEL_TIERS.VERY_STRONG);
    }

    // Escalate on repeated failure (monotone: max(baseline, threshold tier))
    if (failureCount >= ESCALATE_TO_VERY_STRONG) {
        console.warn(
            `[EscalationRouter] Task failed ${failureCount} times. ` +
            `Escalating to VERY_STRONG model tier.`
        );
        return higherTier(baseline, MODEL_TIERS.VERY_STRONG);
    }

    if (failureCount >= ESCALATE_TO_STRONG) {
        console.warn(
            `[EscalationRouter] Task failed ${failureCount} times. ` +
            `Escalating to STRONG model tier.`
        );
        return higherTier(baseline, MODEL_TIERS.STRONG);
    }

    // Default: role-based mapping
    return baseline;
}

/**
 * Get the escalation path for logging/telemetry.
 *
 * @param {string} agentRole - Agent role ID
 * @param {number} failureCount - Current failure count
 * @returns {string} Human-readable escalation description
 */
function getEscalationPath(agentRole, failureCount = 0) {
    const resolved = resolveModelTier(agentRole, failureCount);
    return `${agentRole} (failures=${failureCount}) → ${resolved}`;
}

/**
 * Gate-4 halt decision (TASK-C7-38, CEO Cycle-10 subsystem-halt ruling;
 * audit R-5 in docs/strategy/p1-p2-completeness-audit-2026-12-12.md).
 *
 * Pure function, no I/O and no logging: the caller (ceremony-run.sh
 * invoke_agent retry loop) acts on the decision — at halt it stops
 * retrying that invocation (subsystem halt), appends a Gate-4 entry to
 * docs/strategy/user_intervention_needed.md, and the ceremony continues
 * with other agents. Halt iff consecutive failures reach
 * MAX_RETRIES_BEFORE_HUMAN (5). The threshold is role-independent: it
 * applies to known roles, unknown roles, and every baseline tier alike
 * (the Gate-4 branch in resolveModelTier likewise fires regardless of
 * role — it is checked before any role-specific tiering).
 *
 * Adding this decision does not change resolveModelTier behavior: the
 * tier resolution (incl. the TASK-C7-35 monotonic max(baseline,
 * threshold) rule and the Gate-4 console.warn) is byte-compatible for
 * existing consumers/tests.
 *
 * @param {string} agentRole - Agent role ID (echoed back; not tiered here)
 * @param {number} [failureCount=0] - Number of consecutive failures
 * @returns {{halt: boolean, threshold: number, agentRole: *, failures: number}}
 */
function gate4Halt(agentRole, failureCount = 0) {
    const failures = Number(failureCount) || 0;
    return {
        halt: failures >= MAX_RETRIES_BEFORE_HUMAN,
        threshold: MAX_RETRIES_BEFORE_HUMAN,
        agentRole: agentRole == null ? null : agentRole,
        failures,
    };
}

module.exports = {
    MODEL_TIERS,
    ROLE_TIER_MAP,
    resolveModelTier,
    getEscalationPath,
    gate4Halt,
    MAX_RETRIES_BEFORE_HUMAN,
};