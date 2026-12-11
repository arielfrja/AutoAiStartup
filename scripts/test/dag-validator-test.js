#!/usr/bin/env node
/**
 * Verification Script: Tarjan DAG Cycle Detection Validator (TASK-P1-02)
 *
 * Tests (acceptance criteria from docs/product/specs/task_TASK-P1-02.md):
 *  1. A valid DAG returns true from validateTaskDAG.
 *  2. topologicalSort returns task IDs in dependency-first execution order.
 *  3. A cyclic graph (A->B->C->A) throws `[DAGValidator] Circular dependency detected`.
 *
 * Exit code 0 = pass, 1 = fail. Prints VERIFIED_PASS on success.
 */
const { validateTaskDAG, topologicalSort } = require('../../src/engine/dag-validator.js');

function assert(cond, msg) {
  if (!cond) throw new Error(msg);
}

try {
  // --- 1. Valid DAG: validateTaskDAG returns true ---
  const valid = [
    { id: 't1', depends_on: [] },
    { id: 't2', depends_on: ['t1'] },
    { id: 't3', depends_on: ['t1', 't2'] }
  ];
  const validResult = validateTaskDAG(valid);
  assert(validResult === true, `Expected validateTaskDAG() === true, got ${validResult}`);
  console.log('[1] Valid DAG (3 tasks) returns true ✓');

  // --- 2. topologicalSort: dependencies first ---
  const order = topologicalSort(valid);
  assert(order.join(',') === 't1,t2,t3', `Expected execution order t1,t2,t3, got ${order.join(',')}`);
  assert(order.indexOf('t1') < order.indexOf('t2'), 't1 must execute before t2');
  assert(order.indexOf('t1') < order.indexOf('t3'), 't1 must execute before t3');
  assert(order.indexOf('t2') < order.indexOf('t3'), 't2 must execute before t3');
  console.log(`[2] topologicalSort gives dependency-first order: ${order.join(' → ')} ✓`);

  // --- 3. Cyclic graph A->B->C->A must throw the documented error ---
  const cyclic = [
    { id: 'A', depends_on: ['C'] },
    { id: 'B', depends_on: ['A'] },
    { id: 'C', depends_on: ['B'] }
  ];
  let threw = false;
  try {
    validateTaskDAG(cyclic);
  } catch (err) {
    threw = true;
    assert(
      /\[DAGValidator\] Circular dependency detected/.test(err.message),
      `Error message must match documented format; got: ${err.message}`
    );
    console.log(`[3] Cycle A→B→C→A detected: ${err.message.split('\n')[0]} ✓ (message truncated)`);
  }
  assert(threw, 'Expected validateTaskDAG to throw on a cyclic graph');
  console.log('[3b] Cycle guard throws (did not return false-negative) ✓');

  console.log('\nVERIFIED_PASS');
  process.exit(0);
} catch (err) {
  console.error(`\nFAIL: ${err.message}`);
  process.exit(1);
}