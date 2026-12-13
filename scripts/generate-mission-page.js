#!/usr/bin/env node
/**
 * scripts/generate-mission-page.js — generated thin mission page (Control Tower retirement 3b).
 *
 * Reads file-derived truth only (no server, no network):
 *   .agile_system/ceremony_state.json, telemetry.json, board.json (required),
 *   .agile_system/guard_receipt.json + micro_guard_state.json (TASK-C7-47
 *   status strip, optional — see below),
 *   .agile_system/github-project.json (SSOT: repo + Project URL/title + agent_apps),
 *   quota from telemetry.current.quota block (TASK-C7-18 R1; null = unknown — stale snapshot never presented as current),
 *   docs/meetings session .md listing, .agile_system/agent_workspaces context.md
 *   listing, and the agents/ directory listing (roster is derived, never hardcoded).
 *
 * Emits one self-contained HTML file (inline CSS only, zero external requests;
 * the GitHub Project deep-link anchor is the single allowed external URL).
 * Output is deterministic: sorted entries, no volatile timestamps, so re-runs
 * are byte-identical. All file-derived text is HTML-escaped.
 *
 * Guard status strip (TASK-C7-47, UX amendment): the first section on the
 * page renders the latest guard receipt — generated_at (the receipt ts,
 * never wall-clock now, preserving determinism), verdict
 * (SKIP/FINDING/FULL from receipt.strip_verdict, else derived), finding
 * classes (metadata only), pull OK/FAIL, and next_floor_due (receipt
 * value, else last_full_micro_at+6h from guard state). With no receipt
 * the strip renders verdict STALE instead of silently looking current.
 * A generator FAILURE is handled by the caller (ceremony-run guard tick
 * overwrites mission.html with a minimal FAIL page) — this script still
 * exits 2 writing nothing when board.json is missing, by contract.
 *
 * Missing optional files render as "unavailable" and exit 0. A missing or
 * unreadable board.json is fatal (exit 2): counts are the point of the page.
 *
 * Usage:
 *   node scripts/generate-mission-page.js [--project-root DIR] [--out FILE]
 * Defaults: project-root = current working directory, out = <root>/dashboard/mission.html.
 * Zero external dependencies (Node built-ins only), CommonJS like siblings.
 */
'use strict';
const fs = require('fs');
const path = require('path');

const USAGE = 'Usage: node scripts/generate-mission-page.js [--project-root DIR] [--out FILE]';

function escapeHtml(v) {
  return String(v == null ? '' : v)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function readJsonOptional(file) {
  try {
    const parsed = JSON.parse(fs.readFileSync(file, 'utf8'));
    return parsed && typeof parsed === 'object' ? parsed : null;
  } catch (_) {
    return null;
  }
}

function listEntries(dir) {
  try {
    return fs.readdirSync(dir, { withFileTypes: true });
  } catch (_) {
    return null; // null = directory unavailable (distinct from empty)
  }
}

function stableStringify(v) {
  if (v === null || typeof v !== 'object') return JSON.stringify(v);
  if (Array.isArray(v)) return '[' + v.map(stableStringify).join(',') + ']';
  return '{' + Object.keys(v).sort().map((k) => JSON.stringify(k) + ':' + stableStringify(v[k])).join(',') + '}';
}

function parseArgs(argv) {
  const opts = { projectRoot: process.cwd(), out: null };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--project-root' || a === '--out') {
      const val = argv[i + 1];
      if (!val || val.startsWith('--')) throw new Error(`missing value for ${a}`);
      if (a === '--project-root') opts.projectRoot = val; else opts.out = val;
      i++;
    } else if (a.startsWith('--project-root=')) {
      opts.projectRoot = a.slice('--project-root='.length);
      if (!opts.projectRoot) throw new Error('missing value for --project-root');
    } else if (a.startsWith('--out=')) {
      opts.out = a.slice('--out='.length);
      if (!opts.out) throw new Error('missing value for --out');
    } else if (a === '--help' || a === '-h') {
      console.log(USAGE);
      process.exit(0);
    } else {
      throw new Error(`unknown argument: ${a}`);
    }
  }
  return opts;
}

function buildProjectUrl(ssot) {
  if (!ssot || !ssot.project || typeof ssot.project !== 'object') return null;
  const owner = String(ssot.project.owner || '').trim();
  const number = Number(ssot.project.number);
  if (!owner || !Number.isInteger(number) || number <= 0) return null;
  const kind = /org/i.test(String(ssot.project.owner_type || '')) ? 'orgs' : 'users';
  return `https://github.com/${kind}/${encodeURIComponent(owner)}/projects/${number}`;
}

function parseSnapshotTime(v) {
  // system_snapshot saved_at shape: 2026-08-04_1039 (local, minute precision)
  if (typeof v !== 'string') return null;
  const m = v.trim().match(/^(\d{4})-(\d{2})-(\d{2})_(\d{2})(\d{2})$/);
  const d = m ? new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5])) : new Date(v);
  return Number.isNaN(d.getTime()) ? null : d;
}

function resolveQuota(telemetry, snapshot) {
  const cur = telemetry && telemetry.current && typeof telemetry.current === 'object'
    ? telemetry.current : null;
  const block = cur && cur.quota && typeof cur.quota === 'object' ? cur.quota : null;
  if (block) {
    // TASK-C7-18: derivation-owned quota block is authoritative.
    // utilization null (stale_snapshot / unavailable / github-only) renders
    // N/A — never fall through to the snapshot value.
    if (block.source === 'github_api_rate_limit') return null;
    return (typeof block.utilization === 'number' && Number.isFinite(block.utilization))
      ? { value: block.utilization, source: block.source }
      : null;
  }
  const candidates = [
    [telemetry && telemetry.quota_utilization, 'telemetry.json'],
    [cur && cur.quota_utilization, 'telemetry.json'],
  ];
  for (const [value, source] of candidates) {
    if (typeof value === 'number' && Number.isFinite(value)) return { value, source };
  }
  // Legacy snapshot fallback: only a FRESH snapshot may pose as current
  // (< 24h old). The 2026-08-04 snapshot therefore renders N/A (R1).
  const savedAt = snapshot && parseSnapshotTime(snapshot.saved_at);
  if (snapshot && typeof snapshot.quota_utilization === 'number' && Number.isFinite(snapshot.quota_utilization)
      && savedAt && (Date.now() - savedAt.getTime()) <= 24 * 3600000) {
    return { value: snapshot.quota_utilization, source: 'system_snapshot.json (fresh)' };
  }
  return null;
}

function unavailable() {
  return '<p><em>unavailable</em></p>';
}

function guardStripFields(receipt, guardState) {
  const fallbackFloor = () => {
    const lf = guardState && guardState.last_full_micro_at;
    const ms = typeof lf === 'string' ? Date.parse(lf) : NaN;
    return Number.isNaN(ms) ? 'unavailable' : new Date(ms + 6 * 3600000).toISOString();
  };
  if (!receipt || typeof receipt !== 'object') {
    return { generated_at: 'unavailable', verdict: 'STALE', findings: 'unavailable', pull: 'FAIL', next_floor_due: fallbackFloor() };
  }
  const findings = Array.isArray(receipt.findings) ? receipt.findings : [];
  const classes = [...new Set(findings.map((f) => f && typeof f.class === 'string' ? f.class : '').filter(Boolean))];
  let verdict = typeof receipt.strip_verdict === 'string' ? receipt.strip_verdict : '';
  if (!['SKIP', 'FINDING', 'FULL'].includes(verdict)) {
    if (receipt.verdict === 'would_skip') verdict = receipt.action === 'fire' ? 'FULL' : 'SKIP';
    else verdict = classes.length ? 'FINDING' : 'FULL';
  }
  return {
    generated_at: typeof receipt.ts === 'string' && receipt.ts ? receipt.ts : 'unavailable',
    verdict,
    findings: classes.length ? classes.join(', ') : 'none',
    pull: receipt.pull_ok === true ? 'OK' : 'FAIL',
    next_floor_due: typeof receipt.next_floor_due === 'string' && receipt.next_floor_due ? receipt.next_floor_due : fallbackFloor(),
  };
}

function buildHtml(root, board, ceremony, telemetry, snapshot, ssot, receipt, guardState) {
  const agile = path.join(root, '.agile_system');

  // --- meetings: newest 50, newest first (filename order is chronological), sorted = deterministic
  const meetingEntries = listEntries(path.join(root, 'docs', 'meetings'));
  const meetingNames = meetingEntries === null ? null
    : meetingEntries.filter((e) => e.isFile() && e.name.endsWith('.md') && e.name.includes('session'))
      .map((e) => e.name).sort();
  const meetingCount = meetingNames === null ? 0 : meetingNames.length;
  const meetingShown = meetingNames === null ? [] : meetingNames.slice().reverse().slice(0, 50);

  // --- workspaces: directory listing (derived counts, never hardcoded)
  const wsEntries = listEntries(path.join(agile, 'agent_workspaces'));
  const workspaceDirs = wsEntries === null ? [] : wsEntries.filter((e) => e.isDirectory()).map((e) => e.name).sort();
  const ramByDir = new Map();
  let ramCount = 0;
  for (const dir of workspaceDirs) {
    const has = fs.existsSync(path.join(agile, 'agent_workspaces', dir, 'context.md'));
    ramByDir.set(dir, has);
    if (has) ramCount++;
  }

  // --- roster: derived from agents/ listing + SSOT agent_apps status
  const agentEntries = listEntries(path.join(root, 'agents'));
  const agentFiles = agentEntries === null ? [] : agentEntries
    .filter((e) => e.isFile() && e.name.endsWith('.md')).map((e) => e.name).sort();
  const agentApps = ssot && ssot.identity && ssot.identity.agent_apps && typeof ssot.identity.agent_apps === 'object'
    ? ssot.identity.agent_apps : null;

  const projectUrl = buildProjectUrl(ssot);
  const projectTitle = ssot && ssot.project && ssot.project.title ? String(ssot.project.title) : null;
  const repo = ssot && ssot.repo ? String(ssot.repo) : null;

  // --- board counts by state: canonical column order first, unknown states sorted after
  const tasks = Array.isArray(board.tasks) ? board.tasks : [];
  const counts = new Map();
  for (const t of tasks) {
    const s = t && t.state != null ? String(t.state) : '(none)';
    counts.set(s, (counts.get(s) || 0) + 1);
  }
  const orderedStates = [];
  if (Array.isArray(board.columns)) {
    for (const c of board.columns) {
      const s = String(c);
      if (!orderedStates.includes(s)) orderedStates.push(s);
    }
  }
  for (const s of Array.from(counts.keys()).sort()) {
    if (!orderedStates.includes(s)) orderedStates.push(s);
  }

  const quota = resolveQuota(telemetry, snapshot);

  const lines = [];
  lines.push('<!DOCTYPE html>');
  lines.push('<!-- GENERATED — do not hand-edit. Regenerate: node scripts/generate-mission-page.js -->');
  lines.push('<html lang="en">');
  lines.push('<head>');
  lines.push('<meta charset="utf-8">');
  lines.push('<meta name="viewport" content="width=device-width, initial-scale=1">');
  lines.push(`<title>${escapeHtml(projectTitle || 'AutoAiStartup')} — mission</title>`);
  lines.push('<style>');
  lines.push('body{font-family:system-ui,sans-serif;margin:1rem;line-height:1.45;color:#111;background:#fff}');
  lines.push('code{font-family:ui-monospace,monospace;font-size:.9em}table{border-collapse:collapse;margin:.5rem 0}');
  lines.push('th,td{border:1px solid #999;padding:.3rem .6rem;text-align:left}section{margin:1.5rem 0}h2{margin-bottom:.4rem}');
  lines.push('</style>');
  lines.push('</head>');
  lines.push('<body id="mission">');

  // guard status strip (TASK-C7-47): alive/last-check/why/next-floor at a glance
  const strip = guardStripFields(receipt, guardState);
  lines.push('<section id="guard-strip">');
  lines.push(`<p>Guard: generated_at=<time>${escapeHtml(strip.generated_at)}</time> · verdict=<strong>${escapeHtml(strip.verdict)}</strong> · findings=${escapeHtml(strip.findings)} · pull=${escapeHtml(strip.pull)} · next_floor_due=${escapeHtml(strip.next_floor_due)}</p>`);
  lines.push('</section>');

  // header: Project deep-link (the one allowed external URL) + mirror label
  lines.push('<header>');
  lines.push(`<h1>Mission${projectTitle ? ' — ' + escapeHtml(projectTitle) : ''}</h1>`);
  if (projectUrl) {
    lines.push(`<p>GitHub Project: <a href="${escapeHtml(projectUrl)}">${escapeHtml(projectTitle || projectUrl)}</a></p>`);
  } else {
    lines.push('<p>GitHub Project: <em>unavailable</em></p>');
  }
  if (repo) lines.push(`<p>Repository: <code>${escapeHtml(repo)}</code></p>`);
  lines.push('<p><strong>mirror — GitHub is SOT</strong> — read-only generated snapshot; board mutations happen in GitHub / Termux files.</p>');
  lines.push('</header>');

  // ceremony state
  lines.push('<section id="ceremony">');
  lines.push('<h2>Ceremony state</h2>');
  if (!ceremony) {
    lines.push(unavailable());
  } else {
    lines.push('<dl>');
    const fields = [
      ['Status', ceremony.status], ['Name', ceremony.name], ['Started', ceremony.started_at], ['Log', ceremony.log],
    ];
    for (const [label, value] of fields) {
      lines.push(`<dt>${label}</dt><dd>${value == null || value === '' ? 'N/A' : escapeHtml(value)}</dd>`);
    }
    const parts = Array.isArray(ceremony.participants) ? ceremony.participants.join(', ') : '';
    lines.push(`<dt>Participants</dt><dd>${parts ? escapeHtml(parts) : 'N/A'}</dd>`);
    lines.push('</dl>');
  }
  lines.push('</section>');

  // board snapshot counts by state
  lines.push('<section id="board">');
  lines.push('<h2>Board snapshot</h2>');
  lines.push('<p>Counts by state (mirror):</p>');
  lines.push('<table>');
  lines.push('<tr><th>State</th><th>Count</th></tr>');
  for (const s of orderedStates) {
    lines.push(`<tr><td><code>${escapeHtml(s)}</code></td><td>${counts.get(s) || 0}</td></tr>`);
  }
  lines.push(`<tr><th>Total tasks</th><th>${tasks.length}</th></tr>`);
  lines.push('</table>');
  lines.push('</section>');

  // telemetry summary + quota (N/A unless genuinely sourced)
  lines.push('<section id="telemetry">');
  lines.push('<h2>Telemetry</h2>');
  if (!telemetry) {
    lines.push(unavailable());
  } else {
    const src = telemetry.current && typeof telemetry.current === 'object' && !Array.isArray(telemetry.current)
      ? telemetry.current : telemetry;
    lines.push('<ul>');
    for (const k of Object.keys(src).sort()) {
      const v = src[k];
      const rendered = v === null || typeof v !== 'object' ? String(v) : stableStringify(v);
      lines.push(`<li><code>${escapeHtml(k)}</code>: ${escapeHtml(rendered)}</li>`);
    }
    if (Array.isArray(telemetry.sprints)) lines.push(`<li>Sprints recorded: ${telemetry.sprints.length}</li>`);
    lines.push('</ul>');
  }
  lines.push(quota
    ? `<p>Quota utilization: ${escapeHtml(quota.value)} (${escapeHtml(quota.source)})</p>`
    : '<p>Quota utilization: N/A</p>');
  lines.push('</section>');

  // meetings index: newest 50, newest first, repo-relative paths
  lines.push('<section id="meetings">');
  lines.push('<h2>Meetings index</h2>');
  if (meetingNames === null) {
    lines.push(unavailable());
  } else if (meetingShown.length === 0) {
    lines.push('<p>none found</p>');
  } else {
    lines.push('<ul>');
    for (const name of meetingShown) {
      lines.push(`<li><code>docs/meetings/${escapeHtml(name)}</code></li>`);
    }
    lines.push('</ul>');
  }
  lines.push('</section>');

  // agent roster: agents/ listing + per-agent RAM path + SSOT status
  lines.push('<section id="roster">');
  lines.push('<h2>Agent roster</h2>');
  if (agentEntries === null) {
    lines.push(unavailable());
  } else {
    lines.push('<table>');
    lines.push('<tr><th>Agent</th><th>File</th><th>RAM (context.md)</th><th>SSOT status</th></tr>');
    for (const file of agentFiles) {
      const id = file.slice(0, -'.md'.length);
      const norm = id.replace(/-/g, '_');
      let ramCell;
      if (ramByDir.has(norm) && ramByDir.get(norm)) {
        ramCell = `<code>.agile_system/agent_workspaces/${escapeHtml(norm)}/context.md</code>`;
      } else if (ramByDir.has(id) && ramByDir.get(id)) {
        ramCell = `<code>.agile_system/agent_workspaces/${escapeHtml(id)}/context.md</code>`;
      } else if (ramByDir.has(norm)) {
        ramCell = `<code>.agile_system/agent_workspaces/${escapeHtml(norm)}/</code> (no context.md)`;
      } else if (ramByDir.has(id)) {
        ramCell = `<code>.agile_system/agent_workspaces/${escapeHtml(id)}/</code> (no context.md)`;
      } else {
        ramCell = '<em>unavailable</em>';
      }
      let ssotCell;
      if (agentApps === null) ssotCell = '<em>unavailable</em>';
      else if (Object.prototype.hasOwnProperty.call(agentApps, id)) {
        const app = agentApps[id] || {};
        const status = app.status != null ? String(app.status) : 'N/A';
        ssotCell = escapeHtml(app.app_slug ? `${status} (${app.app_slug})` : status);
      } else ssotCell = 'not in SSOT';
      lines.push(`<tr><td><code>${escapeHtml(id)}</code></td><td><code>agents/${escapeHtml(file)}</code></td><td>${ramCell}</td><td>${ssotCell}</td></tr>`);
    }
    lines.push('</table>');
  }
  lines.push('</section>');

  // integrity counts footer
  lines.push('<footer id="integrity">');
  lines.push('<h2>Integrity counts</h2>');
  lines.push('<ul>');
  lines.push(`<li>Meetings count (docs/meetings/*session*.md): ${meetingCount}</li>`);
  lines.push(`<li>Workspace count (.agile_system/agent_workspaces/ directories): ${workspaceDirs.length}</li>`);
  lines.push(`<li>RAM files (context.md): ${ramCount}</li>`);
  lines.push(`<li>Roster count (agents/*.md): ${agentFiles.length}</li>`);
  lines.push('</ul>');
  lines.push('</footer>');

  lines.push('</body>');
  lines.push('</html>');
  return lines.join('\n') + '\n';
}

function main(argv) {
  let opts;
  try {
    opts = parseArgs(argv);
  } catch (e) {
    console.error(`generate-mission-page: ${e.message}`);
    console.error(USAGE);
    process.exit(2);
  }
  const root = path.resolve(opts.projectRoot);
  const agile = path.join(root, '.agile_system');

  // board.json is required: missing/unreadable -> exit 2 (no snapshot without counts)
  let board = null;
  try {
    const parsed = JSON.parse(fs.readFileSync(path.join(agile, 'board.json'), 'utf8'));
    if (parsed && typeof parsed === 'object') board = parsed;
  } catch (_) { board = null; }
  if (board === null) {
    console.error(`generate-mission-page: required board file missing or invalid: ${path.join(agile, 'board.json')}`);
    process.exit(2);
  }

  const ceremony = readJsonOptional(path.join(agile, 'ceremony_state.json'));
  const telemetry = readJsonOptional(path.join(agile, 'telemetry.json'));
  const snapshot = readJsonOptional(path.join(agile, 'system_snapshot.json'));
  const ssot = readJsonOptional(path.join(agile, 'github-project.json'));
  const receipt = readJsonOptional(path.join(agile, 'guard_receipt.json'));
  const guardState = readJsonOptional(path.join(agile, 'micro_guard_state.json'));

  const html = buildHtml(root, board, ceremony, telemetry, snapshot, ssot, receipt, guardState);
  const out = opts.out ? path.resolve(opts.out) : path.join(root, 'dashboard', 'mission.html');
  try {
    fs.mkdirSync(path.dirname(out), { recursive: true });
    fs.writeFileSync(out, html, 'utf8');
  } catch (e) {
    console.error(`generate-mission-page: failed to write ${out}: ${e.message}`);
    process.exit(1);
  }
  console.log(`mission page written: ${out} (${Buffer.byteLength(html, 'utf8')} bytes)`);
}

if (require.main === module) main(process.argv.slice(2));
module.exports = { escapeHtml, buildProjectUrl, parseArgs, stableStringify, resolveQuota };
