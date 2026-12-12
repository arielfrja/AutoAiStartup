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
 *   [6] TASK-P2-01 literal AC: a sample CLASS file achieves >30% token
 *       reduction while retaining all function signatures; single-line
 *       bodies (constructor/method/function/arrow) are stripped, not leaked
 *   [7] module itself passes `node --check` (syntax)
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

// ---- [6] TASK-P2-01 literal AC: sample class file, mixed single/multi-line ----
// AC (docs/product/specs/task_TASK-P2-01.md): "A sample class file processed
// by `generateCodeSkeleton` achieves >30% token reduction while retaining
// all function signatures."
const CLASS_FIXTURE = [
  '/** Sample class file for the TASK-P2-01 literal AC. */',
  'class Calculator extends Base {',
  '  constructor(seedValue){ super(); this._seed = seedValue; this._SECRET_CTOR_TOKEN = seedValue * 2; }',
  '  get label() { return "label:" + this._seed; }',
  '  addAll(values) {',
  '    let total = this._seed;',
  '    for (const v of values) { total += v * this._MULTI_BODY_TOKEN; }',
  '    return total;',
  '  }',
  '  describe() { return `seed=${this._seed} }`; }',
  '  scale(factor){ const weights={a:1,b:2}; return weights.a * factor * this._SINGLE_LINE_TOKEN; }',
  '  async load(id){ const res = await fetchSecret(id); return res.json(); }',
  '  static create(){ return new Calculator(SECRET_STATIC_TOKEN); }',
  '  reset(){ this._seed = 0; SECRET_HELPER_CALL(); }',
  '}',
  'function standalone(a){ return a + STANDALONE_SECRET_TOKEN; }',
  'const doubleIt = (n) => { return n * 2 + ARROW_SECRET_TOKEN; };',
  'module.exports = { Calculator, standalone, doubleIt };'
].join('\n');

console.log('== [6] class fixture: >30% reduction + all signatures (P2-01 AC) ==');
const sk3 = generateCodeSkeleton(CLASS_FIXTURE);
const byteSaved = Math.round(
  (1 - Buffer.byteLength(sk3, 'utf8') / Buffer.byteLength(CLASS_FIXTURE, 'utf8')) * 100);
if (byteSaved > 30) ok('class fixture byte reduction ' + byteSaved + '% (> 30%)');
else bad('class fixture byte reduction only ' + byteSaved + '% (must be > 30%)');

const SIGS = [
  /class Calculator extends Base \{/,
  /constructor\(seedValue\)/,
  /get label\(\)/,
  /addAll\(values\)/,
  /describe\(\)/,
  /scale\(factor\)/,
  /async load\(id\)/,
  /static create\(\)/,
  /reset\(\)/,
  /function standalone\(a\)/,
  /doubleIt = \(n\) =>/
];
const missingSigs = SIGS.filter(re => !re.test(sk3));
if (missingSigs.length === 0) ok('all ' + SIGS.length + ' class/function signatures retained');
else bad('signatures lost: ' + missingSigs.join(' | '));

const BODY_TOKENS = [
  'SECRET_CTOR_TOKEN', '_MULTI_BODY_TOKEN', '_SINGLE_LINE_TOKEN',
  'STANDALONE_SECRET_TOKEN', 'ARROW_SECRET_TOKEN', 'SECRET_STATIC_TOKEN',
  'SECRET_HELPER_CALL', 'fetchSecret', 'this._seed = seedValue',
  'total +=', 'return total'
];
const leakedTokens = BODY_TOKENS.filter(tok => sk3.includes(tok));
if (leakedTokens.length === 0) ok('no single/multi-line body tokens leaked');
else bad('body tokens leaked: ' + leakedTokens.join(' | '));

const COLLAPSED = [
  /constructor\(seedValue\)\{ \}/,
  /scale\(factor\)\{ \}/,
  /function standalone\(a\)\{ \}/,
  /doubleIt = \(n\) => \{ \};/
];
const notCollapsed = COLLAPSED.filter(re => !re.test(sk3));
if (notCollapsed.length === 0) ok('single-line bodies collapsed to `signature { }`');
else bad('single-line bodies not collapsed: ' + notCollapsed.join(' | '));

if (/module\.exports = \{ Calculator, standalone, doubleIt \};/.test(sk3)) ok('class fixture: module.exports line intact');
else bad('class fixture: module.exports line altered');

console.log('== [7] node --check on pruner ==');
try {
  execFileSync('node', ['--check', prunerPath], { stdio: 'pipe' });
  ok('node --check passes');
} catch (e) {
  bad('node --check failed: ' + e.message);
}

console.log('\nRESULT: PASS=' + PASS + ' FAIL=' + FAIL);
if (FAIL === 0) { console.log('VERIFIED_PASS'); process.exit(0); }
console.log('VERIFIED_FAIL'); process.exit(1);