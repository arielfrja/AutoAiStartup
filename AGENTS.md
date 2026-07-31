# AutoAiStartup — Global Agent Rules

## Project Purpose
This repository is the canonical, installable source for the **Autonomous AI Startup Company** framework: a 24/7 multi-agent enterprise that runs strategy, R&D, product, engineering, QA, release, growth, and customer success autonomously. See `specs.md` for the master enterprise specification.

## The 15-Agent Enterprise (15 corporate roles)
- **Layer 1 — Executive:** `ceo-agent`, `cpo-agent`, `cmo-agent`, `cso-agent`, `cs-agent`
- **Layer 2 — R&D:** `chief-scientist-agent` (VP R&D), `research-scientist-agent`, `ml-engineer-agent`
- **Layer 3 — Product & Architecture:** `po-agent`, `ux-agent`, `tech-lead-agent`
- **Layer 4 — Delivery:** `sm-agent`, `dev-agent`, `qa-agent`, `devops-agent`
- **Quality gates:** Embedded self-critique + higher-rank review (no dedicated critic agent)

## The 5-File Context Delta Injection Rule
Subagents are NEVER injected with full chat history. The runner loads exactly 5 files per domain before invocation:
- **Delivery** (Dev/QA/DevOps/PO/UX/Tech Lead): `user_intent_raw.md` + `task_<id>.md` + latest API contract + latest session log + personal RAM
- **Research** (VP R&D/Research Scientist/ML Engineer): `user_intent_raw.md` + `spike_<id>.md` + `benchmarks/latest.md` + dataset spec + personal RAM
- **Executive** (CEO/CPO/CMO/CSO/CS): `user_intent_raw.md` + `okrs.json` + `telemetry.json` + `churn_analysis.md` + personal RAM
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

## When Editing This Repo
- Update `specs.md` first when the architecture changes; agents/commands/templates must follow the spec.
- Keep templates in `templates/` minimal — `/startup-init` copies them into a user's project and the user fills them in.
- Never hardcode `~/.config/opencode/` paths in agents/commands/scripts — use relative paths (`docs/...`, `.agile_system/...`) or `${PLUGIN_ROOT}` so the plugin is portable across CLI agents.
