# EXECUTIVE STRATEGY & MASTER REMEDIATION PLAN (2026)
**Document:** `docs/strategy/audit_response_2026.md`  
**Author:** CEO Agent (`ceo-agent`)  
**Target Architecture:** AutoAiStartup 15-Agent Corporate Enterprise Framework  
**Reference Audit:** `./extras/gemini_report_20260807.md`  
**Date:** August 7, 2026  
**Classification:** Executive Directive — Immediate Action Required  

---

## 1. EXECUTIVE OVERVIEW & STRATEGIC REALIGNMENT

### 1.1 Context & Strategic Imperative
On August 7, 2026, a comprehensive architectural and security audit (`./extras/gemini_report_20260807.md`) was completed across all active branches (`main`, `develop`, `feat/ceremony-engine-v3`, `feat/dashboard-live`, `feat/recovery-pipeline`).

While confirming the framework's core architectural strengths—document-driven state machine, isolated R&D sandboxing (`experiments/`), bounded 4 decision gates, and zero-backend CLI portability—the audit identified **9 critical systemic vulnerabilities**. Left unaddressed, these flaws cause state corruption via Semantic Drift, host system takeover via unisolated script execution (RCE), race conditions during concurrent operations, and security exposure over unauthenticated APIs.

As CEO, I hereby issue this **Master Remediation Plan**. All roadmap feature additions are frozen effective immediately. Engineering throughput is re-allocated 100% to **Phase 0 (Immediate Stabilization)**, **Phase 1 (State & Branch Integration)**, and **Phase 2 (Cognitive Escalation Routing)**.

### 1.2 The "Weak Model Executability Protocol"
Per founder intent (`docs/strategy/user_intent_raw.md`), AutoAiStartup operates on **free/cheap LLM models** (e.g., DeepSeek Flash, Gemini Flash, Llama 8B) running on mobile hardware (Android / Termux / 12GB RAM) at zero operational cost.

Weak models suffer from rapid context decay, attention loss, and logic breakdown when given high-level or ambiguous instructions. Therefore, **every remediation task in this blueprint is designed for weak-model execution**:
1. **Strict Atomic Scope:** Tasks modify 1-2 files maximum.
2. **Deterministic Inputs & Outputs:** Exact file paths, exact function signatures, and explicit line-level logic pseudocode are specified.
3. **Self-Contained Code Blueprints:** Weak models act as coders following precise architectural blueprints rather than inventing implementation details.
4. **Automated Verification Harnesses:** Every task contains a single-line headless bash test (`node -e "..."` or `bash test.sh`) that returns `0` on success and `1` on failure, allowing weak models to self-verify their output deterministically.

---

## 2. SYSTEMIC VULNERABILITIES & ARCHITECTURAL REMEDIATIONS

```
┌─────────────────────────────────────────────────────────────────────────────────────────────────────────┐
3. MATRIX OF AUDIT FINDINGS & TECHNICAL BLUEPRINTS                                                       │
├──────────────────────────┬─────────────────────────────────────────┬────────────────────────────────────┤
│ Vulnerability Vectors    │ Root Cause                              │ Architectural Remediation          │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.1 Semantic Drift       │ Repetitive CRUD overwriting of JSON     │ Event Sourcing Engine              │
│                          │ state files causes lossy compression    │ (`src/engine/event-store.js`)      │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.2 Fake Sandbox RCE     │ Prototype execution runs unconfined on  │ Containerized Exec Sandbox         │
│                          │ host operating system                   │ (`scripts/lib/sandbox_exec.sh`)    │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.3 Data Race Conditions │ Concurrent non-atomic file operations   │ Atomic File I/O & Mutex Locking    │
│                          │ without lockfiles                       │ (`src/utils/atomic-io.js`)         │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.4 Context Explosion    │ "5-File Rule" restricts file count, not  │ AST Code Skeletonization           │
│                          │ token length                            │ (`src/utils/ast-pruner.js`)        │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.5 CLI Symlink Fragility│ `install.sh` symlinks Claude markdown   │ Native Target Format Transformer   │
│                          │ directly to non-Claude CLIs             │ in `install.sh`                    │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.6 Control Tower RCE/XSS│ Zero-auth endpoints, prompt injection   │ Bearer Token Auth & DOMPurify      │
│                          │ vectors, unsanitized DOM rendering      │ (`control-tower-server-hardened.js`)│
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.7 Split-Brain Reset    │ `git reset` rolls back disk while FSM   │ Isolated Git Ref Snapshots         │
│                          │ holds stale RAM state                   │ (`refs/auto-snapshots/`)           │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.8 DAG Deadlocks        │ LLM generates circular dependencies     │ Tarjan's Cycle Detection           │
│                          │ in task graph                           │ (`src/engine/dag-validator.js`)    │
├──────────────────────────┼─────────────────────────────────────────┼────────────────────────────────────┤
│ 4.9 Epistemic Retry Loops│ Retrying failed tasks with same weak    │ Multi-Tier Model Escalation Router │
│                          │ model endlessly                         │ (`src/engine/escalation-router.js`)│
└──────────────────────────┴─────────────────────────────────────────┴────────────────────────────────────┘
```

---

## 3. DELEGATED ACTION ITEMS & ROLE MANDATES

The CEO Agent assigns the following executive directives to company role leads:

### 3.1 @cso-agent & @tech-lead-agent (Control Tower & API Security)
- **Focus:** Audit Section 4.6 & Section 7.6.
- **Mandate:** Harden Control Tower HTTP and WebSocket endpoints. Implement `STARTUP_API_KEY` Bearer Token authentication for mutation endpoints, enforce CORS domain matching, sanitize all incoming user directives against prompt injection, and integrate DOMPurify on dashboard rendering.

### 3.2 @chief-scientist-agent & @ml-engineer-agent (Execution Sandbox)
- **Focus:** Audit Section 4.2 & Section 7.2.
- **Mandate:** Replace unconfined host execution in `experiments/` with containerized execution isolation (`scripts/lib/sandbox_exec.sh`). Enforce zero network access (`--network none`), read-only root filesystems, CPU/memory limits, and tmpfs mounts.

### 3.3 @tech-lead-agent & @sm-agent (Core Architecture & State Engine)
- **Focus:** Audit Sections 4.1, 4.3, 4.7, 4.8 & Sections 7.1, 7.3, 7.4, 7.5.
- **Mandate:** Deliver production specifications and code modules for:
  1. `src/utils/atomic-io.js`: Mutex locking (`proper-lockfile`) and atomic file writes (`temp-file && move`).
  2. `src/engine/event-store.js`: Append-only event store to eliminate Semantic Drift.
  3. `src/engine/dag-validator.js`: Tarjan's algorithm for DAG cycle detection in `v3`.
  4. `src/utils/ast-pruner.js`: Tree-Sitter AST code skeletonizer for token-aware context loading.

### 3.4 @cpo-agent & @po-agent (Roadmap & Story Specification)
- **Focus:** Audit Section 8 (Strategic Roadmap).
- **Mandate:** Restructure `.agile_system/board.json` into Phase 0, Phase 1, and Phase 2 tasks. Refine every task into a weak-model-executable User Story containing exact input/output contracts, pseudocode, and automated verification commands.

### 3.5 @devops-agent (Installation & Recovery Infrastructure)
- **Focus:** Audit Section 4.5, 4.7 & Section 7.7.
- **Mandate:** Refactor `install.sh` to generate target-native configuration files for Claude Code, OpenCode, and Aider. Implement `src/recovery/git-snapshot.js` to store automated recovery snapshots under isolated Git references (`refs/auto-snapshots/`).

### 3.6 @critic-agent (Gauntlet Audit)
- **Focus:** Comprehensive Review.
- **Mandate:** Conduct a strict Gauntlet audit on all proposed remediation specifications prior to developer implementation.

---

## 4. ENVIRONMENT-AGNOSTIC ARCHITECTURAL SPECIFICATIONS & DESIGN PATTERNS

To ensure maximum portability across diverse operating systems (Windows, Linux, macOS, Termux) and runtimes (Node.js, Python, Bash, PowerShell), we avoid hardcoding rigid code snippets. Instead, we define **abstract design patterns, behavioral requirements, and environment-adaptive implementation instructions** that any AI agent can dynamically adapt to its local environment.

---

### TASK P0-1: Atomic File I/O & Mutex Locking
- **Target Module:** `src/utils/atomic-io` (or equivalent local module)
- **Core Objective:** Prevent file truncation, partial writes, and syntax errors during concurrent read/write operations on shared state files.
- **Abstract Design Pattern:** **Mutex Lock + Write-to-Temp-and-Rename**
  1. **Exclusive Lock Acquisition:** Before reading or writing, acquire an exclusive lock on the target file. If the lock is held by another process, retry with exponential backoff up to a configurable timeout.
  2. **Atomic Write Sequence:**
     - Write the updated data to a unique temporary file in the same directory (e.g., `target.json.tmp.<random>`).
     - Verify the temporary file was written completely and is syntactically valid.
     - Atomically rename/move the temporary file to replace the target file.
  3. **Lock Release:** Release the exclusive lock, ensuring cleanup occurs even if errors are thrown.
- **Environment-Adaptive Implementation Instructions:**
  - **Node.js Environment:** Use `proper-lockfile` or `graceful-fs`. If dependencies cannot be installed, implement a lightweight lockfile pattern using directory creation (`fs.mkdirSync` is atomic across POSIX and Windows).
  - **Python Environment:** Use `portalocker` or the native `fcntl` module (POSIX) and `msvcrt` (Windows) to handle file locking.
  - **Bash/Shell Environment:** Use `flock` (POSIX) or a lock directory (`mkdir /tmp/lockdir`) to gate critical sections.
- **Adaptive Verification Strategy:**
  - The implementing agent must write a test script that spawns 10 concurrent processes attempting to write unique keys to a single JSON file.
  - The test passes if the final JSON file is syntactically valid and contains all written keys without truncation.

---

### TASK P0-2: Hardened Control Tower & Authenticated API
- **Target Module:** `scripts/control-tower-server` (or equivalent local server)
- **Core Objective:** Secure the dashboard control surface against unauthorized remote access, prompt injection, and Cross-Site Scripting (XSS).
- **Abstract Design Pattern:** **Bearer Token Gatekeeper + Input Sanitization**
  1. **Token Authentication:** Read a secure token from the environment (e.g., `STARTUP_API_KEY`). Reject any incoming HTTP request or WebSocket connection lacking a matching `Authorization: Bearer <token>` header or query parameter with a `401 Unauthorized` status.
  2. **CORS Hardening:** Restrict allowed origins to the local dashboard host (e.g., `localhost` or `127.0.0.1`). Reject cross-origin requests.
  3. **XSS Mitigation:** Sanitize all data rendered in the dashboard. Any markdown or text containing HTML tags must be passed through a strict HTML sanitizer before rendering.
- **Environment-Adaptive Implementation Instructions:**
  - **Node.js Environment:** Implement using the native `http` module or `express`. Use `DOMPurify` or `sanitize-html` for XSS prevention.
  - **Python Environment:** Implement using `http.server` or `FastAPI`. Use `bleach` for HTML sanitization.
- **Adaptive Verification Strategy:**
  - The implementing agent must write a test script that makes an unauthenticated request to a mutation endpoint and asserts a `401` response, followed by an authenticated request asserting a `200` response.

---

### TASK P0-3: Containerized Execution Sandbox Wrapper
- **Target Module:** `scripts/lib/sandbox_exec` (or equivalent local script)
- **Core Objective:** Isolate the execution of experimental R&D scripts to prevent arbitrary Remote Code Execution (RCE) on the host OS.
- **Abstract Design Pattern:** **Isolated Runtime Sandbox**
  1. **Isolation Check:** Detect available containerization or virtualization runtimes on the host system (Docker, Podman, LXC, or systemd-nspawn).
  2. **Secure Execution:**
     - Disable network access (`--network none`).
     - Limit memory (e.g., max 512MB) and CPU usage (e.g., max 1 core).
     - Mount the workspace directory as read-only, allowing write access only to designated output folders (e.g., `experiments/evaluations/`).
     - Run as a non-root user.
  3. **Fallback Execution:** If no containerization runtime is available, execute the script using a restricted subprocess with a strict execution timeout and limited environment variables.
- **Environment-Adaptive Implementation Instructions:**
  - **Docker/Podman Available:** Execute via `docker run` with `--rm`, `--network none`, `--memory`, and `-v` read-only mounts.
  - **Windows Environment (No Docker):** Execute via Windows Sandbox or a restricted PowerShell Job with low privilege tokens.
  - **Termux/Android Environment:** Execute via a restricted `proot` or `chroot` jail if root is available, or fallback to a timeout-bounded subprocess.
- **Adaptive Verification Strategy:**
  - The implementing agent must execute a test script that attempts to access the internet (e.g., `curl` or `urllib`) or write to a system directory outside the sandbox. The test passes if the execution fails or is blocked.

---

### TASK P1-1: Append-Only Event Sourcing Engine
- **Target Module:** `src/engine/event-store`
- **Core Objective:** Eliminate Semantic Drift by storing state as an immutable sequence of historical events rather than overwriting flat JSON files.
- **Abstract Design Pattern:** **Event Sourcing & Dynamic Projection**
  1. **Immutable Event Append:** Every state change (e.g., task creation, status update, OKR progress) is written as an individual, immutable JSON event file named with a chronological timestamp prefix (e.g., `YYYYMMDD-HHMMSS-EVENT_TYPE-UUID.json`).
  2. **Write-Once Enforcement:** Write event files with exclusive creation flags (e.g., `wx` in Node, `x` in Python) to guarantee that historical events can never be modified or overwritten.
  3. **Deterministic State Projection:** To read the current state, read all event files in chronological order and replay them sequentially onto an empty state object.
- **Environment-Adaptive Implementation Instructions:**
  - **Node.js Environment:** Use `fs.writeFile` with `{ flag: 'wx' }` for writing events, and `fs.readdir` to sort and replay them.
  - **Python Environment:** Use `open(file, 'x')` to write events, and `os.listdir` to sort and replay.
- **Adaptive Verification Strategy:**
  - The implementing agent must write a test that appends 3 sequential events, projects the state, asserts the final state is correct, and attempts to overwrite an existing event file (asserting that the overwrite fails).

---

### TASK P1-2: Tarjan's DAG Cycle Detection Validator
- **Target Module:** `src/engine/dag-validator`
- **Core Objective:** Prevent infinite execution loops and topological sort deadlocks by validating task dependency graphs before they are committed.
- **Abstract Design Pattern:** **Tarjan's Strongly Connected Components (SCC) / DFS Cycle Detection**
  1. **Graph Construction:** Represent tasks as nodes and their `depends_on` fields as directed edges.
  2. **Depth-First Search (DFS) Traversal:**
     - Maintain a `visited` set to track fully processed nodes.
     - Maintain an active `recursion_stack` set to track nodes in the current DFS path.
     - If a node is encountered that is already in the `recursion_stack`, a circular dependency (cycle) exists.
  3. **Validation Gate:** Throw an explicit error detailing the cycle path if any cycle is detected, blocking the state commit.
- **Environment-Adaptive Implementation Instructions:**
  - Implement as a pure, dependency-free function in the native runtime language (JavaScript, Python, etc.) to ensure zero-dependency portability.
- **Adaptive Verification Strategy:**
  - The implementing agent must write a test that passes a valid DAG (asserting success) and a cyclic graph (asserting that an error is thrown with the correct cycle details).

---

### TASK P1-3: Isolated Git Snapshot Checkpointing Engine
- **Target Module:** `src/recovery/git-snapshot`
- **Core Objective:** Store automated state recovery snapshots without polluting the main branch commit history or causing split-brain states.
- **Abstract Design Pattern:** **Isolated Git Reference Checkpointing**
  1. **Staging:** Stage all current changes in the workspace (`git add -A`).
  2. **Write Tree:** Generate a Git tree object representing the current staged state (`git write-tree`).
  3. **Commit Tree:** Create a commit object directly from the tree hash, pointing to the current HEAD commit as its parent, without moving the active branch pointer (`git commit-tree <tree_hash> -p <parent_commit> -m "<message>"`).
  4. **Update Reference:** Write the resulting commit hash to an isolated Git reference namespace (e.g., `refs/auto-snapshots/snapshot-<timestamp>`).
- **Environment-Adaptive Implementation Instructions:**
  - Execute Git commands via the system's native subprocess execution module.
  - Ensure the script handles cases where Git is not initialized or not installed by falling back to a standard zip/tar archive in a local `.backup/` directory.
- **Adaptive Verification Strategy:**
  - The implementing agent must trigger a snapshot, verify that a new reference is created under `refs/auto-snapshots/`, and assert that the active branch's commit history remains clean.

---

### TASK P2-1: Tree-Sitter AST Code Skeletonizer & Context Pruner
- **Target Module:** `src/utils/ast-pruner`
- **Core Objective:** Prevent context window bloat by stripping implementation details from source code files while retaining structural signatures.
- **Abstract Design Pattern:** **AST Signature Filtering**
  1. **Parsing:** Parse the target source file into an Abstract Syntax Tree (AST).
  2. **Traversal:** Traverse the tree and identify structural nodes: class declarations, function declarations, method definitions, and exports.
  3. **Skeleton Generation:** Reconstruct a skeleton of the file containing only the signatures, docstrings, and comments, replacing function bodies with empty stubs (e.g., `/* implementation stubbed */`).
  4. **Fallback:** If parsing fails or the runtime lacks AST libraries, fall back to regex-based signature extraction or line-bounded truncation.
- **Environment-Adaptive Implementation Instructions:**
  - **Node.js Environment:** Use `tree-sitter` and `tree-sitter-javascript` if available. Fallback to a regex-based line parser if native bindings fail to compile on Termux.
  - **Python Environment:** Use the native `ast` module for Python files, or `tree-sitter` Python bindings.
- **Adaptive Verification Strategy:**
  - The implementing agent must parse a sample file containing a class and multiple methods, asserting that the output contains the class and method signatures but none of the inner console logs or variable assignments.

---

### TASK P2-2: Dynamic Multi-Tier Model Escalation Router
- **Target Module:** `src/engine/escalation-router`
- **Core Objective:** Optimize API token costs and prevent infinite retry loops by dynamically routing complex or failing tasks to higher-tier models.
- **Abstract Design Pattern:** **Cognitive Escalation Router**
  1. **Role-Based Routing:** Map agent roles to default model tiers based on task complexity (e.g., Scrum Master -> Weak, Developer -> Medium, Tech Lead -> Strong, CEO -> Very Strong).
  2. **Failure-Based Escalation:** Track consecutive task failures. If a task fails QA or enters a retry loop:
     - On failure 1: Retry with the same model but inject a "self-correction" prompt.
     - On failure 2: Escalate the task to a higher-tier model (e.g., Medium -> Strong).
     - On failure 5: Halt and trigger Human Decision Gate 4 (Emergency Deadlock).
- **Environment-Adaptive Implementation Instructions:**
  - Store model mappings in an environment-agnostic configuration file (e.g., `.agile_system/workflows.json` or `schedule.json`).
- **Adaptive Verification Strategy:**
  - The implementing agent must write a test that simulates task failures and asserts that the resolved model tier escalates correctly at each threshold.

---

## 5. SUMMARY OF RESTRUCTURED AGILITY BOARD PRIORITIES

The `.agile_system/board.json` is restructured into three clean execution phases:

1. **Phase 0 (Immediate System Stabilization - P0)**
   - `TASK-P0-01`: Atomic File I/O & Mutex Locking (`src/utils/atomic-io`) [High / Tech Lead]
   - `TASK-P0-02`: Hardened Control Tower Server & Auth (`scripts/control-tower-server-hardened`) [High / CSO]
   - `TASK-P0-03`: Containerized Execution Sandbox Wrapper (`scripts/lib/sandbox_exec`) [High / Chief Scientist]
   - `TASK-P0-04`: Target CLI Transformer in `install.sh` [High / DevOps]

2. **Phase 1 (State & Branch Integration - P1)**
   - `TASK-P1-01`: Append-Only Event Sourcing Engine (`src/engine/event-store`) [High / Tech Lead]
   - `TASK-P1-02`: Tarjan's DAG Cycle Detection in FSM Engine (`src/engine/dag-validator`) [High / Tech Lead]
   - `TASK-P1-03`: Isolated Git Ref Snapshot Checkpointer (`src/recovery/git-snapshot`) [High / DevOps]

3. **Phase 2 (Cognitive Optimization & Escalation Routing - P2)**
   - `TASK-P2-01`: Tree-Sitter AST Code Skeletonizer (`src/utils/ast-pruner`) [Medium / Tech Lead]
   - `TASK-P2-02`: Dynamic Model Escalation Router (`src/engine/escalation-router`) [Medium / Tech Lead]
   - `TASK-P2-03`: Offline Vendor Assets Bundling [Medium / UX Agent]

---

## 6. CONCLUSION & NEXT STEPS

This Master Remediation Plan provides a deterministic, environment-agnostic, and weak-model-executable blueprint that directly solves every vulnerability identified in `./extras/gemini_report_20260807.md`.

All agent leads are ordered to inspect their respective blueprints, acknowledge their tasks, and execute verification-first implementations according to this schedule.
