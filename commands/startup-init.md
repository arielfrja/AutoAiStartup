---
description: Bootstrap the Startup Enterprise Orchestration system (24/7 autonomous AI company) in the current project. Creates .agile_system/ (board, okrs, workflows, schedule, snapshot, archive, manifest, ceremonies), full docs/ tree (strategy, market, feedback, research, product, ux, architecture, meetings), experiments/ R&D sandbox, src/, tests/, infra/. 14 corporate roles with embedded self-critique + higher-rank review (framework catalog; an instance may run an active subset via `active_agents` in schedule.json — empty = all 14).
agent: ceo-agent
---

# Startup Enterprise System Initialization

Scaffold the complete AI Startup Company framework in the current project root. Transforms the repo into an autonomous multi-agent company: Layer 1 (Executive: CEO / CMO (Growth & Revenue) / CS) defines strategy and direction, Layer 2 (R&D Arm: VP R&D / Research Scientist (Research Engineer)) de-risks high-uncertainty algorithms in an isolated sandbox, Layer 3 (Product & Architecture: PO / UX / Tech Lead) translates strategy into shippable specs, Layer 4 (Delivery: Delivery Orchestrator (sm-agent) / Dev / QA / DevOps) ships it through embedded self-critique + higher-rank review quality gates, and Layer 5 (Fleet & Security: Security / AgentOps) audits the fleet itself. The Gauntlet loop is an AgentOps-owned function invoked by SM — there is no critic seat.

## Directories to create

```
.agile_system/
.agile_system/agents/
.agile_system/skills/
.agile_system/archive/
.agile_system/ceremonies/
.agile_system/agent_workspaces/
.agile_system/agent_workspaces/ceo_agent/
.agile_system/agent_workspaces/cmo_agent/
.agile_system/agent_workspaces/cs_agent/
.agile_system/agent_workspaces/chief_scientist_agent/
.agile_system/agent_workspaces/research_scientist_agent/
.agile_system/agent_workspaces/po_agent/
.agile_system/agent_workspaces/sm_agent/
.agile_system/agent_workspaces/tech_lead_agent/
.agile_system/agent_workspaces/dev_agent/
.agile_system/agent_workspaces/qa_agent/
.agile_system/agent_workspaces/devops_agent/
.agile_system/agent_workspaces/ux_agent/
.agile_system/agent_workspaces/security_agent/
.agile_system/agent_workspaces/agentops_agent/
docs/strategy/
docs/market/
docs/feedback/
docs/research/
docs/research/spikes/
docs/research/feasibility_reports/
docs/research/benchmarks/
docs/product/
docs/product/specs/
docs/ux/
docs/ux/wireframes/
docs/architecture/
docs/architecture/rfcs/
docs/architecture/adrs/
docs/architecture/api_contracts/
docs/meetings/
experiments/
experiments/prototypes/
experiments/datasets/
experiments/evaluations/
src/
tests/unit/
tests/integration/
tests/e2e/
infra/
.github/workflows/
dashboard/
```

## Files to create

The plugin ships templates in its own `templates/` directory. Copy each template into the target project, then fill the placeholders. Do NOT invent the contents yourself — read the plugin templates verbatim and copy them.

### State files (from `${PLUGIN_ROOT}/templates/`)

- `.agile_system/board.json`              ← copy `templates/board.json`
- `.agile_system/okrs.json`               ← copy `templates/okrs.json`
- `.agile_system/workflows.json`          ← copy `templates/workflows.json` (includes the `RESEARCH_FEASIBILITY_SPIKE` state)
- `.agile_system/telemetry.json`          ← copy `templates/telemetry.json`
- `.agile_system/schedule.json`           ← copy `templates/schedule.json` (includes `research_spike_review` cadence; `active_agents: []` = full 14-agent catalog — set a core subset, e.g. dogfood core 11, to run fewer agents per ceremony)
- `.agile_system/ceremony_state.json`     ← copy `templates/ceremony_state.json`
- `.agile_system/system_snapshot.json`    ← copy `templates/system_snapshot.json`
- `.agile_system/estimation_calibration.json` ← copy `templates/estimation_calibration.json` (v2 seed; recomputed by `scripts/estimation-calibrate.js`)
- `.agile_system/manifest.md`             ← copy `templates/manifest.md` (14 agents)

### Instance config (GitHub transport, specs §12.2) — framework vs instance

This repo (where you ran `/startup-init`) is the **instance/target repo** the team will live in and maintain — not the framework/plugin repo. Generate its instance config from the template:

- `.agile_system/github-project.json` ← copy `templates/github-project-mapping.json`, then replace **every** `{{PLACEHOLDER}}` with this repo's real values: `repo` = `<owner>/<this-repo>`, `project.owner` = same owner (user or org), `project.number` = `null` until the PO creates the Project, `identity.transport.transport_account` = the PO's machine-account username. The template's `_example_instance_0` block (the framework repo dogfooding itself) is documentation only — do not copy its values unless this repo *is* that example. This file is the **instance SSOT** (specs §12.6): expand it to the full **14-agent skeleton** (`identity.agent_apps`, one entry per agent from `templates/github-apps-matrix.json`: slug `autoai-<agent>`, status `not_registered`, null IDs, key_env/key_file pointers, permissions snapshot) — `/startup-init` generates all 14, never just the pilot trio. **Track it:** add `!.agile_system/github-project.json` + `*.pem` to this repo's `.gitignore` (non-secret inventory is committable; keys/tokens never are — `_secrets_note` in the file states the boundary).
- **Gate-2/O2 per-instance checklist:** the machine account is invited Write on *this* repo and on *this* repo's Project by this repo's admin (PO) — exact clicks: `${PLUGIN_ROOT}/docs/strategy/gate2_o2_runbook.md` "PER TARGET REPO" section (the machine-account/PAT/`GH_TOKEN` parts are ONCE-per-device, done by the PO beforehand). Until that invite exists, sync stays dry-run.
- **Non-empty existing repo (the common case — e.g. a live web app):** inventory before scaffolding: (1) list existing open issues (`gh issue list --state open`) and optionally import each as a board task (`autoai_id` marker, idempotent — never duplicate on re-run); (2) note existing branch protection / CODEOWNERS / CI — the enterprise extends them, never overwrites (devops-agent extends CI; tech-lead-agent respects CODEOWNERS); (3) `src/` (and `tests/`, `infra/`) templates are placeholders — create them **only where absent**, never overwrite existing code/layout.

### Skills (from `${PLUGIN_ROOT}/templates/skills/`)

- `.agile_system/skills/git_skills.md`
- `.agile_system/skills/testing_skills.md`
- `.agile_system/skills/quality_bars.md`
- `.agile_system/skills/okr_skills.md`
- `.agile_system/skills/context_loader.md`   ← 5-File Rule, three domain payloads (delivery / research / executive)
- `.agile_system/skills/quota_manager.md`
- `.agile_system/skills/research_skills.md` ← Research Spike + Feasibility Report + Go/No-Go ruling protocol

### Agent system prompts (from `${PLUGIN_ROOT}/agents/`)

Copy each of these into `.agile_system/agents/` with the underscore form of the agent id:
- `ceo_agent.md` ← `agents/ceo-agent.md`
- `cmo_agent.md` ← `agents/cmo-agent.md`
- `cs_agent.md` ← `agents/cs-agent.md`
- `chief_scientist_agent.md` ← `agents/chief-scientist-agent.md`   (VP R&D)
- `research_scientist_agent.md` ← `agents/research-scientist-agent.md`
- `po_agent.md` ← `agents/po-agent.md`
- `ux_agent.md` ← `agents/ux-agent.md`
- `tech_lead_agent.md` ← `agents/tech-lead-agent.md`
- `sm_agent.md` ← `agents/sm-agent.md`
- `dev_agent.md` ← `agents/dev-agent.md`
- `qa_agent.md` ← `agents/qa-agent.md`
- `devops_agent.md` ← `agents/devops-agent.md`
- `security_agent.md` ← `agents/security-agent.md`
- `agentops_agent.md` ← `agents/agentops-agent.md`

### Per-agent L1 RAM checkpoint (`.agile_system/agent_workspaces/<agent_id>/context.md`)

Create one for every agent id listed above, using this template:

```markdown
# L1 Workspace Context — <AGENT ROLE>

## Active Task Metadata
- Task ID: <board id>
- Status: <in_progress|blocked|completed>

## Mental Model & Progress
- <What you understand about the current task and what has been done>

## Working Variables
- <Key variables, file paths, command history>

## Immediate Next Action
- <The exact next step to take on resume>
```

### Strategy docs (`docs/strategy/`)
- `user_intent_raw.md` — **IMMUTABLE SOURCE OF TRUTH** (read-only for ALL agents, never edit/summarize): raw human seed vision written once at initialization. Leave a single-line H1 placeholder: `# Founder Intent (immutable — do not edit)` and instruct the user to fill it in. Trigger the **Initial Seed Vision** Human Decision Gate.
- `user_intervention_needed.md` — template for human decision gates (written by SM/CEO when halting)
- `vision.md` — long-term company vision, mission statement, strategic pillars (owned by CEO)
- `business_model.md` — monetization tiers, pricing structures, revenue streams (owned by CMO, Growth & Revenue; CEO approves)
- `okrs.md` — human-readable active/historical OKRs (owned by CEO)
- `investor_report.md` — automated company health update from telemetry (owned by CEO)

### Market docs (`docs/market/`)
- `target_audiences.md` — Ideal Customer Profiles, persona definitions (owned by CMO)
- `gtm_strategy.md` — positioning, campaigns, launch messaging (owned by CMO)
- `competitor_analysis.md` — market landscape, feature matrix vs competitors (owned by CMO)

### Feedback docs (`docs/feedback/`)
- `insights.md` — aggregated user feedback, feature requests, pain points (owned by CS)
- `churn_analysis.md` — root-cause analysis of user drop-offs (owned by CS)

### Research docs (`docs/research/`) — R&D Arm level
- `spikes/` — one file per Research Spike (`spike_<id>.md`) commissioned by VP R&D. See `.agile_system/skills/research_skills.md` for the required sections (Hypothesis, Success criteria, Compute budget, Time-box, Owner, Dataset).
- `feasibility_reports/` — one file per spike (`report_<id>.md`) authored by Research Scientist. See `research_skills.md` for the required sections (Verdict, Metrics table, Caveats, Production refactor notes).
- `benchmarks/latest.md` — single rolling summary of the most recent benchmark run (latency p50/p95, accuracy, RAM, $ / 1k calls). Updated by Research Scientist (Research Engineer) after each `experiments/evaluations/` run.

### Product docs (`docs/product/`)
- `roadmap.md` — multi-quarter macro roadmap, horizon-tagged epic definitions (owned by PO). Consumes `docs/research/feasibility_reports/` so the roadmap reflects Go/No-Go rulings.
- `specs/` — one file per User Story (`task_<id>.md`) with Given-When-Then acceptance criteria AND a `quality_bar` block (type + reference + pass condition). Owned by PO.

### UX docs (`docs/ux/`)
- `design_system.md` — UI components, design tokens, accessibility specs (owned by UX)
- `wireframes/` — SVG/HTML layouts and interaction flows (owned by UX)

### Architecture docs (`docs/architecture/`)
- `rfcs/` — Requests for Comments for major architectural changes (owned by Tech Lead)
- `adrs/` — Architectural Decision Records (owned by Tech Lead)
- `api_contracts/` — OpenAPI specs, DB schemas, system diagrams (owned by Tech Lead). The Delivery Domain 5-File Rule references `api_contracts/latest.md` — keep that file current as the canonical contract.

### Meeting logs (`docs/meetings/`) — Append-only decision records (owned by SM)
- `_template.md` ← copy `templates/meetings/_template.md` (exactly 3 sections: Approved Decisions, Assigned Tasks, Hard Metrics)
- `YYYY-MM-DD_HHMM_session.md` — one immutable log per ceremony (micro-sync, sprint, exec review, research spike review); never edited once closed

### `experiments/` — ISOLATED R&D SANDBOX (specs §3, §5)
- `prototypes/` — PoC code scripts (`run_<id>.py` / `.ts`). NEVER imported by `src/`. Self-contained; pin deps locally.
- `datasets/` — evaluation datasets and a single `sample_spec.json` (schema, size, splits, distribution) consumed by the Research 5-File Rule.
- `evaluations/` — benchmark logs (`<spike_id>_run_<n>.json`) produced by Research Scientist (Research Engineer) runs.

### `dashboard/index.html` — Control Tower (zero-backend operations dashboard)

Copy the canonical `${PLUGIN_ROOT}/dashboard/index.html` verbatim into `dashboard/index.html` — it is a self-contained single-file web app (Vue 3 + Tailwind via CDN). Do not rewrite or summarize it. It has:
- 5 tier modules with the 14-agent matrix (Executive / R&D / Product & Architecture / Delivery / Fleet & Security), each agent's `context.md` RAM inspector/editor
- 18-stage pipeline stepper including `RESEARCH_FEASIBILITY_SPIKE`
- Quota circuit-breaker gauge (80% warning / 95% safe-pause)
- 4 Human Decision Gates
- 5-File Context Delta Inspector (exposes all three domain payloads: delivery / research / executive)
- Zero backend via W3C File System Access API — the founder picks the repo root; the dashboard reads/writes `.agile_system/` and `docs/` every 2s.

**Serve it:** `bash ${PLUGIN_ROOT}/scripts/serve-dashboard.sh` (or `/serve-control-tower`) starts a zero-dependency Node static server at `http://localhost:8080/dashboard`.

## Resume After Interruption

If the pipeline was stopped (host restart, crash, manual pause), run:

```bash
/resume-enterprise
```

This reads `.agile_system/system_snapshot.json` (if present) and each agent's `.agile_system/agent_workspaces/<id>/context.md`, unlocks the board, re-hydrates every agent's last checkpoint, and continues execution from the exact saved state. See `specs.md` §6.3 for the full recovery algorithm.

## Post-creation

1. Run `bash ${PLUGIN_ROOT}/scripts/schedule-ceremonies.sh "$(pwd)"` to register the micro_sync (1h), sprint_cycle (8h), and exec_review (24h) Termux scheduled jobs (the optional `research_spike_review` cadence runs in-band with exec_review in the runner; no separate Termux job needed unless the user wants one). Ceremony events arrive via `.agile_system/ceremonies/*.sh` wrappers; SM orchestrates the pause/resume protocol (agents checkpoint to `.agile_system/agent_workspaces/<id>/context.md` before yielding).
2. Serve the Control Tower with `bash ${PLUGIN_ROOT}/scripts/serve-dashboard.sh` (or `/serve-control-tower`) — it opens `http://localhost:8080/dashboard`, where the founder connects the repo folder via the File System Access API.
3. Place `AGENTS.md` at the project root so the host CLI agent picks up the conventions. (Copy `${PLUGIN_ROOT}/AGENTS.md` and customize; the shipped copy already points at `specs.md` for the authoritative matrix.)
4. Verify the instance config resolves to THIS repo: `node ${PLUGIN_ROOT}/scripts/github-project-sync.js --project-root "$(pwd)"` (dry-run default) must print `RESOLVED instance: repo=<owner>/<this-repo>` from `instance-config:…` — if it prints the placeholder WARNING, fix `.agile_system/github-project.json` before reporting done.
5. Report the complete structure and explain the enterprise workflow (Phases 0 to 7):

```
PHASE 0: RESEARCH & EXPERIMENTAL SANDBOX (R&D ARM)
        PO/Tech Lead flags technical risk -> VP R&D commissions Research Spike
        -> Research Scientist (Research Engineer) builds PoC + datasets/benchmarks in experiments/prototypes/
        -> VP R&D issues Go / No-Go from docs/research/feasibility_reports/
        -> Go: poC refactored into src/ by Dev; No-Go: roadmap adjusts
PHASE 1: EXECUTIVE STRATEGY & OKR SETTING  -> CEO (vision, OKRs), CMO (business_model.md)
PHASE 2: MARKET DISCOVERY & FEEDBACK       -> CMO (audiences, GTM) + CS (insights)
PHASE 3: MACRO ROADMAP ALIGNMENT           -> PO (synthesizes strategy + feasibility + market into horizon-tagged Epics in roadmap.md)
PHASE 4: SPRINT REFINEMENT & TECH DESIGN   -> PO (user stories) + UX (wireframes) + Tech Lead (RFC/ADR)
PHASE 5: AGILE DEVELOPMENT & TDD INNER LOOP -> Dev refactors PoC into production src/ (R-G-R) -> self-critique + Tech Lead review -> CODE_REVIEW
PHASE 6: CI/CD PIPELINE, QA & ACCEPTANCE   -> DevOps (staging) -> QA (Playwright E2E) -> self-critique + PO review -> PO acceptance
PHASE 7: PRODUCTION RELEASE & RETROSPECTIVE -> DevOps (prod) -> CMO (GTM) -> CS (feedback) -> CEO (OKR review) -> loop back to PHASE 1
```

**Key differences from the previous 13-agent pipeline:**
1. **R&D Arm** (specs §5): PO or Tech Lead can route a high-risk feature into `RESEARCH_FEASIBILITY_SPIKE` instead of letting it stall `src/`. The state branches from `MARKET_DISCOVERY`: Go advances to `ROADMAP_BUILDING`; No-Go returns to `STRATEGY_DEFINITION` with findings.
2. **Three 5-File payloads** (specs §4.2): Delivery, Research, and Executive domains each have their own 5 files. The runner MUST inject the right set per subagent. See `.agile_system/skills/context_loader.md`.
3. **Embedded self-critique + higher-rank review** (Gauntlet loop = AgentOps-owned function invoked by SM; no critic seat): After dev codes -> self-critique against quality bar -> Tech Lead reviews (CODE_REVIEW). After QA -> self-critique against acceptance criteria -> PO reviews (PRODUCT_ACCEPTANCE). Quality bar is set by PO per story.
4. **OKRs in `okrs.json`** — CEO evaluates at `RETROSPECTIVE_AND_OKR_REVIEW`; loop restarts at strategy. Telemetry now also tracks `research_spikes_run` and `feasibility_go_rate`.

**24/7 Autonomous Operation (see `schedule.json`):**
- **Ceremonies:** Micro-Sync (1h), Sprint Cycle (6–12h), Executive Board Review (24h). All asynchronous via structured files, never free-form chat. Each writes an immutable session log to `docs/meetings/`.
- **Quota circuit breaker:** 80% = pause background tasks; 95% = Safe Snapshot (system_snapshot.json + board lock + quota_pause_report.md); auto-resume on quota reset. See `.agile_system/skills/quota_manager.md`.
- **Human gates (halt ONLY on 4 conditions):** initial seed vision, external financial/legal actions, fundamental strategic pivot, 5-loop emergency deadlock. Otherwise 99% autonomous.
- **Zero-loss memory:** `user_intent_raw.md` is the immutable Source of Truth (read-only for all agents). The 5-File Context Delta Injection loads exactly five files per task per domain. Raw logs archive to `.agile_system/archive/` every 24h; active state lives only in lean JSON.

**Try it:**
1. `@ceo-agent "define our Q3 vision and OKRs"` — start the strategic cycle
2. `@chief-scientist-agent "run a feasibility spike on real-time AI document summarization"` — exercise the R&D Arm
3. `@ceo-agent "run the enterprise pipeline"` — orchestrate the full 24/7 delivery cycle
4. Check `.agile_system/board.json`, `.agile_system/okrs.json`, `.agile_system/workflows.json`, `.agile_system/schedule.json`, `docs/research/spikes/`, `experiments/evaluations/` for state
