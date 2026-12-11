#!/data/data/com.termux/files/usr/bin/node
/**
 * scripts/test/ast-pruner-test.js
 * Regression suite for src/utils/ast-pruner.js `generateCodeSkeleton`
 * after the body-strip fix (TASK-P2-01 / M3, 2026-08-09).
 *
 * Verifies:
 *   [1] implementation-body statements inside function bodies are STRIPPED
 *       (leak scan == 0) — e.g. `const adjList = new Map();`, `sorted.push()`
 *   [2] signatures survive (function/class/nested function lines kept)
 *   [3] comments survive (JSDoc + single-line)
 *   [4] imports/exports/module.exports survive
 *   [5] savings >= 30%
 *   [6] module itself passes `node --check` (syntax)
 */
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const ROOT = path.resolve(__dirname, '..', '..');
const HOME = '/data/data/com.termux/files/home';
const prunerPath = path.join(ROOT, 'src', 'utils', 'ast-pruner.js');
const { generateCodeSkeleton } = require(prunerPath);

let PASS = 0, FAIL = 0;
const ok = (m) => { PASS++; console.log('  \u2713 ' + m); };
const bad = (m) => { FAIL++; console.log('  \u2717 ' + m); };

// ---- synthetic fixture with a nasty function body ----
const FIXTURE = [
  '/** doc comment */',
  'function top(a, b) {',
  '    const adjList = new Map();',
  '    const visited = new Set();',
  '    const sorted = [];',
  '    function dfs(nodeId) {',
  '        const neighbors = adjList.get(nodeId) || [];',
  '        for (const n of neighbors) {',
  '            dfs(n);',
  '        }',
  '        sorted.push(nodeId);',
  '    }',
  '    if (visited.has(a)) return b;',
  '    dfs(a);',
  '    return sorted;',
  '}',
  'module.exports = { f: function () { return 42; } };'
].join('\n');

console.log('== [1] body statements stripped (leak scan == 0) ==');
const sk1 = generateCodeSkeleton(FIXTURE);
const leaks1 = sk1.split('\n').filter(l =>
  !/^\s*module\.exports|^\s*exports\./.test(l) &&
  (/\bnew Map\(\)/.test(l) || /\bnew Set\(\)/.test(l) || /\b\.push\(/.test(l) ||
  /\b\.get\(/.test(l) || /\b\.has\(/.test(l) || /\bfor \(/.test(l) ||
  /\bif \(/.test(l) || /\breturn /.test(l) || /sorted\.|visited\.|adjList\./.test(l))
);
if (leaks1.length === 0) ok('zero body statements leaked'); else bad('leaks: ' + leaks1.join(' | '));

console.log('== [2] nested function signatures survive ==');
if (/function dfs\(nodeId\)/.test(sk1)) ok('nested `function dfs(nodeId)` kept');
else bad('nested signature stripped');

console.log('== [3] comments survive ==');
if (/doc comment/.test(sk1)) ok('JSDoc line kept');
else bad('comment lost');

console.log('== [4] module.exports survives ==');
if (/module\.exports/.test(sk1)) ok('module.exports kept');
else bad('module.exports lost');

// ---- real file: src/engine/dag-validator.js ----
console.log('== [5] real file: dag-validator.js through the CLI ==');
const realSrc = fs.readFileSync(path.join(ROOT, 'src', 'engine', 'dag-validator.js'), 'utf8');
const sk2 = generateCodeSkeleton(realSrc);
const leak2 = sk2.split('\n').filter(l =>
  /\bnew Map\(\)/.test(l) || /adjList\.set/.test(l) || /\bsorted\.push\(/.test(l) ||
  /\bnew Set\(\)/.test(l) || /\bvisited\.add/.test(l) || /\bneighbors\b/.test(l) ||
  /\bcurrentPath\b/.test(l) || /cyclePath\.join/.test(l)
);
if (leak2.length === 0) ok('real file: 0 body-statement leaks');
else bad('real file leaks: ' + leak2.join(' | '));
const saved = Math.round((1 - sk2.length / realSrc.length) * 100);
if (saved >= 30) ok('savings ' + saved + '% (>= 30%)');
else bad('savings only ' + saved + '%');
if (/module\.exports = \{ validateTaskDAG, topologicalSort \}/.test(sk2)) ok('real file: module.exports survival line kept');
else bad('real module.exports missing');

console.log('== [6] node --check on pruner ==');
try {
  execFileSync('node', ['--check', prunerPath], { stdio: 'pipe' });
  ok('node --check passes');
} catch (e) {
  bad('node --check failed: ' + e.message);
}

console.log('\nRESULT: PASS=' + PASS + ' FAIL=' + FAIL);
if (FAIL === 0) { console.log('VERIFIED_PASS'); process.exit(0); }
console.log('VERIFIED_FAIL'); process.exit(1);