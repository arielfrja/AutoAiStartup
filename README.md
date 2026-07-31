# AutoAiStartup

> The canonical, installable source for the **Autonomous AI Startup Company** framework — a 24/7 multi-agent enterprise that runs strategy, R&D, product, engineering, QA, release, growth, and customer success autonomously. 15 corporate subagents + 1 read-only Gauntlet critic, zero-loss memory, R&D spike sandbox.

## What it gives you

16 specialized AI subagents organised in a corporate structure, orchestrated by a Scrum Master through a deterministic state machine, with:

- **Layer 1 — Executive:** `ceo-agent`, `cpo-agent`, `cmo-agent`, `cso-agent`, `cs-agent`
- **Layer 2 — R&D Arm:** `chief-scientist-agent` (VP R&D), `research-scientist-agent`, `ml-engineer-agent` — de-risk unproven algorithms in `experiments/` before they touch `src/`
- **Layer 3 — Product & Architecture:** `po-agent`, `ux-agent`, `tech-lead-agent`
- **Layer 4 — Delivery:** `sm-agent`, `dev-agent`, `qa-agent`, `devops-agent`
- **Quality gate:** `critic-agent` (read-only Gauntlet critic)

Operational features (per `specs.md`):

- **R&D Spike pipeline** — high-risk features branch into `RESEARCH_FEASIBILITY_SPIKE`: PoC in `experiments/prototypes/`, dataset in `experiments/datasets/`, metrics in `experiments/evaluations/`, a feasibility report, a VP R&D Go/No-Go ruling. Go → refactor into `src/`. No-Go → roadmap adjusts. No PoC code pollutes production.
- **24/7 ceremonies** — Micro-Sync (1h), Sprint Cycle (6–12h), Executive Board Review (24h). All asynchronous via structured `.agile_system/` and `docs/meetings/` files; never free-form chat.
- **Quota circuit breaker** — 80% warning pauses background tasks; 95% safe-pause snapshots state, locks the board, suspends loops; auto-resumes on quota reset.
- **Zero-loss memory** — `docs/strategy/user_intent_raw.md` is the immutable Source of Truth. Subagents receive **5 files per invocation** (never full history), chosen by domain: Delivery / Research / Executive payloads.
- **4 Human Decision Gates only** — initial seed vision, external financial/legal, fundamental strategic pivot, 5-loop emergency deadlock. Otherwise 99% autonomous.

See `specs.md` for the full master specification (directory architecture, access control matrix, 5-File Rule, phase lifecycle).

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

# copy instead of symlink, dry-run, or uninstall
./install.sh --copy
./install.sh --dry-run
./install.sh --uninstall
```

Or via npm (after `npm publish`):

```bash
npm install -g auto-ai-startup
auto-ai-startup            # runs install.sh, auto-detects target
```

## Usage

In any project repo, from a CLI agent powered by the installed plugin:

```
/startup-init              # scaffold the 16-agent company in the current repo
/serve-control-tower       # serve the zero-backend dashboard at :8080/dashboard
/gauntlet                  # run a Gauntlet Loop on any artifact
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

## Repository layout

```
AutoAiStartup/
├── specs.md             # master enterprise specification (authoritative)
├── AGENTS.md            # cross-CLI global agent rules
├── install.sh           # cross-CLI installer
├── package.json
├── agents/              # 16 agent system prompts (portable; no host paths)
├── commands/            # slash commands: startup-init, agile-init, gauntlet, serve-control-tower
├── scripts/             # ceremony.sh, serve-dashboard.sh, control-tower-server.js, schedule-ceremonies.sh
├── dashboard/           # zero-backend Control Tower (Vue 3 + Tailwind via CDN)
├── skills/              # bundled skill: gauntlet-loop
└── templates/           # files written by /startup-init into the target project
    ├── board.json, okrs.json, workflows.json, telemetry.json,
    │   schedule.json, ceremony_state.json, system_snapshot.json, manifest.md
    ├── skills/          # context_loader.md (5-File Rule), git_skills.md, testing_skills.md,
    │                    # quality_bars.md, okr_skills.md, quota_manager.md, research_skills.md
    └── meetings/_template.md
```

## Unsupported CLI agents

If your tool is not one of opencode / Claude Code / Codex / Aider / Copilot CLI / Antigravity:

1. `./install.sh --target generic` writes the agents, commands, scripts, dashboard, skills to `$PLUGIN_TARGET_DIR` (or `~/.auto-ai-startup/`).
2. Tell your tool to load each `agents/*.md` as a subagent system prompt (the frontmatter is YAML-compatible: `description`, `mode`, `permission`, optional `temperature`).
3. Wire each `commands/*.md` as a slash command (`/startup-init`, `/agile-init`, `/gauntlet`, `/serve-control-tower`).
4. Run `scripts/schedule-ceremonies.sh <project_root>` for 24/7 cadence (Termux/Android only — elsewhere, schedule the three ceremonies yourself at 1h / 8h / 24h).
5. Serve the dashboard via `scripts/serve-dashboard.sh` (Node 18+) or any static file server pointed at `dashboard/`.
6. Use the YAML `permission:` block in each agent file as the source of truth for directory-level read/write access control (see `specs.md` §5).

## Editing this repo

- Update `specs.md` first when the architecture changes; `agents/`, `commands/`, `templates/` follow the spec.
- Keep `templates/` minimal — `/startup-init` copies them into a user's project and the user fills them in.
- Never hardcode `~/.config/opencode/` paths in `agents/`/`commands/`/`scripts/` — use relative paths (`docs/...`, `.agile_system/...`) or `${PLUGIN_ROOT}` so the plugin stays portable.
- The `.opencode/` directory inside this repo is local scaffolding state (git-ignored) — do not commit it.

## License

MIT © arielfrja
