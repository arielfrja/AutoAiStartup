#!/data/data/com.termux/files/usr/bin/bash
# check-updates.sh — Update Check & Sync Cycle for the Startup Enterprise.
# Propagates updated plugin files (agents/skills/commands/scripts/templates/dashboard) from:
#   (1) the installed CLI config (opencode, claude-code, generic) — local upstream, and
#   (2) the canonical GitHub repository (master branch, via tagged RELEASES) — remote upstream.
#
# Usage: check-updates.sh <project_root> [--check|--apply]
#   --check  (default) report differences + newest GitHub release without changing anything
#   --apply  install/update local files AND apply any newer GitHub release (VERSION bumped)
#
# GitHub release detection:
#   - Repo: env AUTOAI_REPO (e.g. arielfrja/AutoAiStartup) OR derived from `git remote get-url origin`.
#   - Local version: $PROJECT/VERSION (falls back to package.json version).
#   - Release source: gh api releases/latest (preferred) or api.github.com via curl.
#   - Apply: downloads <repo>/archive/refs/tags/<tag>.tar.gz and syncs the whitelisted file set.
#
# Safety:
#   - NEVER touches project state: .agile_system/*.json, agent_workspaces/, docs/, experiments/
#   - Only the canonical AutoAiStartup file set is synced (whitelisted names)
#   - cmp detects real content differences (resolves symlinks from install.sh)
#   - Exit 0 in every outcome (missing upstream / offline are not errors)
set -u

PROJECT="${1:?usage: check-updates.sh <project_root> [--check|--apply]}"
MODE="${2:---check}"
PROJECT="$(cd "$PROJECT" 2>/dev/null && pwd)" || { echo "project not found: $1" >&2; exit 1; }
[ "$MODE" = "--check" ] || [ "$MODE" = "--apply" ] || { echo "unknown mode: $MODE (--check|--apply)" >&2; exit 2; }

UPDATED=0; MISSING=0; SAME=0
REMOTE_TAG=""; REMOTE_REPO=""

# --- canonical name filters (only AutoAiStartup files are synced) ---
known_agent() { # $1 = source basename (e.g. chief-scientist-agent.md)
  case "$1" in
    ceo-agent.md|cmo-agent.md|cs-agent.md| \
    chief-scientist-agent.md|research-scientist-agent.md| \
    po-agent.md|ux-agent.md|tech-lead-agent.md|sm-agent.md|dev-agent.md|qa-agent.md|devops-agent.md|security-agent.md|agentops-agent.md) return 0 ;;
    *) return 1 ;;
  esac
}
known_skill() {
  case "$1" in
    git_skills.md|testing_skills.md|quality_bars.md|okr_skills.md|context_loader.md|quota_manager.md|research_skills.md|feedback_skills.md) return 0 ;;
    *) return 1 ;;
  esac
}
known_command() {
  case "$1" in
    startup-init.md|startup-resume.md|startup-dashboard.md|startup-feedback.md|startup-update.md) return 0 ;;
    *) return 1 ;;
  esac
}
known_script() {
  case "$1" in
    ceremony.sh|ceremony-run.sh|schedule-ceremonies.sh|serve-dashboard.sh|control-tower-server.js|control-tower-server-hardened.js|feedback-ingest.sh|check-updates.sh|cleanup.sh|context-skeleton.sh|github-project-sync.js|parse-reply.py|agent-env.sh|generate-mission-page.js|github-apps-manifest.js|github-apps-token.js|github-apps-create.js|github-apps-status.js|github-apps-create-test.js|generate-mission-page-test.js) return 0 ;;
    *) return 1 ;;
  esac
}
known_template() {
  case "$1" in
    board.json|okrs.json|workflows.json|telemetry.json|schedule.json|ceremony_state.json|system_snapshot.json|manifest.md|github-project-mapping.json|github-apps-matrix.json) return 0 ;;
    *) return 1 ;;
  esac
}

# --- sync a single pair (from any upstream root) ---
sync_pair() { # $1 src, $2 dst, $3 label
  local src="$1" dst="$2" label="$3"
  [ -f "$src" ] || return 0
  if [ ! -f "$dst" ]; then
    if [ "$APPLY" = 1 ]; then
      mkdir -p "$(dirname "$dst")"; cp -L "$src" "$dst"
      echo "  + $label: $dst (installed)"; UPDATED=$((UPDATED+1))
    else
      echo "  + $label: $dst MISSING (would install)"; MISSING=$((MISSING+1))
    fi
    return 0
  fi
  if ! cmp -s "$src" "$dst"; then
    if [ "$APPLY" = 1 ]; then
      cp -L "$src" "$dst"
      echo "  ~ $label: $dst (updated)"; UPDATED=$((UPDATED+1))
    else
      echo "  ~ $label: $dst DIFFERS (would update)"; UPDATED=$((UPDATED+1))
    fi
  else
    SAME=$((SAME+1))
  fi
}

# --- sync the whole whitelist from one upstream root ---
sync_from_root() { # $1 = upstream root
  local ROOT="$1"
  echo "upstream root: $ROOT"

  # agents:  <x>-agent.md -> .agile_system/agents/<x>_agent.md
  if [ -d "$ROOT/agents" ]; then
    for f in "$ROOT/agents/"*.md; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_agent "$base" || continue
      underscore="$(printf '%s' "$base" | tr '-' '_')"
      sync_pair "$f" "$PROJECT/.agile_system/agents/$underscore" "agent"
    done
  fi

  # skills
  if [ -d "$ROOT/skills" ]; then
    for f in "$ROOT/skills/"*.md; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_skill "$base" || continue
      sync_pair "$f" "$PROJECT/.agile_system/skills/$base" "skill"
    done
  fi

  # commands
  if [ -d "$ROOT/commands" ]; then
    for f in "$ROOT/commands/"*.md; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_command "$base" || continue
      sync_pair "$f" "$PROJECT/commands/$base" "command"
    done
  fi

  # scripts
  if [ -d "$ROOT/scripts" ]; then
    for f in "$ROOT/scripts/"*.sh "$ROOT/scripts/"*.js; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_script "$base" || continue
      sync_pair "$f" "$PROJECT/scripts/$base" "script"
    done
  fi

  # templates
  if [ -d "$ROOT/templates" ]; then
    for f in "$ROOT/templates/"*.json "$ROOT/templates/manifest.md"; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_template "$base" || continue
      sync_pair "$f" "$PROJECT/templates/$base" "template"
    done
  fi

  # dashboard
  if [ -f "$ROOT/dashboard/index.html" ]; then
    sync_pair "$ROOT/dashboard/index.html" "$PROJECT/dashboard/index.html" "dashboard"
  fi

  # version marker (release metadata, not project state)
  if [ -f "$ROOT/VERSION" ]; then
    sync_pair "$ROOT/VERSION" "$PROJECT/VERSION" "version"
  fi
}

# --- version compare: echo -1 | 0 | 1 (a vs b), dot-numeric, tolerates v prefix ---
vercmp() {
  local a="${1#v}" b="${2#v}"
  local av bv
  for i in 1 2 3; do
    av="$(printf '%s' "$a" | cut -d. -f"$i" | sed 's/[^0-9].*//')"
    bv="$(printf '%s' "$b" | cut -d. -f"$i" | sed 's/[^0-9].*//')"
    [ -n "$av" ] || av=0
    [ -n "$bv" ] || bv=0
    if [ "$av" -gt "$bv" ] 2>/dev/null; then echo 1; return; fi
    if [ "$av" -lt "$bv" ] 2>/dev/null; then echo -1; return; fi
  done
  echo 0
}

# --- GitHub release check (master branch / tagged releases) ---
remote_check() {
  local REPO="${AUTOAI_REPO:-}"
  if [ -z "$REPO" ] && command -v git >/dev/null 2>&1 && git -C "$PROJECT" remote get-url origin >/dev/null 2>&1; then
    local url; url="$(git -C "$PROJECT" remote get-url origin)"
    case "$url" in
      *github.com/*) REPO="$(printf '%s' "$url" | sed -E 's#.*github\.com[/:]([^/]+/[^/]+)(\.git)?$#\1#')" ;;
    esac
  fi
  if [ -z "$REPO" ]; then
    echo "release: SKIPPED (no GitHub repo; set AUTOAI_REPO=owner/repo)"
    return 0
  fi
  local LOCAL_V=""
  [ -f "$PROJECT/VERSION" ] && LOCAL_V="$(cat "$PROJECT/VERSION")"
  if [ -z "$LOCAL_V" ] && [ -f "$PROJECT/package.json" ] && command -v node >/dev/null 2>&1; then
    LOCAL_V="$(node -e "try{console.log(require('$PROJECT/package.json').version)}catch(e){}" 2>/dev/null)"
  fi
  if [ -z "$LOCAL_V" ]; then
    echo "release: SKIPPED (no VERSION file in project)"
    return 0
  fi

  local tag=""
  if command -v gh >/dev/null 2>&1; then
    tag="$(gh api "repos/$REPO/releases/latest" --jq .tag_name 2>/dev/null || true)"
  fi
  if [ -z "$tag" ] && command -v curl >/dev/null 2>&1; then
    tag="$(curl -fsSL --connect-timeout 8 "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null \
      | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{console.log(JSON.parse(s).tag_name||'')}catch(e){}})" 2>/dev/null || true)"
  fi
  if [ -z "$tag" ]; then
    echo "release: SKIPPED (offline or gh/curl unavailable for $REPO)"
    return 0
  fi
  # Validate the tag looks like a version (e.g. v1.2.3 or 1.2.3). A raw GitHub
  # error body (e.g. 404 "{message:Not Found}") must be treated as "no release
  # yet" rather than compared as a version.
  case "$tag" in
    v[0-9]*|[0-9]*) : ;;
    *) echo "release: SKIPPED ($REPO has no tagged release yet)"; return 0 ;;
  esac

  local c; c="$(vercmp "$tag" "$LOCAL_V")"
  if [ "$c" -le 0 ]; then
    echo "release: $REPO @ $tag (up to date — local $LOCAL_V)"
  else
    echo "release: $REPO @ $tag is NEWER than local $LOCAL_V"
    REMOTE_TAG="$tag"; REMOTE_REPO="$REPO"
  fi
}

# --- apply a newer GitHub release (download tarball -> sync whitelist -> bump VERSION) ---
apply_release() {
  local tmp tgz root
  tmp="$(mktemp -d)"
  tgz="$tmp/release.tgz"
  echo "downloading https://github.com/$REMOTE_REPO/archive/refs/tags/$REMOTE_TAG.tar.gz"
  if ! command -v curl >/dev/null 2>&1 || ! curl -fsSL --connect-timeout 15 "https://github.com/$REMOTE_REPO/archive/refs/tags/$REMOTE_TAG.tar.gz" -o "$tgz" 2>/dev/null; then
    echo "release: DOWNLOAD FAILED for $REMOTE_TAG (network?) — local sync unaffected"
    rm -rf "$tmp"; return 0
  fi
  mkdir -p "$tmp/x"
  tar -xzf "$tgz" -C "$tmp/x" 2>/dev/null || { echo "release: EXTRACT FAILED"; rm -rf "$tmp"; return 0; }
  root="$(find "$tmp/x" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | head -1)"
  if [ -z "$root" ]; then
    echo "release: EMPTY tarball"; rm -rf "$tmp"; return 0
  fi
  sync_from_root "$root"
  printf '%s\n' "${REMOTE_TAG#v}" > "$PROJECT/VERSION"
  echo "release applied: ${REMOTE_TAG#v} (VERSION bumped to ${REMOTE_TAG#v})"
  rm -rf "$tmp"
}

# ================= main =================
APPLY=0; [ "$MODE" = "--apply" ] && APPLY=1
echo "mode: $MODE"

# 1. local upstream (installed CLI config)
ROOT=""
[ -n "${AUTOAI_ROOT:-}" ] && [ -d "$AUTOAI_ROOT" ] && ROOT="$AUTOAI_ROOT"
if [ -z "$ROOT" ] && [ -d "$HOME/.config/opencode" ]; then ROOT="$HOME/.config/opencode"; fi
if [ -z "$ROOT" ] && [ -d "$HOME/.auto-ai-startup" ]; then ROOT="$HOME/.auto-ai-startup"; fi
if [ -z "$ROOT" ] && [ -d "$PROJECT/.claude" ]; then ROOT="$PROJECT/.claude"; fi
if [ -z "$ROOT" ] && [ -d "$HOME/.claude" ]; then ROOT="$HOME/.claude"; fi
if [ -n "$ROOT" ]; then
  sync_from_root "$ROOT"
else
  echo "upstream root: (none — no install found; set AUTOAI_ROOT or run ./install.sh)"
fi

# 2. remote release (GitHub master branch / tagged releases)
remote_check
if [ "$MODE" = "--apply" ] && [ -n "$REMOTE_TAG" ]; then
  apply_release
fi

# 3. summary
echo "summary: mode=$MODE updated=$UPDATED identical=$SAME missing=$MISSING"
if [ "$MISSING" -gt 0 ] && [ "$APPLY" = 0 ]; then
  echo "note: run 'check-updates.sh <project> --apply' to install/update."
fi
exit 0
