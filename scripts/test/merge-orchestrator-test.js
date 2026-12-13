#!/usr/bin/env node
/* scripts/test/merge-orchestrator-test.js — T4 merge orchestrator (fixture git
 * repo + stub gh; token via --token-file fixture, never a real credential). */
'use strict';
const assert = require('assert');
const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const { parseBranch, mergeRamSections, classifyBranch, hybridRamPlan, splitSectionsOccurrence } = require('../merge-orchestrator.js');

const ROOT = path.join(__dirname, '..', '..');
let pass = 0;
const ok = (name, cond) => { assert.ok(cond, name); pass++; console.log(`  ✓ ${name}`); };

function git(cwd, ...args) {
  return execFileSync('git', args, { cwd, encoding: 'utf8', env: { ...process.env, GIT_AUTHOR_NAME: 'fixture', GIT_AUTHOR_EMAIL: 'f@fixture.invalid', GIT_COMMITTER_NAME: 'fixture', GIT_COMMITTER_EMAIL: 'f@fixture.invalid' } }).trim();
}

console.log('[1] pure helpers: parseBranch + RAM section union/conflict');
ok('parseBranch splits agent/task', JSON.stringify(parseBranch('agent/dev-agent/EPIC-1-T4')) ===
  JSON.stringify({ branch: 'agent/dev-agent/EPIC-1-T4', agent: 'dev-agent', taskId: 'EPIC-1-T4' }));
ok('non-agent branch rejected', parseBranch('main') === null);
{
  const base = '# RAM\n\n## Notes\nbase note\n';
  const main = base + '\n## Lessons Main\nmain lesson\n';
  const branch = base + '\n## Lessons Branch\nbranch lesson\n';
  const u = mergeRamSections(base, main, branch);
  ok('union: both appends present, no conflict', !u.conflict && u.merged.includes('main lesson') && u.merged.includes('branch lesson'));
  const c = mergeRamSections(base, base.replace('base note', 'main edit'), base.replace('base note', 'branch edit'));
  ok('same-heading divergent edits conflict', c.conflict === true && c.conflicts.includes('Notes'));
}

console.log('[2] fixture repo + stub gh: list classification');
const tmp = fs.mkdtempSync(path.join(ROOT, '.agile_system', '.orch-test-'));
try {
  const bare = path.join(tmp, 'origin.git');
  const seed = path.join(tmp, 'seed');
  execFileSync('git', ['init', '--bare', bare], { encoding: 'utf8' });
  fs.mkdirSync(path.join(seed, '.agile_system', 'agent_workspaces', 'dev_agent'), { recursive: true });
  fs.mkdirSync(path.join(seed, '.agile_system', 'agent_workspaces', 'qa_agent'), { recursive: true });
  git(seed, 'init', '-b', 'main');
  fs.writeFileSync(path.join(seed, 'README.md'), 'line1\n');
  fs.writeFileSync(path.join(seed, '.agile_system', 'agent_workspaces', 'dev_agent', 'context.md'), '# RAM\n\n## Notes\nbase note\n\n## Working Variables\nbase vars\n\n## Immediate Next Action\nbase next\n');
  fs.writeFileSync(path.join(seed, '.agile_system', 'agent_workspaces', 'qa_agent', 'context.md'), '# RAM\n\n## Notes\nbase note\n');
  git(seed, 'add', '-A'); git(seed, 'commit', '-m', 'base');
  git(seed, 'remote', 'add', 'origin', bare); git(seed, 'push', '-u', 'origin', 'main');
  // TASK-A clean branch + RAM append
  git(seed, 'checkout', '-b', 'agent/dev-agent/TASK-A');
  fs.writeFileSync(path.join(seed, 'a.txt'), 'a\n');
  fs.appendFileSync(path.join(seed, '.agile_system', 'agent_workspaces', 'dev_agent', 'context.md'), '\n## Ceremony Digest (micro_sync TASK-A)\nbranch lesson\n');
  git(seed, 'add', '-A'); git(seed, 'commit', '-m', 'task A');
  // TASK-C merged into main
  git(seed, 'checkout', 'main');
  const cBranch = git(seed, 'checkout', '-b', 'agent/dev-agent/TASK-C');
  fs.writeFileSync(path.join(seed, 'c.txt'), 'c\n'); git(seed, 'add', '-A'); git(seed, 'commit', '-m', 'task C');
  git(seed, 'checkout', 'main'); git(seed, 'merge', '--no-edit', 'agent/dev-agent/TASK-C');
  // main RAM append (after TASK-A branched)
  fs.appendFileSync(path.join(seed, '.agile_system', 'agent_workspaces', 'dev_agent', 'context.md'), '\n## Ceremony Digest (micro_sync MAIN)\nmain lesson\n');
  fs.writeFileSync(path.join(seed, 'README.md'), 'line1-main\n');
  { const dc = path.join(seed, '.agile_system', 'agent_workspaces', 'dev_agent', 'context.md');
    fs.writeFileSync(dc, fs.readFileSync(dc, 'utf8').replace('base next', 'main next action')); }
  fs.writeFileSync(path.join(seed, '.agile_system', 'agent_workspaces', 'qa_agent', 'context.md'), '# RAM\n\n## Notes\nmain edit\n');
  git(seed, 'commit', '-am', 'main opposing edits'); git(seed, 'push', 'origin', 'main');
  // TASK-B conflict branch from original base (same README line + RAM heading)
  git(seed, 'checkout', '-b', 'agent/qa-agent/TASK-B', git(seed, 'rev-list', '--max-parents=0', 'main'));
  fs.writeFileSync(path.join(seed, 'README.md'), 'conflict-branch\n');
  fs.writeFileSync(path.join(seed, '.agile_system', 'agent_workspaces', 'qa_agent', 'context.md'), '# RAM\n\n## Notes\nbranch edit\n');
  git(seed, 'add', '-A'); git(seed, 'commit', '-m', 'task B conflict');
  // TASK-E: disjoint canonical edit (Working Variables) vs main's Immediate edit -> merge-file clean
  git(seed, 'checkout', '-b', 'agent/dev-agent/TASK-E', git(seed, 'rev-list', '--max-parents=0', 'main'));
  { const dc = path.join(seed, '.agile_system', 'agent_workspaces', 'dev_agent', 'context.md');
    fs.writeFileSync(dc, fs.readFileSync(dc, 'utf8').replace('base vars', 'branch vars')); }
  git(seed, 'add', '-A'); git(seed, 'commit', '-m', 'task E canonical edit');
  git(seed, 'checkout', 'main');
  // TASK-D clean branch after B
  git(seed, 'checkout', '-b', 'agent/qa-agent/TASK-D', 'main');
  fs.writeFileSync(path.join(seed, 'd.txt'), 'd\n'); git(seed, 'add', '-A'); git(seed, 'commit', '-m', 'task D');
  git(seed, 'checkout', 'main');

  // fixture project = seed (has origin bare + branches)
  fs.writeFileSync(path.join(seed, '.agile_system', 'board.json'), JSON.stringify({ tasks: ['TASK-A', 'TASK-B', 'TASK-C', 'TASK-D', 'TASK-E'].map(id => ({ id, state: 'CLOSED' })) }));
  // stub gh
  const stubDir = path.join(tmp, 'stub'); fs.mkdirSync(stubDir);
  const stub = path.join(stubDir, 'gh-stub.js');
  fs.writeFileSync(stub, `#!${process.execPath}
const fs=require('fs'), path=require('path');
const dir=process.env.GH_STUB_DIR;
const log=path.join(dir,'calls.log');
fs.appendFileSync(log, process.argv.slice(2).join(' ') + ' GH_TOKEN_SET=' + (process.env.GH_TOKEN?'yes':'no') + '\\n');
const prsFile=path.join(dir,'prs.json');
let prs={}; try{ prs=JSON.parse(fs.readFileSync(prsFile,'utf8')); }catch{}
const args=process.argv.slice(2);
function save(){ fs.writeFileSync(prsFile, JSON.stringify(prs)); }
if(args[0]==='pr' && args[1]==='list'){
  const head=args[args.indexOf('--head')+1];
  const rows=Object.values(prs).filter(p=>p.head===head);
  console.log(JSON.stringify(rows)); process.exit(0);
}
if(args[0]==='pr' && args[1]==='create'){
  const head=args[args.indexOf('--head')+1];
  const n=100+Object.keys(prs).length;
  prs[head]={number:n,state:'OPEN',reviewDecision:'REVIEW_REQUIRED',head,url:'https://github.com/fixture/repo/pull/'+n,mergedBy:null};
  save(); console.log('https://github.com/fixture/repo/pull/'+n); process.exit(0);
}
if(args[0]==='pr' && args[1]==='merge'){
  const num=Number(args[2]);
  const ent=Object.values(prs).find(p=>p.number===num);
  if(!ent){ console.error('no such PR'); process.exit(1); }
  if(ent.reviewDecision!=='APPROVED'){ console.error('Pull request is not mergeable: base branch policy prohibits'); process.exit(1); }
  ent.state='MERGED'; ent.mergedBy={login:'autoai-devops-agent[bot]'}; save();
  console.log('Merged'); process.exit(0);
}
if(args[0]==='pr' && args[1]==='view'){
  const num=Number(args[2]);
  const ent=Object.values(prs).find(p=>p.number===num);
  console.log(JSON.stringify(ent||{state:'OPEN',mergedBy:null})); process.exit(0);
}
if(args[0]==='issue' && args[1]==='list'){
  const search=args.join(' ');
  const m=search.match(/(TASK-[A-D])/);
  console.log(JSON.stringify(m?[{number:900,title:'['+m[1]+'] fixture',url:'https://github.com/fixture/repo/issues/900'}]:[])); process.exit(0);
}
console.log('stub-unhandled'); process.exit(0);
`);
  fs.chmodSync(stub, 0o755);
  fs.chmodSync(stub, 0o755);
  fs.writeFileSync(path.join(stubDir, 'prs.json'), JSON.stringify({
    'agent/dev-agent/TASK-C': { number: 55, state: 'MERGED', reviewDecision: 'APPROVED', head: 'agent/dev-agent/TASK-C', url: 'https://github.com/fixture/repo/pull/55', mergedBy: { login: 'autoai-devops-agent[bot]' } }
  }));
  const tokenFile = path.join(tmp, 'token.txt'); fs.writeFileSync(tokenFile, 'stub-token-not-real');
  const orch = path.join(ROOT, 'scripts', 'merge-orchestrator.js');
  const run = (args, extraEnv = {}) => {
    try {
      const out = execFileSync('node', [orch, '--project-root', seed, '--repo', 'fixture/repo', '--gh-bin', stub, '--token-file', tokenFile, ...args],
        { encoding: 'utf8', env: { ...process.env, GH_STUB_DIR: stubDir, ...extraEnv } });
      return { code: 0, out };
    } catch (e) { return { code: e.status || 1, out: String(e.stdout || '') + String(e.stderr || '') }; }
  };
  const calls = () => fs.existsSync(path.join(stubDir, 'calls.log')) ? fs.readFileSync(path.join(stubDir, 'calls.log'), 'utf8') : '';
  const remoteHas = branch => { try { execFileSync('git', ['ls-remote', '--heads', bare, branch], { encoding: 'utf8' }); return execFileSync('git', ['ls-remote', '--heads', bare, branch], { encoding: 'utf8' }).trim().length > 0; } catch { return false; } };

  const list = run(['list']);
  ok('list: TASK-A no-pr', /TASK-A.*status=no-pr/.test(list.out));
  ok('list: TASK-B blocked (content-conflict)', /TASK-B.*status=blocked/.test(list.out));
  ok('list: TASK-C merged', /TASK-C.*status=merged/.test(list.out));
  ok('list: TASK-D no-pr', /TASK-D.*status=no-pr/.test(list.out));

  console.log('[2b] list --json (TASK-C7-49): machine-readable rows, human table unchanged');
  {
    const listJson = run(['list', '--json']);
    let parsed = null;
    try { parsed = JSON.parse(listJson.out.trim()); } catch { /* assert below fails */ }
    ok('list --json: exit 0 + parseable {repo,base,branches}', listJson.code === 0 && !!parsed && parsed.repo === 'fixture/repo' && parsed.base === 'main' && Array.isArray(parsed.branches));
    ok('list --json: compact single-line output (bounded when logged once)', listJson.out.trim().split('\n').length === 1);
    const byTask = id => (parsed.branches || []).find(r => r.taskId === id) || {};
    const a = byTask('TASK-A'), b = byTask('TASK-B'), c = byTask('TASK-C'), d = byTask('TASK-D');
    ok('list --json: TASK-A row shape (branch/agent/taskId/boardState/ahead/pr/ram/status)',
      a.branch === 'agent/dev-agent/TASK-A' && a.agent === 'dev-agent' && a.boardState === 'CLOSED' &&
      a.ahead > 0 && a.pr === null && typeof a.ram === 'string' && a.status === 'no-pr');
    ok('list --json: TASK-B blocked + TASK-C merged rows preserved',
      b.status === 'blocked' && c.status === 'merged' && c.pr && c.pr.state === 'MERGED' && c.pr.number === 55);
    ok('list --json: TASK-D no-pr row present', d.status === 'no-pr');
    ok('list --json: no human [list] table header leaked into stdout', !listJson.out.includes('[list]'));
  }

  const dryOpen = run(['open']);
  ok('open dry-run: no pr create calls', !calls().includes('pr create'));
  ok('open dry-run: nothing pushed', !remoteHas('agent/dev-agent/TASK-A'));

  const applied = run(['open', '--apply'], { AUTOAI_ORCH_APPLY: '1' });
  ok('open apply exits 1 by design (stopped at later blocked branch)', applied.code === 1 && applied.out.includes('STOP blocked agent/qa-agent/TASK-B'));
  ok('open apply pushed TASK-A + created PR', remoteHas('agent/dev-agent/TASK-A') && calls().includes('pr create'));
  ok('open apply stopped at TASK-B conflict (TASK-D untouched: not pushed, no PR created)', !remoteHas('agent/qa-agent/TASK-D') && !calls().split('\n').some(l => l.includes('pr create') && l.includes('TASK-D')));
  const createsAfterFirst = (calls().match(/pr create/g) || []).length;
  const again = run(['open', '--apply'], { AUTOAI_ORCH_APPLY: '1' });
  ok('open re-run idempotent (no second create for TASK-A)', (calls().match(/pr create/g) || []).length === createsAfterFirst);

  const dryMerge = run(['merge']);
  ok('merge dry-run: no merge calls', !calls().includes('pr merge'));
  const neg = run(['merge', '--apply'], { AUTOAI_ORCH_APPLY: '1' });
  ok('merge without approval refused (exit!=0, no merge call)', neg.code !== 0 && !calls().includes('pr merge'));

  const prsPath = path.join(stubDir, 'prs.json');
  const prs = JSON.parse(fs.readFileSync(prsPath, 'utf8'));
  prs['agent/dev-agent/TASK-A'].reviewDecision = 'APPROVED';
  fs.writeFileSync(prsPath, JSON.stringify(prs));
  const mergedRun = run(['merge', '--apply', '--task', 'TASK-A'], { AUTOAI_ORCH_APPLY: '1' });
  ok('merge APPROVED: succeeds', mergedRun.code === 0 && calls().includes('pr merge'));
  const prsAfter = JSON.parse(fs.readFileSync(prsPath, 'utf8'));
  ok('stub PR state MERGED by devops bot', prsAfter['agent/dev-agent/TASK-A'].state === 'MERGED');

console.log('[3] hybrid RAM plan (c/a/b/d) direct + union commit on TASK-A');
{
  const planE = hybridRamPlan(seed, 'main', 'agent/dev-agent/TASK-E');
  const fE = planE.files.find(f => f.path.endsWith('dev_agent/context.md'));
  ok('(a) disjoint canonical edits merge clean via merge-file', fE && fE.action === 'merge-file' && fE.content.includes('branch vars') && fE.content.includes('main next action'));
  const planA = hybridRamPlan(seed, 'main', 'agent/dev-agent/TASK-A');
  const fA = planA.files.find(f => f.path.endsWith('dev_agent/context.md'));
  ok('(b) digest appends union (both lessons present)', !planA.conflict && fA && fA.content.includes('branch lesson') && fA.content.includes('main lesson'));
  const dup = mergeRamSections('# R\n\n## Ceremony Digest (x)\none\n', '# R\n\n## Ceremony Digest (x)\none\n\n## Ceremony Digest (x)\ntwo\n', '# R\n\n## Ceremony Digest (x)\none\n\n## Ceremony Digest (x)\nthree\n');
  ok('occurrence-indexed duplicate digest headings preserved', !dup.conflict && dup.merged.includes('two') && dup.merged.includes('three'));
}
console.log('[4] union commit pushed on TASK-A branch (bare origin)');
{
  const bareFile = execFileSync('git', ['--git-dir', bare, 'show', 'agent/dev-agent/TASK-A:.agile_system/agent_workspaces/dev_agent/context.md'], { encoding: 'utf8' });
  ok('bare TASK-A RAM contains both digest lessons', bareFile.includes('branch lesson') && bareFile.includes('main lesson'));
  const logLine = execFileSync('git', ['--git-dir', bare, 'log', '-1', '--format=%an|%ae|%cn|%ce|%s', 'agent/dev-agent/TASK-A'], { encoding: 'utf8' }).trim();
  ok('union commit: author=branch tip author, committer=devops bot, msg=RAM union-merge', logLine.includes('f@fixture.invalid') && logLine.includes('autoai-devops-agent[bot]@users.noreply.github.com') && logLine.includes('RAM union-merge for TASK-A'));
}
console.log('[5] Closes# template with --task');
{
  const before = (calls().match(/pr create/g) || []).length;
  const r = run(['open', '--apply', '--task', 'TASK-D'], { AUTOAI_ORCH_APPLY: '1' });
  ok('open --task TASK-D creates PR with Closes #900 line', r.code === 0 && calls().includes('Closes #900'));
  ok('no duplicate creates beyond TASK-D', (calls().match(/pr create/g) || []).length === before + 1);
}

} finally { fs.rmSync(tmp, { recursive: true, force: true }); }

console.log(`\nRESULT: PASS=${pass} FAIL=0`);
console.log('VERIFIED_PASS');
