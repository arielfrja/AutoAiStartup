# Company Vision

> Owned by: CEO — updated at Executive Board Review (24h cadence)

## Mission Statement
- The product is the **platform itself** — and the company **develops itself**. We run the Autonomous
  AI Startup Company (15 agents) on autopilot, and every cycle we improve the platform that runs it:
  dogfood-first as THE strategy, not a pillar.
- The platform delivers **better products in a better way**: strategy, R&D, product, engineering, QA,
  release, growth, and customer success running 24/7, on any device (Android-first), at near-zero
  cost. Today it targets **any software product**; the door stays open to physical product areas
  later (3D printing, CAD design) — we "hire" the relevant agents by creating new agent files.

## Strategic Pillars
1. **Self-development (dogfood-first):** the platform is the product we ship — every bug, command,
   and dashboard fix improves the platform, proven daily by the founder on a Moto G84.
2. **Zero-click operations:** ceremonies (1h/8h/24h) and update checks run unattended; agents resume
   from checkpoints after any interruption.
3. **Feedback-driven iteration:** every report (bug/feature/review/support/praise) flows CS → the
   relevant agent with a closed loop back to the reporter.
4. **Android-first UX:** the Control Tower dashboard must work on mobile browsers (HTTP-first),
   not just desktop with File System API.

## Long-Term Vision
- A founder types a product vision once; the platform autonomously researches, builds, releases, and
  iterates — and the platform itself is the first product proven this way. Human input only at the
  4 Decision Gates. Currently: private distribution, no fixed public timeline (both re-decided
  weekly with the founder).

## CEO Directive — Modernization Loop (2026-12-11, founder-ordered continuous loop)

The CEO runs a continuous autonomous loop (delegate → review → decide → re-delegate) until the
founder says stop. Board (`board.json`) and GitHub Project #1 are kept in sync **every cycle**
(sync script apply/pull; parity verified, counts reported). Modernization pillars this cycle:
GitHub as code+project platform per instance repo (specs §12), one GitHub App bot per role
(trio verified 2026-12-11; 12 remaining), per-agent isolated environments sized for this device
(worktree/HOME/token first; shared proot if spike proves it; real containers when a LAN host
exists), and an autonomous-AI roster redesign (remove/merge human-centric roles, add missing
AI-native roles such as security and agent-operations). CEO decides within OKRs; the 4 Human
Decision Gates still halt for the founder.

### CEO Decisions — Cycle 1 rulings (2026-12-11, on roster audit + env spike)

- **Q1 APPROVED:** target roster = **14** (merge `cpo-agent`→`po-agent`, `cso-agent`→`cmo-agent`,
  `ml-engineer-agent`→`research-scientist-agent`; create `security-agent` + `agentops-agent`).
- **Q2:** shadow `critic-agent` is **not** a seat — purge phantom references; Gauntlet loop is a
  function owned by AgentOps, invoked by SM. Fix all "16-agent" texts.
- **Q3:** `sm-agent` id kept, retitled **Delivery Orchestrator** in prose (no id rename churn).
- **Q4:** framework catalog ships all 14; dogfood instance #0 runs an active subset (core 11;
  Growth/CS/UX on-demand) via schedule participation config — no forked ids.
- **Q5:** new **Fleet** context payload for Security/AgentOps (intent, GitHub SSOT+status,
  telemetry, latest security/eval report, own RAM).
- **Q6:** Security bot least-privilege approved: `contents:read, issues:write,
  pull_requests:read, actions:read, checks:read` (metadata implicit); key-blind by design.
- **Environments:** Tier 0 (worktree/HOME/per-agent minted token) **GO — implement launcher,
  pool=2**; Tier 1b (crane-extracted Alpine rootfs + proot tool layer, model (a) native agent
  process) **CONDITIONAL GO** when a tool-sandbox need is proven; proot-distro desktop instance
  rejected for this device; Tier 2 containers **NO-GO on phone**, revisit on a LAN host.
- **Control Tower:** phased retirement **approved** per
  `docs/strategy/control-tower-retirement-assessment.md` (3a banner → 3b generated
  mission snapshot → 3c feedback `--github` → 3d deletion gated on founder Android
  sign-off §2). `TASK_STATUS_UPDATED` audit event is **preserved** in the adapter
  path when mutate APIs retire.
- **PM delegation rule (founder-directed):** the project-manager **delegates** execution
  subtasks to specialist agents (devops/backend/qa/security/research per task) and owns
  coordination, integration, board/GitHub sync, and verification of their returns — it does
  not silently do all implementation itself. Every PM return payload includes a delegation
  map (agent type + subtask + outcome); if delegation is unavailable in-session, PM reports
  that limitation explicitly instead of absorbing the work.
  **Depth-limit amendment (2026-12-12):** harness subagent depth is 1 — a depth-1 PM cannot
  spawn specialists (verified SEC-02 run). Working model: PM returns a delegation plan;
  **CEO spawns the specialists directly** and PM integrates/verifies their returns.
