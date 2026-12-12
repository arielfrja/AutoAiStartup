/**
 * src/utils/atomic-io.js
 *
 * ENVIRONMENT-ADAPTIVE ATOMIC FILE I/O & MUTEX LOCKING
 *
 * Design Pattern: Write-to-Temp-and-Rename with Directory-Based Mutex Locking
 *
 * Provides safe concurrent read/write operations on shared state files using:
 * 1. Directory-based locking (fs.mkdirSync is atomic across POSIX and Windows)
 * 2. Write-to-temp-file-and-rename pattern (atomic across POSIX and Windows)
 * 3. Exponential backoff retry for lock contention
 *
 * Zero external dependencies — uses only Node.js built-in modules.
 * Portable across Linux, macOS, Windows, and Termux/Android.
 */

const fs = require('fs');
const path = require('path');

/**
 * Acquire an exclusive lock on a file path using a lock directory.
 * fs.mkdirSync is atomic on all platforms supported by Node.js.
 *
 * @param {string} lockPath - Path to the lock directory
 * @param {number} [maxRetries=5] - Maximum number of retry attempts
 * @param {number} [baseDelay=200] - Base delay in ms for exponential backoff
 * @returns {Promise<function>} Release function to unlock
 */
async function acquireLock(lockPath, maxRetries = 5, baseDelay = 200) {
    let attempt = 0;
    
    while (attempt < maxRetries) {
        try {
            fs.mkdirSync(lockPath);
            // Lock acquired successfully
            return async function releaseLock() {
                try {
                    fs.rmdirSync(lockPath);
                } catch (cleanupErr) {
                    console.warn(`[atomic-io] Lock cleanup warning: ${cleanupErr.message}`);
                }
            };
        } catch (err) {
            if (err.code === 'EEXIST') {
                // Lock held by another process, retry with backoff
                attempt++;
                if (attempt >= maxRetries) {
                    throw new Error(`[atomic-io] Could not acquire lock after ${maxRetries} attempts: ${lockPath}`);
                }
                const delay = baseDelay * Math.pow(2, attempt - 1);
                await new Promise(resolve => setTimeout(resolve, delay));
            } else {
                throw err;
            }
        }
    }
    
    throw new Error(`[atomic-io] Lock acquisition failed: ${lockPath}`);
}

/**
 * Safely read a JSON file with mutex locking.
 *
 * @param {string} filePath - Path to the JSON file
 * @param {*} [fallback={}] - Default value if file doesn't exist or parse fails
 * @returns {Promise<*>} Parsed JSON data or fallback
 */
async function readJsonSafe(filePath, fallback = {}) {
    const lockPath = filePath + '.lock';
    let release;
    
    try {
        release = await acquireLock(lockPath);
        
        try {
            fs.accessSync(filePath, fs.constants.R_OK);
        } catch {
            // File doesn't exist or can't be read
            return fallback;
        }
        
        const raw = fs.readFileSync(filePath, 'utf-8');
        
        try {
            return JSON.parse(raw);
        } catch (parseErr) {
            console.warn(`[atomic-io] JSON parse failed for ${filePath}: ${parseErr.message}`);
            return fallback;
        }
    } catch (lockErr) {
        console.error(`[atomic-io] Lock error reading ${filePath}: ${lockErr.message}`);
        return fallback;
    } finally {
        if (release) {
            try {
                await release();
            } catch {}
        }
    }
}

/**
 * Atomically write data to a JSON file using write-to-temp-and-rename pattern.
 *
 * @param {string} filePath - Path to write to
 * @param {*} data - Data to serialize as JSON
 * @returns {Promise<void>}
 */
async function writeJsonAtomic(filePath, data) {
    const dir = path.dirname(filePath);
    const lockPath = filePath + '.lock';
    let release;
    
    try {
        // Ensure target directory exists
        fs.mkdirSync(dir, { recursive: true });
        
        release = await acquireLock(lockPath);
        
        // Write to temporary file
        const randomSuffix = Date.now().toString(36) + Math.random().toString(36).substring(2, 7);
        const tempPath = filePath + '.tmp.' + randomSuffix;
        
        const json = JSON.stringify(data, null, 2);

        // Write + fsync the temp file before rename, so a crash/power loss
        // after the rename cannot expose a zero-filled or torn target file.
        const fd = fs.openSync(tempPath, 'w');
        try {
            fs.writeFileSync(fd, json, 'utf-8');
            fs.fsyncSync(fd);
        } finally {
            fs.closeSync(fd);
        }

        // Verify the written file is valid JSON
        const verification = fs.readFileSync(tempPath, 'utf-8');
        try {
            JSON.parse(verification);
        } catch (verifyErr) {
            fs.unlinkSync(tempPath);
            throw new Error(`[atomic-io] Verification failed — written file is not valid JSON: ${verifyErr.message}`);
        }

        // Atomic rename: overwrite target atomically
        fs.renameSync(tempPath, filePath);

        // Best-effort directory fsync so the rename itself is durable.
        // Some filesystems/platforms reject directory fsync — non-fatal.
        try {
            const dirFd = fs.openSync(dir, 'r');
            try { fs.fsyncSync(dirFd); } finally { fs.closeSync(dirFd); }
        } catch { /* directory fsync unsupported here — rename already landed */ }
    } catch (err) {
        throw new Error(`[atomic-io] Atomic write failed for ${filePath}: ${err.message}`);
    } finally {
        if (release) {
            try {
                await release();
            } catch {}
        }
    }
}

module.exports = { readJsonSafe, writeJsonAtomic };