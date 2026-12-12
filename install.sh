#!/usr/bin/env bash
# install.sh — Install the AutoAiStartup plugin into a CLI AI agent's directory.
# Supports: opencode, claude-code, codex, aider, copilot-cli, antigravity, generic.
# Files are ALWAYS copied (never symlinked) so installs survive container
# volumes and non-POSIX filesystems. --copy kept for backward compatibility.
# Target-native generation (TASK-P0-04 / TASK-C7-13): claude-code agents/commands
# are emitted as Markdown+YAML front-matter (name/description) plus a generated
# CLAUDE.md; aider agents are emitted as YAML definitions + conventions prompts
# plus a generated .aider.conf.yml. The opencode path is unchanged (raw
# opencode-format files, flat). Generated root files (CLAUDE.md /
# .aider.conf.yml) are marker-guarded: an existing file without the
# "autoai:managed" marker is a user file and is never overwritten or removed.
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

# Spec alias (TASK-P0-04 rule 1): --target claude == claude-code.
[ "$TARGET" = claude ] && TARGET=claude-code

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
  generic)
    BASE="${PLUGIN_TARGET_DIR:-$HOME/.auto-ai-startup}"
    DEST_AGENTS="$BASE/agents"; DEST_COMMANDS="$BASE/commands"
    DEST_SCRIPTS="$BASE/scripts"; DEST_DASHBOARD="$BASE/dashboard"; DEST_SKILLS="$BASE/skills"
    SUPPORTED=0;;
  *)
    # TASK-P0-04 rule 1: unknown targets fail listing the supported values
    # (explicit --target generic remains the unsupported-CLI escape hatch).
    echo "error: unknown target '$TARGET'" >&2
    echo "supported targets: opencode|claude-code|codex|aider|copilot-cli|antigravity|generic (alias: claude)" >&2
    exit 2;;
esac

action() { if [ "$DRY_RUN" = 1 ]; then echo "[dry-run] $*"; else eval "$@"; fi; }

# ---------------------------------------------------------------- helpers --
# Source agent/command files are opencode-format Markdown: a YAML front-matter
# block (--- … ---, first key usually description:) followed by the prompt body.
# The emitters below transform that tree per target; nothing is hardcoded to a
# roster (file lists are derived from $PLUGIN_ROOT at run time).

yaml_escape() { # yaml_escape <string> — escape for a double-quoted YAML scalar
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

frontmatter_value() { # frontmatter_value <file> <key> — first front-matter value
  awk -v key="$2" '
    NR==1 && $0=="---" { fm=1; next }
    fm && $0=="---" { exit }
    fm && index($0, key ":")==1 { v=substr($0, length(key)+2); sub(/^ +/, "", v); print v; exit }
  ' "$1"
}

strip_frontmatter() { # strip_frontmatter <file> — prompt body only
  awk '
    NR==1 && $0=="---" { fm=1; next }
    fm && $0=="---" { fm=0; next }
    !fm { print }
  ' "$1"
}

permission_block() { # permission_block <file> — raw `permission:` YAML block, verbatim
  awk '
    NR==1 && $0=="---" { fm=1; next }
    fm && $0=="---" { exit }
    fm && $0=="permission:" { inp=1; print; next }
    fm && inp && /^[^[:space:]]/ { inp=0 }
    fm && inp { print }
  ' "$1"
}

is_managed() { # is_managed <file> — true iff generated by this installer
  [ -f "$1" ] && grep -q 'autoai:managed' "$1" 2>/dev/null
}

install_flat_dir() { # install_flat_dir <kind> — flat per-entry copy (claude/aider support dirs)
  local kind="$1" src="$PLUGIN_ROOT/$1" dst_parent="$BASE/$1" f name
  [ -d "$src" ] || return 0
  action "mkdir -p \"$dst_parent\""
  for f in "$src"/*; do
    [ -e "$f" ] || continue
    name="$(basename "$f")"
    action "rm -rf \"$dst_parent/$name\""
    action "cp -r \"$f\" \"$dst_parent/$name\""
  done
}

remove_legacy_nested() { # pre-native installs nested <kind>/<kind>/…; drop that managed subtree
  local kind
  for kind in agents commands scripts dashboard skills; do
    action "rm -rf \"$BASE/$kind/$kind\" 2>/dev/null; true"
  done
}

emit_claude_agents() { # Claude-native: Markdown + YAML front-matter (name, description)
  local src dst stem desc
  action "mkdir -p \"$BASE/agents\""
  for src in "$PLUGIN_ROOT"/agents/*.md; do
    [ -e "$src" ] || continue
    stem="$(basename "$src" .md)"; dst="$BASE/agents/$stem.md"
    if [ "$DRY_RUN" = 1 ]; then
      echo "[dry-run] generate claude agent $dst (name=$stem, from $src)"
      continue
    fi
    mkdir -p "$BASE/agents"
    desc="$(yaml_escape "$(frontmatter_value "$src" description)")"
    # NOTE: the opencode permission block has no Claude path-pattern equivalent;
    # the prompt body retains the write-zone rules as instructions (see PR-C7-13).
    { printf -- '---\nname: "%s"\ndescription: "%s"\n---\n\n' "$stem" "$desc";
      strip_frontmatter "$src"; } > "$dst"
  done
}

emit_claude_commands() { # Claude-native commands: Markdown + YAML front-matter (description)
  local src dst stem desc
  action "mkdir -p \"$BASE/commands\""
  for src in "$PLUGIN_ROOT"/commands/*.md; do
    [ -e "$src" ] || continue
    stem="$(basename "$src" .md)"; dst="$BASE/commands/$stem.md"
    if [ "$DRY_RUN" = 1 ]; then
      echo "[dry-run] generate claude command $dst (from $src)"
      continue
    fi
    mkdir -p "$BASE/commands"
    desc="$(yaml_escape "$(frontmatter_value "$src" description)")"
    { printf -- '---\ndescription: "%s"\n---\n\n' "$desc";
      strip_frontmatter "$src"; } > "$dst"
  done
}

emit_claude_md() { # generated CLAUDE.md (marker-guarded; roster derived from agents/)
  local dst="$BASE/CLAUDE.md" src stem agent_list="" cmd_list="" agent_count=0 cmd_count=0
  if [ -e "$dst" ] && ! is_managed "$dst"; then
    echo "note: preserving existing non-AutoAiStartup $dst (generated CLAUDE.md skipped)"
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then echo "[dry-run] generate $dst (managed CLAUDE.md)"; return 0; fi
  for src in "$PLUGIN_ROOT"/agents/*.md; do
    [ -e "$src" ] || continue
    stem="$(basename "$src" .md)"
    agent_list="${agent_list}  - ${stem}
"
    agent_count=$((agent_count+1))
  done
  for src in "$PLUGIN_ROOT"/commands/*.md; do
    [ -e "$src" ] || continue
    stem="$(basename "$src" .md)"
    cmd_list="${cmd_list}  - /${stem}
"
    cmd_count=$((cmd_count+1))
  done
  mkdir -p "$BASE"
  cat > "$dst" <<EOF
# AutoAiStartup — Claude Code instructions
<!-- autoai:managed CLAUDE.md — generated by install.sh --target claude-code; regenerate by re-running install.sh (unmanaged files are preserved) -->

This directory is the AutoAiStartup plugin install for Claude Code. Subagents in
\`agents/\` are Claude-native (YAML front-matter: name, description); slash commands
in \`commands/\` are Claude-native (YAML front-matter: description).

Read the framework rules in \$PLUGIN_ROOT/AGENTS.md and the master spec in
\$PLUGIN_ROOT/specs.md before acting. Follow the 5-File context rule (specs §8).

Available subagents (${agent_count}):
$agent_list
Available slash commands (${cmd_count}):
$cmd_list
Workspace conventions: specs.md §3 (directory architecture), §4 (access matrix),
§8 (5-File Rule context delta injection). The Gauntlet loop is an AgentOps-owned
function invoked by SM — there is no critic seat.
EOF
}

emit_aider_agents() { # Aider-native: per-agent YAML definition + conventions prompt
  local src stem desc mode yaml_dst conv_dst
  action "mkdir -p \"$BASE/agents\""
  action "mkdir -p \"$BASE/conventions\""
  for src in "$PLUGIN_ROOT"/agents/*.md; do
    [ -e "$src" ] || continue
    stem="$(basename "$src" .md)"
    yaml_dst="$BASE/agents/$stem.yaml"; conv_dst="$BASE/conventions/$stem.md"
    if [ "$DRY_RUN" = 1 ]; then
      echo "[dry-run] generate aider agent $yaml_dst + conventions $conv_dst (from $src)"
      continue
    fi
    mkdir -p "$BASE/agents" "$BASE/conventions"
    desc="$(yaml_escape "$(frontmatter_value "$src" description)")"
    mode="$(yaml_escape "$(frontmatter_value "$src" mode)")"
    strip_frontmatter "$src" > "$conv_dst"
    { printf '# autoai:managed aider-agent — generated by install.sh --target aider; regenerate by re-running install.sh\n';
      printf 'name: "%s"\n' "$stem";
      printf 'description: "%s"\n' "$desc";
      printf 'mode: "%s"\n' "$mode";
      printf 'conventions: "conventions/%s.md"\n' "$stem";
      permission_block "$src"; } > "$yaml_dst"
  done
}

emit_aider_config() { # generated .aider.conf.yml (marker-guarded; read: conventions prompts)
  local dst="$BASE/.aider.conf.yml" src stem lines=""
  if [ -e "$dst" ] && ! is_managed "$dst"; then
    echo "note: preserving existing non-AutoAiStartup $dst (generated .aider.conf.yml skipped)"
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then echo "[dry-run] generate $dst (managed .aider.conf.yml)"; return 0; fi
  for src in "$PLUGIN_ROOT"/agents/*.md; do
    [ -e "$src" ] || continue
    stem="$(basename "$src" .md)"
    lines="${lines}  - \"conventions/${stem}.md\"
"
  done
  mkdir -p "$BASE"
  cat > "$dst" <<EOF
# AutoAiStartup — Aider configuration
# autoai:managed aider-config — generated by install.sh --target aider; regenerate by re-running install.sh (unmanaged files are preserved)
# Agent definitions (YAML): agents/<agent-id>.yaml — name, description, conventions, permission.
# Agent prompts: conventions/<agent-id>.md (source prompt body, front-matter stripped).
# NOTE: Aider resolves \`read:\` paths relative to the working directory. Run aider
# from the directory containing conventions/, or copy conventions/ alongside your
# project's .aider.conf.yml and adjust the paths below.
read:
$lines
EOF
}

if [ "$UNINSTALL" = 1 ]; then
  echo "Uninstalling AutoAiStartup from $TARGET ($BASE)..."
  for dir in agents commands scripts dashboard skills; do
    case "$TARGET" in
      opencode|codex|copilot-cli|antigravity|generic)
        action "rm -rf \"$BASE/$dir/auto-ai-startup\" 2>/dev/null; true";;
      claude-code|aider)
        # Remove the shipped set generically (manifest derived from $PLUGIN_ROOT
        # at uninstall time, never a hand-kept name list): flat files the native
        # emitters ship today, plus the legacy nested <dir>/<dir>/ copies.
        # User files with other names in these dirs are left untouched.
        for f in "$PLUGIN_ROOT/$dir"/*; do
          [ -e "$f" ] || continue
          name="$(basename "$f")"
          action "rm -rf \"$BASE/$dir/$name\" 2>/dev/null; true"
          action "rm -rf \"$BASE/$dir/$dir/$name\" 2>/dev/null; true"
          if [ "$TARGET" = aider ] && [ "$dir" = agents ]; then
            stem="${name%.md}"
            action "rm -f \"$BASE/agents/$stem.yaml\" 2>/dev/null; true"
            action "rm -f \"$BASE/conventions/$stem.md\" 2>/dev/null; true"
          fi
        done;;
    esac
  done
  # Generated root files: remove only when marker-managed, else preserve.
  if [ "$TARGET" = claude-code ] && [ -f "$BASE/CLAUDE.md" ]; then
    if is_managed "$BASE/CLAUDE.md"; then
      action "rm -f \"$BASE/CLAUDE.md\" 2>/dev/null; true"
    else
      echo "note: leaving unmanaged $BASE/CLAUDE.md untouched"
    fi
  fi
  if [ "$TARGET" = aider ]; then
    if [ -f "$BASE/.aider.conf.yml" ]; then
      if is_managed "$BASE/.aider.conf.yml"; then
        action "rm -f \"$BASE/.aider.conf.yml\" 2>/dev/null; true"
      else
        echo "note: leaving unmanaged $BASE/.aider.conf.yml untouched"
      fi
    fi
    action "rmdir \"$BASE/conventions\" 2>/dev/null; true"
  fi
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

# opencode: unchanged — flat raw copies (merge into the existing
# agents/commands/scripts/dashboard/skills dirs) so subagents appear
# alongside built-ins.
# claude-code / aider: target-native generation (see helpers above) + flat
# copies for the support dirs that have no native agent format.
# codex / copilot-cli / antigravity / generic: legacy whole-folder copies.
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
elif [ "$TARGET" = claude-code ]; then
  remove_legacy_nested
  emit_claude_agents
  emit_claude_commands
  install_flat_dir scripts
  install_flat_dir dashboard
  install_flat_dir skills
  emit_claude_md
elif [ "$TARGET" = aider ]; then
  remove_legacy_nested
  emit_aider_agents
  # Aider has no slash-command registry: commands are shipped flat as
  # reference copies alongside the native YAML agent definitions.
  install_flat_dir commands
  install_flat_dir scripts
  install_flat_dir dashboard
  install_flat_dir skills
  emit_aider_config
else
  install_dir "$PLUGIN_ROOT/agents"   "$DEST_AGENTS"
  install_dir "$PLUGIN_ROOT/commands" "$DEST_COMMANDS"
  install_dir "$PLUGIN_ROOT/scripts" "$DEST_SCRIPTS"
  install_dir "$PLUGIN_ROOT/dashboard" "$DEST_DASHBOARD"
  install_dir "$PLUGIN_ROOT/skills"  "$DEST_SKILLS"
fi

echo
echo "Done. Next steps:"
echo "  - In any project repo, run /startup-init (opencode/claude-code) or invoke SM with the agile_system spec."
echo "  - Serve the dashboard: bash \$PLUGIN_ROOT/scripts/serve-dashboard.sh"
echo "  - Schedule 24/7 ceremonies: bash \$PLUGIN_ROOT/scripts/schedule-ceremonies.sh \"\$PWD\""
echo "  - To uninstall: \$PLUGIN_ROOT/install.sh --target $TARGET --uninstall"
[ "$SUPPORTED" = 0 ] && echo "  - Unsupported target $TARGET: wire your agent CLI to read $BASE/agents/*.md as system prompts and $BASE/commands/*.md as slash commands."
exit 0
