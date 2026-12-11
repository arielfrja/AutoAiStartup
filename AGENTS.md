# AutoAiStartup — Global Agent Rules

## Project Purpose
This repository is the canonical, installable source for the **Autonomous AI Startup Company** framework: a 24/7 multi-agent enterprise that runs strategy, R&D, product, engineering, QA, release, growth, and customer success autonomously. See `specs.md` for the master enterprise specification.

## The 14-Agent Enterprise (14 corporate roles)
- **Layer 1 — Executive:** `ceo-agent`, `cmo-agent` (Growth & Revenue), `cs-agent`
- **Layer 2 — R&D:** `chief-scientist-agent` (VP R&D), `research-scientist-agent` (Research Engineer)
- **Layer 3 — Product & Architecture:** `po-agent`, `ux-agent`, `tech-lead-agent`
- **Layer 4 — Delivery:** `sm-agent` (Delivery Orchestrator; id kept), `dev-agent`, `qa-agent`, `devops-agent`
- **Layer 5 — Fleet & Security:** `security-agent` (key-blind, → CEO direct), `agentops-agent` (→ CEO + SM)
- **Quality gates:** Embedded self-critique + higher-rank review. The Gauntlet loop is an AgentOps-owned function invoked by SM — there is no critic seat/agent. Framework catalog = all 14; an instance may run an active subset via `active_agents` in `schedule.json` (empty = all).

## The 5-File Context Delta Injection Rule
Subagents are NEVER injected with full chat history. The runner loads exactly 5 files per domain before invocation:
- **Delivery** (Dev/QA/DevOps/PO/UX/Tech Lead): `user_intent_raw.md` + `task_<id>.md` + latest API contract + latest session log + personal RAM
- **Research** (VP R&D/Research Scientist): `user_intent_raw.md` + `spike_<id>.md` + `benchmarks/latest.md` + dataset spec + personal RAM
- **Executive** (CEO/CMO/CS): `user_intent_raw.md` + `okrs.json` + `telemetry.json` + `churn_analysis.md` + personal RAM
- **Fleet** (Security/AgentOps): `user_intent_raw.md` + `.agile_system/github-project.json` (SSOT) + status-script output + `telemetry.json` + latest security/eval report + personal RAM
- `docs/strategy/user_intent_raw.md` is the **immutable Source of Truth** — read-only for ALL agents, never summarized or rewritten.

## Security & Access Control
Directory-level read/write access is enforced per agent. See `specs.md` Section 5 for the authoritative permission matrix. Never bypass agent write scopes.

## Human Intervention — 4 Decision Gates only
The system is 99% autonomous. It halts for human input ONLY:
1. **Initial Seed Vision** — written once at `/startup-init`
2. **External Financial & Legal Actions** — domains, unapproved paid APIs/cloud, live payment gateways
3. **Fundamental Strategic Pivot** — beyond user-defined OKRs (CEO escalates)
4. **Emergency Deadlock** — dev/QA loop on the same bug 5+ times AND Tech Lead cannot resolve

When halted, the request is written to `docs/strategy/user_intervention_needed.md` and affected subsystems pause until the user responds.

## Canonical Source
The agents, commands, scripts, dashboard, and skills in this repo are the **source of truth**. Use `./install.sh` to sync them into your CLI agent's directory (opencode, Claude Code, Codex, Aider, Copilot CLI, Antigravity, or any compatible agent). See `README.md` for usage.

## Customer Feedback Intake
Customers reach the company via `scripts/feedback-ingest.sh` (or `/startup-feedback`): bugs enter the delivery pipeline as board tasks (dev-agent), feature requests go to the PO roadmap, and every item is logged to `docs/feedback/inbox/` and aggregated in `docs/feedback/insights.md`. Tickets are **open-write for all 14 agents but read-restricted to the CS agent** (per `specs.md` §5/§10). See `specs.md` §10 and `.agile_system/skills/feedback_skills.md`.

## Update Check & Sync Cycle
`scripts/check-updates.sh` (or `/startup-update`) propagates updated agents/skills/commands/scripts/templates from the installed CLI config (upstream priority: `$AUTOAI_ROOT` → `~/.config/opencode` → `~/.auto-ai-startup` → `<project>/.claude` → `~/.claude`) into this project. It runs as step 0 of `/startup-resume`, daily via the `update_check` cadence (Termux job 3004), and also applies changes when the GitHub repo (`github.com/<owner>/<repo>`, from `git remote` or `AUTOAI_REPO`) ships a new **release** on master/main (VERSION marker; see `specs.md` §11). It never touches state JSON, `agent_workspaces/`, `docs/`, or `experiments/`. See `specs.md` §11.

## When Editing This Repo
- Update `specs.md` first when the architecture changes; agents/commands/templates must follow the spec.
- Keep templates in `templates/` minimal — `/startup-init` copies them into a user's project and the user fills them in.
- Never hardcode `~/.config/opencode/` paths in agents/commands/scripts — use relative paths (`docs/...`, `.agile_system/...`) or `${PLUGIN_ROOT}` so the plugin is portable across CLI agents.
