---
description: Check the installed CLI config (opencode, Claude Code, etc.) for updated AutoAiStartup agents/skills/commands/scripts and propagate them into this project. Also runs automatically on /startup-resume and on the daily update_check cadence.
agent: ceo-agent
---

# Startup Update Check

Propagate the latest plugin files (agent prompts, skills, commands, scripts, templates, dashboard)
from the installed CLI configuration into this project's `.agile_system/`, `commands/`, `scripts/`,
`templates/`, and `dashboard/` — so this enterprise always runs the current agents/skills.

## Usage

```bash
bash ${PLUGIN_ROOT}/scripts/check-updates.sh "$(pwd)" --check   # report only
bash ${PLUGIN_ROOT}/scripts/check-updates.sh "$(pwd)" --apply   # install/update
bash ${PLUGIN_ROOT}/scripts/check-updates.sh "$(pwd)" --pr --dry-run  # GitHub instances: show update-PR plan
bash ${PLUGIN_ROOT}/scripts/check-updates.sh "$(pwd)" --pr           # GitHub instances: open update PR (reviewed, never direct-write)
```

**PR mode (`--pr`, specs §11.7):** GitHub-ruleset instances should land framework updates as
bot PRs (dev author → tech-lead approve → devops merge) instead of direct `--apply` tree
writes. Opt-in via flag or `AUTOAI_UPDATE_PR=1` (`--check`⇒`--pr --dry-run`,
`--apply`⇒`--pr`). Default behavior is unchanged.
```

Or run this command with no arguments — it applies updates:

```bash
/startup-update
```

## Upstream detection (priority order)

1. `$AUTOAI_ROOT` (explicit override)
2. `~/.config/opencode` (opencode install — `install.sh --target opencode`)
3. `~/.auto-ai-startup` (generic install)
4. `<project>/.claude` or `~/.claude` (Claude Code install)

## Safety guarantees

- **Never touches project state:** `.agile_system/*.json` (board/okrs/workflows/telemetry/schedule/
  ceremony_state/system_snapshot), `agent_workspaces/`, `docs/`, `experiments/`, `src/`, `tests/`.
- Only the canonical AutoAiStartup file set is synced (known agent/skill/command/script/template names).
- `cmp` detects real content changes (handles symlink installs from `install.sh`).

## When it runs

- **Manually:** `/startup-update`
- **On resume:** step 0 of `/startup-resume` (before agents re-hydrate)
- **Daily:** `update_check` cadence in `.agile_system/schedule.json` (Termux job 3004)

## GitHub release-triggered updates

Updates are also applied whenever the canonical **GitHub repository** ships a new **release** on
master/main:

- Repo: derived from `git remote get-url origin`, or set `AUTOAI_REPO=owner/repo`.
- Local version marker: `VERSION` file at the project root (falls back to `package.json` version).
- `--check` queries `gh api repos/<repo>/releases/latest` (fallback: api.github.com via curl) and
  reports whether the newest release tag is newer than the local version.
- `--apply` downloads `<repo>/archive/refs/tags/<tag>.tar.gz`, syncs the whitelisted file set
  (state JSON / workspaces / docs / experiments never touched), and bumps `VERSION`.
- Offline or no release ⇒ reported, exit 0 (never an error).

## Output

```
mode: --apply
release: arielfrja/AutoAiStartup @ v0.2.0 is NEWER than local 0.1.0
downloading https://github.com/arielfrja/AutoAiStartup/archive/refs/tags/v0.2.0.tar.gz
upstream root: ~/.config/opencode
  ~ agent: .agile_system/agents/ceo_agent.md (updated)
  + skill: .agile_system/skills/feedback_skills.md (installed)
release applied: 0.2.0 (VERSION bumped to 0.2.0)
summary: mode=--apply updated=2 identical=14 missing=0
```
