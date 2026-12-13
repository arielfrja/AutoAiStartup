#!/usr/bin/env node
/* scripts/test/generate-mission-page-test.js — 3b mission-page generator verification.
 * Black-box: runs scripts/generate-mission-page.js against temp project-root
 * fixtures (no network) + the live repo read-only (output to a temp file).
 * Run: node scripts/test/generate-mission-page-test.js ; exits 0 + VERIFIED_PASS.
 *
 * Section [8] board source (fixture-portable, TASK-C7-06): the runtime board
 * (.agile_system/board.json) is gitignored, so a fresh clone has none and the
 * generator exits 2 there. Resolution order: $AUTOAI_TEST_PROJECT_ROOT (if
 * set, board REQUIRED there) -> live repo root IF .agile_system/board.json
 * exists (live mode, unchanged assertions) -> a temp fixture project root
 * (synthetic board/ceremony/telemetry/SSOT copy, agents/*.md stubs,
 * agent_workspaces stubs, docs/meetings fixtures). The mode is printed;
 * all counts are derived from that root's filesystem.
 */
'use strict';
const assert = require('assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..', '..');
const GEN = path.join(ROOT, 'scripts', 'generate-mission-page.js');
const tmpRoots = [];

let pass = 0;
const ok = (name, cond) => { assert.ok(cond, name); pass++; console.log(`  ✓ ${name}`); };

function runGen(projectRoot, out) {
  const args = [GEN, '--project-root', projectRoot];
  if (out) args.push('--out', out);
  return spawnSync(process.execPath, args, { encoding: 'utf8' });
}
function writeJson(root, rel, obj) {
  const p = path.join(root, rel);
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, JSON.stringify(obj, null, 1));
}
function meetingCountExpected(root) {
  try {
    return fs.readdirSync(path.join(root, 'docs', 'meetings'))
      .filter((n) => n.endsWith('.md') && n.includes('session')).length;
  } catch (_) { return 0; } // generator renders count 0 when the dir is absent
}
function workspaceCountExpected(root) {
  try {
    return fs.readdirSync(path.join(root, '.agile_system', 'agent_workspaces'), { withFileTypes: true })
      .filter((e) => e.isDirectory()).length;
  } catch (_) { return 0; }
}
function rosterCountExpected(root) {
  try {
    return fs.readdirSync(path.join(root, 'agents')).filter((n) => n.endsWith('.md')).length;
  } catch (_) { return 0; }
}
function countOccurrences(haystack, needle) { return haystack.split(needle).length - 1; }

function makeFixture() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'mission-page-test-'));
  tmpRoots.push(root);
  writeJson(root, '.agile_system/board.json', {
    columns: ['TODO', 'DONE'],
    tasks: [
      { id: 'T-1', state: 'DONE' }, { id: 'T-2', state: 'DONE' }, { id: 'T-3', state: 'CUSTOM_X' },
    ],
  });
  writeJson(root, '.agile_system/ceremony_state.json', {
    status: 'IN_SESSION_FIXTURE', name: 'micro_sync', started_at: '2026-01-01_0000',
    log: 'logs/ceremony.log', participants: ['alpha-agent'],
  });
  writeJson(root, '.agile_system/telemetry.json', { current: { bugs: 2, feedback_received: 1 } });
  writeJson(root, '.agile_system/github-project.json', {
    repo: 'acme/webapp',
    project: { owner: 'acme', owner_type: 'organization', number: 7, title: 'WebApp <Board>' },
    identity: { agent_apps: { 'alpha-agent': { app_slug: 'autoai-alpha-agent', status: 'verified' } } },
  });
  fs.mkdirSync(path.join(root, 'agents'), { recursive: true });
  fs.writeFileSync(path.join(root, 'agents', 'alpha-agent.md'), '# alpha\n');
  fs.writeFileSync(path.join(root, 'agents', 'beta-agent.md'), '# beta\n');
  fs.mkdirSync(path.join(root, '.agile_system', 'agent_workspaces', 'alpha_agent'), { recursive: true });
  fs.writeFileSync(path.join(root, '.agile_system', 'agent_workspaces', 'alpha_agent', 'context.md'), 'ram\n');
  fs.mkdirSync(path.join(root, '.agile_system', 'agent_workspaces', 'lonely_agent'), { recursive: true });
  fs.mkdirSync(path.join(root, 'docs', 'meetings'), { recursive: true });
  for (let i = 1; i <= 55; i++) {
    fs.writeFileSync(path.join(root, 'docs', 'meetings', `2026-03-${String(i).padStart(2, '0')}_session.md`), 'log\n');
  }
  fs.writeFileSync(path.join(root, 'docs', 'meetings', '2026-04-01_<script>_session.md'), 'log\n');
  fs.writeFileSync(path.join(root, 'docs', 'meetings', 'notes.md'), 'not a session meeting\n');
  return root;
}

function makeSection8Fixture() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'mission-page-section8-'));
  tmpRoots.push(root);
  writeJson(root, '.agile_system/board.json', {
    columns: ['TODO', 'DEV_EXECUTION', 'CLOSED'],
    tasks: [
      { id: 'LIVE-FIX-1', state: 'DEV_EXECUTION' },
      { id: 'LIVE-FIX-2', state: 'CLOSED' },
      { id: 'LIVE-FIX-3', state: 'CLOSED' },
    ],
  });
  writeJson(root, '.agile_system/ceremony_state.json', {
    status: 'IN_SESSION_FIXTURE_SECTION8', name: 'micro_sync', started_at: '2026-01-01_0000',
    log: 'logs/ceremony.log', participants: ['dev-agent'],
  });
  writeJson(root, '.agile_system/telemetry.json', { current: { bugs: 0, feedback_received: 0 } });
  // SSOT: copy the tracked instance SSOT from the repo when present (it is
  // committed, so it exists in a fresh clone); else a minimal synthetic SSOT
  // with an owner+number so exactly one external Project URL renders.
  const trackedSsot = path.join(ROOT, '.agile_system', 'github-project.json');
  const fixtureSsot = path.join(root, '.agile_system', 'github-project.json');
  if (fs.existsSync(trackedSsot)) {
    fs.mkdirSync(path.dirname(fixtureSsot), { recursive: true });
    fs.copyFileSync(trackedSsot, fixtureSsot);
  } else {
    writeJson(root, '.agile_system/github-project.json', {
      repo: 'acme/webapp',
      project: { owner: 'acme', owner_type: 'organization', number: 7, title: 'Fixture Board' },
      identity: { agent_apps: {} },
    });
  }
  fs.mkdirSync(path.join(root, 'agents'), { recursive: true });
  for (const a of ['dev-agent', 'qa-agent', 'ceo-agent']) {
    fs.writeFileSync(path.join(root, 'agents', `${a}.md`), `# ${a}\n`);
  }
  fs.mkdirSync(path.join(root, '.agile_system', 'agent_workspaces', 'alpha_agent'), { recursive: true });
  fs.writeFileSync(path.join(root, '.agile_system', 'agent_workspaces', 'alpha_agent', 'context.md'), 'ram\n');
  fs.mkdirSync(path.join(root, '.agile_system', 'agent_workspaces', 'beta_agent'), { recursive: true });
  fs.mkdirSync(path.join(root, 'docs', 'meetings'), { recursive: true });
  fs.writeFileSync(path.join(root, 'docs', 'meetings', '2026-01-01_session.md'), 'log\n');
  fs.writeFileSync(path.join(root, 'docs', 'meetings', '2026-01-02_session.md'), 'log\n');
  fs.writeFileSync(path.join(root, 'docs', 'meetings', 'notes.md'), 'not a session meeting\n');
  return root;
}

function resolveSection8Root() {
  const envRoot = process.env.AUTOAI_TEST_PROJECT_ROOT;
  if (envRoot) {
    const root = path.resolve(envRoot);
    if (!fs.existsSync(path.join(root, '.agile_system', 'board.json'))) {
      throw new Error(`AUTOAI_TEST_PROJECT_ROOT=${root} has no .agile_system/board.json — refusing to silently fall back to a fixture`);
    }
    return { mode: 'env', root };
  }
  if (fs.existsSync(path.join(ROOT, '.agile_system', 'board.json'))) return { mode: 'live', root: ROOT };
  return { mode: 'fixture', root: makeSection8Fixture() };
}

try {
  const fixture = makeFixture();
  const defaultOut = path.join(fixture, 'dashboard', 'mission.html');
  const customOut = path.join(fixture, 'custom', 'mission2.html');

  console.log('[1] generator runs on fixture (default out + --out), determinism');
  const r1 = runGen(fixture);
  ok('default-out run exit 0', r1.status === 0);
  ok('default out is <root>/dashboard/mission.html', fs.existsSync(defaultOut));
  const bytes1 = fs.readFileSync(defaultOut);
  const r2 = runGen(fixture, customOut);
  ok('--out run exit 0', r2.status === 0);
  const bytes2 = fs.readFileSync(customOut);
  const r3 = runGen(fixture);
  ok('re-run exit 0', r3.status === 0);
  ok('byte-identical across runs (--out vs default)', bytes1.equals(bytes2));
  ok('byte-identical on immediate re-run', bytes1.equals(fs.readFileSync(defaultOut)));

  const html = bytes1.toString('utf8');

  console.log('[2] external-reference scan (Project anchor is the only external URL)');
  ok('exactly one https:// occurrence', countOccurrences(html, 'https://') === 1);
  ok('no http:// at all', !html.includes('http://'));
  ok('no cdn. reference', !html.includes('cdn.'));
  ok('no <script tag', !/<script/i.test(html));
  ok('no <link tag', !/<link/i.test(html));
  const extRefs = html.match(/(?:src|href)\s*=\s*"https?:\/\/[^"]*"/g) || [];
  ok('exactly one external src/href', extRefs.length === 1);
  ok('the external ref is the org Project URL from SSOT',
    extRefs.length === 1 && extRefs[0].includes('href="https://github.com/orgs/acme/projects/7"'));

  console.log('[3] derived counts match the fixture filesystem');
  const expectedMeetings = meetingCountExpected(fixture);
  ok(`meetings count == *session*.md files (${expectedMeetings})`,
    html.includes(`Meetings count (docs/meetings/*session*.md): ${expectedMeetings}`));
  ok('workspace count == agent_workspaces/ dir count (2)',
    html.includes('Workspace count (.agile_system/agent_workspaces/ directories): 2'));
  ok('RAM count == context.md files (1)', html.includes('RAM files (context.md): 1'));
  ok('roster count == agents/*.md files (2)', html.includes('Roster count (agents/*.md): 2'));
  ok('meetings index capped at newest 50',
    (html.match(/<li><code>docs\/meetings\//g) || []).length === 50);
  ok('newest meeting listed first (script-named file, escaped)',
    html.indexOf('2026-04-01_') < html.indexOf('2026-03-55_session.md'));
  ok('oldest meetings fall off the 50-cap', !html.includes('2026-03-01_session.md'));

  console.log('[4] board / ceremony / telemetry / roster content');
  ok('ceremony state string renders', html.includes('IN_SESSION_FIXTURE'));
  ok('board count DONE=2', html.includes('<code>DONE</code></td><td>2</td>'));
  ok('board count TODO=0 (column with no tasks)', html.includes('<code>TODO</code></td><td>0</td>'));
  ok('unknown task state CUSTOM_X still counted', html.includes('<code>CUSTOM_X</code></td><td>1</td>'));
  ok('total tasks = 3', html.includes('<tr><th>Total tasks</th><th>3</th></tr>'));
  ok('quota N/A when no source provides it', html.includes('Quota utilization: N/A'));
  ok('mirror — GitHub is SOT label present', html.includes('mirror — GitHub is SOT'));
  ok('SSOT status renders for alpha-agent', html.includes('verified (autoai-alpha-agent)'));
  ok('beta-agent honestly not in SSOT', html.includes('not in SSOT'));
  ok('RAM path renders for alpha-agent',
    html.includes('.agile_system/agent_workspaces/alpha_agent/context.md'));

  console.log('[5] HTML escaping of file-derived text');
  ok('meeting filename <script> rendered escaped', html.includes('&lt;script&gt;'));
  ok('raw <script> nowhere in output', !html.includes('<script>'));
  ok('Project title <Board> rendered escaped', html.includes('WebApp &lt;Board&gt;') && !html.includes('<Board>'));

  console.log('[6] missing optional files render "unavailable", exit 0');
  const bare = fs.mkdtempSync(path.join(os.tmpdir(), 'mission-page-bare-'));
  tmpRoots.push(bare);
  writeJson(bare, '.agile_system/board.json', { columns: [], tasks: [] });
  const rBare = runGen(bare);
  ok('bare fixture (board only) exit 0', rBare.status === 0);
  const bareHtml = fs.readFileSync(path.join(bare, 'dashboard', 'mission.html'), 'utf8');
  ok('unavailable rendered for missing optionals', bareHtml.includes('unavailable'));
  ok('bare counts are zero-derived',
    bareHtml.includes('Meetings count (docs/meetings/*session*.md): 0') &&
    bareHtml.includes('Roster count (agents/*.md): 0'));

  console.log('[7] missing board.json exits 2 and writes nothing');
  const noBoard = fs.mkdtempSync(path.join(os.tmpdir(), 'mission-page-noboard-'));
  tmpRoots.push(noBoard);
  const rNo = runGen(noBoard);
  ok('exit code 2', rNo.status === 2);
  ok('no mission.html written', !fs.existsSync(path.join(noBoard, 'dashboard', 'mission.html')));

  console.log('[8] live-or-fixture repo: counts derived from the filesystem (roster-proof, no hardcoded numbers)');
  const { mode: section8Mode, root: section8Root } = resolveSection8Root();
  console.log(`  [mode] section-8 source: ${section8Mode} (${section8Root})`);
  const liveOut = fs.mkdtempSync(path.join(os.tmpdir(), 'mission-page-live-'));
  tmpRoots.push(liveOut);
  const liveFile = path.join(liveOut, 'mission.html');
  const rLive = runGen(section8Root, liveFile);
  ok(`${section8Mode} run exit 0`, rLive.status === 0);
  const liveHtml = fs.readFileSync(liveFile, 'utf8');
  ok('key sections present (ceremony/board/telemetry/meetings/roster + integrity)',
    ['id="ceremony"', 'id="board"', 'id="telemetry"', 'id="meetings"', 'id="roster"', 'id="integrity"']
      .every((s) => liveHtml.includes(s)));
  const liveMeetings = meetingCountExpected(section8Root);
  const liveWorkspaces = workspaceCountExpected(section8Root);
  const liveRoster = rosterCountExpected(section8Root);
  ok(`${section8Mode} meetings count == ${liveMeetings}`,
    liveHtml.includes(`Meetings count (docs/meetings/*session*.md): ${liveMeetings}`));
  ok(`${section8Mode} workspace count == ${liveWorkspaces}`,
    liveHtml.includes(`Workspace count (.agile_system/agent_workspaces/ directories): ${liveWorkspaces}`));
  ok(`${section8Mode} roster count == ${liveRoster} (derived from agents/, not hardcoded)`,
    liveHtml.includes(`Roster count (agents/*.md): ${liveRoster}`));
  const ceremonyPath = path.join(section8Root, '.agile_system', 'ceremony_state.json');
  if (fs.existsSync(ceremonyPath)) {
    const liveCeremony = JSON.parse(fs.readFileSync(ceremonyPath, 'utf8'));
    ok(`${section8Mode} ceremony status renders`, liveHtml.includes(String(liveCeremony.status)));
  } else {
    ok(`${section8Mode} ceremony unavailable when file absent`, liveHtml.includes('unavailable'));
  }
  // External-URL expectation derived from the SSOT at the target root: the
  // generator emits the Project anchor iff SSOT has owner + positive number
  // (1 in live/fixture modes where an SSOT is present, 0 without one).
  let expectedHttps = 0;
  const ssotPath = path.join(section8Root, '.agile_system', 'github-project.json');
  if (fs.existsSync(ssotPath)) {
    try {
      const ssot = JSON.parse(fs.readFileSync(ssotPath, 'utf8'));
      if (ssot.project && String(ssot.project.owner || '').trim() && Number(ssot.project.number) > 0) expectedHttps = 1;
    } catch (_) { /* unreadable SSOT renders no Project anchor */ }
  }
  ok(`${section8Mode} page external URL count == ${expectedHttps} (derived from SSOT)`,
    countOccurrences(liveHtml, 'https://') === expectedHttps);
  ok(`${section8Mode} page identifies as mission`, /mission/i.test(liveHtml));

  console.log('[9] guard status strip (TASK-C7-47): receipt fields render at top; absent receipt renders STALE');
  {
    // No receipt in the fixture root -> STALE strip, static (deterministic).
    const stripHtml = fs.readFileSync(defaultOut, 'utf8');
    ok('strip section present without receipt', stripHtml.includes('id="guard-strip"'));
    ok('strip verdict STALE without receipt', stripHtml.includes('verdict=<strong>STALE</strong>'));
    ok('strip pull FAIL without receipt', stripHtml.includes('pull=FAIL'));
    ok('strip precedes the header (top of page)',
      stripHtml.indexOf('id="guard-strip"') < stripHtml.indexOf('<header>'));
    // Fixture receipt -> strip renders its exact metadata fields.
    writeJson(fixture, '.agile_system/guard_receipt.json', {
      ts: '2026-12-13T10:00:00.000Z', mode: 'enforce', pull_ok: true,
      fetched_board_hash: 'abc123', findings: [], hooks_ran: ['dag'],
      verdict: 'would_skip', action: 'skip', strip_verdict: 'SKIP',
      next_floor_due: '2026-12-13T16:00:00.000Z',
    });
    writeJson(fixture, '.agile_system/micro_guard_state.json',
      { last_full_micro_at: '2026-12-13T10:00:00.000Z' });
    const rStrip = runGen(fixture, path.join(fixture, 'strip.html'));
    ok('strip run exit 0', rStrip.status === 0);
    const strip2 = fs.readFileSync(path.join(fixture, 'strip.html'), 'utf8');
    ok('strip generated_at == receipt ts', strip2.includes('generated_at=<time>2026-12-13T10:00:00.000Z</time>'));
    ok('strip verdict SKIP from receipt', strip2.includes('verdict=<strong>SKIP</strong>'));
    ok('strip findings none', strip2.includes('findings=none'));
    ok('strip pull OK', strip2.includes('pull=OK'));
    ok('strip next_floor_due from receipt', strip2.includes('next_floor_due=2026-12-13T16:00:00.000Z'));
    // Findings classes render (metadata only); a would_skip+fire receipt derives FULL.
    writeJson(fixture, '.agile_system/guard_receipt.json', {
      ts: '2026-12-13T11:00:00.000Z', mode: 'shadow', pull_ok: false,
      findings: [{ id: 'x1', class: 'churn_spike', source: 'inbox', entity_refs: [] },
        { id: 'x2', class: 'acceptance_ready', source: 'board', entity_refs: ['T-9'] }],
      verdict: 'fire', action: 'fire',
    });
    const rStrip2 = runGen(fixture, path.join(fixture, 'strip2.html'));
    ok('strip2 run exit 0', rStrip2.status === 0);
    const strip3 = fs.readFileSync(path.join(fixture, 'strip2.html'), 'utf8');
    ok('strip verdict FINDING derived from findings', strip3.includes('verdict=<strong>FINDING</strong>'));
    ok('strip lists finding classes', strip3.includes('findings=churn_spike, acceptance_ready'));
    ok('strip pull FAIL', strip3.includes('pull=FAIL'));
    ok('strip next_floor_due falls back to last_full+6h',
      strip3.includes('next_floor_due=2026-12-13T16:00:00.000Z'));
    // Re-run with the same receipt is byte-identical (determinism preserved).
    const rStrip3 = runGen(fixture, path.join(fixture, 'strip3.html'));
    ok('strip re-run exit 0', rStrip3.status === 0);
    ok('strip output byte-identical on re-run',
      fs.readFileSync(path.join(fixture, 'strip2.html')).equals(fs.readFileSync(path.join(fixture, 'strip3.html'))));
  }
} finally {
  for (const d of tmpRoots) {
    try { fs.rmSync(d, { recursive: true, force: true }); } catch (_) { /* best-effort cleanup */ }
  }
}

console.log(`\nRESULT: PASS=${pass} FAIL=0`);
console.log('VERIFIED_PASS');
