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
 *  5. CRITIC_LOOP routing (TASK-C7-19): the Gauntlet loop is an AgentOps-owned
 *     function invoked by SM, not a seat — `*_CRITIC_LOOP` workflow states
 *     route to `agentops-agent` (STRONG), no critic role is tiered, and
 *     `workflows.json` recognizes both critic-loop states.
 *
 * Exit code 0 = pass, 1 = fail. Prints VERIFIED_PASS on success.
 */
const fs = require('fs');
const path = require('path');
const { MODEL_TIERS, ROLE_TIER_MAP, resolveModelTier } = require('../../src/engine/escalation-router.js');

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

  // --- 5. CRITIC_LOOP routing (TASK-C7-19) ---
  // Router input is a role, not a workflow state: nothing drops a state.
  // The Gauntlet function owner is agentops-agent; there is no critic seat.
  assert(resolveModelTier('agentops-agent', 0) === MODEL_TIERS.STRONG,
    'Gauntlet function owner (agentops-agent) must route at STRONG');
  assert(!('critic-agent' in ROLE_TIER_MAP),
    'there must be no tiered critic seat — Gauntlet is a function, not a role');
  const wfCandidates = [
    path.join(__dirname, '..', '..', 'templates', 'workflows.json'),
    path.join(__dirname, '..', '..', '.agile_system', 'workflows.json'),
  ];
  const wfPath = wfCandidates.find((p) => fs.existsSync(p));
  assert(wfPath, 'workflows.json not found in templates/ or .agile_system/');
  const wf = JSON.parse(fs.readFileSync(wfPath, 'utf8'));
  const devCritic = wf.states && wf.states.DEV_CRITIC_LOOP;
  const qaCritic = wf.states && wf.states.QA_CRITIC_LOOP;
  assert(devCritic && qaCritic, 'workflows.json must recognize DEV_CRITIC_LOOP and QA_CRITIC_LOOP states');
  assert(devCritic.on_enter === 'agentops-agent', 'DEV_CRITIC_LOOP on_enter must be the Gauntlet function owner (agentops-agent)');
  assert(qaCritic.on_enter === 'agentops-agent', 'QA_CRITIC_LOOP on_enter must be the Gauntlet function owner (agentops-agent)');
  assert(devCritic.transitions.includes('CODE_REVIEW') && devCritic.transitions.includes('DEV_EXECUTION'),
    'DEV_CRITIC_LOOP must transition PASS->CODE_REVIEW and GAP->DEV_EXECUTION');
  assert(qaCritic.transitions.includes('PRODUCT_ACCEPTANCE') && qaCritic.transitions.includes('QA_AUTOMATION'),
    'QA_CRITIC_LOOP must transition PASS->PRODUCT_ACCEPTANCE and GAP->QA_AUTOMATION');
  assert(wf.states.DEV_EXECUTION.transitions.includes('DEV_CRITIC_LOOP'),
    'DEV_EXECUTION must be able to enter DEV_CRITIC_LOOP');
  assert(wf.states.QA_AUTOMATION.transitions.includes('QA_CRITIC_LOOP'),
    'QA_AUTOMATION must be able to enter QA_CRITIC_LOOP');
  console.log('[5] CRITIC_LOOP routing: agentops-agent function owner (STRONG, no critic seat); DEV/QA_CRITIC_LOOP recognized ✓');

  console.log('\nVERIFIED_PASS');
  process.exit(0);
} catch (err) {
  console.error(`\nFAIL: ${err.message}`);
  process.exit(1);
} finally {
  console.warn = origWarn;
}
