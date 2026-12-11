#!/usr/bin/env node
/**
 * Verification Script: Multi-Tier Cognitive Escalation Router (TASK-P2-02)
 *
 * Tests (acceptance criteria from docs/product/specs/task_TASK-P2-02.md):
 *  1. Role-to-tier baselines: sm-agent->WEAK, dev-agent->MEDIUM,
 *     tech-lead-agent->STRONG, ceo-agent->VERY_STRONG.
 *  2. 2 consecutive failures -> escalate to STRONG.
 *  3. 4 consecutive failures -> escalate to VERY_STRONG.
 *  4. 5 consecutive failures -> Human Decision Gate 4 (Emergency Deadlock) warning.
 *
 * Exit code 0 = pass, 1 = fail. Prints VERIFIED_PASS on success.
 */
const { MODEL_TIERS, resolveModelTier } = require('../../src/engine/escalation-router.js');

function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

// Capture console.warn so the Human Gate 4 trigger is provable, not just printed.
const warnings = [];
const origWarn = console.warn;
console.warn = (...args) => { warnings.push(args.join(' ')); };

try {
  // --- 1. Role baselines per spec ---
  assert(resolveModelTier('sm-agent', 0) === MODEL_TIERS.WEAK, 'sm-agent baseline must be WEAK');
  assert(resolveModelTier('dev-agent', 0) === MODEL_TIERS.MEDIUM, 'dev-agent baseline must be MEDIUM');
  assert(resolveModelTier('tech-lead-agent', 0) === MODEL_TIERS.STRONG, 'tech-lead-agent baseline must be STRONG');
  assert(resolveModelTier('ceo-agent', 0) === MODEL_TIERS.VERY_STRONG, 'ceo-agent baseline must be VERY_STRONG');
  assert(resolveModelTier('security-agent', 0) === MODEL_TIERS.VERY_STRONG, 'security-agent baseline must be VERY_STRONG');
  assert(resolveModelTier('agentops-agent', 0) === MODEL_TIERS.STRONG, 'agentops-agent baseline must be STRONG');
  assert(resolveModelTier('unknown-role', 0) === MODEL_TIERS.WEAK, 'unknown role must default to WEAK');
  console.log('[1] Role baselines: sm=WEAK dev=MEDIUM tech-lead=STRONG ceo/security=VERY_STRONG agentops=STRONG ✓');

  // --- 2. Failure escalation thresholds ---
  assert(resolveModelTier('dev-agent', 2) === MODEL_TIERS.STRONG, 'dev-agent with 2 failures must escalate to STRONG');
  console.log('[2] 2 consecutive failures -> STRONG ✓');

  assert(resolveModelTier('dev-agent', 4) === MODEL_TIERS.VERY_STRONG, 'dev-agent with 4 failures must escalate to VERY_STRONG');
  console.log('[3] 4 consecutive failures -> VERY_STRONG ✓');

  // --- 3. Human Decision Gate 4 at 5 failures (Emergency Deadlock) ---
  const gateResult = resolveModelTier('dev-agent', 5);
  assert(gateResult === MODEL_TIERS.VERY_STRONG, '5-failure path must still resolve to a worst-case tier');
  assert(
    warnings.some(w => /Human Decision Gate 4.*Emergency Deadlock/.test(w)),
    '5 consecutive failures must emit the Human Decision Gate 4 (Emergency Deadlock) warning'
  );
  console.log('[4] 5 consecutive failures -> Human Decision Gate 4 (Emergency Deadlock) ✓');

  console.log('\nVERIFIED_PASS');
  process.exit(0);
} catch (err) {
  console.error(`\nFAIL: ${err.message}`);
  process.exit(1);
} finally {
  console.warn = origWarn;
}