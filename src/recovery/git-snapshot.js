/**
 * src/recovery/git-snapshot.js
 *
 * Isolated Git Snapshot Checkpointing Engine
 *
 * Stores automated state recovery snapshots without polluting the main
 * branch commit history or causing split-brain states.
 *
 * Design Pattern: Isolated Git Reference Checkpointing
 * - Uses git plumbing commands (write-tree, commit-tree) to create commits
 *   without moving the active branch pointer
 * - Stores snapshots under refs/auto-snapshots/ namespace
 * - Falls back to local archive when Git is unavailable
 *
 * Environment-adaptive: Works with Git if available, falls back gracefully.
 */

const { execSync } = require('child_process');
const fs = require('fs');
const path = require('path');

/**
 * Create an isolated snapshot of the current workspace state.
 *
 * @param {string} label - A descriptive label for the snapshot
 * @param {string} [workspaceDir] - Workspace directory (defaults to process.cwd())
 * @returns {string|null} The snapshot tag on success, null on failure
 */
function createIsolatedSnapshot(label, workspaceDir) {
    const cwd = workspaceDir || process.cwd();
    
    try {
        // Verify we're in a Git repository
        try {
            execSync('git rev-parse --git-dir', { cwd, stdio: 'pipe' });
        } catch {
            console.warn('[GitSnapshot] Not a Git repository — falling back to local archive.');
            return createLocalArchive(label, cwd);
        }
        
        const timestamp = new Date().toISOString().replace(/[:.]/g, '-');
        const sanitizedLabel = label.replace(/[^a-zA-Z0-9_-]/g, '_');
        const snapshotTag = `snapshot-${sanitizedLabel}-${timestamp}`;
        
        // Stage all current changes
        execSync('git add -A', { cwd, stdio: 'pipe' });
        
        // Generate tree hash from staged state
        const treeHash = execSync('git write-tree', { cwd, stdio: 'pipe' })
            .toString().trim();
        
        // Get parent commit hash
        const parentCommit = execSync('git rev-parse HEAD', { cwd, stdio: 'pipe' })
            .toString().trim();
        
        // Create commit object without moving branch pointer
        const commitHash = execSync(
            `git commit-tree ${treeHash} -p ${parentCommit} -m "SNAPSHOT: ${label}"`,
            { cwd, stdio: 'pipe' }
        ).toString().trim();
        
        // Write to isolated reference namespace
        execSync(
            `git update-ref refs/auto-snapshots/${snapshotTag} ${commitHash}`,
            { cwd, stdio: 'pipe' }
        );
        
        console.log(
            `[GitSnapshot] Created: refs/auto-snapshots/${snapshotTag} ` +
            `(commit: ${commitHash.slice(0, 8)})`
        );
        
        return snapshotTag;
        
    } catch (err) {
        console.error(`[GitSnapshot] Failed: ${err.message}`);
        
        // Fallback: create local archive
        try {
            return createLocalArchive(label, cwd);
        } catch {
            return null;
        }
    }
}

/**
 * Fallback snapshot method when Git is unavailable.
 * Creates a timestamped archive directory in .backup/.
 *
 * @param {string} label - Snapshot label
 * @param {string} cwd - Workspace directory
 * @returns {string|null} Snapshot path on success
 */
function createLocalArchive(label, cwd) {
    const timestamp = new Date().toISOString().replace(/[:.]/g, '-');
    const sanitizedLabel = label.replace(/[^a-zA-Z0-9_-]/g, '_');
    const backupDir = path.join(cwd, '.backup');
    const snapshotDir = path.join(backupDir, `snapshot-${sanitizedLabel}-${timestamp}`);
    
    fs.mkdirSync(snapshotDir, { recursive: true });
    
    // Copy key state files
    const stateFiles = [
        '.agile_system/board.json',
        '.agile_system/okrs.json',
        '.agile_system/telemetry.json',
        '.agile_system/system_snapshot.json'
    ];
    
    for (const relPath of stateFiles) {
        const src = path.join(cwd, relPath);
        if (fs.existsSync(src)) {
            const dest = path.join(snapshotDir, path.basename(relPath));
            fs.copyFileSync(src, dest);
        }
    }
    
    console.log(`[GitSnapshot] Local archive created: ${snapshotDir}`);
    return snapshotDir;
}

/**
 * List all available snapshots.
 *
 * @param {string} [workspaceDir] - Workspace directory
 * @returns {string[]} Array of snapshot references
 */
function listSnapshots(workspaceDir) {
    const cwd = workspaceDir || process.cwd();
    
    try {
        const refs = execSync(
            'git for-each-ref --format="%(refname)" refs/auto-snapshots/',
            { cwd, stdio: 'pipe' }
        ).toString().trim().split('\n').filter(Boolean);
        
        return refs;
    } catch {
        // No Git or no snapshots
        const backupDir = path.join(cwd, '.backup');
        if (fs.existsSync(backupDir)) {
            return fs.readdirSync(backupDir)
                .filter(f => f.startsWith('snapshot-'))
                .map(f => path.join(backupDir, f));
        }
        return [];
    }
}

module.exports = { createIsolatedSnapshot, listSnapshots };