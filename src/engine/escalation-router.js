/**
 * src/engine/escalation-router.js
 *
 * Multi-Tier Cognitive Escalation Router
 *
 * Dynamically routes tasks to appropriate model tiers based on:
 * - Agent role complexity requirements
 * - Consecutive failure count (escalation on repeated failure)
 *
 * Design Pattern: Role-Based + Failure-Escalation Routing
 * - Prevents epistemic retry loops by escalating to stronger models
 * - Saves tokens by using weak models for simple tasks
 *
 * Zero external dependencies — pure JavaScript.
 */

/**
 * Model tier definitions.
 * These are abstract labels — the actual model resolution happens
 * at the system runner level based on available models.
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
 * Maps agent roles to their baseline model tier.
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
 * Escalation thresholds:
 *   - failureCount >= ESCALATE_TO_STRONG: Escalate from WEAK/MEDIUM to STRONG
 *   - failureCount >= ESCALATE_TO_VERY_STRONG: Escalate from STRONG to VERY_STRONG
 *   - failureCount >= MAX_RETRIES_BEFORE_HUMAN: Trigger Human Decision Gate 4
 */
const ESCALATE_TO_STRONG = 2;
const ESCALATE_TO_VERY_STRONG = 4;
const MAX_RETRIES_BEFORE_HUMAN = 5;

/**
 * Resolve the appropriate model tier for a given task.
 *
 * @param {string} agentRole - The agent role ID (e.g., 'dev-agent')
 * @param {number} [failureCount=0] - Number of consecutive failures
 * @returns {string} The resolved model tier constant
 */
function resolveModelTier(agentRole, failureCount = 0) {
    // Emergency deadlock — human escalation gate
    if (failureCount >= MAX_RETRIES_BEFORE_HUMAN) {
        console.warn(
            `[EscalationRouter] Task failed ${failureCount} times. ` +
            `Triggering Human Decision Gate 4 (Emergency Deadlock).`
        );
        return MODEL_TIERS.VERY_STRONG;
    }
    
    // Escalate on repeated failure
    if (failureCount >= ESCALATE_TO_VERY_STRONG) {
        console.warn(
            `[EscalationRouter] Task failed ${failureCount} times. ` +
            `Escalating to VERY_STRONG model tier.`
        );
        return MODEL_TIERS.VERY_STRONG;
    }
    
    if (failureCount >= ESCALATE_TO_STRONG) {
        console.warn(
            `[EscalationRouter] Task failed ${failureCount} times. ` +
            `Escalating to STRONG model tier.`
        );
        return MODEL_TIERS.STRONG;
    }
    
    // Default: role-based mapping
    return ROLE_TIER_MAP[agentRole] || MODEL_TIERS.WEAK;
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

module.exports = { MODEL_TIERS, ROLE_TIER_MAP, resolveModelTier, getEscalationPath };