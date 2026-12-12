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
 *  6. Escalation monotonicity (TASK-C7-35, C7-26 audit R-4): the result is
 *     max(baseline, threshold tier) — failures never downgrade a
 *     high-baseline role (pre-fix probe: ceo@2 -> tier-strong-model).
 *  7. Gate-4 halt decision (TASK-C7-38, audit R-5): pure gate4Halt() —
 *     halt iff failures>=5, role-independent (unknown role @5 halts),
 *     threshold=5, no warning emitted by the pure decision; and
 *     resolveModelTier behavior unchanged by the halt addition.
 *
 * Exit code 0 = pass, 1 = fail. Prints VERIFIED_PASS on success.
 */
const fs = require('fs');
const path = require('path');
const { MODEL_TIERS, ROLE_TIER_MAP, resolveModelTier, gate4Halt } = require('../../src/engine/escalation-router.js');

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

  // --- 6. Escalation monotonicity (TASK-C7-35, C7-26 audit R-4) ---
  // Result = max(baseline, threshold tier): failures never downgrade a
  // high-baseline role. (Pre-fix probe: ceo@2 -> tier-strong-model.)
  for (const failures of [0, 2, 3, 5]) {
    assert(resolveModelTier('ceo-agent', failures) === MODEL_TIERS.VERY_STRONG,
      `ceo-agent with ${failures} failures must stay VERY_STRONG (monotone baseline floor)`);
  }
  for (const failures of [2, 3]) {
    assert(resolveModelTier('security-agent', failures) === MODEL_TIERS.VERY_STRONG,
      `security-agent with ${failures} failures must stay VERY_STRONG (monotone baseline floor)`);
  }
  // WEAK baselines still escalate at the STRONG threshold (existing behavior).
  assert(resolveModelTier('sm-agent', 2) === MODEL_TIERS.STRONG,
    'sm-agent (WEAK baseline) with 2 failures must still escalate to STRONG');
  assert(resolveModelTier('cs-agent', 2) === MODEL_TIERS.STRONG,
    'cs-agent (WEAK baseline) with 2 failures must still escalate to STRONG');
  // STRONG baselines never drop below STRONG, and still reach VERY_STRONG at 4.
  for (const failures of [2, 3]) {
    assert(resolveModelTier('tech-lead-agent', failures) === MODEL_TIERS.STRONG,
      `tech-lead-agent (STRONG baseline) with ${failures} failures must stay at least STRONG`);
    assert(resolveModelTier('agentops-agent', failures) === MODEL_TIERS.STRONG,
      `agentops-agent (STRONG baseline) with ${failures} failures must stay at least STRONG`);
  }
  assert(resolveModelTier('tech-lead-agent', 4) === MODEL_TIERS.VERY_STRONG,
    'tech-lead-agent with 4 failures must escalate to VERY_STRONG');
  // Generic invariant: resolved tier is non-decreasing in failureCount for every role.
  const tierRank = [MODEL_TIERS.WEAK, MODEL_TIERS.MEDIUM, MODEL_TIERS.STRONG, MODEL_TIERS.VERY_STRONG];
  for (const role of [...Object.keys(ROLE_TIER_MAP), 'unknown-role']) {
    let prev = -1;
    for (let failures = 0; failures <= 6; failures++) {
      const rank = tierRank.indexOf(resolveModelTier(role, failures));
      assert(rank >= prev, `${role} tier must be non-decreasing in failureCount (decreased at ${failures} failures)`);
      prev = rank;
    }
  }
  console.log('[6] Escalation monotonicity (TASK-C7-35): ceo@0,2,3,5 + security@2,3 stay VERY_STRONG; WEAK still escalates to STRONG@2; STRONG never drops below STRONG; all roles non-decreasing ✓');

  // --- 7. Gate-4 halt decision (TASK-C7-38, audit R-5) ---
  // Pure decision: halt iff failures>=5, role-independent, threshold 5.
  assert(typeof gate4Halt === 'function', 'gate4Halt must be exported');
  for (const role of ['ceo-agent', 'dev-agent', 'sm-agent']) {
    const at4 = gate4Halt(role, 4);
    assert(at4.halt === false && at4.threshold === 5,
      `${role} @4 failures must NOT halt (threshold=5)`);
    const at5 = gate4Halt(role, 5);
    assert(at5.halt === true && at5.threshold === 5 && at5.failures === 5,
      `${role} @5 failures must halt with threshold=5`);
    assert(gate4Halt(role, 0).halt === false, `${role} @0 failures must not halt`);
    assert(gate4Halt(role, 6).halt === true && gate4Halt(role, 7).halt === true,
      `${role} @6/@7 failures must still halt`);
  }
  // Unknown role: threshold is role-independent (Gate-4 branch precedes
  // any role lookup in resolveModelTier), so @5 halts, @4 does not.
  assert(gate4Halt('unknown-role', 5).halt === true, 'unknown role @5 must halt (role-independent threshold)');
  assert(gate4Halt('unknown-role', 4).halt === false, 'unknown role @4 must not halt');
  assert(gate4Halt('unknown-role', 5).threshold === 5, 'unknown role halt threshold must be 5');
  // Purity: the decision itself emits no console.warn (logging/halt side
  // effects belong to the ceremony consumer, not the pure router).
  const warnCountBefore = warnings.length;
  gate4Halt('dev-agent', 5);
  gate4Halt('ceo-agent', 9);
  assert(warnings.length === warnCountBefore, 'gate4Halt must be pure — no console.warn side effect');
  // resolveModelTier unchanged by the halt addition (byte-compatible
  // behavior for existing consumers): same tiers at/around the gate.
  assert(resolveModelTier('dev-agent', 5) === MODEL_TIERS.VERY_STRONG,
    'dev-agent @5 tier must remain VERY_STRONG after gate4Halt addition');
  assert(resolveModelTier('dev-agent', 4) === MODEL_TIERS.VERY_STRONG,
    'dev-agent @4 tier must remain VERY_STRONG after gate4Halt addition');
  assert(resolveModelTier('ceo-agent', 5) === MODEL_TIERS.VERY_STRONG,
    'ceo-agent @5 tier must remain VERY_STRONG (monotone) after gate4Halt addition');
  assert(resolveModelTier('sm-agent', 5) === MODEL_TIERS.VERY_STRONG,
    'sm-agent @5 tier must remain VERY_STRONG after gate4Halt addition');
  assert(resolveModelTier('unknown-role', 5) === MODEL_TIERS.VERY_STRONG,
    'unknown-role @5 tier must remain VERY_STRONG after gate4Halt addition');
  console.log('[7] Gate-4 halt decision (TASK-C7-38): halt@5 for ceo/dev/sm (threshold=5, @4/@0 false, @6/@7 true); unknown-role@5 true (role-independent); pure (no warn); resolveModelTier unchanged ✓');

  console.log('\nVERIFIED_PASS');
  process.exit(0);
} catch (err) {
  console.error(`\nFAIL: ${err.message}`);
  process.exit(1);
} finally {
  console.warn = origWarn;
}
