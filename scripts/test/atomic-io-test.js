#!/usr/bin/env node
/**
 * scripts/test/atomic-io-test.js
 *
 * Verification test for Atomic File I/O & Mutex Locking.
 * Tests:
 * 1. Basic write/read cycle
 * 2. Read fallback for non-existent files
 * 3. Large file write integrity
 * 4. Concurrent write safety (10 parallel writers, verify JSON never corrupts)
 * 5. 5 concurrent read-modify-write writers accumulating unique keys
 *
 * Exit: 0 = VERIFIED_PASS, 1 = FAIL
 */

const path = require('path');
const fs = require('fs');
const os = require('os');
const { writeJsonAtomic, readJsonSafe } = require('../../src/utils/atomic-io');

const TEST_DIR = path.join(os.tmpdir(), 'atomic-io-verify-' + Date.now());
let allPassed = true;

async function runTest() {
    console.log('[TEST] Starting Atomic File I/O verification...\n');

    fs.mkdirSync(TEST_DIR, { recursive: true });
    const testFile = path.join(TEST_DIR, 'test_data.json');

    // ============================================================
    // TEST 1: Basic write and read
    // ============================================================
    console.log('--- Test 1: Basic write and read ---');
    try {
        await writeJsonAtomic(testFile, { hello: 'world', count: 42 });
        const data = await readJsonSafe(testFile, {});
        if (data.hello === 'world' && data.count === 42) {
            console.log('[PASS] Basic write/read cycle works');
        } else {
            console.error('[FAIL] Data mismatch:', JSON.stringify(data));
            allPassed = false;
        }
    } catch (err) {
        console.error('[FAIL] Exception:', err.message);
        allPassed = false;
    }

    // ============================================================
    // TEST 2: Read non-existent file returns fallback
    // ============================================================
    console.log('\n--- Test 2: Read non-existent file ---');
    try {
        const missing = await readJsonSafe(testFile + '.nonexistent', { default: true });
        if (missing.default === true) {
            console.log('[PASS] Non-existent file returns fallback');
        } else {
            console.error('[FAIL] Wrong fallback value');
            allPassed = false;
        }
    } catch (err) {
        console.error('[FAIL] Exception:', err.message);
        allPassed = false;
    }

    // ============================================================
    // TEST 3: Large file write integrity
    // ============================================================
    console.log('\n--- Test 3: Large file write integrity ---');
    try {
        const largeData = { items: [] };
        for (let i = 0; i < 100; i++) {
            largeData.items.push({ id: `item_${i}`, value: 'x'.repeat(1000) });
        }
        await writeJsonAtomic(testFile, largeData);
        const rawContent = fs.readFileSync(testFile, 'utf-8');
        const parsed = JSON.parse(rawContent);
        if (parsed.items.length === 100) {
            console.log('[PASS] Large file written and read back with full integrity');
        } else {
            console.error('[FAIL] Data loss detected');
            allPassed = false;
        }
    } catch (err) {
        console.error('[FAIL] Exception:', err.message);
        allPassed = false;
    }

    // ============================================================
    // TEST 4: Concurrent write safety — file never becomes corrupt
    // ============================================================
    console.log('\n--- Test 4: Concurrent write safety ---');
    try {
        const NUM_WRITERS = 10;
        const writePromises = [];
        for (let i = 0; i < NUM_WRITERS; i++) {
            writePromises.push(
                (async (index) => {
                    await writeJsonAtomic(testFile, { writer: index, timestamp: Date.now(), data: `payload_${index}` });
                })(i)
            );
        }
        await Promise.all(writePromises);
        // Verify the file is valid JSON — this is the critical test
        const finalRaw = fs.readFileSync(testFile, 'utf-8');
        JSON.parse(finalRaw); // throws if invalid
        console.log('[PASS] After 10 concurrent writes, JSON is valid');
    } catch (err) {
        console.error('[FAIL] JSON corruption or error:', err.message);
        allPassed = false;
    }

    // ============================================================
    // TEST 5: Concurrent read-modify-write — 5 writers accumulate unique keys
    // ============================================================
    console.log('\n--- Test 5: Concurrent read-modify-write ---');
    try {
        await writeJsonAtomic(testFile, {});

        const NUM_WRITERS = 5;
        const rwPromises = [];
        for (let i = 0; i < NUM_WRITERS; i++) {
            rwPromises.push(
                (async (index) => {
                    const current = await readJsonSafe(testFile, {});
                    current[`key_${index}`] = `value_${index}`;
                    await writeJsonAtomic(testFile, current);
                })(i)
            );
        }
        await Promise.all(rwPromises);

        const finalData = await readJsonSafe(testFile, {});
        let allKeysPresent = true;
        for (let i = 0; i < NUM_WRITERS; i++) {
            if (finalData[`key_${i}`] !== `value_${i}`) {
                console.error(`[FAIL] Missing key: key_${i}`);
                allKeysPresent = false;
            }
        }
        if (allKeysPresent) {
            console.log(`[PASS] All ${NUM_WRITERS} keys present after concurrent read-modify-write`);
        } else {
            allPassed = false;
        }
    } catch (err) {
        console.error('[FAIL] Exception:', err.message);
        allPassed = false;
    }

    // ============================================================
    // Clean up
    // ============================================================
    try { fs.rmSync(TEST_DIR, { recursive: true, force: true }); } catch {}

    // ============================================================
    // Final verdict
    // ============================================================
    if (allPassed) {
        console.log('\nVERIFIED_PASS');
        process.exit(0);
    } else {
        console.log('\nFAIL');
        process.exit(1);
    }
}

runTest().catch(err => {
    console.error(`[FATAL] ${err.message}`);
    process.exit(1);
});