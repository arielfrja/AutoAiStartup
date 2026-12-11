# BOARD RESTRUCTURE SPECIFICATION & TASK CATALOG (P0 / P1 / P2)
**Document:** `docs/strategy/board_restructure_spec.md`  
**Author:** CEO Agent (`ceo-agent`)  
**Target Roles:** Product Owner (`po-agent`), Scrum Master (`sm-agent`), Tech Lead (`tech-lead-agent`), Developer (`dev-agent`)  
**Date:** August 7, 2026  

---

## 1. EXECUTIVE DIRECTIVE FOR BOARD RESTRUCTURE

In response to `./extras/gemini_report_20260807.md`, `.agile_system/board.json` must be restructured immediately into three sequential execution phases. All existing roadmap feature tasks are paused until Phase 0 (Immediate Stabilization) and Phase 1 (State & Branch Integration) achieve 100% QA verification.

Every task listed below is engineered according to the **Weak Model Executability Protocol**:
- **Atomic Scope:** 1-2 files per task
- **Explicit Inputs/Outputs:** No ambiguity in signatures or target paths
- **Environment-Agnostic Design Pattern:** Focus on intent and pattern rather than hardcoding environment assumptions
- **Automated Verification Harness:** Single-command headless test script or validation routine

---

## 2. PHASE 0: IMMEDIATE STABILIZATION (P0 — EMERGENCY)

### TASK P0-01: Atomic File I/O & Mutex Locking
- **ID:** `TASK-P0-01`
- **Title:** Implement Atomic File I/O and Directory-Based Mutex Locking
- **Assignee:** `tech-lead-agent` / `dev-agent`
- **Priority:** High / P0
- **Target Module:** `src/utils/atomic-io.js`
- **Design Pattern:** Write-to-Temp-and-Rename with Directory-Based Mutex Locking
- **Behavioral Requirements:**
  1. `readJsonSafe(filePath, fallback)`: Attempts directory lock acquisition (`fs.mkdirSync`), reads and parses JSON, releases lock in `finally`. Returns `fallback` if file missing or parse fails.
  2. `writeJsonAtomic(filePath, data)`: Acquires directory lock, writes to temporary file (`filePath.tmp.<random>`), validates JSON syntax of written temp file, atomically renames temp file to target path (`fs.renameSync`), releases lock.
  3. Lock retry loop: 5 attempts max, exponential backoff starting at 200ms.
  4. Zero external npm dependencies — uses built-in runtime filesystem modules only.
- **Acceptance Criteria:**
  - `src/utils/atomic-io.js` exists and exports `readJsonSafe` and `writeJsonAtomic`.
  - `scripts/test/atomic-io-test.js` passes with 10 concurrent writers writing to a single file without file corruption or syntax error.
  - Test command exits with status code `0` and outputs `✅ [VERIFIED_PASS]`.

---

### TASK P0-02: Hardened Control Tower Server & Auth Gatekeeper
- **ID:** `TASK-P0-02`
- **Title:** Implement Bearer Token Authentication & CORS Hardening on Control Tower Server
- **Assignee:** `cso-agent` / `dev-agent`
- **Priority:** High / P0
- **Target Module:** `scripts/control-tower-server-hardened.js`
- **Design Pattern:** Bearer Token Gatekeeper + CORS Domain Matching + Input Sanitization
- **Behavioral Requirements:**
  1. Reads `STARTUP_API_KEY` from environment. Fallbacks to local dev token with security warning.
  2. Protects all mutation endpoints (`/api/mutate/*`) with HTTP Bearer token verification. Unauthenticated requests return `401 Unauthorized`.
  3. Matches request origin against `ALLOWED_ORIGIN` (`http://localhost:8080`). Untrusted origins receive `403 Forbidden`.
  4. Implements Server-Sent Events (SSE) endpoint at `/api/events` for real-time telemetry streaming.
  5. Uses `src/utils/atomic-io.js` for reading `.agile_system/board.json` and `.agile_system/telemetry.json`.
  6. Sanitizes user-submitted strings before writing to prevent XSS payloads.
- **Acceptance Criteria:**
  - `scripts/control-tower-server-hardened.js` exists.
  - Unauthenticated request to `/api/mutate/task-status` returns `401`.
  - Authenticated request with `Authorization: Bearer <key>` succeeds with `200`.
  - GET `/api/board` returns valid board JSON.

---

### TASK P0-03: Containerized Prototype Execution Sandbox
- **ID:** `TASK-P0-03`
- **Title:** Implement Containerized Execution Sandbox for R&D Prototype Scripts
- **Assignee:** `chief-scientist-agent` / `devops-agent`
- **Priority:** High / P0
- **Target Module:** `scripts/lib/sandbox_exec.sh`
- **Design Pattern:** Runtime Detection + Isolated Sandbox Execution
- **Behavioral Requirements:**
  1. Detects available container runtime (`docker`, `podman`, `nerdctl`).
  2. If container runtime found: executes script inside lightweight container with `--network none`, `--memory 512m`, `--cpus 1.0`, `--read-only` root, tmpfs mount, and non-root user execution. Mounts `experiments/` read-only and `experiments/evaluations/` read-write.
  3. If container runtime unavailable: falls back to timeout-bounded subprocess execution (`timeout <sec> python3 <script>`).
- **Acceptance Criteria:**
  - `scripts/lib/sandbox_exec.sh` exists and is executable (`chmod +x`).
  - Executing script that attempts network access inside sandbox is blocked or fails gracefully.
  - Timed-out scripts exit with code `124`.

---

### TASK P0-04: Target CLI Install Format Transformer
- **ID:** `TASK-P0-04`
- **Title:** Refactor install.sh with Native Target CLI Format Detection & Direct File Copies
- **Assignee:** `devops-agent`
- **Priority:** High / P0
- **Target Module:** `install.sh`
- **Design Pattern:** Target CLI Detection + Direct File Copy (Replacing Broken Symlinks)
- **Behavioral Requirements:**
  1. Detects target CLI environment (`.opencode/`, `.claude/`, Aider).
  2. Generates target-native agent definitions (OpenCode `AGENTS.md` format vs Claude Markdown with YAML frontmatter vs Aider YAML).
  3. Replaces fragile symbolic links (`ln -s`) with direct file copy (`cp`) to support mounted container volumes and non-POSIX filesystems.
- **Acceptance Criteria:**
  - `./install.sh --target opencode --copy` exits 0.
  - Installed files in target directory are valid, uncorrupted agent definitions.

---

## 3. PHASE 1: STATE & BRANCH INTEGRATION (P1 — HIGH)

### TASK P1-01: Append-Only Event Sourcing Engine
- **ID:** `TASK-P1-01`
- **Title:** Implement Append-Only Event Logger & State Projection Engine
- **Assignee:** `tech-lead-agent` / `dev-agent`
- **Priority:** High / P1
- **Target Module:** `src/engine/event-store.js`
- **Design Pattern:** Immutable Event Log + Dynamic Read Projection
- **Behavioral Requirements:**
  1. `appendEvent(eventType, agentId, payload)`: Writes event file to `.agile_system/events/` named `YYYY-MM-DDTHH-mm-ss-sss-EVENTTYPE-UUID.json` using exclusive creation flag (`wx`). Overwrites throw `EEXIST`.
  2. `projectBoardState()`: Reads all `.json` files in events directory, sorts chronologically by filename, replays events (`TASK_CREATED`, `TASK_STATUS_UPDATED`) onto state object, returns projected tasks array.
- **Acceptance Criteria:**
  - `src/engine/event-store.js` exists.
  - `scripts/test/event-store-test.js` passes with `VERIFIED_PASS`.
  - Overwriting an existing event file throws an `EEXIST` error.

---

### TASK P1-02: Tarjan's DAG Cycle Detection Validator
- **ID:** `TASK-P1-02`
- **Title:** Integrate Tarjan's Cycle Detection Algorithm into FSM DAG Engine
- **Assignee:** `tech-lead-agent`
- **Priority:** High / P1
- **Target Module:** `src/engine/dag-validator.js`
- **Design Pattern:** DFS Recursion Stack Cycle Detection + Topological Sorting
- **Behavioral Requirements:**
  1. `validateTaskDAG(tasks)`: Constructs adjacency list from `depends_on` arrays. Performs DFS tracking `visited` and active `recursionStack`. Throws explicit error detailing cycle path if cycle detected. Returns `true` if valid DAG.
  2. `topologicalSort(tasks)`: Validates graph then returns task IDs in valid execution order (dependencies first).
- **Acceptance Criteria:**
  - `src/engine/dag-validator.js` exists.
  - Valid DAG returns `true` and sorts correctly.
  - Graph with cycle (`A->B->C->A`) throws `[DAGValidator] Circular dependency detected`.

---

### TASK P1-03: Isolated Git Ref Snapshot Checkpointing
- **ID:** `TASK-P1-03`
- **Title:** Implement Isolated Git Reference Checkpointing Engine
- **Assignee:** `devops-agent` / `dev-agent`
- **Priority:** High / P1
- **Target Module:** `src/recovery/git-snapshot.js`
- **Design Pattern:** Git Plumbing Reference Isolation (`refs/auto-snapshots/`)
- **Behavioral Requirements:**
  1. `createIsolatedSnapshot(label)`: Stages changes (`git add -A`), writes tree (`git write-tree`), creates commit object pointing to HEAD as parent (`git commit-tree`), updates reference `refs/auto-snapshots/snapshot-<label>-<timestamp>`.
  2. Does NOT move current branch pointer (HEAD remains untouched).
  3. Fallback: Creates local timestamped folder in `.backup/` if Git unavailable.
- **Acceptance Criteria:**
  - `src/recovery/git-snapshot.js` exists.
  - Snapshot creates reference under `refs/auto-snapshots/`.
  - `git log --oneline` shows active branch history remains clean.

---

## 4. PHASE 2: COGNITIVE OPTIMIZATION (P2 — MEDIUM)

### TASK P2-01: AST Code Skeletonizer & Context Pruner
- **ID:** `TASK-P2-01`
- **Title:** Implement AST Code Skeletonizer for Token-Aware Context Loading
- **Assignee:** `tech-lead-agent`
- **Priority:** Medium / P2
- **Target Module:** `src/utils/ast-pruner.js`
- **Design Pattern:** AST Structural Signature Extraction
- **Behavioral Requirements:**
  1. `generateCodeSkeleton(sourceCode)`: Extracts function/class declarations, imports, exports, and top-level comments while stripping method implementation bodies.
  2. `estimateTokenSavings(original, skeleton)`: Returns character counts and percentage savings.
- **Acceptance Criteria:**
  - `src/utils/ast-pruner.js` exists.
  - Sample class file processed by `generateCodeSkeleton` achieves >30% token reduction while retaining all function signatures.

---

### TASK P2-02: Multi-Tier Cognitive Escalation Router
- **ID:** `TASK-P2-02`
- **Title:** Implement Dynamic Model Tier Escalation Router
- **Assignee:** `tech-lead-agent`
- **Priority:** Medium / P2
- **Target Module:** `src/engine/escalation-router.js`
- **Design Pattern:** Role-Based Baseline + Failure-Triggered Escalation
- **Behavioral Requirements:**
  1. Maps roles to baseline tiers (`sm-agent` -> WEAK, `dev-agent` -> MEDIUM, `tech-lead` -> STRONG, `ceo-agent` -> VERY_STRONG).
  2. On 2 consecutive failures: escalates task to `STRONG` tier.
  3. On 4 consecutive failures: escalates task to `VERY_STRONG` tier.
  4. On 5 consecutive failures: triggers Human Decision Gate 4 (Emergency Deadlock).
- **Acceptance Criteria:**
  - `src/engine/escalation-router.js` exists.
  - Unit tests verify role baselines and failure escalation thresholds.

---

## 5. SUMMARY FOR PRODUCT OWNER & SCRUM MASTER

The Product Owner (`po-agent`) and Scrum Master (`sm-agent`) are instructed to consume this specification document and update `.agile_system/board.json` task statuses accordingly.
