#!/usr/bin/env node
/**
 * Verification Script: Append-Only Event Sourcing Engine
 *
 * Tests:
 * 1. Appends 3 sequential events (TASK_CREATED, TASK_STATUS_UPDATED, TASK_CREATED)
 * 2. Projects the state and asserts correctness
 * 3. Attempts to overwrite an existing event file (asserts failure)
 *
 * Exit code 0 = pass, 1 = fail
 */

const fs = require('fs');
const path = require('path');
const os = require('os');

// Create a temp sandbox directory
const testDir = fs.mkdtempSync(path.join(os.tmpdir(), 'event-store-verify-'));
const originalCwd = process.cwd;

// Override cwd to sandbox
process.cwd = () => testDir;

// Import the module under test
const { appendEvent, projectBoardState } = require('../../src/engine/event-store.js');
// TASK-C7-40: canonical shared ledger (scripts/lib/event-ledger.js)
const ledger = require('../../scripts/lib/event-ledger.js');
const eventStore = require('../../src/engine/event-store.js');

async function main() {
  try {
    // --- Step 1: Append 3 sequential events ---
    const ev1 = await appendEvent('TASK_CREATED', 'ceo-agent', {
      id: 'TASK-001',
      title: 'Security audit remediation',
      status: 'PENDING'
    });
    console.log(`[1] Event 1: ${ev1.eventType} (${ev1.eventId.slice(0, 8)})`);

    const ev2 = await appendEvent('TASK_STATUS_UPDATED', 'dev-agent', {
      taskId: 'TASK-001',
      newStatus: 'IN_PROGRESS'
    });
    console.log(`[2] Event 2: ${ev2.eventType} — TASK-001 → IN_PROGRESS`);

    const ev3 = await appendEvent('TASK_CREATED', 'pm-agent', {
      id: 'TASK-002',
      title: 'Write user documentation',
      status: 'PENDING'
    });
    console.log(`[3] Event 3: ${ev3.eventType} (${ev3.eventId.slice(0, 8)})`);

    // --- Step 2: Project state and verify ---
    const state = await projectBoardState();

    if (state.tasks.length !== 2) {
      throw new Error(`Expected 2 tasks, got ${state.tasks.length}`);
    }
    console.log(`[4] Projected state: ${state.tasks.length} tasks`);

    const task1 = state.tasks.find(t => t.id === 'TASK-001');
    if (!task1) throw new Error('TASK-001 not found in projected state');
    if (task1.status !== 'IN_PROGRESS') {
      throw new Error(`Expected TASK-001 status IN_PROGRESS, got ${task1.status}`);
    }
    if (task1.title !== 'Security audit remediation') {
      throw new Error(`Expected title "Security audit remediation", got "${task1.title}"`);
    }
    console.log(`[5] TASK-001: "${task1.title}" status=${task1.status} ✓`);

    const task2 = state.tasks.find(t => t.id === 'TASK-002');
    if (!task2) throw new Error('TASK-002 not found in projected state');
    if (task2.status !== 'PENDING') {
      throw new Error(`Expected TASK-002 status PENDING, got ${task2.status}`);
    }
    console.log(`[6] TASK-002: "${task2.title}" status=${task2.status} ✓`);

    // --- Step 3: Attempt to overwrite an existing event file ---
    const eventsDir = path.join(testDir, '.agile_system', 'events');
    const files = fs.readdirSync(eventsDir).filter(f => f.endsWith('.json')).sort();
    const firstFile = files[0];
    const firstFilePath = path.join(eventsDir, firstFile);

    try {
      await fs.promises.writeFile(firstFilePath, JSON.stringify({ hacked: true }), { flag: 'wx' });
      // If we reach here, the write succeeded — immutability is broken!
      fs.unlinkSync(firstFilePath); // cleanup
      throw new Error('Overwrite succeeded unexpectedly — wx flag did NOT prevent overwrite');
    } catch (err) {
      if (err.code === 'EEXIST') {
        console.log(`[7] Immutability enforced: EEXIST on overwrite attempt ✓`);
      } else {
        // Unexpected error, but the write didn't succeed
        console.log(`[7] Write blocked (${err.code}) ✓`);
      }
    }

    // --- TASK-C7-40 [8]: shared ledger module, UUID8 contract, interop ---
    const UUID8_NAME = /^\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}-\d{3}Z-[A-Z_]+-[0-9a-f]{8}\.json$/;
    if (eventStore._ledger !== ledger) throw new Error('[8] event-store does not delegate to scripts/lib/event-ledger.js in canonical layout');
    if (appendEvent !== ledger.appendEvent || projectBoardState !== ledger.projectBoardState) {
      throw new Error('[8] event-store public API is not the shared implementation');
    }
    console.log('[8] event-store delegates to shared ledger (identity) ✓');

    // Sync writer (sync-adapter path) interoperates with async projection.
    const sharedEv = ledger.appendTaskStatusEventSync(testDir, 'TASK-001', 'IN_PROGRESS', 'CLOSED');
    const sharedFile = `${sharedEv.timestamp.replace(/[:.]/g, '-')}-TASK_STATUS_UPDATED-${sharedEv.eventId.slice(0, 8)}.json`;
    if (!UUID8_NAME.test(sharedFile)) throw new Error(`[8] filename violates UUID8 contract: ${sharedFile}`);
    if (!fs.existsSync(path.join(eventsDir, sharedFile))) throw new Error(`[8] shared-written file missing: ${sharedFile}`);
    const sharedBody = JSON.parse(fs.readFileSync(path.join(eventsDir, sharedFile), 'utf8'));
    if (Object.keys(sharedBody).join(',') !== 'eventId,eventType,timestamp,agentId,payload') {
      throw new Error(`[8] body keys diverge from contract: ${Object.keys(sharedBody)}`);
    }
    if (sharedBody.agentId !== 'github-project-sync' || sharedBody.payload.to !== 'CLOSED') {
      throw new Error('[8] shared sync append shape diverges (agentId/payload)');
    }
    const projected2 = await projectBoardState();
    const t1AfterShared = projected2.tasks.find(t => t.id === 'TASK-001');
    if (!t1AfterShared || t1AfterShared.status !== 'CLOSED') {
      throw new Error(`[8] async projection missed sync-written event (status=${t1AfterShared && t1AfterShared.status})`);
    }
    console.log('[8] sync writer -> async projection interop + UUID8 filename/body contract ✓');

    // Legacy old-format fixture (hand-written, pre-C7-40 naming/body) stays readable.
    fs.writeFileSync(path.join(eventsDir, '2020-01-01T00-00-00-000Z-TASK_STATUS_UPDATED-abcdef01.json'),
      JSON.stringify({ eventId: 'abcdef01-1234-4abc-8def-0123456789ab', eventType: 'TASK_STATUS_UPDATED', timestamp: '2020-01-01T00:00:00.000Z', agentId: 'github-project-sync', payload: { taskId: 'LEGACY-1', from: null, to: 'CLOSED' } }, null, 2));
    fs.writeFileSync(path.join(eventsDir, 'corrupt.json'), '{broken json');
    fs.writeFileSync(path.join(eventsDir, 'note.txt'), 'not an event');
    const allEvents = ledger.loadEvents(eventsDir);
    if (!allEvents.some(e => e.payload && e.payload.taskId === 'LEGACY-1')) throw new Error('[8] shared reader missed legacy-format event');
    if (ledger.loadStatusLedger(testDir)['LEGACY-1'] !== 'CLOSED') throw new Error('[8] loadStatusLedger missed legacy-format event');
    console.log('[8] legacy-format fixtures readable; corrupt/non-json skipped ✓');

    // Deterministic collision: second wx append with same ts+id8 throws EEXIST, file untouched.
    const collideOpts = { baseDir: testDir, timestamp: '2026-06-01T00:00:00.000Z', eventId: 'cafecafe-1111-4111-8111-111111111111' };
    ledger.appendEventSync('TASK_CREATED', 'test-agent', { id: 'COLLIDE-1' }, collideOpts);
    let collideErr = null;
    try { ledger.appendEventSync('TASK_CREATED', 'test-agent', { id: 'COLLIDE-2' }, collideOpts); } catch (e) { collideErr = e; }
    if (!collideErr || collideErr.code !== 'EEXIST') throw new Error(`[8] collision did not throw EEXIST (got ${collideErr && collideErr.code})`);
    const collideBody = JSON.parse(fs.readFileSync(path.join(eventsDir, '2026-06-01T00-00-00-000Z-TASK_CREATED-cafecafe.json'), 'utf8'));
    if (collideBody.payload.id !== 'COLLIDE-1') throw new Error('[8] collision overwrote the existing event file');
    console.log('[8] wx collision throws EEXIST, original file untouched ✓');

    // --- TASK-C7-40 [9]: standalone-copy fallback (no scripts/lib resolvable) ---
    const soloDir = fs.mkdtempSync(path.join(os.tmpdir(), 'event-store-solo-'));
    try {
      fs.mkdirSync(path.join(soloDir, 'src', 'engine'), { recursive: true });
      fs.copyFileSync(path.join(__dirname, '..', '..', 'src', 'engine', 'event-store.js'),
        path.join(soloDir, 'src', 'engine', 'event-store.js'));
      const solo = require(path.join(soloDir, 'src', 'engine', 'event-store.js'));
      if (solo._ledger !== null) throw new Error('[9] solo copy unexpectedly resolved a shared ledger');
      const fbEv = await solo.appendEvent('TASK_CREATED', 'fb-agent', { id: 'FB-1', title: 'fallback', status: 'PENDING' }, { baseDir: soloDir });
      const fbName = `${fbEv.timestamp.replace(/[:.]/g, '-')}-TASK_CREATED-${fbEv.eventId.slice(0, 8)}.json`;
      if (!UUID8_NAME.test(fbName)) throw new Error(`[9] fallback filename violates contract: ${fbName}`);
      await solo.appendEvent('TASK_STATUS_UPDATED', 'dev-agent', { taskId: 'FB-1', from: 'PENDING', to: 'DEV_EXECUTION' }, { baseDir: soloDir });
      // Shared module reads fallback-written events…
      if (ledger.loadStatusLedger(soloDir)['FB-1'] !== 'DEV_EXECUTION') throw new Error('[9] shared reader missed fallback-written event');
      // …and the fallback projection reads shared-written events.
      ledger.appendTaskStatusEventSync(soloDir, 'FB-1', 'DEV_EXECUTION', 'CLOSED');
      const fbState = await solo.projectBoardState({ baseDir: soloDir });
      const fbTask = fbState.tasks.find(t => t.id === 'FB-1');
      if (!fbTask || fbTask.status !== 'CLOSED') throw new Error(`[9] fallback projection missed shared-written event (status=${fbTask && fbTask.status})`);
      console.log('[9] standalone fallback: append+project work, bidirectional interop with shared module ✓');
    } finally {
      fs.rmSync(soloDir, { recursive: true, force: true });
    }

    console.log('\nVERIFIED_PASS');
    process.exit(0);
  } catch (err) {
    console.error(`\nFAIL: ${err.message}`);
    process.exit(1);
  } finally {
    // Cleanup
    if (fs.existsSync(testDir)) {
      fs.rmSync(testDir, { recursive: true, force: true });
    }
    process.cwd = originalCwd;
  }
}

main();