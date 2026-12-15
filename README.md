# AutoAiStartup

> The canonical, installable source for the **Autonomous AI Startup Company** framework — a 24/7 multi-agent enterprise that runs strategy, R&D, product, engineering, QA, release, growth, customer success, fleet security and agent operations autonomously. 14 corporate subagents, zero-loss memory, R&D spike sandbox.

## What it gives you

14 specialized AI subagents organised in a corporate structure, orchestrated by a Delivery Orchestrator (`sm-agent`) through a deterministic state machine, with:

- **Layer 1 — Executive:** `ceo-agent`, `cmo-agent` (Growth & Revenue), `cs-agent`
- **Layer 2 — R&D Arm:** `chief-scientist-agent` (VP R&D), `research-scientist-agent` (Research Engineer) — de-risk unproven algorithms in `experiments/` before they touch `src/`
- **Layer 3 — Product & Architecture:** `po-agent`, `ux-agent`, `tech-lead-agent`
- **Layer 4 — Delivery:** `sm-agent` (Delivery Orchestrator), `dev-agent`, `qa-agent`, `devops-agent`
- **Layer 5 — Fleet & Security:** `security-agent` (key-blind fleet audit → CEO), `agentops-agent` (fleet reliability → CEO + SM)
- **Quality gate:** the Gauntlet loop — an AgentOps-owned function invoked by SM (no critic seat)

Operational features (per `specs.md`):

- **R&D Spike pipeline** — high-risk features branch into `RESEARCH_FEASIBILITY_SPIKE`: PoC in `experiments/prototypes/`, dataset in `experiments/datasets/`, metrics in `experiments/evaluations/`, a feasibility report, a VP R&D Go/No-Go ruling. Go → refactor into `src/`. No-Go → roadmap adjusts. No PoC code pollutes production.
- **24/7 ceremonies** — Micro-Sync (1h), Sprint Cycle (6–12h), Executive Board Review (24h). All asynchronous via structured `.agile_system/` and `docs/meetings/` files; never free-form chat.
- **Quota circuit breaker** — 80% warning pauses background tasks; 95% safe-pause snapshots state, locks the board, suspends loops; auto-resumes on quota reset.
- **Zero-loss memory** — `docs/strategy/user_intent_raw.md` is the immutable Source of Truth. Subagents receive **5 files per invocation** (never full history), chosen by domain: Delivery / Research / Executive / Fleet payloads.
- **4 Human Decision Gates only** — initial seed vision, external financial/legal, fundamental strategic pivot, 5-loop emergency deadlock. Otherwise 99% autonomous.
- **Customer feedback intake** — bugs, reviews, feature requests, support, and praise enter via a single ingestion path (`/startup-feedback` or `scripts/feedback-ingest.sh`). Tickets are open-write to all agents, read-restricted to Customer Success. Aggregated in `docs/feedback/insights.md` and surfaced to executives.
- **Self-updating plugin** — `scripts/check-updates.sh` syncs agents, commands, scripts, and templates from the installed CLI config AND from the canonical GitHub repository (via tagged releases on master). Runs daily (Termux job 3004) and on `/startup-resume` step 0. Version-gated via `VERSION` file.

See `specs.md` for the full master specification (directory architecture, access control matrix, 5-File Rule, phase lifecycle).

## Prerequisites

Before you start, make sure you have:

- **git** — to clone and version the repo.
- **Node.js 18+** — required only for the Control Tower dashboard server and the `update_check` ceremony script; the agents themselves run inside your CLI.
- **One installed CLI agent** — opencode, Claude Code, Codex, Aider, Copilot CLI, or Antigravity (any compatible agent).
- **Termux on Android, or a desktop terminal** (bash/zsh) — Termux additionally enables the scheduled 24/7 ceremonies.

> **No paid APIs required to start.** The system runs with the agent/model you already have — there is nothing extra to subscribe to.


## Install

Pick your CLI agent AI tool:

```bash
# 1. clone
git clone https://github.com/arielfrja/AutoAiStartup.git
cd AutoAiStartup

# 2. install into your CLI agent (auto-detected)
./install.sh

# or specify explicitly
./install.sh --target opencode        # ~/.config/opencode/
./install.sh --target claude-code     # .claude/ in cwd (+ CLAUDE.md)
./install.sh --target codex           # $CODEX_HOME or ~/.codex/
./install.sh --target aider           # $AIDER_CONFIG_DIR or ~/.aider/
./install.sh --target copilot-cli     # ~/.copilot/
./install.sh --target antigravity    # ~/.antigravity/
./install.sh --target generic        # $PLUGIN_TARGET_DIR or ~/.auto-ai-startup/

# files are copied (never symlinked) so installs survive container volume mounts
./install.sh --copy     # explicit copy flag (this is already the default)
./install.sh --dry-run
./install.sh --uninstall
```

Native formats (TASK-P0-04): `--target claude-code` transforms `agents/`/`commands/` into Claude-native Markdown with YAML front-matter (`<base>/agents/<id>.md` with `name`/`description`; `<base>/commands/<id>.md` with `description`) and generates a managed `CLAUDE.md` listing the full roster. `--target aider` generates per-agent YAML definitions (`<base>/agents/<id>.yaml`), their prompt bodies as conventions (`<base>/conventions/<id>.md`), and a managed `.aider.conf.yml` whose `read:` list loads those conventions. The opencode path is unchanged (raw opencode-format files, flat). Script/dashboard/skill support files are copied flat for both targets. Generated `CLAUDE.md`/`.aider.conf.yml` files carry an `autoai:managed` marker: an existing file without it is a user file and is preserved on both install and uninstall. Unknown `--target` values fail with the supported list (explicit `--target generic` remains the escape hatch; `--target claude` is an alias for `claude-code`).

Or via npm (after `npm publish`):

```bash
npm install -g auto-ai-startup
auto-ai-startup            # runs install.sh, auto-detects target
```


## First-Run Walkthrough

Go from zero to a running autonomous startup in under a day:

1. **Clone or copy this repo** into a new project directory:
   ```bash
   git clone https://github.com/arielfrja/AutoAiStartup.git my-startup
   cd my-startup
   ```
2. **Install into your CLI agent** — syncs agents, commands, scripts, and the dashboard into your CLI's config:
   ```bash
   ./install.sh
   ```
3. **Seed the enterprise** — run in your CLI:
   ```
   /startup-init
   ```
   This copies `templates/` into the project and writes the initial **seed vision** to `docs/strategy/user_intent_raw.md`. That file is **Human Intervention Gate 1** — `/startup-init` waits for you to fill it in before the company starts.
4. **Know your state files** — everything lives in plain files:
   | File | Purpose |
   |------|---------|
   | `.agile_system/board.json` | Task board (kanban columns + all tasks) |
   | `.agile_system/okrs.json` | Quarterly OKRs — the company's goals |
   | `.agile_system/telemetry.json` | Usage and health counters |
   | `.agile_system/agent_workspaces/<agent_id>/context.md` | Per-agent working RAM (14 agents) |
   | `docs/strategy/user_intent_raw.md` | **Immutable Source of Truth** — never rewritten; read by every agent |
5. **Start the 24/7 autonomous loop** — run in your CLI:
   ```
   /startup-resume
   ```
   The company wakes up and runs ceremonies on a fixed cadence: `micro_sync` (1h), `sprint_cycle` (8h), `exec_review` (24h), `update_check` (24h).
6. **Open the Control Tower dashboard**:
   ```bash
   ./scripts/serve-dashboard.sh
   ```
   Then visit **http://localhost:8080/dashboard** — 3 tabs: **Agile Task Board**, **Meetings & Ceremonies**, **14 Agent Workspaces**.


## Commands

All functionality is exposed as slash commands inside your CLI agent:

| Command | What it does |
|---------|--------------|
| `/startup-init` | **Seed** — scaffolds the full enterprise in the current repo: `.agile_system/` state files, `docs/` tree, `experiments/` R&D sandbox, `src/`/`tests/`/`infra/`, and the 14 corporate agents. Waits for the seed vision (Gate 1). |
| `/startup-resume` | **Run** — resumes the enterprise: CEO evaluates the snapshot, wakes the active agents (14-agent catalog; subset per `schedule.json`), and continues the autonomous loop (step 0 = update check). |
| `/startup-dashboard` | **Control Tower** — serves the zero-backend dashboard at `:8080/dashboard` and opens it in your browser. |
| `/startup-update` | **Sync updates** — propagates updated agents/skills/commands/scripts/templates from the installed CLI config (and canonical GitHub releases) into this project. Also runs on `/startup-resume` step 0 and the daily `update_check` cadence. |
| `/startup-feedback` | **Customer feedback intake** — ingests bug / review / feature / support / praise into `docs/feedback/inbox` + `insights.md`, creates a board task for bugs, and updates telemetry. |

## Usage

In any project repo, from a CLI agent powered by the installed plugin:

```
/startup-init              # scaffold the 14-agent company in the current repo
/startup-dashboard         # serve the zero-backend dashboard at :8080/dashboard
/startup-feedback          # ingest customer feedback (bug, review, feature, support, praise)
/startup-update            # manually trigger the update-check & sync cycle
```

Then talk to the subagents:

```
@ceo-agent "define our Q3 vision and OKRs"
@chief-scientist-agent "feasibility spike on real-time AI document summarization"
@sm-agent "run the enterprise pipeline"
```

Schedule the 24/7 ceremonies (Termux/Android):

```bash
bash "$(plugin root)/scripts/schedule-ceremonies.sh" "$PWD"
```

Jobs phase-register at distinct minutes (micro_sync :07, sprint_cycle :37, exec_review :52 — the script waits for each target minute before registering, chunked ≤60s sleeps; a re-arm can take up to ~1h). Hand-kept job 3004 (`update_check`) is manually registered at :22 — see the header of `scripts/schedule-ceremonies.sh` for the exact command.

## Repository layout

```
AutoAiStartup/
├── specs.md             # master enterprise specification (authoritative)
├── AGENTS.md            # cross-CLI global agent rules
├── install.sh           # cross-CLI installer
├── package.json
├── agents/              # 14 agent system prompts (portable; no host paths)
├── commands/            # slash commands: startup-init, startup-dashboard, startup-resume
├── scripts/             # ceremony.sh, serve-dashboard.sh, control-tower-server.js, schedule-ceremonies.sh
├── dashboard/           # zero-backend Control Tower (Vue 3 + Tailwind via CDN)
└── templates/           # files written by /startup-init into the target project
    ├── board.json, okrs.json, workflows.json, telemetry.json,
    │   schedule.json, ceremony_state.json, system_snapshot.json, manifest.md
    ├── skills/          # context_loader.md (5-File Rule), git_skills.md, testing_skills.md,
    │                    # quality_bars.md, okr_skills.md, quota_manager.md, research_skills.md
    └── meetings/_template.md
```


## Troubleshooting

- **Dashboard opens blank** → the dashboard is served by a small Node server, not by the CLI. Start it with `./scripts/serve-dashboard.sh` and open `http://localhost:8080/dashboard`.
- **`/startup-init` hangs** → it is waiting for the seed vision in `docs/strategy/user_intent_raw.md` (Human Intervention Gate 1). Fill in the vision and it will proceed.
- **`npm pack` shows no VERSION** → run `./scripts/check-updates.sh` or add a `VERSION` file to the repo root. See `pkg/npm/PUBLISH_CHECKLIST.md` for the full publish flow.
- **Agents stuck looping on the same bug 5+ times** → this triggers the **Emergency Deadlock** gate: the Tech Lead escalates to the founder. It is one of only 4 human decision gates — the loop halts there on purpose.

## Unsupported CLI agents

If your tool is not one of opencode / Claude Code / Codex / Aider / Copilot CLI / Antigravity:

1. `./install.sh --target generic` writes the agents, commands, scripts, dashboard, skills to `$PLUGIN_TARGET_DIR` (or `~/.auto-ai-startup/`).
2. Tell your tool to load each `agents/*.md` as a subagent system prompt (the frontmatter is YAML-compatible: `description`, `mode`, `permission`, optional `temperature`).
3. Wire each `commands/*.md` as a slash command (`/startup-init`, `/startup-dashboard`, `/startup-resume`).
4. Run `scripts/schedule-ceremonies.sh <project_root>` for 24/7 cadence (Termux/Android only — elsewhere, schedule the three ceremonies yourself at 1h / 8h / 24h).
5. Serve the dashboard via `scripts/serve-dashboard.sh` (Node 18+) or any static file server pointed at `dashboard/`.
6. Use the YAML `permission:` block in each agent file as the source of truth for directory-level read/write access control (see `specs.md` §5).

## Editing this repo

- Update `specs.md` first when the architecture changes; `agents/`, `commands/`, `templates/` follow the spec.
- Keep `templates/` minimal — `/startup-init` copies them into a user's project and the user fills them in.
- Never hardcode `~/.config/opencode/` paths in `agents/`/`commands/`/`scripts/` — use relative paths (`docs/...`, `.agile_system/...`) or `${PLUGIN_ROOT}` so the plugin stays portable.
- The `.opencode/` directory inside this repo is local scaffolding state (git-ignored) — do not commit it.

## Contact

To reach the company — report a bug, request a feature, give feedback, or ask a question:

- **Direct script (from any directory):**
  ```bash
  /path/to/AutoAiStartup/scripts/feedback-ingest.sh /path/to/project bug "Title" "Details"
  /path/to/AutoAiStartup/scripts/feedback-ingest.sh /path/to/project feature "Title" "Details"
  /path/to/AutoAiStartup/scripts/feedback-ingest.sh /path/to/project review "Title" "Details"
  /path/to/AutoAiStartup/scripts/feedback-ingest.sh /path/to/project support "Title" "Details"
  /path/to/AutoAiStartup/scripts/feedback-ingest.sh /path/to/project praise "Title" "Details"
  ```
  No `cd` needed — just the full path to the script and the full path to your project.
- **GitHub Issues:** open an issue at [github.com/arielfrja/AutoAiStartup/issues](https://github.com/arielfrja/AutoAiStartup/issues)
- **Human founder:** reach out via GitHub profile at [github.com/arielfrja](https://github.com/arielfrja)

## License

MIT © arielfrja