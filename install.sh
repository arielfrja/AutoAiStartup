#!/usr/bin/env bash
# install.sh — Install the AutoAiStartup plugin into a CLI AI agent's directory.
# Supports: opencode, claude-code, codex, aider, copilot-cli, antigravity, generic.
# Files are ALWAYS copied (never symlinked) so installs survive container
# volumes and non-POSIX filesystems. --copy kept for backward compatibility.
set -u

PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET=""
UNINSTALL=0
DRY_RUN=0
SCOPE="workspace"   # DEFAULT: project-local (--scope workspace). --global opts into machine-wide install.

usage() {
  cat <<EOF
Usage: install.sh [options]
  --target <id>      Agent CLI target: opencode|claude-code|codex|aider|copilot-cli|antigravity|generic
  --scope <scope>    workspace (default, project-local .opencode/ or .claude/) | global (machine-wide)
  --global           Shorthand for --scope global (enables the 14 agents in EVERY project)
  --copy             Copy files (DEFAULT — always copies; flag kept for compatibility)
  --uninstall        Remove AutoAiStartup files from the target
  --dry-run         Show the planned actions without modifying anything
  -h, --help        Show this help
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --target) TARGET="$2"; shift 2;;
    --scope) SCOPE="$2"; shift 2;;
    --global) SCOPE=global; shift;;
    --copy) :; shift;;  # copy is always used; flag preserved for backward compatibility
    --uninstall) UNINSTALL=1; shift;;
    --dry-run) DRY_RUN=1; shift;;
    -h|--help) usage; exit 0;;
    *) echo "unknown arg: $1" >&2; usage; exit 2;;
  esac
done

# Auto-detect target if not provided.
if [ -z "$TARGET" ]; then
  if [ -n "${CODEX_HOME:-}" ] || [ -d "$HOME/.codex" ]; then TARGET=codex
  elif [ -d "$HOME/.claude" ] || command -v claude >/dev/null 2>&1; then TARGET=claude-code
  elif [ -d "$HOME/.config/opencode" ] || command -v opencode >/dev/null 2>&1; then TARGET=opencode
  elif [ -n "${AIDER_CONFIG_DIR:-}" ] || command -v aider >/dev/null 2>&1; then TARGET=aider
  elif [ -d "$HOME/.copilot" ] || command -v copilot >/dev/null 2>&1; then TARGET=copilot-cli
  elif [ -d "$HOME/.antigravity" ] || command -v antigravity >/dev/null 2>&1; then TARGET=antigravity
  else TARGET=generic
  fi
  echo "Auto-detected target: $TARGET (override with --target)"
fi

# Resolve target directories per agent CLI.
case "$TARGET" in
  opencode)
    BASE="$HOME/.config/opencode"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=1;;
  claude-code)
    BASE="${CLAUDE_PROJECT_DIR:-$PWD/.claude}"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=1;;
  codex)
    BASE="${CODEX_HOME:-$HOME/.codex}"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=1;;
  aider)
    BASE="${AIDER_CONFIG_DIR:-$HOME/.aider}"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=1;;
  copilot-cli)
    BASE="$HOME/.copilot"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=1;;
  antigravity)
    BASE="$HOME/.antigravity"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=1;;
  generic|*)
    BASE="${PLUGIN_TARGET_DIR:-$HOME/.auto-ai-startup}"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=0;;
esac

action() { if [ "$DRY_RUN" = 1 ]; then echo "[dry-run] $*"; else eval "$@"; fi; }

if [ "$UNINSTALL" = 1 ]; then
  echo "Uninstalling AutoAiStartup from $TARGET ($BASE)..."
  for dir in agents commands scripts dashboard skills; do
    case "$TARGET" in
      opencode|codex|aider|copilot-cli|antigravity|generic)
        action "rm -rf \"$BASE/$dir/auto-ai-startup\" 2>/dev/null; true";;
      claude-code)
        # Claude Code keeps files flat; remove the full current agent/plugin set
        # generically — every file the installer ships today (manifest derived
        # from $PLUGIN_ROOT at uninstall time, never a hand-kept name list).
        for f in "$PLUGIN_ROOT/$dir"/*; do
          [ -e "$f" ] || continue
          action "rm -rf \"$BASE/$dir/$(basename "$f")\" 2>/dev/null; true"
        done;;
    esac
  done
  echo "Uninstall complete. (Per-agent scratchpads and workspace artifacts in your projects are untouched.)"
  exit 0
fi

echo "Installing AutoAiStartup -> $TARGET"
echo "  base: $BASE"
echo "  mode: copy (direct copy — symlinks not used)"
[ "$SUPPORTED" = 1 ] || echo "  note: $TARGET is not officially supported — installing into $BASE. See README 'Unsupported agents' for wiring."
echo

install_dir() {
  local src="$1" dst_parent="$2"
  [ -d "$src" ] || return 0
  action "mkdir -p \"$dst_parent\""
  # Copy path: remove stale symlink (leftover from older installs) or
  # leftover dir first, then copy. Ensures non-POSIX/container FS safety.
  action "rm -rf \"$dst_parent/$(basename $src)\""
  action "cp -r \"$src\" \"$dst_parent/\""
}

# opencode / codex / aider / copilot-cli / antigravity / generic: replace the whole folder's
# AutoAiStartup content. For opencode specifically we install flat (merge into the existing
# agents/commands/scripts/dashboard/skills dirs) so subagents appear alongside built-ins.
if [ "$TARGET" = opencode ]; then
  for kind in agents commands scripts dashboard skills; do
    src="$PLUGIN_ROOT/$kind"; dst_parent="$BASE/$kind"
    [ -d "$src" ] || continue
    action "mkdir -p \"$dst_parent\""
    for f in "$src"/*; do
      [ -e "$f" ] || continue
      name="$(basename "$f")"
      # rm -rf first removes stale symlinks/old files; cp -r then copies fresh.
      action "rm -rf \"$dst_parent/$name\""
      action "cp -r \"$f\" \"$dst_parent/$name\""
    done
  done
else
  install_dir "$PLUGIN_ROOT/agents"   "$DEST_AGENTS"
  install_dir "$PLUGIN_ROOT/commands" "$DEST_COMMANDS"
  install_dir "$PLUGIN_ROOT/scripts" "$DEST_SCRIPTS"
  install_dir "$PLUGIN_ROOT/dashboard" "$DEST_DASHBOARD"
  install_dir "$PLUGIN_ROOT/skills"  "$DEST_SKILLS"
fi

# Claude Code: emit CLAUDE.md that imports AGENTS.md
if [ "$TARGET" = claude-code ] && [ "$DRY_RUN" = 0 ]; then
  mkdir -p "$BASE"
  cat > "$BASE/CLAUDE.md" <<EOF
# AutoAiStartup — Claude Code instructions

This project uses the Autonomous AI Startup Company framework. Read the global
agent rules in this directory's AGENTS.md (or the repo's \$PLUGIN_ROOT/AGENTS.md)
and the master spec in \$PLUGIN_ROOT/specs.md.

Available slash commands (in .claude/commands/):
- /startup-init   scaffold the .agile_system/ + docs/ + experiments/ tree (14-agent company)
- /startup-resume  resume an interrupted pipeline run
- /startup-dashboard     serve the zero-backend dashboard at http://localhost:8080

Available subagents (in .claude/agents/): ceo, cmo, cs,
chief-scientist, research-scientist, po, ux, tech-lead, sm, dev,
qa, devops, security, agentops (14 total). The Gauntlet loop is an
AgentOps-owned function invoked by SM — there is no critic seat.

Workspace conventions: see specs.md §3 (directory architecture), §4 (access matrix),
§8 (5-File Rule context delta injection).
EOF
fi

echo
echo "Done. Next steps:"
echo "  - In any project repo, run /startup-init (opencode/claude-code) or invoke SM with the agile_system spec."
echo "  - Serve the dashboard: bash \$PLUGIN_ROOT/scripts/serve-dashboard.sh"
echo "  - Schedule 24/7 ceremonies: bash \$PLUGIN_ROOT/scripts/schedule-ceremonies.sh \"\$PWD\""
echo "  - To uninstall: \$PLUGIN_ROOT/install.sh --target $TARGET --uninstall"
[ "$SUPPORTED" = 0 ] && echo "  - Unsupported target $TARGET: wire your agent CLI to read $BASE/agents/*.md as system prompts and $BASE/commands/*.md as slash commands."
exit 0
