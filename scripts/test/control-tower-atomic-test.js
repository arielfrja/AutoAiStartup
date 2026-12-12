#!/usr/bin/env node
/**
 * scripts/test/control-tower-atomic-test.js
 *
 * TASK-C7-11 — fixture suite for atomic-io wiring in the surviving
 * control-tower paths (P0-01/02 remaining):
 *   - hardened server board/telemetry/ceremony reads via readJsonSafe
 *   - mutate task-status writes via writeJsonAtomic (tmp+fsync+rename+lock)
 *   - concurrent reads during writes never observe partial JSON
 *     (both lock-mediated API reads and lock-free direct file reads)
 *   - auth gates unchanged: 401 no/wrong token, 403 evil origin
 *   - dashboard token flow: GET /api/session-token (Origin-gated) issues the
 *     Bearer token the dashboard presents on mutate calls; dashboard source
 *     carries the /api/session-token -> Bearer mutate plumbing
 *   - sync adapter board-mirror write helper (writeBoardAtomic) is atomic:
 *     concurrent writers, valid JSON after, no tmp/lock leftovers
 *
 * Runs the real hardened server on an ephemeral port against a temp project
 * root. No network beyond loopback, no GitHub calls.
 *
 * Exit: 0 = VERIFIED_PASS, 1 = FAIL
 */
'use strict';
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');

const { createServer } = require('../control-tower-server-hardened.js');
const { writeBoardAtomic } = require('../github-project-sync.js');

const API_KEY = 'fixture-key-c7-11';
const ALLOWED_ORIGIN = 'http://localhost:8080';
const EVIL_ORIGIN = 'http://evil.example';

let failures = 0;
function check(name, cond, detail) {
  if (cond) { console.log(`[PASS] ${name}`); }
  else { failures++; console.error(`[FAIL] ${name}${detail ? ' — ' + detail : ''}`); }
}

function request(port, { method = 'GET', path: p, headers = {}, body = null }) {
  return new Promise((resolve, reject) => {
    const data = body == null ? null : JSON.stringify(body);
    const req = http.request({
      host: '127.0.0.1', port, path: p, method,
      headers: Object.assign(data ? { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data) } : {}, headers)
    }, (res) => {
      let buf = '';
      res.on('data', (c) => { buf += c; });
      res.on('end', () => {
        let json = null;
        try { json = JSON.parse(buf); } catch { /* non-JSON */ }
        resolve({ status: res.statusCode, body: buf, json, headers: res.headers });
      });
    });
    req.on('error', reject);
    if (data) req.write(data);
    req.end();
  });
}

async function main() {
  const fix = fs.mkdtempSync(path.join(os.tmpdir(), 'ct-atomic-'));
  const agile = path.join(fix, '.agile_system');
  fs.mkdirSync(agile, { recursive: true });
  const boardFile = path.join(agile, 'board.json');
  const seedBoard = () => ({
    tasks: [{ id: 'TASK-FIX-1', title: 'Fixture task', state: 'TODO', assignee: 'dev-agent' }],
    columns: ['TODO', 'DEV_EXECUTION', 'DONE']
  });
  fs.writeFileSync(boardFile, JSON.stringify(seedBoard(), null, 2));
  fs.writeFileSync(path.join(agile, 'telemetry.json'), JSON.stringify({ current: { bugs: 1 }, quota_utilization: 0.5 }, null, 2));
  fs.writeFileSync(path.join(agile, 'ceremony_state.json'), JSON.stringify({ stage: 'fixture' }, null, 2));

  const leftovers = (dir) => fs.readdirSync(dir).filter((f) => f.includes('.tmp.') || f.endsWith('.lock'));
  const diskBoard = () => JSON.parse(fs.readFileSync(boardFile, 'utf8'));

  const server = createServer({ root: fix, apiKey: API_KEY, allowedOrigin: ALLOWED_ORIGIN });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const port = server.address().port;
  const auth = { Authorization: 'Bearer ' + API_KEY };
  const allowed = { Origin: ALLOWED_ORIGIN };

  try {
    // --- atomic reads over the API -----------------------------------------
    let r = await request(port, { path: '/api/board', headers: allowed });
    check('GET /api/board 200 + valid board JSON', r.status === 200 && r.json && r.json.tasks && r.json.tasks[0].id === 'TASK-FIX-1', 'status=' + r.status);
    r = await request(port, { path: '/api/telemetry', headers: allowed });
    check('GET /api/telemetry 200', r.status === 200 && r.json && r.json.current && r.json.current.bugs === 1, 'status=' + r.status);
    r = await request(port, { path: '/api/ceremony-state', headers: allowed });
    check('GET /api/ceremony-state 200', r.status === 200 && r.json && r.json.stage === 'fixture', 'status=' + r.status);
    r = await request(port, { path: '/board.json', headers: allowed });
    check('GET /board.json alias 200 (atomic read)', r.status === 200 && r.json && r.json.tasks && r.json.tasks.length === 1, 'status=' + r.status);

    // --- auth gates unchanged ----------------------------------------------
    r = await request(port, { method: 'POST', path: '/api/mutate/task-status', headers: allowed, body: { taskId: 'TASK-FIX-1', status: 'DEV_EXECUTION' } });
    check('mutate without token -> 401', r.status === 401, 'status=' + r.status);
    check('board unchanged after 401', diskBoard().tasks[0].state === 'TODO');
    r = await request(port, { method: 'POST', path: '/api/mutate/task-status', headers: { Authorization: 'Bearer wrong-key', Origin: ALLOWED_ORIGIN }, body: { taskId: 'TASK-FIX-1', status: 'DEV_EXECUTION' } });
    check('mutate with wrong token -> 401', r.status === 401, 'status=' + r.status);
    r = await request(port, { method: 'POST', path: '/api/mutate/task-status', headers: Object.assign({}, auth, { Origin: EVIL_ORIGIN }), body: { taskId: 'TASK-FIX-1', status: 'DEV_EXECUTION' } });
    check('mutate with evil Origin -> 403', r.status === 403, 'status=' + r.status);
    check('board unchanged after 403', diskBoard().tasks[0].state === 'TODO');

    // --- dashboard token flow ----------------------------------------------
    r = await request(port, { path: '/api/session-token', headers: { Origin: EVIL_ORIGIN } });
    check('GET /api/session-token evil Origin -> 403', r.status === 403, 'status=' + r.status);
    r = await request(port, { path: '/api/session-token', headers: allowed });
    check('GET /api/session-token allowed Origin -> 200 + token', r.status === 200 && r.json && r.json.token === API_KEY && r.json.devTokenFallback === false, 'status=' + r.status + ' body=' + r.body);
    const sessionToken = r.json && r.json.token;
    check('session-token response is no-store', /no-store/.test(String((r.headers && r.headers['cache-control']) || '')));

    const dash = fs.readFileSync(path.join(__dirname, '..', '..', 'dashboard', 'index.html'), 'utf8');
    check('dashboard wires session-token -> Bearer mutate flow',
      dash.includes('/api/session-token') && dash.includes('/api/mutate/task-status') && dash.includes('Bearer ') && dash.includes('mutateTaskStatus'));

    // Full spec'd flow: token from session endpoint performs the mutate.
    r = await request(port, { method: 'POST', path: '/api/mutate/task-status', headers: Object.assign({ Authorization: 'Bearer ' + sessionToken }, allowed), body: { taskId: 'TASK-FIX-1', status: 'DEV_EXECUTION' } });
    check('mutate with session-issued token -> 200', r.status === 200 && r.json && r.json.ok === true, 'status=' + r.status + ' body=' + r.body);
    check('board persisted atomically (disk state updated)', diskBoard().tasks[0].state === 'DEV_EXECUTION');
    check('no tmp/lock leftovers after mutate', leftovers(agile).length === 0, leftovers(agile).join(','));

    // --- concurrent reads during writes never partial -----------------------
    let partialReads = 0;
    let failedMutates = 0;
    for (let round = 0; round < 8; round++) {
      const target = round % 2 === 0 ? 'TODO' : 'DEV_EXECUTION';
      const mutateP = request(port, { method: 'POST', path: '/api/mutate/task-status', headers: Object.assign({}, auth, allowed), body: { taskId: 'TASK-FIX-1', status: target } });
      const reads = [];
      for (let i = 0; i < 8; i++) {
        reads.push(request(port, { path: '/api/board', headers: allowed }).then((gr) => {
          if (gr.status !== 200 || !gr.json || !Array.isArray(gr.json.tasks)) partialReads++;
        }).catch(() => { partialReads++; }));
        // Lock-free direct read (legacy-server / sync-adapter style): atomic
        // rename must make torn reads impossible even without the lock.
        reads.push(Promise.resolve().then(() => {
          try { JSON.parse(fs.readFileSync(boardFile, 'utf8')); } catch { partialReads++; }
        }));
      }
      const mr = await mutateP;
      if (mr.status !== 200) failedMutates++;
      await Promise.all(reads);
    }
    check('128 concurrent reads during writes: never partial/invalid', partialReads === 0, 'partialReads=' + partialReads);
    check('8 concurrent-with-reads mutates all 200', failedMutates === 0, 'failedMutates=' + failedMutates);
    const finalState = diskBoard().tasks[0].state;
    check('final on-disk board valid, state in columns', finalState === 'TODO' || finalState === 'DEV_EXECUTION', 'state=' + finalState);
    check('no tmp/lock leftovers after concurrent rounds', leftovers(agile).length === 0, leftovers(agile).join(','));

    // --- SSE endpoint still opens -------------------------------------------
    const sseCode = await new Promise((resolve) => {
      const req = http.get({ host: '127.0.0.1', port, path: '/api/events', headers: allowed }, (res) => {
        let buf = '';
        res.on('data', (c) => { buf += c; if (buf.includes(': connected')) { req.destroy(); resolve(res.statusCode); } });
      });
      req.on('error', () => resolve(0));
      setTimeout(() => { req.destroy(); resolve(0); }, 3000).unref();
    });
    check('GET /api/events opens SSE stream (200 + connected frame)', sseCode === 200, 'code=' + sseCode);

    // --- sync adapter board-mirror atomic write -----------------------------
    const syncBoard = path.join(fix, 'sync-board.json');
    await Promise.all([0, 1, 2, 3, 4].map((i) => writeBoardAtomic(syncBoard, { tasks: [{ id: 'TASK-FIX-1', state: 'DEV_EXECUTION', w: i }] })));
    let syncOk = true;
    try { JSON.parse(fs.readFileSync(syncBoard, 'utf8')); } catch { syncOk = false; }
    check('sync writeBoardAtomic: 5 concurrent writers, valid JSON after', syncOk);
    check('sync writeBoardAtomic: no tmp/lock leftovers', leftovers(fix).length === 0, leftovers(fix).join(','));
    await writeBoardAtomic(syncBoard, { tasks: [{ id: 'TASK-FIX-1', state: 'DONE' }] });
    check('sync writeBoardAtomic: read-back matches last write', JSON.parse(fs.readFileSync(syncBoard, 'utf8')).tasks[0].state === 'DONE');
  } finally {
    await new Promise((resolve) => server.close(resolve));
    try { fs.rmSync(fix, { recursive: true, force: true }); } catch { /* best effort */ }
  }

  if (failures === 0) {
    console.log('\n✅ [VERIFIED_PASS] control-tower atomic suite');
    process.exit(0);
  }
  console.error(`\nFAIL: ${failures} check(s) failed`);
  process.exit(1);
}

const watchdog = setTimeout(() => { console.error('[FATAL] watchdog timeout'); process.exit(1); }, 60000);
main()
  .then(() => clearTimeout(watchdog))
  .catch((err) => { clearTimeout(watchdog); console.error('[FATAL] ' + (err && err.stack ? err.stack : err)); process.exit(1); });
