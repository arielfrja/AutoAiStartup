/**
 * src/engine/dag-validator.js
 *
 * DAG (Directed Acyclic Graph) Cycle Detection Validator
 *
 * Uses Tarjan's DFS-based cycle detection algorithm to validate task
 * dependency graphs before they are committed to the FSM engine.
 *
 * Design Pattern: DFS Recursion Stack
 * - Maintains a `visited` set for fully processed nodes
 * - Maintains an active `recursionStack` for the current DFS path
 * - A node found in the recursion stack = circular dependency
 *
 * Zero external dependencies — pure JavaScript.
 * Portable across all environments that run JavaScript.
 */

/**
 * Validate a Directed Acyclic Graph (DAG) of task dependencies.
 *
 * @param {Array} tasks - Array of task objects, each with:
 *   - id {string}: Unique task identifier
 *   - depends_on {string[]}: Array of task IDs this task depends on
 * @returns {boolean} True if the graph is a valid DAG (no cycles)
 * @throws {Error} If a circular dependency is detected, with the cycle path
 */
function validateTaskDAG(tasks) {
    // Build adjacency list
    const adjList = new Map();
    const taskMap = new Map();
    
    tasks.forEach(t => {
        adjList.set(t.id, t.depends_on || []);
        taskMap.set(t.id, t);
    });
    
    const visited = new Set();
    const recursionStack = new Set();
    let cyclePath = [];
    
    function hasCycle(nodeId, path = []) {
        if (recursionStack.has(nodeId)) {
            // Found cycle — capture the path
            const cycleStart = path.indexOf(nodeId);
            cyclePath = path.slice(cycleStart).concat(nodeId);
            return true;
        }
        
        if (visited.has(nodeId)) {
            return false;
        }
        
        visited.add(nodeId);
        recursionStack.add(nodeId);
        const currentPath = [...path, nodeId];
        
        const neighbors = adjList.get(nodeId) || [];
        for (const neighbor of neighbors) {
            if (hasCycle(neighbor, currentPath)) {
                return true;
            }
        }
        
        recursionStack.delete(nodeId);
        return false;
    }
    
    for (const task of tasks) {
        if (hasCycle(task.id)) {
            const cycleStr = cyclePath.join(' → ');
            throw new Error(
                `[DAGValidator] Circular dependency detected: ${cycleStr}`
            );
        }
    }
    
    return true;
}

/**
 * Topological sort of a validated DAG.
 * Returns tasks in execution order (dependencies first).
 *
 * @param {Array} tasks - Array of task objects with id and depends_on
 * @returns {string[]} Ordered task IDs
 * @throws {Error} If the graph contains cycles
 */
function topologicalSort(tasks) {
    // First validate
    validateTaskDAG(tasks);
    
    const adjList = new Map();
    tasks.forEach(t => adjList.set(t.id, t.depends_on || []));
    
    const visited = new Set();
    const sorted = [];
    
    function dfs(nodeId) {
        if (visited.has(nodeId)) return;
        visited.add(nodeId);
        
        const neighbors = adjList.get(nodeId) || [];
        for (const neighbor of neighbors) {
            dfs(neighbor);
        }
        
        sorted.push(nodeId);
    }
    
    for (const task of tasks) {
        dfs(task.id);
    }
    
    // DFS post-order already appends a node only AFTER all its dependencies,
    // so `sorted` IS the valid execution order (dependencies first). No reverse.
    // (Fixed 2026-08-09: `.reverse()` previously emitted dependencies LAST,
    // violating the documented contract "Return task IDs in valid execution
    // order (dependencies first)" from docs/product/specs/task_TASK-P1-02.md.)
    return sorted;
}

module.exports = { validateTaskDAG, topologicalSort };