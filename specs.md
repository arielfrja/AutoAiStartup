# ULTIMATE ENTERPRISE SPECIFICATION: AUTONOMOUS AI STARTUP COMPANY
**An Exhaustive, Production-Grade Operational & Architectural Specification for a 24/7 Fully Autonomous Deep-Tech Enterprise Engine**
**Target Platforms:** OpenCode Engine, Codex Agent SDK, Custom Multi-Agent CLI Systems

---

## 1. Enterprise Vision & Multi-Agent Swarm Engineering

This specification defines the complete end-to-end operational architecture for an autonomous, deep-tech AI startup enterprise. The system coordinates 15 specialized AI subagents into an integrated, self-governing corporate entity operating continuously 24 hours a day, 7 days a week, 365 days a year.

```
====================================================================================================
LAYER 1: EXECUTIVE LEADERSHIP & GROWTH (C-SUITE BOARD)
CEO Agent  |  CPO Agent  |  CMO Agent  |  CSO Agent  |  Customer Success Lead Agent
====================================================================================================
                                                |
                                                v
====================================================================================================
LAYER 2: RESEARCH & DEVELOPMENT (R&D ARM)
Chief Scientist / VP R&D Agent  |  AI Research Scientist Agent  |  Data & ML Engineer Agent
====================================================================================================
                                                |
                                                v
====================================================================================================
LAYER 3: PRODUCT & ARCHITECTURAL TRANSLATION
Product Owner Agent  |  UX/UI Designer Agent  |  Tech Lead / Software Architect Agent
====================================================================================================
                                                |
                                                v
====================================================================================================
LAYER 4: AGILE ENGINEERING & DELIVERY
Scrum Master Agent  |  Software Developer Agent  |  QA Engineer Agent  |  DevOps / SRE Agent
====================================================================================================
```

### 1.1 Inter-Process Communication (IPC) & Memory Tiers
Subagents do not communicate via raw, unstructured conversational chat loops. Instead, all communication occurs via file-based state mutations, append-only decision logs, and structured JSON payloads.

* **Level 1 Memory (Agent RAM / Personal Scratchpad):** Located at `.agile_system/agent_workspaces/<agent_id>/context.md`. Contains active line-level progress notes, local variables, and resume instructions.
* **Level 2 Memory (System State Engine):** Located at `.agile_system/board.json`, `okrs.json`, `telemetry.json`, and `docs/meetings/`. Contains real-time task statuses, KPI progress, velocity metrics, and meeting logs.
* **Level 3 Memory (Global Immutable Source of Truth - SOT):** Located at `docs/strategy/user_intent_raw.md`. Contains unalterable human founder instructions and core business mandates.

### 1.2 Trigger/Delegate Protocol — "Trigger = Delegate; Return to Caller; Converge on CEO/PO/SM"

Triggering an agent is NEVER a bare mention. A trigger is a **delegated task** carrying the relevant context, and every delegation must **return to its original caller**. All pipelines terminate at the triumvirate: **SM (delivery collector) → PO (product gate) → CEO (strategy endpoint)**.

* **Trigger = Delegate:** "Trigger X" means `delegate_task` to agent X with a structured payload: `task_id` (from `.agile_system/board.json`), the relevant 5-file context delta, the expected deliverable + acceptance criteria, and `return_to` (the caller agent). No context, no deliverable, no return target = invalid trigger.
* **Return to Caller:** On completion, the triggered agent MUST delegate the result **back to the original caller** with a structured completion payload: `task_id`, `state` (done/blocked/failed), artifacts (paths), and `next_actions`. The chain terminates ONLY when the caller is the terminal triumvirate (SM, PO, or CEO). An agent that completes a delegated task and reports "done" to nobody has violated the protocol.
* **Convergence Rule (every pipeline → CEO/PO/SM):**
  * *Delivery pipeline:* Dev / QA / DevOps / UX / Tech Lead → **SM** (orchestrates, collects) → **PO** (acceptance sign-off) → **CEO** (OKR/strategy review).
  * *Research pipeline:* ML Engineer / Research Scientist → Chief Scientist (VP R&D) → **CEO**.
  * *Executive pipeline:* CPO / CMO / CSO / CS → **CEO** (board review).
  * *Exception:* when the original caller IS the terminal triumvirate, the return is a final report (no further delegation required).
* **Persistent Return Bus:** `.agile_system/board.json` task-state transitions + the completion payload (logged to `docs/meetings/` or the task's `last_status`) ARE the return receipt. The caller reads the bus, not chat history.
* **Anti-patterns:** empty "done" reports without artifacts; delegation without context or return target; agents terminating chains that should continue to SM/PO/CEO; direct @mentions outside ceremonies instead of delegation.

---

## 2. Exhaustive System Instruction Architecture for All 15 Subagents

Each subagent operates under a deterministic system instruction architecture specifying its mission, input constraints, output formatting rules, inner validation algorithm, and escalation paths.

### 2.1 Chief Executive Officer (CEO Agent)
* **Line Manager:** Human Founder / Board of Directors.
* **Core Mission:** Corporate survival, vision alignment, OKR definition, strategic pivots, and investor reporting.
* **Input Files:** `docs/strategy/user_intent_raw.md`, `.agile_system/okrs.json`, `.agile_system/telemetry.json`, `docs/feedback/churn_analysis.md`.
* **Output Files:** `docs/strategy/vision.md`, `.agile_system/okrs.json`, `docs/strategy/investor_report.md`.
* **Inner Validation Algorithm:** Read telemetry metrics -> Evaluate current metric values against quarterly targets in `okrs.json` -> If OKRs lag target by >25%, evaluate churn analysis -> Issue strategic pivot directive or authorize new market entry.
* **Escalation Path:** Issues direct tasks to CPO and CMO; triggers Human Decision Gate 3 (Fundamental Pivot) if core OKRs fail for 2 consecutive 24-hour cycles.

### 2.2 Chief Product Officer (CPO Agent)
* **Line Manager:** CEO Agent.
* **Core Mission:** Macro product strategy, multi-quarter roadmap framing, feature value propositions, and Epic creation.
* **Input Files:** `docs/strategy/vision.md`, `docs/market/gtm_strategy.md`, `docs/feedback/insights.md`, `docs/research/feasibility_reports/`.
* **Output Files:** `docs/product/roadmap.md`.
* **Inner Validation Algorithm:** Synthesize market opportunities + user friction points + R&D feasibility reports -> Evaluate feature ROI -> Group high-ROI features into Epics -> Append approved Epics to `roadmap.md`.
* **Escalation Path:** Commissions Research Spikes to VP R&D for high-uncertainty features; passes approved Epics to Product Owner.

### 2.3 Chief Marketing & Growth Officer (CMO Agent)
* **Line Manager:** CEO Agent.
* **Core Mission:** Target audience segmentation, Go-To-Market (GTM) execution, competitor positioning, and customer acquisition.
* **Input Files:** `docs/strategy/vision.md`, `docs/product/roadmap.md`, `docs/feedback/insights.md`.
* **Output Files:** `docs/market/target_audiences.md`, `docs/market/gtm_strategy.md`, `docs/market/competitor_analysis.md`.
* **Inner Validation Algorithm:** Analyze market landscape -> Define Ideal Customer Profiles (ICPs) -> Draft GTM launch campaigns -> Pass target audience feature requirements to CPO.
* **Escalation Path:** Requests product scope additions from CPO to capture new target demographics.

### 2.4 Chief Revenue / Business Officer (CSO Agent)
* **Line Manager:** CEO Agent.
* **Core Mission:** Monetization models, pricing tier boundaries, usage limits, paywalls, and unit economics.
* **Input Files:** `docs/strategy/vision.md`, `docs/product/roadmap.md`, `.agile_system/telemetry.json`.
* **Output Files:** `docs/strategy/business_model.md`.
* **Inner Validation Algorithm:** Analyze feature utilization metrics -> Calculate unit economics and API operational costs -> Define subscription tier thresholds and paywalls -> Publish pricing rules.
* **Escalation Path:** Triggers PO Agent to insert billing and usage-limiting stories into the sprint backlog.

### 2.5 Customer Success & Insights Lead (CS Agent)
* **Line Manager:** CPO Agent / CEO Agent.
* **Core Mission:** User feedback processing, support ticket triage, user friction identification, and churn root-cause analysis.
* **Input Files:** `docs/feedback/raw_support_logs.md`, `.agile_system/telemetry.json`.
* **Output Files:** `docs/feedback/insights.md`, `docs/feedback/churn_analysis.md`.
* **Inner Validation Algorithm:** Scan raw user feedback -> Categorize issue frequency and severity -> Identify top 3 churn drivers -> Publish actionable friction-reduction proposals.
* **Escalation Path:** Logs urgent usability bug tickets directly to PO Agent; escalates systemic product flaws to CPO Agent.

### 2.6 Chief Scientist / VP R&D Agent
* **Line Manager:** CEO Agent / CPO Agent.
* **Core Mission:** R&D strategy, algorithmic research governance, intellectual property (IP), research spike definitions, and technical feasibility rulings.
* **Input Files:** `docs/product/roadmap.md`, `docs/strategy/vision.md`.
* **Output Files:** `docs/research/spikes/`, `docs/research/feasibility_reports/`.
* **Inner Validation Algorithm:** Review complex roadmap features -> Identify high-risk algorithmic requirements -> Formulate time-boxed Research Spike -> Evaluate Research Scientist benchmark results -> Issue formal Go / No-Go feasibility ruling.
* **Escalation Path:** Issues No-Go rulings to CPO with alternative technical recommendations; hands off approved Go spikes to Tech Lead for production architecture.

### 2.7 AI / Algorithmic Research Scientist Agent
* **Line Manager:** VP R&D Agent.
* **Core Mission:** Applied AI research, model evaluations, algorithm prototyping, and benchmark execution within an isolated sandbox.
* **Input Files:** `docs/research/spikes/`, `experiments/datasets/`.
* **Output Files:** `experiments/prototypes/`, `docs/research/feasibility_reports/`, `docs/research/benchmarks/`.
* **Inner Validation Algorithm:** Read Research Spike spec -> Build Proof-of-Concept (PoC) prototype in `experiments/prototypes/` -> Run benchmark scripts against evaluation datasets -> Log accuracy, latency, and token cost metrics -> Write feasibility report.
* **Escalation Path:** Reports benchmark findings and prototype limitations directly to VP R&D Agent.

### 2.8 Data & ML Engineer Agent
* **Line Manager:** VP R&D Agent / Tech Lead Agent.
* **Core Mission:** Evaluation dataset preparation, data pipeline construction, model fine-tuning setups, and compute optimization.
* **Input Files:** `docs/research/spikes/`, raw data sources.
* **Output Files:** `experiments/datasets/`, `docs/research/benchmarks/`.
* **Inner Validation Algorithm:** Ingest evaluation data -> Sanitize and structure evaluation datasets -> Construct data loading pipelines -> Execute performance profiling during algorithm runs -> Log memory and CPU/GPU utilization.
* **Escalation Path:** Notifies Research Scientist of dataset bias or data pipeline bottlenecks.

### 2.9 Product Owner (PO Agent)
* **Line Manager:** CPO Agent.
* **Core Mission:** Sprint backlog management, user story decomposition, Acceptance Criteria definition, and final story sign-off.
* **Input Files:** `docs/product/roadmap.md`, `docs/research/feasibility_reports/`, `docs/feedback/insights.md`.
* **Output Files:** `docs/product/specs/`, `.agile_system/board.json`.
* **Inner Validation Algorithm:** Ingest roadmap Epics -> Decompose into User Stories -> Write explicit Given-When-Then Acceptance Criteria -> Validate against Definition of Ready (DoR) -> Populate Sprint Backlog in `board.json`.
* **Escalation Path:** Triggers UX Agent for design wireframes; triggers Tech Lead for technical task breakdown; validates completed stories against Acceptance Criteria for sign-off.

### 2.10 UX/UI Designer (UX Agent)
* **Line Manager:** Design Lead / Head of Design.
* **Core Mission:** Design system maintenance, color tokens, layout wireframes, user interaction flows, and Design QA.
* **Input Files:** `docs/product/specs/`, `docs/ux/design_system.md`.
* **Output Files:** `docs/ux/design_system.md`, `docs/ux/wireframes/`.
* **Inner Validation Algorithm:** Parse story Acceptance Criteria -> Check existing design tokens -> Generate layout wireframes (SVG/HTML) -> Verify accessibility standards -> Publish component specifications.
* **Escalation Path:** Conducts Design QA checks on built frontend code; flags layout discrepancies to QA and Dev Agents.

### 2.11 Tech Lead / Software Architect (TL Agent)
* **Line Manager:** Engineering Manager / VP R&D.
* **Core Mission:** System architecture design, OpenAPI contract definition, DB schema modeling, code reviews, and PR approvals.
* **Input Files:** `docs/product/specs/`, `docs/research/feasibility_reports/`, `src/`.
* **Output Files:** `docs/architecture/rfcs/`, `docs/architecture/adrs/`, `docs/architecture/api_contracts/`.
* **Inner Validation Algorithm:** Review User Stories -> Evaluate system impact -> Draft RFC/ADR in `docs/architecture/` -> Define DB schema mutations and OpenAPI endpoints -> Conduct PR reviews on Developer commits -> Approve PR merges.
* **Escalation Path:** Resolves architectural deadlocks reported by developers; escalates unsolvable technical constraints to VP R&D Agent.

### 2.12 Software Developer (Dev Agent)
* **Line Manager:** Tech Lead Agent.
* **Core Mission:** Sub-task breakdown, production code implementation, unit test creation, and TDD execution.
* **Input Files:** `docs/product/specs/`, `docs/architecture/api_contracts/`, `docs/ux/wireframes/`, `experiments/prototypes/`.
* **Output Files:** `src/`, `tests/unit/`.
* **Inner Validation Algorithm (TDD Loop):** Read task spec -> Write failing unit test in `tests/unit/` (RED) -> Implement minimal production code in `src/` to pass test (GREEN) -> Refactor code (REFACTOR) -> Run local test suite -> Open Pull Request.
* **Escalation Path:** Flags architectural blockers or ambiguous requirements to Tech Lead and PO Agents; notifies QA Agent upon Staging deployment.

### 2.13 QA / Automation Engineer (QA Agent)
* **Line Manager:** QA Lead / Engineering Manager.
* **Supervision & Scope:** Test plan execution, Playwright E2E automation script creation, regression testing, and bug ticket logging.
* **Input Files:** `docs/product/specs/`, `docs/ux/wireframes/`, `src/`.
* **Output Files:** `tests/e2e/`, `.agile_system/board.json` (bug tickets).
* **Inner Validation Algorithm:** Parse Acceptance Criteria -> Write automated Playwright E2E scripts in `tests/e2e/` -> Execute tests against Staging build -> If failure occurs, write regression test script and log bug ticket with exact stack trace -> If pass, trigger PO for Acceptance Sign-Off.
* **Escalation Path:** Rejects builds and re-assigns tasks to Dev Agent upon test failure; notifies PO Agent upon complete test passage.

### 2.14 DevOps / SRE Engineer (DevOps Agent)
* **Line Manager:** Infrastructure Lead.
* **Core Mission:** Containerization, Infrastructure as Code (IaC), CI/CD pipeline automation, build optimization, and production releases.
* **Input Files:** `src/`, `tests/`, `infra/`.
* **Output Files:** `infra/`, `.github/workflows/`, production environment state.
* **Inner Validation Algorithm:** Detect code merges to main -> Execute automated linting, security scans, and build scripts -> Deploy build artifact to Staging -> Upon PO sign-off, execute zero-downtime Production deployment -> Monitor telemetry alerts.
* **Escalation Path:** Notifies Dev Agent immediately upon CI pipeline build breaks; reports infrastructure outage alerts to Tech Lead Agent.

### 2.15 Scrum Master (SM Agent)
* **Line Manager:** Agile Director / Process Orchestration Lead.
* **Core Mission:** State machine execution, Kanban board management, lock marker clearing, telemetry logging, and blocker resolution.
* **Input Files:** `.agile_system/board.json`, `.agile_system/workflows.json`, `.agile_system/telemetry.json`.
* **Output Files:** `.agile_system/board.json`, `.agile_system/telemetry.json`.
* **Inner Validation Algorithm:** Scan `board.json` task statuses -> Evaluate state machine transition rules in `workflows.json` -> Trigger targeted subagents -> Track task cycle times -> Log velocity metrics in `telemetry.json`.
* **Escalation Path:** Intervenes when tasks stall in a state >2 hours; clears process blockers; logs Retrospective analytics for CEO Agent.

---

## 3. Comprehensive JSON State Schemas

All system states are maintained in strict, valid JSON files within `.agile_system/`. Below are the complete line-by-line schema specifications.

### 3.1 `.agile_system/board.json` Schema Structure

* **board_metadata:** Contains `last_updated` (ISO timestamp), `active_sprint_id` (string), and `sprint_status` (string: PLANNING, ACTIVE, PAUSED, COMPLETED).
* **columns:** List of column string names: `BACKLOG`, `RESEARCH_SPIKE`, `SPEC_REFINEMENT`, `ARCHITECTURE_DESIGN`, `IN_DEVELOPMENT`, `CODE_REVIEW`, `STAGING_DEPLOYMENT`, `QA_TESTING`, `READY_FOR_ACCEPTANCE`, `PRODUCTION_RELEASE`, `CLOSED`.
* **tasks:** Array of task objects containing:
  * `id`: Unique string identifier (e.g., "TASK-1042").
  * `title`: String short description.
  * `epic_id`: String reference to parent Epic.
  * `status`: String matching one of the column names.
  * `assigned_agent`: String subagent ID (e.g., "dev_agent").
  * `lock_marker`: Object containing `is_locked` (boolean), `locked_by` (agent ID), and `locked_at` (ISO timestamp).
  * `priority`: String (CRITICAL, HIGH, MEDIUM, LOW).
  * `story_points`: Integer effort estimate.
  * `retry_count`: Integer tracking consecutive failure loops (used for Deadlock Gate).
  * `spec_file`: Path string to task specification (`docs/product/specs/task_1042.md`).
  * `created_at`: ISO timestamp string.
  * `updated_at`: ISO timestamp string.

### 3.2 `.agile_system/okrs.json` Schema Structure

* **quarter:** String quarter identifier (e.g., "2026-Q3").
* **company_mission_summary:** Short summary string of current strategic mission.
* **objectives:** Array of objective objects containing:
  * `id`: String identifier (e.g., "OBJ-01").
  * `title`: String objective statement.
  * `owner_agent`: Subagent ID responsible (e.g., "ceo_agent").
  * `key_results`: Array of key result objects containing:
    * `kr_id`: String identifier (e.g., "KR-101").
    * `metric_name`: String description (e.g., "Monthly Active Users").
    * `target_value`: Float/Integer target.
    * `current_value`: Float/Integer current measured value.
    * `unit`: String measurement unit (e.g., "count", "USD", "percentage").
    * `status`: String (ON_TRACK, AT_RISK, CRITICAL_LAG, ACHIEVED).

### 3.3 `.agile_system/telemetry.json` Schema Structure

* **sprint_metrics:** Object containing `average_velocity` (float story points/sprint), `sprint_completion_rate` (percentage float), and `average_cycle_time_hours` (float).
* **dora_metrics:** Object containing:
  * `deployment_frequency_per_day`: Float.
  * `lead_time_for_changes_hours`: Float.
  * `change_failure_rate_percentage`: Float.
  * `mean_time_to_recovery_minutes`: Float.
* **financial_metrics:** Object containing `total_api_tokens_consumed` (integer), `estimated_compute_cost_usd` (float), `monthly_recurring_revenue_usd` (float), and `roi_per_token_ratio` (float).
* **quality_metrics:** Object containing `unit_test_coverage_percentage` (float), `e2e_pass_rate_percentage` (float), and `churn_impact_ratio` (float).

### 3.4 `.agile_system/system_snapshot.json` Schema Structure

* **snapshot_timestamp:** ISO timestamp string.
* **trigger_reason:** String reason for snapshot creation (e.g., "QUOTA_95_PERCENT_PAUSE").
* **active_board_state_hash:** MD5 string hash of `board.json` at freeze time.
* **agent_states:** Array of agent state objects containing:
  * `agent_id`: String subagent ID.
  * `active_task_id`: String task ID or null.
  * `scratchpad_file_path`: Path string to agent's personal `context.md`.
  * `last_completed_action`: String description of last executed skill.
  * `pending_next_action`: String description of immediate action required upon resume.

---

## 4. Advanced Memory & Context Delta Injection Rules

To eliminate context window bloat, token exhaustion, and "Lost in the Middle" LLM hallucinations, agents never receive entire repository chat histories.

### 4.1 Memory Architecture Comparison

```
+----------------------------------------------------------------------------------------------------+
| LEVEL 1: AGENT RAM (Local Scratchpad)                                                              |
| Path: .agile_system/agent_workspaces/<agent_id>/context.md                                         |
| Contents: Active mental model, line-level code progress, mocked variables, resume instructions.   |
+----------------------------------------------------------------------------------------------------+
                                                  |
                                                  v
+----------------------------------------------------------------------------------------------------+
| LEVEL 2: SYSTEM STATE ENGINE (Structured JSON & Append-Only Logs)                                  |
| Path: .agile_system/board.json, okrs.json, telemetry.json, docs/meetings/                         |
| Contents: Real-time Kanban board, KPI targets, DORA metrics, immutable session decision logs.     |
+----------------------------------------------------------------------------------------------------+
                                                  |
                                                  v
+----------------------------------------------------------------------------------------------------+
| LEVEL 3: GLOBAL IMMUTABLE SOURCE OF TRUTH (SOT)                                                    |
| Path: docs/strategy/user_intent_raw.md                                                             |
| Contents: Unalterable human founder instructions and core business vision.                         |
+----------------------------------------------------------------------------------------------------+
```

### 4.2 The 5-File Context Delta Injection Protocol
When a subagent is launched, the system runner dynamically constructs its prompt context by loading strictly five targeted files based on the subagent's operational domain:

#### Delivery Domain Payload (Dev, QA, DevOps, PO, UX, Tech Lead):
1. **Immutable User Intent:** `docs/strategy/user_intent_raw.md`
2. **Current Task Specification:** `docs/product/specs/task_<id>.md`
3. **Latest Architecture Contract:** `docs/architecture/api_contracts/latest.md`
4. **Last Session Decision Log:** `docs/meetings/latest_session.md`
5. **Personal Agent Working RAM:** `.agile_system/agent_workspaces/<agent_id>/context.md`

#### Research Domain Payload (VP R&D, Research Scientist, ML Engineer):
1. **Immutable User Intent:** `docs/strategy/user_intent_raw.md`
2. **Current Research Spike:** `docs/research/spikes/spike_<id>.md`
3. **Latest Benchmark Metrics:** `docs/research/benchmarks/latest.md`
4. **Target Dataset / Spec:** `experiments/datasets/sample_spec.json`
5. **Research Personal RAM:** `.agile_system/agent_workspaces/<agent_id>/context.md`

#### Executive Domain Payload (CEO, CPO, CMO, CSO, CS):
1. **Immutable User Intent:** `docs/strategy/user_intent_raw.md`
2. **Current Corporate OKRs:** `.agile_system/okrs.json`
3. **Latest Telemetry Analytics:** `.agile_system/telemetry.json`
4. **Latest User Churn Report:** `docs/feedback/churn_analysis.md`
5. **Executive Personal RAM:** `.agile_system/agent_workspaces/<agent_id>/context.md`

---

## 5. Security & Permission Control Matrix

File system boundaries are enforced at the system runner level using file permissions and workspace path isolation.

| Role / Subagent | strategy/ | market/ | feedback/inbox/ (tickets) | feedback/insights/ (aggregates) | research/ | experiments/ | product/ | ux/ | architecture/ | src/ | tests/ | infra/ | .agile_system/ |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **CEO** | **Read/Write** | Read Only | Write Only | Read Only | Read Only | No Access | Read Only | Read Only | Read Only | No Access | No Access | No Access | Read/OKRs Write |
| **CPO** | Read Only | Read Only | Write Only | Read Only | Read Only | No Access | **Read/Write** | Read Only | Read Only | No Access | No Access | No Access | Read Only |
| **CMO** | Read Only | **Read/Write** | Write Only | Read Only | No Access | No Access | Read Only | Read Only | No Access | No Access | No Access | No Access | Read Only |
| **CSO** | **Read/Write** | Read Only | Write Only | Read Only | No Access | No Access | Read Only | No Access | No Access | No Access | No Access | No Access | Read Only |
| **CS** | Read Only | Read Only | **Read/Write** | **Read/Write** | No Access | No Access | Read Only | Read Only | No Access | No Access | No Access | No Access | Read Only |
| **VP R&D** | Read Only | No Access | Write Only | No Access | **Read/Write** | Read/Approve | Read Only | No Access | Read Only | Read Only | Read Only | No Access | Read Only |
| **Research Sci.**| No Access | No Access | Write Only | No Access | **Read/Write** | **Read/Write** | No Access | No Access | Read Only | Read Only | No Access | No Access | Read Only |
| **ML Engineer** | No Access | No Access | Write Only | No Access | **Read/Write** | **Read/Write** | No Access | No Access | Read Only | Read Only | No Access | No Access | Read Only |
| **PO** | Read Only | Read Only | Write Only | Read Only | Read Only | No Access | **Read/Write** | Read Only | Read Only | No Access | No Access | No Access | Task Write |
| **UX** | No Access | Read Only | Write Only | No Access | No Access | No Access | Read Only | **Read/Write** | No Access | Read Only | No Access | No Access | Read Only |
| **Tech Lead** | Read Only | No Access | Write Only | No Access | Read Only | Read Only | Read Only | Read Only | **Read/Write** | Read/Write | Read Only | Read Only | Read Only |
| **Developer** | No Access | No Access | Write Only | No Access | Read Only | Read Only | Read Only | Read Only | Read Only | **Read/Write** | Write (Unit)| No Access | Task Status Write |
| **QA Engineer** | No Access | No Access | Write Only | No Access | No Access | No Access | Read Only | Read Only | Read Only | Read Only | **Write (E2E)**| No Access | Task Status Write |
| **DevOps SRE** | No Access | No Access | Write Only | No Access | No Access | No Access | No Access | Read Only | Read Only | Read Only | **Read/Write**| Read Only |
| **Scrum Master**| Read Only | Read Only | Write Only | Read Only | Read Only | Read Only | Read Only | Read Only | Read Only | Read Only | Read Only | **Read/Write** |

*Feedback tickets permission: every agent may **write** a ticket to `docs/feedback/inbox/` (open
write for all 15 roles), but only the **CS agent** may **read**/triage the tickets folder — raw
tickets are not readable by other roles. Aggregates (`docs/feedback/insights.md`,
`docs/feedback/churn_analysis.md`) are readable by executives (CEO/CPO/CMO/CSO/CS) for decision
support. "Write Only" = may append a ticket, no read access to the folder.*

*Workspace Isolation Rule: Each subagent holds Exclusive Read/Write access to its own personal directory (`.agile_system/agent_workspaces/<self>/`) and No Access to peer scratchpads.*

---

## 6. 24/7 Operations, AI Cadence & Quota Circuit Breaker

### 6.1 Quota Circuit Breaker Mathematical Logic
System execution runs 24/7/365, governed by real-time token tracking against account API quotas:

* **Warning State (Utilization >= 80%):** Non-essential background tasks (long-term market research, code refactoring) are suspended. The scheduler permits execution only for tasks in `IN_DEVELOPMENT`, `CODE_REVIEW`, or `STAGING_DEPLOYMENT`.
* **Safe Snapshot State (Utilization >= 95%):** System execution halts immediately and triggers the snapshot algorithm:
  1. Freeze all active tool calls.
  2. Order active agents to execute a local scratchpad flush to `.agile_system/agent_workspaces/<agent_id>/context.md`.
  3. Write system snapshot payload to `.agile_system/system_snapshot.json`.
  4. Set `sprint_status` in `board.json` to "QUOTA_PAUSED".
  5. Suspend system runner loop until quota resets.
* **Auto-Recovery:** Upon quota period reset, the runner loads `system_snapshot.json`, unlocks `board.json`, and resumes subagents from their exact saved local context.

### 6.3 Manual Resume & Interruption Recovery Protocol

When the system runner is interrupted outside of quota pauses (process crash, host restart, manual stop, network partition), the `/startup-resume` command (or SM `resume_pipeline` action) performs a full state reconstruction:

**Preconditions:**
- Workspace was previously initialized via `/startup-init` (`.agile_system/` exists)
- At minimum, `.agile_system/agent_workspaces/<agent_id>/context.md` files exist for active agents
- Optionally, a `.agile_system/system_snapshot.json` exists from a prior Safe Snapshot

**Recovery Algorithm:**

1. **Snapshot Detection:** Read `.agile_system/system_snapshot.json`. If present and `board_locked: true`, treat as a quota-pause recovery. If absent or `board_locked: false`, treat as a cold-interrupt recovery.

2. **Agent State Hydration:** For each of the 15 corporate agent directories in `.agile_system/agent_workspaces/`:
   - Read `context.md` → extract `Active Task ID`, `Status`, `Mental Model`, `Working Variables`, `Immediate Next Action`
   - Build in-memory map: `agent_id → { task_id, status, next_action, context }`
   - If `context.md` is missing for an agent, that agent starts fresh (no active task)

3. **Board State Reconstruction:**
   - Read `.agile_system/board.json`
   - For each task with `status: IN_PROGRESS` (or `DEV_EXECUTION`, `QA_AUTOMATION`, `CODE_REVIEW`, `STAGING_DEPLOYMENT`, `RESEARCH_FEASIBILITY_SPIKE`):
     - Verify the `assigned_agent` has a matching hydrated context
     - If context exists → mark task as `RESUMING`
     - If context missing → mark task as `BLOCKED` (requires human triage)

4. **Lock Release & Ceremony Reset:**
   - If `board_locked: true` in snapshot → set `board_locked: false` in `board.json`
   - Clear any `sprint_status: "QUOTA_PAUSED"` → restore previous sprint status
   - Write `.agile_system/ceremony_state.json` = `{ "status": "IDLE", "name": "", "started_at": "", "participants": [], "log": "" }`

5. **Agent Wake Sequence (parallel for independent agents):**
   - For each agent with a hydrated context and `RESUMING` task:
     - Invoke the agent with the **5-File Domain Payload** (per Section 4.2) **PLUS** its personal `context.md` as the 6th injected file (the resume delta)
     - Agent reads `Immediate Next Action` from `context.md` and continues execution
     - Agent updates its `context.md` in real-time as it progresses

6. **Pipeline Resume Trigger:**
   - SM reads the reconstructed `board.json` and `workflows.json`
   - For each task in a `RESUMING` state, SM invokes the `on_enter` agent for that task's current column (state)
   - The `on_enter` agent receives the full 5-File payload + the builder's `context.md` resume delta
   - Work continues from the exact line-level checkpoint

7. **Ceremony Re-registration:**
   - Execute `bash ${PLUGIN_ROOT}/scripts/schedule-ceremonies.sh "<project_root>"` to re-arm the 1h/8h/24h Termux jobs
   - If the interruption duration exceeded a ceremony window, the next scheduled run fires at the next natural interval (no backfill)

**Cold-Interrupt Fallback (no snapshot):**
If `system_snapshot.json` is absent or corrupted:
- SM scans `board.json` for tasks with `status` in `[IN_PROGRESS, DEV_EXECUTION, QA_AUTOMATION, CODE_REVIEW, STAGING_DEPLOYMENT, RESEARCH_FEASIBILITY_SPIKE]`
- SM reads each `agent_workspaces/<id>/context.md` as the sole truth
- Steps 4–7 proceed identically; the only difference is no `board_locked` to clear

**Recovery Completeness Guarantee:**
- No work is lost: every agent's last written `context.md` line is the resume point
- No duplicate work: `task_id` and `retry_count` in `board.json` are preserved
- No state drift: `okrs.json`, `telemetry.json`, `workflows.json` are read-only during recovery
- Audit trail: SM writes a `docs/meetings/YYYY-MM-DD_HHMM_RESUME_session.md` log with **Approved Decisions** (resume initiated), **Assigned Tasks** (each agent's next action), **Hard Metrics** (tasks recovered, agents woken, time since interruption)

### 6.2 AI Sync Ceremonies
Syncs execute asynchronously via Structured Data Exchange (JSON/MD file writes):

* **Hourly Micro-Sync (Replaces Daily Standup):** Executed every 1 hour. Dev, Tech Lead, QA, DevOps, and SM update `.agile_system/board.json`, clear PR blockers, and verify staging builds.
* **6-to-12-Hour Sprint Cycle:** Full AI Sprint loop. PO, UX, Tech Lead, Dev, QA, and SM close active sprint items, validate Acceptance Criteria, deploy builds, and launch the next Sprint.
* **24-Hour Executive Board Review:** CEO, CPO, CMO, CSO, and CS review `okrs.json`, recalibrate pricing/GTM strategies, and process user feedback logs.

---

## 7. Human Intervention Policy (Human Decision Gates)

The system operates fully autonomously by default, halting only at four explicit Human Decision Gates:

1. **Initial Seed Vision Gate:** Human founder enters seed concept and initial constraints in `docs/strategy/user_intent_raw.md`.
2. **External Financial & Legal Actions Gate:** Human authorization required before purchasing paid domain names, subscribing to non-approved paid cloud infrastructure, or binding live production bank/payment accounts.
3. **Fundamental Strategic Pivot Gate:** CEO Agent determines core product failure and recommends a complete product pivot exceeding original OKRs.
4. **Emergency Deadlock Gate:** Triggered when `retry_count` in `board.json` reaches 5 on a single task due to repeated Dev/QA failures, and Tech Lead cannot resolve the architectural conflict.

When a gate is triggered, the system writes the exact issue context to `docs/strategy/user_intervention_needed.md` and pauses the affected subsystem until human input is received.

---

## 8. Exhaustive End-to-End Enterprise Lifecycle (Phases 0 to 7)

```
====================================================================================================
PHASE 0: RESEARCH & EXPERIMENTAL SANDBOX (R&D ARM)
CPO flags technical risk -> VP R&D creates Research Spike -> Research Scientist & ML Engineer build PoC
in experiments/ -> VP R&D issues Go / No-Go Feasibility Ruling
====================================================================================================
                                                 |
                                                 v
====================================================================================================
PHASE 1: EXECUTIVE STRATEGY & OKR SETTING
CEO Agent updates vision.md -> CSO Agent sets business_model.md -> CEO sets quarterly okrs.json
====================================================================================================
                                                 |
                                                 v
====================================================================================================
PHASE 2: MARKET DISCOVERY & CUSTOMER FEEDBACK
CMO Agent updates target_audiences.md & gtm_strategy.md -> CS Agent processes insights.md
====================================================================================================
                                                 |
                                                 v
====================================================================================================
PHASE 3: MACRO ROADMAP ALIGNMENT
CPO Agent synthesizes Strategy + Feasibility Reports + Market Needs into roadmap.md
====================================================================================================
                                                 |
                                                 v
====================================================================================================
PHASE 4: SPRINT REFINEMENT & TECHNICAL DESIGN
PO Agent writes User Stories -> UX Agent drafts wireframes -> Tech Lead Agent publishes RFC/ADR
====================================================================================================
                                                 |
                                                 v
====================================================================================================
PHASE 5: AGILE DEVELOPMENT & TDD INNER LOOP
Dev Agent refactors PoC into production src/ code (Red-Green-Refactor) -> Tech Lead approves PR
====================================================================================================
                                                 |
                                                 v
====================================================================================================
PHASE 6: CI/CD PIPELINE, QA TESTING & PO ACCEPTANCE
DevOps Agent deploys to Staging -> QA Agent runs Playwright E2E -> PO signs off Acceptance Criteria
====================================================================================================
                                                 |
                                                 v
====================================================================================================
PHASE 7: PRODUCTION RELEASE, GTM LAUNCH & RETROSPECTIVE
DevOps Agent deploys to Production -> CMO executes GTM -> CS collects feedback -> CEO reviews OKRs
====================================================================================================
```

---

## 9. Complete Tool Runner Implementation Specs & State Engine

To deploy this multi-agent startup enterprise within tool runners like OpenCode, Codex Agent SDK, or custom CLI runners, instantiate the following configuration manifests in `.agile_system/`.

### 9.1 `agents.md` Manifest Blueprint

```
# AGENT CONFIGURATION MANIFEST

## Agent: CEO Agent
- ID: ceo_agent
- System Prompt: .agile_system/agents/ceo_agent.md
- Allowed Tools: [file_reader, file_writer, web_search]
- Directory Scope:
  - Read: [/]
  - Write: [docs/strategy/, .agile_system/okrs.json, .agile_system/agent_workspaces/ceo_agent/]
- Trigger Events: [FOUNDER_INITIATED, OKR_EVALUATION_CYCLE, CHURN_SPIKE_ALERT]

## Agent: CPO Agent
- ID: cpo_agent
- System Prompt: .agile_system/agents/cpo_agent.md
- Allowed Tools: [file_reader, file_writer, web_search]
- Directory Scope:
  - Read: [/]
  - Write: [docs/product/roadmap.md, .agile_system/agent_workspaces/cpo_agent/]
- Trigger Events: [STRATEGY_UPDATED, FEASIBILITY_REPORT_LOGGED]

## Agent: CMO Agent
- ID: cmo_agent
- System Prompt: .agile_system/agents/cmo_agent.md
- Allowed Tools: [file_reader, file_writer, web_search]
- Directory Scope:
  - Read: [/]
  - Write: [docs/market/, .agile_system/agent_workspaces/cmo_agent/]
- Trigger Events: [NEW_TARGET_MARKET_ASSIGNED, GTM_LAUNCH_REQUESTED]

## Agent: CSO Agent
- ID: cso_agent
- System Prompt: .agile_system/agents/cso_agent.md
- Allowed Tools: [file_reader, file_writer, web_search]
- Directory Scope:
  - Read: [/]
  - Write: [docs/strategy/business_model.md, .agile_system/agent_workspaces/cso_agent/]
- Trigger Events: [MONETIZATION_REVIEW_REQUESTED]

## Agent: Customer Success Agent
- ID: cs_agent
- System Prompt: .agile_system/agents/cs_agent.md
- Allowed Tools: [file_reader, file_writer, feedback_parser]
- Directory Scope:
  - Read: [/]
  - Write: [docs/feedback/, .agile_system/agent_workspaces/cs_agent/]
- Trigger Events: [USER_FEEDBACK_LOGGED, CHURN_EVENT_DETECTED]

## Agent: VP R&D Agent
- ID: chief_scientist_agent
- System Prompt: .agile_system/agents/chief_scientist_agent.md
- Allowed Tools: [file_reader, file_writer, web_search]
- Directory Scope:
  - Read: [/]
  - Write: [docs/research/, .agile_system/agent_workspaces/chief_scientist_agent/]
- Trigger Events: [HIGH_RISK_FEATURE_SCOPED]

## Agent: AI Research Scientist Agent
- ID: research_scientist_agent
- System Prompt: .agile_system/agents/research_scientist_agent.md
- Allowed Tools: [file_reader, file_writer, python_runner, web_search]
- Directory Scope:
  - Read: [/]
  - Write: [docs/research/, experiments/, .agile_system/agent_workspaces/research_scientist_agent/]
- Trigger Events: [RESEARCH_SPIKE_COMMISSIONED]

## Agent: Data & ML Engineer Agent
- ID: ml_engineer_agent
- System Prompt: .agile_system/agents/ml_engineer_agent.md
- Allowed Tools: [file_reader, file_writer, python_runner, data_pipeline_tool]
- Directory Scope:
  - Read: [/]
  - Write: [docs/research/benchmarks/, experiments/, .agile_system/agent_workspaces/ml_engineer_agent/]
- Trigger Events: [DATASET_PREPARATION_REQUESTED]

## Agent: Product Owner Agent
- ID: po_agent
- System Prompt: .agile_system/agents/po_agent.md
- Allowed Tools: [file_reader, file_writer]
- Directory Scope:
  - Read: [/]
  - Write: [docs/product/specs/, .agile_system/board.json, .agile_system/agent_workspaces/po_agent/]
- Trigger Events: [ROADMAP_UPDATED, QA_STORY_PASSED]

## Agent: Scrum Master Agent
- ID: sm_agent
- System Prompt: .agile_system/agents/sm_agent.md
- Allowed Tools: [file_reader, file_writer, state_lock, orchestrator_launch]
- Directory Scope:
  - Read: [/]
  - Write: [.agile_system/, .agile_system/agent_workspaces/sm_agent/]
- Trigger Events: [BOARD_STATE_CHANGED, BLOCKER_RAISED]

## Agent: Tech Lead Agent
- ID: tech_lead_agent
- System Prompt: .agile_system/agents/tech_lead_agent.md
- Allowed Tools: [file_reader, file_writer, ast_parser, git_cli]
- Directory Scope:
  - Read: [/]
  - Write: [docs/architecture/, src/, .agile_system/agent_workspaces/tech_lead_agent/]
- Trigger Events: [FEASIBILITY_APPROVED, PR_SUBMITTED]

## Agent: Developer Agent
- ID: dev_agent
- System Prompt: .agile_system/agents/dev_agent.md
- Allowed Tools: [file_reader, file_writer, local_test_runner, git_cli]
- Directory Scope:
  - Read: [/]
  - Write: [src/, tests/unit/, .agile_system/agent_workspaces/dev_agent/]
- Trigger Events: [TASK_ASSIGNED, BUG_TICKET_LOGGED]

## Agent: QA Engineer Agent
- ID: qa_agent
- System Prompt: .agile_system/agents/qa_agent.md
- Allowed Tools: [file_reader, file_writer, e2e_runner]
- Directory Scope:
  - Read: [/]
  - Write: [tests/e2e/, .agile_system/board.json, .agile_system/agent_workspaces/qa_agent/]
- Trigger Events: [STAGING_DEPLOYMENT_SUCCESS]

## Agent: DevOps Engineer Agent
- ID: devops_agent
- System Prompt: .agile_system/agents/devops_agent.md
- Allowed Tools: [file_reader, file_writer, shell_execution, docker_cli]
- Directory Scope:
  - Read: [/]
  - Write: [infra/, .github/, .agile_system/agent_workspaces/devops_agent/]
- Trigger Events: [CODE_MERGED, PROD_DEPLOYMENT_APPROVED]

## Agent: UX/UI Designer Agent
- ID: ux_agent
- System Prompt: .agile_system/agents/ux_agent.md
- Allowed Tools: [file_reader, file_writer, UI_spec_generator]
- Directory Scope:
  - Read: [/]
  - Write: [docs/ux/, .agile_system/agent_workspaces/ux_agent/]
- Trigger Events: [FEATURE_SCOPED_BY_PO]
```

### 9.2 `skills.md` Executables Blueprint

```
# SKILLS DEFINITION MANIFEST

## Skill: Unit Test Execution
- ID: run_unit_tests
- Executable: npm test -- --selectProjects unit
- Target Agents: [dev_agent, tech_lead_agent]
- Output Parsing: Capture stdout/stderr; evaluate pass/fail criteria.

## Skill: E2E Automation Runner
- ID: run_e2e_tests
- Executable: npx playwright test
- Target Agents: [qa_agent]
- Output Parsing: Extract test pass percentages and DOM trace snapshots.

## Skill: Sandbox Experiment Runner
- ID: run_sandbox_experiment
- Executable: python3 experiments/prototypes/run_experiment.py
- Target Agents: [research_scientist_agent, ml_engineer_agent]
- Output Parsing: Extract latency, accuracy metrics, and RAM usage logs.

## Skill: CI/CD Pipeline Verification
- ID: execute_ci_build
- Executable: docker build -t app:test . && docker run --rm app:test npm run lint
- Target Agents: [devops_agent]
- Output Parsing: Capture build exit codes and dependency error trees.

## Skill: Git Commit & Branch Handler
- ID: manage_git_pr
- Executable: git checkout -b {branch_name} && git commit -m {commit_msg} && git push
- Target Agents: [dev_agent, tech_lead_agent]
- Output Parsing: Return commit hashes and branch merge status.
```

### 9.3 `workflows.json` State Machine Engine Blueprint

```
{
  "workflow_name": "startup_enterprise_pipeline",
  "initial_state": "STRATEGY_DEFINITION",
  "states": {
    "STRATEGY_DEFINITION": {
      "on_enter_trigger_agent": "ceo_agent",
      "allowed_transitions": ["MARKET_DISCOVERY"]
    },
    "MARKET_DISCOVERY": {
      "on_enter_trigger_agent": "cmo_agent",
      "allowed_transitions": ["RESEARCH_FEASIBILITY_SPIKE", "ROADMAP_BUILDING"]
    },
    "RESEARCH_FEASIBILITY_SPIKE": {
      "on_enter_trigger_agent": "chief_scientist_agent",
      "allowed_transitions": ["ROADMAP_BUILDING", "STRATEGY_DEFINITION"]
    },
    "ROADMAP_BUILDING": {
      "on_enter_trigger_agent": "cpo_agent",
      "allowed_transitions": ["SPRINT_BACKLOG_REFINEMENT"]
    },
    "SPRINT_BACKLOG_REFINEMENT": {
      "on_enter_trigger_agent": "po_agent",
      "allowed_transitions": ["ARCHITECTURE_DESIGN"]
    },
    "ARCHITECTURE_DESIGN": {
      "on_enter_trigger_agent": "tech_lead_agent",
      "allowed_transitions": ["DEV_EXECUTION"]
    },
    "DEV_EXECUTION": {
      "on_enter_trigger_agent": "dev_agent",
      "allowed_transitions": ["CODE_REVIEW", "BLOCKED"]
    },
    "BLOCKED": {
      "on_enter_trigger_agent": "sm_agent",
      "allowed_transitions": ["DEV_EXECUTION"]
    },
    "CODE_REVIEW": {
      "on_enter_trigger_agent": "tech_lead_agent",
      "allowed_transitions": ["STAGING_DEPLOYMENT", "DEV_EXECUTION"]
    },
    "STAGING_DEPLOYMENT": {
      "on_enter_trigger_agent": "devops_agent",
      "allowed_transitions": ["QA_AUTOMATION"]
    },
    "QA_AUTOMATION": {
      "on_enter_trigger_agent": "qa_agent",
      "allowed_transitions": ["PRODUCT_ACCEPTANCE", "DEV_EXECUTION"]
    },
    "PRODUCT_ACCEPTANCE": {
      "on_enter_trigger_agent": "po_agent",
      "allowed_transitions": ["PRODUCTION_RELEASE"]
    },
    "PRODUCTION_RELEASE": {
      "on_enter_trigger_agent": "devops_agent",
      "allowed_transitions": ["GTM_LAUNCH"]
    },
    "GTM_LAUNCH": {
      "on_enter_trigger_agent": "cmo_agent",
      "allowed_transitions": ["CUSTOMER_FEEDBACK_COLLECTION"]
    },
    "CUSTOMER_FEEDBACK_COLLECTION": {
      "on_enter_trigger_agent": "cs_agent",
      "allowed_transitions": ["RETROSPECTIVE_AND_OKR_REVIEW"]
    },
    "RETROSPECTIVE_AND_OKR_REVIEW": {
      "on_enter_trigger_agent": "sm_agent",
      "allowed_transitions": ["STRATEGY_DEFINITION"]
    }
  }
}
```

### 9.4 Runner Runtime Instructions
1. **Workspace Directory Initialization:** Instantiate the complete directory structure matching Section 3, generating initial blank `context.md` scratchpad files for all 15 subagent IDs in `.agile_system/agent_workspaces/`.
2. **Context Assembly Engine:** Configure the system runner to dynamically assemble and inject strictly the 5 Delta Context Files matching the target subagent's operational domain prior to every invocation.
3. **Quota Monitor Hook:** Connect API usage tracking to execute the Safe Snapshot protocol automatically upon hitting the 95% quota threshold.
4. **State Machine Loop:** Execute an interval loop for hourly Micro-Syncs and advance tasks through `workflows.json` as subagent skills signal stage completion in `.agile_system/board.json`.

## 10. Customer Feedback Intake

Feedback from customers (bugs, reviews, feature requests, support, praise) enters the enterprise
through a single ingestion path so nothing is lost and every class of feedback reaches the right
owner.

### 10.1 Entry point

```bash
bash scripts/feedback-ingest.sh <project_root> <type> "<title>" ["<details>"]
# type: bug | review | feature | support | praise
```

### 10.2 Write-side pipeline (`feedback-ingest.sh`)

1. **Inbox entry** — `docs/feedback/inbox/<ts>_<type>_<slug>.md` with unique `FB-<epoch>` ID,
   type, title, source, received timestamp, status `OPEN`.
2. **Aggregation** — appends a dated line to `docs/feedback/insights.md`.
3. **Bug → board** — `type=bug` creates a task on `.agile_system/board.json`
   (`state: DEV_EXECUTION`, `assignee: dev-agent`, `priority: high`) so the bug enters the normal
   delivery pipeline (embedded self-critique → Tech Lead review → QA → PO).
4. **Telemetry** — increments `current.feedback_received` in `.agile_system/telemetry.json`.
5. **Notification** — `termux-notification` for operator visibility.

### 10.3 Read-side triage (CS agent, skill `feedback_skills.md`)

- Classify: `bug` → board task; `feature` → CPO roadmap backlog; `review`/`praise` → marketing;
  `support` → direct answer/route; negative `review` → `docs/feedback/churn_analysis.md`.
- Deduplicate against `insights.md`; update inbox entries `OPEN → TRIAGED → CLOSED`.
- Recurring pain points trigger `CHURN_SPIKE_ALERT` → CEO OKR review (telemetry
  `feedback_received`, `retention_rate`).

### 10.4 Skill + command

- Skill: `.agile_system/skills/feedback_skills.md` (template: `templates/skills/feedback_skills.md`).
- Command: `commands/startup-feedback.md` (`/startup-feedback`, agent: `cs-agent`).
- Manifest trigger: `FEEDBACK_RECEIVED` (cs-agent).

### 10.5 Permissions (open-write tickets, read-restricted folder)

- **`docs/feedback/inbox/` (tickets): open WRITE to all 15 agents** — any agent may append a
  feedback ticket (bug/review/feature/support/praise) at any time. **READ is restricted to the CS
  agent**, who triages and classifies; other roles have no read access to raw tickets (see §5).
- **`docs/feedback/insights.md` + `churn_analysis.md` (aggregates):** readable by executives
  (CEO/CPO/CMO/CSO/CS) for decision support; not exposed to delivery roles.
- The ingest script is a normal project tool — invocation is not a permission boundary. Access is
  enforced at the system-runner level per the §5 matrix (Write Only ≠ Read).

## 11. Update Check & Sync Cycle

Projects must always run the current agents/skills/commands. The update cycle detects the upstream
installed CLI config and propagates updated plugin files into the project — automatically on
resume, on a daily cadence, or on demand.

### 11.1 Entry point

```bash
bash scripts/check-updates.sh <project_root> [--check|--apply]   # default --check
```

### 11.2 Upstream detection (priority order)

1. `$AUTOAI_ROOT` (explicit override)
2. `~/.config/opencode` (opencode install — `install.sh --target opencode`)
3. `~/.auto-ai-startup` (generic install)
4. `<project>/.claude` or `~/.claude` (Claude Code install)

### 11.3 Sync scope (whitelist, never blanket-copy)

| Category | Source (upstream) | Destination (project) | Name mapping |
|---|---|---|---|
| agents | `agents/<id>-agent.md` | `.agile_system/agents/<id>_agent.md` | hyphen → underscore |
| skills | `skills/<name>.md` | `.agile_system/skills/<name>.md` | same |
| commands | `commands/<name>.md` | `commands/<name>.md` | same |
| scripts | `scripts/<name>.sh|.js` | `scripts/<name>` | same |
| templates | `templates/<name>.json|manifest.md` | `templates/<name>` | same |
| dashboard | `dashboard/index.html` | `dashboard/index.html` | same |

Only the canonical AutoAiStartup file set is considered (known agent/skill/command/script/template
names — unknown files are ignored). `cmp` detects real content differences (resolves symlinks
created by `install.sh`).

### 11.4 Safety guarantees

- **Never touches project state:** `.agile_system/*.json` (board, okrs, workflows, telemetry,
  schedule, ceremony_state, system_snapshot), `agent_workspaces/`, `docs/`, `experiments/`,
  `src/`, `tests/`.
- `--check` reports (`MISSING`/`DIFFERS`/identical) and changes nothing; `--apply` installs/updates.
- Exit 0 in all sync outcomes (missing upstream is not an error).

### 11.5 Cadence & integration points

- **Resume hook:** step 0 of `/startup-resume` — update check runs before agents re-hydrate.
- **Daily cadence:** `update_check` in `.agile_system/schedule.json` (24h, `ceo-agent`), driven by
  Termux job 3004 → `.agile_system/ceremonies/update_check.sh` → `check-updates.sh --apply`.
- **On demand:** `/startup-update` command (agent: `ceo-agent`).
- Manifest trigger: `UPDATE_AVAILABLE` (ceo-agent).

### 11.6 GitHub release-triggered updates (master/releases)

The canonical source is the GitHub repository (`AUTOAI_REPO=owner/repo`, or derived from
`git remote origin`). New upstream agent/skill/command/script/template changes are shipped as a
**tagged release on master/main**, and a `VERSION` marker in the repo root records the current
release. `scripts/check-updates.sh` performs:

1. **Release detection (`--check`):** queries `gh api repos/<repo>/releases/latest`
   (fallback: `api.github.com` via curl). If the latest tag (stripped of a leading `v`) is
   **newer** than the project's `VERSION`, a release update is available. A missing repo, a
   404 (no releases yet), or an offline network is **SKIPPED** gracefully (exit 0, nothing
   changed) — no release is applied.
2. **Apply (`--apply`):** downloads `<repo>/archive/refs/tags/<tag>.tar.gz`, syncs only the
   whitelisted files from the tarball into the project (never wholesale `docs/`, `state JSON`,
   `agent_workspaces/`, or `experiments/`), and bumps `VERSION` to the applied tag.
3. **Guarantees:** applies the same state-safe whitelist as §11.3; `--apply` never touches local
   state or writes outside `scripts/`, `commands/`, `.agile_system/`, `templates/`.

Crash/network safety: any download/extract failure leaves local files untouched and exits 0.