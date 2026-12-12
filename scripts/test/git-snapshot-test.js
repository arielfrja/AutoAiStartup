#!/usr/bin/env node
/**
 * scripts/test/git-snapshot-test.js
 *
 * Headless validation for Isolated Git Ref Snapshot Checkpointing
 * (TASK-P1-03, `src/recovery/git-snapshot.js`) — TASK-C7-36 / audit R-1.
 *
 * Traceability to the normative spec (`docs/product/specs/task_TASK-P1-03.md`,
 * source `docs/strategy/board_restructure_spec.md` TASK-P1-03):
 *  - Rule 1 / AC "Snapshot creates a reference under refs/auto-snapshots/":
 *    `createIsolatedSnapshot` stages (`git add -A`), write-trees, commit-trees
 *    with HEAD as parent, and updates `refs/auto-snapshots/snapshot-<label>-<ts>`.
 *  - Rule 2 / AC "`git log --oneline` shows the active branch history remains
 *    clean": HEAD, the branch ref, and the branch log are unchanged by a
 *    snapshot; on a clean tree `git status --porcelain` is also identical
 *    before/after. (On a dirty tree Rule 1's mandated `git add -A` leaves the
 *    changes staged — porcelain then shows the staged form of the same
 *    changes; content and HEAD assertions below pin exactly that.)
 *  - Rule 3: fallback creates a timestamped folder in `.backup/` when Git is
 *    unavailable — exercised here via (a) a non-Git directory (`git rev-parse
 *    --git-dir` fails, git-snapshot.js:34-39) and (b) a Git repo with no HEAD
 *    commit (plumbing error -> outer catch, git-snapshot.js:75-84).
 *  - Deliverable "plus a headless validation": this file (previously ABSENT —
 *    audit R-1; the C7-26 auditor's scratch probe was not committed evidence).
 *
 * Restore ruling (TASK-C7-36): P1-03's Behavioral Rules and Acceptance
 * Criteria require checkpoint creation only — no rule or AC requires a
 * restore/rollback function (the word "rollback" appears only in the
 * Objective prose). Restore is therefore OUT of this spec's scope; adding
 * `restoreSnapshot` would invent semantics the spec never defines. If the
 * Objective wording is to be binding, CEO should amend P1-03 (new rule + AC
 * + restore semantics) as a follow-up task. Section [0] pins the current
 * checkpoint-only export surface so the ruling stays machine-checked.
 *
 * Deterministic: temp fixture repos only, local git identity, no network.
 * All temp directories are removed on exit (trap-cleaned via finally).
 *
 * Exit: 0 = VERIFIED_PASS, 1 = FAIL.
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');

const mod = require('../../src/recovery/git-snapshot.js');
const { createIsolatedSnapshot, listSnapshots } = mod;

const tempDirs = [];
let pass = 0;
let fail = 0;

function ok(cond, msg) {
  if (cond) {
    pass++;
    console.log(`[PASS] ${msg}`);
  } else {
    fail++;
    console.error(`[FAIL] ${msg}`);
  }
}

function git(cwd, args) {
  return execFileSync('git', args, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
}

function gitOk(cwd, args) {
  try {
    git(cwd, args);
    return true;
  } catch {
    return false;
  }
}

function mktmp(prefix) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), prefix));
  tempDirs.push(dir);
  return dir;
}

function initRepo(dir) {
  git(dir, ['init', '-b', 'main']);
  git(dir, ['config', 'user.name', 'Git Snapshot Test']);
  git(dir, ['config', 'user.email', 'git-snapshot-test@example.invalid']);
  git(dir, ['config', 'commit.gpgsign', 'false']);
}

function writeFile(root, rel, content) {
  const p = path.join(root, rel);
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, content);
}

function run() {
  // --- [0] Export surface / restore ruling -------------------------------
  console.log('--- [0] Export surface (checkpoint-only ruling) ---');
  ok(typeof createIsolatedSnapshot === 'function',
    'createIsolatedSnapshot is exported as a function');
  ok(typeof listSnapshots === 'function',
    'listSnapshots is exported as a function');
  ok(mod.restoreSnapshot === undefined,
    'no restoreSnapshot export — P1-03 AC/Rules are checkpoint-only (see header ruling)');

  // --- [1] Git path, clean tree: ref created, HEAD/log/porcelain unchanged
  console.log('--- [1] Git snapshot on a clean tree ---');
  const repoA = mktmp('git-snapshot-test-a-');
  initRepo(repoA);
  writeFile(repoA, 'a.txt', 'alpha-v1\n');
  writeFile(repoA, '.agile_system/board.json', '{"sentinel":"board-v1"}\n');
  git(repoA, ['add', '-A']);
  git(repoA, ['commit', '-m', 'init']);

  const headBefore1 = git(repoA, ['rev-parse', 'HEAD']);
  const branchBefore1 = git(repoA, ['rev-parse', 'main']);
  const logBefore1 = git(repoA, ['log', '--oneline']);
  const porcelainBefore1 = git(repoA, ['status', '--porcelain']);
  ok(porcelainBefore1 === '', 'precondition: fixture tree is clean');

  const tag1 = createIsolatedSnapshot('clean', repoA);
  ok(typeof tag1 === 'string' && /^snapshot-clean-/.test(tag1),
    `clean snapshot returns snapshot-clean-* tag (got ${tag1})`);
  const ref1 = `refs/auto-snapshots/${tag1}`;
  ok(gitOk(repoA, ['rev-parse', '--verify', ref1]),
    `snapshot ref ${ref1} exists under refs/auto-snapshots/`);
  ok(git(repoA, ['rev-parse', 'HEAD']) === headBefore1,
    'HEAD unchanged after clean snapshot');
  ok(git(repoA, ['rev-parse', 'main']) === branchBefore1,
    'branch ref unchanged after clean snapshot');
  ok(git(repoA, ['log', '--oneline']) === logBefore1,
    'git log --oneline unchanged (branch history clean)');
  ok(git(repoA, ['status', '--porcelain']) === porcelainBefore1,
    'git status --porcelain identical before/after on clean tree');
  ok(git(repoA, ['rev-parse', `${ref1}^`]) === headBefore1,
    'snapshot commit parent is HEAD');
  ok(git(repoA, ['rev-parse', `${ref1}^{tree}`]) === git(repoA, ['rev-parse', 'HEAD^{tree}']),
    'snapshot tree equals HEAD tree on clean snapshot');

  // --- [2] Git path, dirty tree: snapshot captures changes, HEAD untouched
  console.log('--- [2] Git snapshot on a dirty tree ---');
  writeFile(repoA, 'a.txt', 'alpha-v2-dirty\n');
  writeFile(repoA, 'new.txt', 'brand-new\n');
  const headBefore2 = git(repoA, ['rev-parse', 'HEAD']);
  const branchBefore2 = git(repoA, ['rev-parse', 'main']);
  const logBefore2 = git(repoA, ['log', '--oneline']);
  const porcelainBefore2 = git(repoA, ['status', '--porcelain']);
  ok(porcelainBefore2 !== '', 'precondition: fixture tree is dirty');

  const tag2 = createIsolatedSnapshot('dirty', repoA);
  ok(typeof tag2 === 'string' && /^snapshot-dirty-/.test(tag2),
    `dirty snapshot returns snapshot-dirty-* tag (got ${tag2})`);
  const ref2 = `refs/auto-snapshots/${tag2}`;
  ok(gitOk(repoA, ['rev-parse', '--verify', ref2]),
    `snapshot ref ${ref2} exists under refs/auto-snapshots/`);
  ok(git(repoA, ['rev-parse', 'HEAD']) === headBefore2,
    'HEAD unchanged after dirty snapshot');
  ok(git(repoA, ['rev-parse', 'main']) === branchBefore2,
    'branch ref unchanged after dirty snapshot');
  ok(git(repoA, ['log', '--oneline']) === logBefore2,
    'git log --oneline unchanged after dirty snapshot');
  ok(git(repoA, ['show', `${ref2}:a.txt`]) === 'alpha-v2-dirty',
    'snapshot tree captures modified tracked file content');
  ok(git(repoA, ['show', `${ref2}:new.txt`]) === 'brand-new',
    'snapshot tree captures newly added file content');
  ok(fs.readFileSync(path.join(repoA, 'a.txt'), 'utf8') === 'alpha-v2-dirty\n',
    'worktree file content unchanged by snapshot');
  // Rule 1 mandates `git add -A`, so the dirty changes stay staged after the
  // snapshot: porcelain differs only in staged-vs-unstaged form, same paths.
  ok(git(repoA, ['status', '--porcelain']) === 'M  a.txt\nA  new.txt',
    'porcelain after dirty snapshot is the staged form of the same changes (git add -A side-effect)');

  // --- [3] listSnapshots (git path) ---------------------------------------
  console.log('--- [3] listSnapshots (git path) ---');
  const listed = listSnapshots(repoA);
  ok(listed.includes(ref1), 'listSnapshots includes the clean snapshot ref');
  ok(listed.includes(ref2), 'listSnapshots includes the dirty snapshot ref');

  // --- [4] .backup fallback: non-Git directory ----------------------------
  console.log('--- [4] .backup fallback (non-Git directory) ---');
  const dirB = mktmp('git-snapshot-test-b-');
  ok(!gitOk(dirB, ['rev-parse', '--git-dir']),
    'precondition: fallback fixture is not a Git repository');
  writeFile(dirB, '.agile_system/board.json', '{"sentinel":"board-nogit"}\n');
  writeFile(dirB, '.agile_system/okrs.json', '{"sentinel":"okrs-nogit"}\n');

  const retB = createIsolatedSnapshot('nogit', dirB);
  ok(typeof retB === 'string' && retB.startsWith(path.join(dirB, '.backup', 'snapshot-nogit-')),
    `.backup fallback returns .backup/snapshot-nogit-* path (got ${retB})`);
  ok(retB && fs.existsSync(retB), 'fallback snapshot directory exists');
  ok(retB && fs.readFileSync(path.join(retB, 'board.json'), 'utf8') === '{"sentinel":"board-nogit"}\n',
    'fallback copies .agile_system/board.json with identical content');
  ok(retB && fs.readFileSync(path.join(retB, 'okrs.json'), 'utf8') === '{"sentinel":"okrs-nogit"}\n',
    'fallback copies .agile_system/okrs.json with identical content');
  ok(listSnapshots(dirB).includes(retB),
    'listSnapshots (fallback path) includes the .backup snapshot');

  // --- [5] .backup fallback: plumbing error (Git repo, no HEAD yet) -------
  console.log('--- [5] .backup fallback (Git repo with no HEAD commit) ---');
  const repoC = mktmp('git-snapshot-test-c-');
  initRepo(repoC);
  writeFile(repoC, 'a.txt', 'uncommitted\n');
  writeFile(repoC, '.agile_system/board.json', '{"sentinel":"board-nohead"}\n');
  ok(gitOk(repoC, ['rev-parse', '--git-dir']),
    'precondition: fixture is a Git repository');
  ok(!gitOk(repoC, ['rev-parse', 'HEAD']),
    'precondition: fixture has no HEAD commit (rev-parse HEAD fails)');

  const retC = createIsolatedSnapshot('nohead', repoC);
  ok(typeof retC === 'string' && retC.startsWith(path.join(repoC, '.backup', 'snapshot-nohead-')),
    `plumbing-failure fallback returns .backup/snapshot-nohead-* path (got ${retC})`);
  ok(retC && fs.existsSync(retC), 'plumbing-failure fallback directory exists');
  ok(retC && fs.readFileSync(path.join(retC, 'board.json'), 'utf8') === '{"sentinel":"board-nohead"}\n',
    'plumbing-failure fallback copies board.json with identical content');
  ok(git(repoC, ['for-each-ref', '--format=%(refname)', 'refs/auto-snapshots/']) === '',
    'no snapshot ref created on the plumbing-failure path');
}

let exitCode = 1;
try {
  run();
  exitCode = fail === 0 ? 0 : 1;
} catch (err) {
  fail++;
  console.error(`[FATAL] ${err.message}`);
  exitCode = 1;
} finally {
  for (const dir of tempDirs) {
    try { fs.rmSync(dir, { recursive: true, force: true }); } catch { /* best effort */ }
  }
}

console.log(`\nPASS=${pass} FAIL=${fail}`);
if (exitCode === 0) {
  console.log('VERIFIED_PASS');
} else {
  console.error('FAIL');
}
process.exit(exitCode);
