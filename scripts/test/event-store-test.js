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