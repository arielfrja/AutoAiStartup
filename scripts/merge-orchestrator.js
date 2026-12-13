#!/usr/bin/env node
/**
 * scripts/merge-orchestrator.js — consume launcher-retained agent branches (T4).
 *
 * Spec: docs/product/specs/task_EPIC-1785776802709-02-T4-merge-orchestrator.md
 * Design lineage: experiments/prototypes/agent-env-spike/LAUNCHER-DESIGN.md
 * (orchestrator fetches branch, merges sequentially, surfaces conflicts) —
 * productionized under the main-bot-gated ruleset as PR-based flows:
 *   list  (default, dry-run)  retained branches × classification table
 *                             [--json] machine-readable rows (TASK-C7-49:
 *                             {repo,base,branches:[{branch,agent,taskId,
 *                             boardState,ahead,pr,ram,status,reason}]},
 *                             compact single-line; consumed by the ceremony
 *                             close hook so it lists ONCE per ceremony)
 *   open  [--apply]           push + PR per ready branch (devops bot identity)
 *   merge [--apply]           squash-merge APPROVED PRs only (devops bot)
 * Mutations require --apply AND env AUTOAI_ORCH_APPLY=1 (double-gate, like the
 * sync adapter). Dry-run is the default for every mode. Sequential processing
 * STOPs at the first blocked branch (conflict / RAM conflict / not approved /
 * any refusal) — remaining branches untouched. Never force-pushes, never
 * auto-resolves content conflicts, never merges without tech-lead approval.
 *
 * Identity (dual transport, specs §12.6): PR author/pusher/merger is the
 * devops bot (autoai-devops-agent[bot]); commit authorship stays with the
 * work agent; tech-lead bot approval gates the merge (ruleset). Tokens are
 * minted in-process (github-app-token.js, SSOT key default) or read from
 * --token-file (test seam), used via env, never printed/stored.
 *
 * Zero external npm dependencies (node built-ins + git + gh).
 */
'use strict';
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

function git(args, { cwd, env } = {}) {
  return execFileSync('git', args, { cwd, encoding: 'utf8', env: { ...process.env, ...(env || {}) } }).trim();
}
function gitTry(args, opts) {
  try { return { ok: true, out: git(args, opts) }; }
  catch (e) { return { ok: false, out: String(e.stdout || ''), err: String(e.stderr || e.message || '') }; }
}
function gh(args, { ghBin = 'gh', token = null } = {}) {
  const env = { ...process.env };
  if (token) env.GH_TOKEN = token;
  return execFileSync(ghBin, args, { encoding: 'utf8', env }).trim();
}

// ---------- pure helpers (exported for tests) ----------
function parseBranch(ref) {
  const parts = String(ref).split('/');
  if (parts[0] !== 'agent' || parts.length < 3) return null;
  return { branch: ref, agent: parts[1], taskId: parts.slice(2).join('/') };
}

function splitSections(md) {
  const out = new Map();
  const parts = String(md || '').split(/\n(?=## )/);
  for (const part of parts) {
    const m = part.match(/^## ([^\n]+)/);
    out.set(m ? m[1].trim() : '', part.replace(/\n+$/, ''));
  }
  return out;
}

// Append-only section union: sections added on branch (vs base) append to main;
// same-heading divergent edits on both sides vs base → conflict (report, don't resolve).
// Occurrence-indexed sections: duplicate headings (observed live Ceremony
// Digest duplicates) key as heading#0, heading#1, ... so unions never drop one.
function splitSectionsOccurrence(md) {
  const out = new Map();
  const counts = new Map();
  for (const part of String(md || '').split(/\n(?=## )/)) {
    const m = part.match(/^## ([^\n]+)/);
    const heading = m ? m[1].trim() : '';
    const n = counts.get(heading) || 0;
    counts.set(heading, n + 1);
    out.set(`${heading}#${n}`, { heading, content: part.replace(/\n+$/, '') });
  }
  return out;
}

function mergeRamSections(base, main, branch) {
  const b = splitSectionsOccurrence(base), m = splitSectionsOccurrence(main), br = splitSectionsOccurrence(branch);
  const appended = [];
  const conflicts = [];
  let merged = String(main || '').replace(/\n+$/, '');
  for (const [key, sec] of br.entries()) {
    const { heading, content } = sec;
    if (heading === '') continue;
    if (!m.has(key)) { appended.push(heading); merged += `\n\n${content}`; continue; }
    if (m.get(key).content === content) continue;
    if (b.get(key) && b.get(key).content === m.get(key).content) {
      merged = merged.replace(m.get(key).content, content);
    } else if (b.get(key) && b.get(key).content === content) { /* main-only edit: keep */ }
    else if (!b.has(key)) { appended.push(heading); merged += `\n\n${content}`; }
    else conflicts.push(heading);
  }
  return { conflict: conflicts.length > 0, conflicts, appended, merged: conflicts.length ? null : merged + '\n' };
}

function classifyBranch({ parsed, boardTask, pr, ahead, conflict, ram }) {
  if (pr && pr.state === 'MERGED') return 'merged';
  if (ahead === 0) return 'stale';
  if (!boardTask) return 'stale';
  if (conflict) return 'blocked';
  if (ram && ram.conflict) return 'blocked';
  if (pr && pr.state === 'OPEN') return 'ready';
  return 'no-pr';
}

// ---------- discovery ----------
function discoverBranches(root) {
  const out = gitTry(['for-each-ref', '--format=%(refname:short)', 'refs/heads/agent'], { cwd: root });
  if (!out.ok) return [];
  return out.out.split('\n').map(s => s.trim()).filter(Boolean).map(parseBranch).filter(Boolean)
    .sort((a, b) => a.branch.localeCompare(b.branch));
}

function aheadCount(root, base, branch) {
  const r = gitTry(['rev-list', '--count', `${base}..${branch}`], { cwd: root });
  return r.ok ? Number(r.out) : null;
}

function isRamContextPath(p) {
  return /^\.agile_system\/agent_workspaces\/[^/]+\/context\.md$/.test(p);
}

// Three-way content-conflict detection (deterministic, version-independent):
// a file conflicts iff both sides changed it vs the merge-base to different
// blob contents. Shared-RAM context.md files are EXCLUDED here — their
// append-union/conflict classification belongs to ramInfo (git-level EOF
// appends conflict textually even when the section union is clean).
function contentConflictFiles(root, base, branch) {
  const mbRes = gitTry(['merge-base', base, branch], { cwd: root });
  if (!mbRes.ok) return [String(branch)];
  const mb = mbRes.out.trim();
  const changed = rev => {
    const r = gitTry(['diff', '--name-only', mb, rev], { cwd: root });
    return r.ok ? r.out.split('\n').map(s => s.trim()).filter(Boolean) : [];
  };
  const both = changed(base).filter(f => changed(branch).includes(f) && !isRamContextPath(f));
  const blob = (rev, f) => { const r = gitTry(['rev-parse', `${rev}:${f}`], { cwd: root }); return r.ok ? r.out.trim() : null; };
  return both.filter(f => {
    const b0 = blob(mb, f), b1 = blob(base, f), b2 = blob(branch, f);
    return b0 !== b1 && b0 !== b2 && b1 !== b2;
  });
}

function hasConflict(root, base, branch) {
  return contentConflictFiles(root, base, branch).length > 0;
}

function showFile(root, rev, p) {
  const r = gitTry(['show', `${rev}:${p}`], { cwd: root });
  return r.ok ? r.out : null;
}

function isRamContextPath(p) {
  return /^\.agile_system\/agent_workspaces\/[^/]+\/context\.md$/.test(p);
}

function showFileOrEmpty(root, rev, p) {
  const v = showFile(root, rev, p);
  return v === null ? '' : v;
}

function hybridRamPlan(root, baseRef, branch) {
  const mbRes = gitTry(['merge-base', baseRef, branch], { cwd: root });
  const mb = mbRes.ok ? mbRes.out.trim() : baseRef;
  const changedRes = gitTry(['diff', '--name-only', mb, branch], { cwd: root });
  const files = (changedRes.ok ? changedRes.out.split('\n').map(x => x.trim()).filter(Boolean) : [])
    .filter(isRamContextPath);
  const plan = { files: [], conflict: false, conflicts: [] };
  const tmpRoot = fs.mkdtempSync(path.join(root, '.agile_system', '.orch-ram-'));
  try {
    for (const rel of files) {
      const baseC = showFileOrEmpty(root, mb, rel);
      const mainC = showFileOrEmpty(root, baseRef, rel);
      const branchC = showFileOrEmpty(root, branch, rel);
      if (branchC === baseC) { plan.files.push({ path: rel, action: 'keep-main', content: mainC }); continue; }
      if (mainC === baseC) { plan.files.push({ path: rel, action: 'take-branch', content: branchC }); continue; }
      const fp = n => path.join(tmpRoot, n);
      fs.writeFileSync(fp('main.md'), mainC);
      fs.writeFileSync(fp('base.md'), baseC);
      fs.writeFileSync(fp('branch.md'), branchC);
      let mfStatus = 0;
      try { execFileSync('git', ['merge-file', fp('main.md'), fp('base.md'), fp('branch.md')], { encoding: 'utf8' }); }
      catch (e) { mfStatus = e.status || 1; }
      const mfText = fs.readFileSync(fp('main.md'), 'utf8');
      const hasMarkers = /^<<<<<<< /m.test(mfText);
      if (mfStatus === 0 && !hasMarkers) {
        plan.files.push({ path: rel, action: 'merge-file', content: mfText }); continue;
      }
      const u = mergeRamSections(baseC, mainC, branchC);
      if (!u.conflict) { plan.files.push({ path: rel, action: 'section-union', content: u.merged }); continue; }
      const digestOnly = u.conflicts.every(h => h.startsWith('Ceremony Digest'));
      if (digestOnly) {
        let merged = mainC.replace(/\n+$/, '');
        for (const sec of splitSectionsOccurrence(branchC).values()) {
          if (sec.heading === '' || !sec.heading.startsWith('Ceremony Digest')) continue;
          if (!merged.includes(sec.content)) merged += `\n\n${sec.content}`;
        }
        plan.files.push({ path: rel, action: 'digest-union', content: merged + '\n' }); continue;
      }
      plan.conflict = true;
      plan.conflicts.push(`${rel} (${u.conflicts.join(',')})`);
      plan.files.push({ path: rel, action: 'conflict', content: null });
    }
  } finally { fs.rmSync(tmpRoot, { recursive: true, force: true }); }
  return plan;
}

function ramInfo(root, base, branch, agent) {
  const rel = `.agile_system/agent_workspaces/${agent.replace(/-/g, '_')}/context.md`;
  const plan = hybridRamPlan(root, base, branch);
  const mine = plan.files.find(f => f.path === rel);
  if (!mine) return { status: 'none' };
  if (mine.action === 'conflict') return { status: 'conflict', conflicts: plan.conflicts };
  if (mine.action === 'take-branch') return { status: 'branch-only' };
  return { status: 'union-available', action: mine.action };
}

function applyUnionCommit(root, branch, taskId, plan) {
  const toWrite = plan.files.filter(f => ['merge-file', 'section-union', 'digest-union'].includes(f.action) && f.content !== null && f.content !== showFileOrEmpty(root, branch, f.path));
  if (!toWrite.length) return null;
  for (const f of toWrite) {
    if (/^<<<<<<< /m.test(f.content)) throw new Error(`conflict markers in union result for ${f.path} — refusing commit`);
  }
  const tip = git(['log', '-1', '--format=%an%x00%ae', branch], { cwd: root }).split('\x00');
  const wtDir = fs.mkdtempSync(path.join(root, '.agile_system', '.orch-wt-'));
  try {
    git(['worktree', 'add', '--detach', wtDir, branch], { cwd: root });
    for (const f of toWrite) {
      const dest = path.join(wtDir, f.path);
      fs.mkdirSync(path.dirname(dest), { recursive: true });
      fs.writeFileSync(dest, f.content);
    }
    git(['add', '--', ...toWrite.map(f => f.path)], { cwd: wtDir });
    const env = {
      GIT_AUTHOR_NAME: tip[0], GIT_AUTHOR_EMAIL: tip[1],
      GIT_COMMITTER_NAME: 'autoai-devops-agent', GIT_COMMITTER_EMAIL: '6165633+autoai-devops-agent[bot]@users.noreply.github.com'
    };
    git(['commit', '-m', `orchestrator: RAM union-merge for ${taskId} (hybrid c/a/b)`], { cwd: wtDir, env });
    const sha = git(['rev-parse', 'HEAD'], { cwd: wtDir });
    git(['update-ref', `refs/heads/${branch}`, sha], { cwd: root });
    return sha;
  } finally {
    try { git(['worktree', 'remove', '--force', wtDir], { cwd: root }); } catch { fs.rmSync(wtDir, { recursive: true, force: true }); }
  }
}

function prForBranch(ghBin, repo, branch, token) {
  try {
    const out = gh(['pr', 'list', '--repo', repo, '--head', branch, '--state', 'all',
      '--json', 'number,state,reviewDecision,url,title', '--limit', '5'], { ghBin, token });
    const rows = JSON.parse(out || '[]');
    return rows[0] || null;
  } catch { return null; }
}

function buildRows({ root, base, repo, ghBin, token, forceTask }) {
  const board = JSON.parse(fs.readFileSync(path.join(root, '.agile_system', 'board.json'), 'utf8'));
  const byId = new Map((board.tasks || []).map(t => [t.id, t]));
  return discoverBranches(root).map(parsed => {
    const boardTask = byId.get(parsed.taskId) || null;
    const ahead = aheadCount(root, base, parsed.branch);
    const pr = prForBranch(ghBin, repo, parsed.branch, token);
    let status;
    let reason = '';
    if (pr && pr.state === 'MERGED') status = 'merged';
    else if (ahead === 0) status = 'stale';
    else if (!boardTask) status = 'stale';
    else if (boardTask.state !== 'CLOSED' && parsed.taskId !== forceTask) { status = 'blocked'; reason = `board-not-closed(${boardTask.state})`; }
    else {
      const conflict = hasConflict(root, base, parsed.branch);
      const ram = ramInfo(root, base, parsed.branch, parsed.agent);
      if (conflict) { status = 'blocked'; reason = 'content-conflict'; }
      else if (ram.status === 'conflict') { status = 'blocked'; reason = `ram-conflict(${ram.conflicts.join(',')})`; }
      else status = classifyBranch({ parsed, boardTask, pr, ahead, conflict: false, ram });
      return { ...parsed, boardState: boardTask ? boardTask.state : null, ahead, pr, ram: ram.status, status: reason ? status : status, reason };
    }
    const ram = ahead > 0 ? ramInfo(root, base, parsed.branch, parsed.agent) : { status: 'none' };
    return { ...parsed, boardState: boardTask ? boardTask.state : null, ahead, pr, ram: ram.status, status, reason };
  });
}

function findTaskIssue(ghBin, repo, taskId, token) {
  try {
    const out = gh(['issue', 'list', '--repo', repo, '--state', 'all', '--limit', '20',
      '--search', `${taskId} in:title autoai`, '--json', 'number,title,url'], { ghBin, token });
    const rows = JSON.parse(out || '[]');
    return rows.find(r => String(r.title || '').startsWith(`[${taskId}]`)) || null;
  } catch { return null; }
}

function acquireToken({ root, tokenFile, repo }) {
  if (tokenFile) return fs.readFileSync(tokenFile, 'utf8').trim();
  const ssot = path.join(root, '.agile_system', 'github-project.json');
  const helper = path.join(root, 'scripts', 'github-app-token.js');
  if (!fs.existsSync(helper)) throw new Error(`token helper not found: ${helper}`);
  return execFileSync('node', [helper, '--live', '--agent', 'devops-agent', '--config', ssot, '--repo', repo],
    { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] }).trim();
}

function pushBranch(root, branch, token) {
  execFileSync('git', ['-c', 'credential.helper=!f() { echo username=x-access-token; echo "password=$ORCH_GH_TOKEN"; }; f',
    'push', '-u', 'origin', branch],
    { cwd: root, encoding: 'utf8', env: { ...process.env, ORCH_GH_TOKEN: token, GIT_TERMINAL_PROMPT: '0' } });
}

function main(argv) {
  const opts = { mode: 'list', base: 'main', ghBin: 'gh' };
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    if (a === 'list' || a === 'open' || a === 'merge') opts.mode = a;
    else if (a === '--json') opts.json = true;
    else if (a === '--apply') opts.apply = true;
    else if (a === '--dry-run') opts.dryRun = true;
    else if (a === '--task') opts.task = argv[++i];
    else if (a === '--project-root') opts.root = path.resolve(argv[++i]);
    else if (a === '--base') opts.base = argv[++i];
    else if (a === '--repo') opts.repo = argv[++i];
    else if (a === '--gh-bin') opts.ghBin = argv[++i];
    else if (a === '--token-file') opts.tokenFile = argv[++i];
    else { console.error(`unknown arg: ${a}`); process.exit(2); }
  }
  const root = opts.root || process.cwd();
  const apply = !!opts.apply && !opts.dryRun;
  if ((opts.mode === 'open' || opts.mode === 'merge') && opts.apply && process.env.AUTOAI_ORCH_APPLY !== '1') {
    console.error('[orch] REFUSED: mutation modes require --apply AND AUTOAI_ORCH_APPLY=1 (double-gate)');
    return 2;
  }
  const ssotPath = path.join(root, '.agile_system', 'github-project.json');
  let repo = opts.repo;
  if (!repo && fs.existsSync(ssotPath)) {
    try { repo = JSON.parse(fs.readFileSync(ssotPath, 'utf8')).repo; } catch { /* ignore */ }
  }
  if (!repo) { console.error('[orch] REFUSED: cannot resolve repo (SSOT missing repo field; pass --repo)'); return 2; }

  // Token only needed (and only minted) for mutating modes; list uses read-only gh (personal env token allowed for reads — token param null).
  let token = null;
  const rows = buildRows({ root, base: opts.base, repo, ghBin: opts.ghBin, token: null, forceTask: opts.task || null });

  if (opts.mode === 'list') {
    if (opts.json) {
      // Machine-readable list (additive, TASK-C7-49): compact single-line
      // JSON so callers can parse without scraping the human table and so
      // logging the full output once stays one bounded line. Rows are the
      // exact buildRows() objects the human table renders.
      console.log(JSON.stringify({ repo, base: opts.base, branches: rows }));
      return 0;
    }
    console.log(`[list] repo=${repo} base=${opts.base} branches=${rows.length} (dry-run)`);
    for (const r of rows) {
      console.log(`${r.branch} task=${r.taskId} board=${r.boardState || '(none)'} ahead=${r.ahead} pr=${r.pr ? `#${r.pr.number} ${r.pr.state}` : '(none)'} ram=${r.ram} status=${r.status}${r.reason ? ` (${r.reason})` : ''}`);
    }
    return 0;
  }

  const selected = opts.task ? rows.filter(r => r.taskId === opts.task) : rows;
  if (opts.task && !selected.length) { console.error(`[orch] REFUSED: no retained branch for task ${opts.task}`); return 2; }

  if (!apply) {
    console.log(`[dry-run] mode=${opts.mode} repo=${repo} — plan only, no push/PR/merge:`);
    for (const r of selected) console.log(`  ${r.branch} status=${r.status} pr=${r.pr ? `#${r.pr.number} ${r.pr.state}` : '(none)'}`);
    return 0;
  }

  // Mutating: acquire token in-process (never printed).
  try { token = acquireToken({ root, tokenFile: opts.tokenFile, repo }); }
  catch (e) { console.error(`[orch] REFUSED: token acquisition failed: ${String(e.message || e).slice(0, 200)}`); return 2; }
  if (!token) { console.error('[orch] REFUSED: empty token'); return 2; }

  if (opts.mode === 'open') {
    for (const r of selected) {
      if (r.status === 'merged' || r.status === 'stale' || r.status === 'ready') {
        console.log(`[open] skip ${r.branch} status=${r.status}${r.pr ? ` pr=#${r.pr.number}` : ''}`);
        continue;
      }
      if (r.status === 'blocked') {
        console.error(`[open] STOP blocked ${r.branch} reason=${r.reason || 'blocked'} — remaining branches untouched`);
        return 1;
      }
      // no-pr: RAM hybrid plan -> union commit (if needed) -> push + create
      try {
        const plan = hybridRamPlan(root, opts.base, r.branch);
        if (plan.conflict) {
          console.error(`[open] STOP blocked ${r.branch} reason=ram-conflict(${plan.conflicts.join(';')}) — remaining branches untouched`);
          return 1;
        }
        const unionSha = applyUnionCommit(root, r.branch, r.taskId, plan);
        if (unionSha) console.log(`[open] ${r.branch} RAM union commit ${unionSha.slice(0, 8)} (hybrid c/a/b)`);
        pushBranch(root, r.branch, token);
        const issue = findTaskIssue(opts.ghBin, repo, r.taskId, token);
        if (opts.task && !issue) console.log(`[open] note: no issue resolved for ${r.taskId} — omitting Closes# line (never fabricated)`);
        const body = [
          `Merge-orchestrator PR for \`${r.taskId}\` (work branch \`agent/${r.agent}/${r.taskId}\`, ${r.ahead} commit(s) ahead of ${opts.base}).`,
          issue ? `Task issue: #${issue.number} ${issue.url}` : `Task: ${r.taskId}`,
          ...(opts.task && issue ? [`Closes #${issue.number}`] : []),
          `RAM classification: ${r.ram}. Awaiting tech-lead bot approval before merge (main-bot-gated ruleset).`,
          '', '— devops-agent (merge orchestrator) · AutoAiStartup'
        ].join('\n');
        const out = gh(['pr', 'create', '--repo', repo, '--base', opts.base, '--head', r.branch,
          '--title', `[${r.taskId}] ${r.agent} work`, '--body', body], { ghBin: opts.ghBin, token });
        console.log(`[open] ${r.branch} pushed, PR: ${String(out).trim()}`);
      } catch (e) {
        console.error(`[open] STOP ${r.branch} failed: ${String((e.stderr || e.message || e)).trim().split('\n')[0].slice(0, 300)}`);
        return 1;
      }
    }
    return 0;
  }

  // merge mode
  for (const r of selected) {
    if (r.status === 'merged') { console.log(`[merge] skip ${r.branch} already merged`); continue; }
    if (!r.pr || r.pr.state !== 'OPEN') {
      console.error(`[merge] STOP ${r.branch} has no OPEN PR (status=${r.status}) — remaining branches untouched`);
      return 1;
    }
    if (r.pr.reviewDecision !== 'APPROVED') {
      console.error(`[merge] STOP ${r.branch} PR #${r.pr.number} reviewDecision=${r.pr.reviewDecision || '(none)'} — approval required before merge`);
      return 1;
    }
    try {
      gh(['pr', 'merge', String(r.pr.number), '--repo', repo, '--squash', '--delete-branch'], { ghBin: opts.ghBin, token });
      const after = JSON.parse(gh(['pr', 'view', String(r.pr.number), '--repo', repo, '--json', 'state,mergedBy'], { ghBin: opts.ghBin, token }));
      if (after.state !== 'MERGED') throw new Error(`post-merge state=${after.state}`);
      console.log(`[merge] ${r.branch} PR #${r.pr.number} MERGED by ${after.mergedBy && after.mergedBy.login}`);
    } catch (e) {
      console.error(`[merge] STOP ${r.branch} failed: ${String((e.stderr || e.message || e)).trim().split('\n')[0].slice(0, 300)}`);
      return 1;
    }
  }
  return 0;
}

if (require.main === module) {
  try { process.exit(main(process.argv)); }
  catch (e) { console.error(`[orch] ERROR: ${String(e.message || e).slice(0, 300)}`); process.exit(1); }
}

module.exports = { parseBranch, splitSections, splitSectionsOccurrence, mergeRamSections, classifyBranch, discoverBranches, buildRows, hybridRamPlan, applyUnionCommit, isRamContextPath };
