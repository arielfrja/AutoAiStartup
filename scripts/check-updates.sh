#!/data/data/com.termux/files/usr/bin/bash
# check-updates.sh — Update Check & Sync Cycle for the Startup Enterprise.
# Propagates updated plugin files (agents/skills/commands/scripts/templates/dashboard) from:
#   (1) the installed CLI config (opencode, claude-code, generic) — local upstream, and
#   (2) the canonical GitHub repository (master branch, via tagged RELEASES) — remote upstream.
#
# Usage: check-updates.sh <project_root> [--check|--apply|--pr [--dry-run]]
#   --check  (default) report differences + newest GitHub release without changing anything
#   --apply  install/update local files AND apply any newer GitHub release (VERSION bumped)
#   --pr     GitHub-instance mode (TASK-C7-31, specs §11.7): detect diffs, sync the whitelist
#            into an isolated git worktree from committed HEAD on branch
#            agentops/update-<version|date>, commit as dev-bot, push, open a PR and leave it
#            OPEN for tech-lead approve -> devops merge. NEVER merges, never writes the
#            instance tree directly. --dry-run prints the plan and changes nothing.
#            Opt-in env: AUTOAI_UPDATE_PR=1 maps --check -> --pr --dry-run and
#            --apply -> --pr (real). Default behavior (flag/env absent) is unchanged.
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

PROJECT="${1:?usage: check-updates.sh <project_root> [--check|--apply|--pr [--dry-run]]}"
MODE="${2:---check}"
EXTRA="${3:-}"
PROJECT="$(cd "$PROJECT" 2>/dev/null && pwd)" || { echo "project not found: $1" >&2; exit 1; }
[ "$MODE" = "--check" ] || [ "$MODE" = "--apply" ] || [ "$MODE" = "--pr" ] || { echo "unknown mode: $MODE (--check|--apply|--pr)" >&2; exit 2; }
[ -z "$EXTRA" ] || [ "$EXTRA" = "--dry-run" ] || { echo "unknown option: $EXTRA (only --dry-run, with --pr)" >&2; exit 2; }
DRY_RUN=0; [ "$EXTRA" = "--dry-run" ] && DRY_RUN=1
# Opt-in PR mode via env (TASK-C7-31): AUTOAI_UPDATE_PR=1 reinterprets the classic flags.
# Unset (default) => behavior byte-identical to before.
if [ "${AUTOAI_UPDATE_PR:-0}" = "1" ]; then
  if [ "$MODE" = "--check" ]; then MODE="--pr"; DRY_RUN=1; fi
  if [ "$MODE" = "--apply" ]; then MODE="--pr"; DRY_RUN=0; fi
fi
if [ "$DRY_RUN" = "1" ] && [ "$MODE" != "--pr" ]; then echo "--dry-run is only valid with --pr (or AUTOAI_UPDATE_PR=1)"; exit 2; fi
# Sync target: instance tree for --check/--apply; isolated worktree for --pr (set later).
TARGET="$PROJECT"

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
    ceremony.sh|ceremony-run.sh|schedule-ceremonies.sh|serve-dashboard.sh|control-tower-server.js|control-tower-server-hardened.js|feedback-ingest.sh|check-updates.sh|cleanup.sh|context-skeleton.sh|github-project-sync.js|parse-reply.py|agent-env.sh|generate-mission-page.js|github-apps-manifest.js|github-apps-token.js|github-apps-create.js|github-apps-status.js|github-apps-create-test.js|generate-mission-page-test.js|clone-ci-gate.sh) return 0 ;;
    *) return 1 ;;
  esac
}
known_script_lib() { # $1 = basename under scripts/lib/ (TASK-C7-40; guard-v2.js TASK-C7-47)
  case "$1" in
    event-ledger.js|guard-v2.js) return 0 ;;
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
      sync_pair "$f" "$TARGET/.agile_system/agents/$underscore" "agent"
    done
  fi

  # skills
  if [ -d "$ROOT/skills" ]; then
    for f in "$ROOT/skills/"*.md; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_skill "$base" || continue
      sync_pair "$f" "$TARGET/.agile_system/skills/$base" "skill"
    done
  fi

  # commands
  if [ -d "$ROOT/commands" ]; then
    for f in "$ROOT/commands/"*.md; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_command "$base" || continue
      sync_pair "$f" "$TARGET/commands/$base" "command"
    done
  fi

  # scripts
  if [ -d "$ROOT/scripts" ]; then
    for f in "$ROOT/scripts/"*.sh "$ROOT/scripts/"*.js; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_script "$base" || continue
      sync_pair "$f" "$TARGET/scripts/$base" "script"
    done
    # scripts/lib (TASK-C7-40): the canonical UUID8 event ledger shared by
    # github-project-sync / estimation-calibrate / event-store delegates by
    # relative path; propagate the whitelisted lib files in the same sync
    # run as their consumers so check-updates targets resolve the shared
    # module instead of engaging standalone fallbacks. guard-v2.js
    # (TASK-C7-47) is whitelisted the same way: ceremony-run.sh resolves
    # it sibling-relative and fails open without it.
    if [ -d "$ROOT/scripts/lib" ]; then
      for f in "$ROOT/scripts/lib/"*.js "$ROOT/scripts/lib/"*.sh; do
        [ -e "$f" ] || continue
        base="$(basename "$f")"
        known_script_lib "$base" || continue
        sync_pair "$f" "$TARGET/scripts/lib/$base" "script-lib"
      done
    fi
  fi

  # templates
  if [ -d "$ROOT/templates" ]; then
    for f in "$ROOT/templates/"*.json "$ROOT/templates/manifest.md"; do
      [ -e "$f" ] || continue
      base="$(basename "$f")"
      known_template "$base" || continue
      sync_pair "$f" "$TARGET/templates/$base" "template"
    done
  fi

  # dashboard
  if [ -f "$ROOT/dashboard/index.html" ]; then
    sync_pair "$ROOT/dashboard/index.html" "$TARGET/dashboard/index.html" "dashboard"
  fi

  # version marker (release metadata, not project state)
  if [ -f "$ROOT/VERSION" ]; then
    sync_pair "$ROOT/VERSION" "$TARGET/VERSION" "version"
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
# --- resolve canonical GitHub repo (AUTOAI_REPO env, else origin remote) ---
REPO_RESOLVED=""
resolve_repo() {
  REPO_RESOLVED="${AUTOAI_REPO:-}"
  if [ -z "$REPO_RESOLVED" ] && command -v git >/dev/null 2>&1 && git -C "$PROJECT" remote get-url origin >/dev/null 2>&1; then
    local url; url="$(git -C "$PROJECT" remote get-url origin)"
    while [ "${url%/}" != "$url" ]; do url="${url%/}"; done
    case "$url" in
      *github.com/*|*github.com:*)
        REPO_RESOLVED="$(printf '%s' "$url" | sed -E 's#.*github\.com[/:]([^/]+/[^/]+)$#\1#')" ;;
    esac
  fi
  # Normalize to a bare owner/repo slug (TASK-C7-33): strip trailing slashes
  # and a trailing .git suffix. The greedy second [^/]+ in the sed above
  # swallows ".git" itself (the old trailing (\.git)? group could never
  # match), so the suffix is stripped here instead — this also covers the
  # AUTOAI_REPO override, which is stripped the same way defensively.
  # Every REPO_RESOLVED caller expects the slug form (gh api repos/<slug>/…,
  # gh pr --repo, release archive URL, token-mint --repo); none expects a
  # .git form (verified by grep of all callers).
  while [ "${REPO_RESOLVED%/}" != "$REPO_RESOLVED" ]; do REPO_RESOLVED="${REPO_RESOLVED%/}"; done
  case "$REPO_RESOLVED" in
    *.git) REPO_RESOLVED="${REPO_RESOLVED%.git}" ;;
  esac
  while [ "${REPO_RESOLVED%/}" != "$REPO_RESOLVED" ]; do REPO_RESOLVED="${REPO_RESOLVED%/}"; done
  printf '%s' "$REPO_RESOLVED"
}

remote_check() {
  resolve_repo >/dev/null
  local REPO="$REPO_RESOLVED"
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
  printf '%s\n' "${REMOTE_TAG#v}" > "$TARGET/VERSION"
  echo "release applied: ${REMOTE_TAG#v} (VERSION bumped to ${REMOTE_TAG#v})"
  rm -rf "$tmp"
}

# --- local upstream root resolution (priority order §11.2; sets ROOT) ---
ROOT=""
resolve_upstream_root() {
  ROOT=""
  [ -n "${AUTOAI_ROOT:-}" ] && [ -d "$AUTOAI_ROOT" ] && ROOT="$AUTOAI_ROOT"
  if [ -z "$ROOT" ] && [ -d "$HOME/.config/opencode" ]; then ROOT="$HOME/.config/opencode"; fi
  if [ -z "$ROOT" ] && [ -d "$HOME/.auto-ai-startup" ]; then ROOT="$HOME/.auto-ai-startup"; fi
  if [ -z "$ROOT" ] && [ -d "$PROJECT/.claude" ]; then ROOT="$PROJECT/.claude"; fi
  if [ -z "$ROOT" ] && [ -d "$HOME/.claude" ]; then ROOT="$HOME/.claude"; fi
}

# --- PR mode (TASK-C7-31, specs §11.7) --------------------------------------
# Identity choice: the update PR is AUTHORED as dev-agent[bot] (it proposes
# framework file changes, exactly like code) so author != approver (tech-lead)
# != merger (devops) holds under main-bot-gated. agentops is the *operator*
# of the cadence, not the author — hence branch prefix agentops/update-* but
# dev-bot commit/push identity. (Merge-orchestrator pushes as devops because
# IT is devops-operated; here dev operates the sync.)
resolve_push_token() { # echoes a token on stdout (never logged), or empty
  if [ -n "${GH_TOKEN:-}" ]; then printf '%s' "$GH_TOKEN"; return 0; fi
  if [ -n "${GITHUB_TOKEN:-}" ]; then printf '%s' "$GITHUB_TOKEN"; return 0; fi
  local ssot="$PROJECT/.agile_system/github-project.json"
  if [ -f "$PROJECT/scripts/github-app-token.js" ] && [ -f "$ssot" ] && command -v node >/dev/null 2>&1; then
    node "$PROJECT/scripts/github-app-token.js" --agent dev-agent --live --config "$ssot" --repo "$REPO_RESOLVED" 2>/dev/null || true
    return 0
  fi
  printf ''
}

pr_existing_open() { # echoes "PR #N branch ..." lines for open agentops/update-* PRs (REPO_RESOLVED required)
  command -v gh >/dev/null 2>&1 || return 0
  [ -n "$REPO_RESOLVED" ] || return 0
  gh pr list --repo "$REPO_RESOLVED" --state open --json number,headRefName,title --limit 50 2>/dev/null \
    | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>{try{JSON.parse(s).filter(p=>(p.headRefName||'').startsWith('agentops/update-')).forEach(p=>console.log('PR #'+p.number+' '+p.headRefName+' — '+(p.title||'')))}catch(e){}})" 2>/dev/null || true
}

pr_mode_main() {
  echo "mode: --pr$( [ "$DRY_RUN" = "1" ] && echo ' (dry-run)' )"
  resolve_upstream_root
  local cap bodyf; cap="$(mktemp)"; bodyf="$(mktemp)"
  # detect pass (writes nothing): local upstream diff counts + release check
  TARGET="$PROJECT"; APPLY=0
  if [ -n "$ROOT" ]; then
    sync_from_root "$ROOT" >"$cap" 2>&1; cat "$cap"
  else
    echo "upstream root: (none — no install found; set AUTOAI_ROOT or run ./install.sh)"
    : >"$cap"
  fi
  remote_check
  resolve_repo >/dev/null
  local files; files="$(grep -E 'DIFFERS|MISSING' "$cap" 2>/dev/null | sed -E 's/^.*: ([^ ]+) (DIFFERS|MISSING).*$/\1/' | sed "s|^$PROJECT/||" | sort -u || true)"
  local have_diffs=0
  [ "$UPDATED" -gt 0 ] || [ "$MISSING" -gt 0 ] && have_diffs=1
  [ -n "$REMOTE_TAG" ] && have_diffs=1
  if [ "$have_diffs" = "0" ]; then
    echo "pr-mode: up to date — no local diffs, no newer release; no branch/PR created"
    rm -f "$cap" "$bodyf"; return 0
  fi
  local slug ver_label branch title src_label
  if [ -n "$REMOTE_TAG" ]; then
    ver_label="${REMOTE_TAG#v}"; slug="$ver_label"; src_label="GitHub release $REMOTE_REPO @ $REMOTE_TAG"
  else
    slug="$(date +%Y%m%d-%H%M)"; ver_label="$slug"; src_label="local upstream root: ${ROOT:-none}"
  fi
  branch="agentops/update-$slug"
  title="chore(update): sync AutoAiStartup framework to $ver_label"
  # PR body (also the dry-run plan draft)
  {
    echo "Automated framework update via \`scripts/check-updates.sh --pr\` (TASK-C7-31, specs §11.7)."
    echo ""
    echo "Source: $src_label"
    echo ""
    echo "Files changed (whitelist sync into isolated worktree):"
    if [ -n "$files" ]; then printf '%s\n' "$files" | sed 's/^/- /'; fi
    [ -n "$REMOTE_TAG" ] && echo "- VERSION (bumped to ${REMOTE_TAG#v}) + release-tarball whitelist files (see diff)"
    echo ""
    echo "State guarantee: \`.agile_system/*.json\` state, \`agent_workspaces/\`, \`docs/\`, \`experiments/\` untouched — the sync writes only inside an isolated worktree from committed HEAD; this branch lands via normal bot PR review (dev author -> tech-lead approve -> devops merge). This mode never merges."
    echo ""
    echo "Refs: none (automated update; no issue closes)"
  } >"$bodyf"
  # idempotency: yesterday's open update PR wins; never stack a second
  local existing; existing="$(pr_existing_open)"
  if [ -n "$existing" ]; then
    echo "pr-mode: update PR already open — not stacking a second:"
    echo "$existing"
    rm -f "$cap" "$bodyf"; return 0
  fi
  if [ "$DRY_RUN" = "1" ]; then
    echo "pr-mode: DRY-RUN plan (nothing written/pushed):"
    echo "  branch: $branch"
    echo "  title:  $title"
    echo "  repo:   ${REPO_RESOLVED:-<unresolved — set AUTOAI_REPO or origin>}"
    echo "  body draft:"
    sed 's/^/    /' "$bodyf"
    rm -f "$cap" "$bodyf"; return 0
  fi
  if [ -z "$REPO_RESOLVED" ]; then
    echo "pr-mode: diffs detected but no GitHub repo resolved (set AUTOAI_REPO or add origin) — plan only, no PR:"
    echo "  branch: $branch"; echo "  title:  $title"; sed 's/^/    /' "$bodyf"
    rm -f "$cap" "$bodyf"; return 0
  fi
  # isolated worktree from committed HEAD (agent-env isolation primitive:
  # worktree-from-committed-base, dirty tree never included). Nested agent-env
  # spawn is NOT used: its branch shape agent/<agent>/<task> + per-run mint +
  # pool semaphore are wrong for an unattended cadence writing branch
  # agentops/update-*; fallback plain branch in checkout documented §11.7.
  local wtroot="${AUTOAI_UPDATE_WORKTREE_PARENT:-${TMPDIR:-/data/data/com.termux/files/usr/tmp}/autoai-update-pr}"
  local wt="$wtroot/$slug" plain=0 orig_branch=""
  mkdir -p "$wtroot" 2>/dev/null || true
  rm -rf "$wt" 2>/dev/null || true
  if ! git -C "$PROJECT" worktree add -b "$branch" "$wt" HEAD >/dev/null 2>&1; then
    echo "pr-mode: git worktree unavailable — plain-branch fallback in checkout (documented §11.7)"
    plain=1; wt="$PROJECT"
    orig_branch="$(git -C "$PROJECT" branch --show-current 2>/dev/null || true)"
    git -C "$PROJECT" checkout -b "$branch" >/dev/null 2>&1 || { echo "pr-mode: cannot create branch $branch — abort"; rm -f "$cap" "$bodyf"; return 1; }
  fi
  pr_cleanup_wt() {
    if [ "$plain" = "0" ]; then
      git -C "$PROJECT" worktree remove --force "$wt" >/dev/null 2>&1 || true
      rm -rf "$wt" 2>/dev/null || true
    else
      [ -n "$orig_branch" ] && git -C "$PROJECT" checkout -q "$orig_branch" >/dev/null 2>&1 || true
    fi
  }
  # sync the whitelist into the worktree only (+ release tarball when newer)
  TARGET="$wt"; APPLY=1
  [ -n "$ROOT" ] && sync_from_root "$ROOT" >/dev/null 2>&1
  if [ -n "$REMOTE_TAG" ]; then apply_release; fi
  # safety assert: only whitelisted paths may be dirty in the worktree
  local changed bad
  changed="$(git -C "$wt" status --porcelain 2>/dev/null | sed 's/^...//' | sort -u)"
  bad="$(printf '%s\n' "$changed" | grep -vE '^(\.agile_system/agents/|\.agile_system/skills/|commands/|scripts/|templates/|dashboard/|VERSION$)' || true)"
  if [ -n "$bad" ]; then
    echo "pr-mode: ABORT — non-whitelist changes refused:"; echo "$bad"
    pr_cleanup_wt; rm -f "$cap" "$bodyf"; return 1
  fi
  if [ -z "$changed" ]; then
    echo "pr-mode: sync produced no changes in worktree — up to date; no PR"
    pr_cleanup_wt; rm -f "$cap" "$bodyf"; return 0
  fi
  git -C "$wt" add -A >/dev/null 2>&1
  local an="${GIT_AUTHOR_NAME:-autoai-dev-agent}" ae="${GIT_AUTHOR_EMAIL:-6165504+autoai-dev-agent[bot]@users.noreply.github.com}"
  GIT_AUTHOR_NAME="$an" GIT_AUTHOR_EMAIL="$ae" GIT_COMMITTER_NAME="$an" GIT_COMMITTER_EMAIL="$ae" \
    git -C "$wt" commit -q -m "$title" -m "Automated update PR (check-updates.sh --pr, TASK-C7-31). Source: $src_label. State untouched guarantee: specs §11.7." \
    || { echo "pr-mode: commit failed — abort"; pr_cleanup_wt; rm -f "$cap" "$bodyf"; return 1; }
  echo "pr-mode: committed on $branch ($(printf '%s\n' "$changed" | wc -l | tr -d ' ') files)"
  # push (dev-bot token when mintable; ambient credentials otherwise)
  local tok; tok="$(resolve_push_token)"
  if [ -n "$tok" ]; then
    GIT_TERMINAL_PROMPT=0 git -C "$wt" -c credential.helper="!f() { echo username=x-access-token; echo \"password=$tok\"; }; f" push -q -u origin "$branch" 2>/dev/null \
      || { echo "pr-mode: push failed (token) — abort"; unset tok; pr_cleanup_wt; rm -f "$cap" "$bodyf"; return 1; }
  else
    git -C "$wt" push -q -u origin "$branch" 2>/dev/null \
      || { echo "pr-mode: push failed (no token/credentials) — abort"; pr_cleanup_wt; rm -f "$cap" "$bodyf"; return 1; }
  fi
  local base; base="$(git -C "$PROJECT" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null | sed 's#^origin/##')"
  [ -n "$base" ] || base=main
  local url rc=0
  if [ -n "$tok" ] && [ -z "${GH_TOKEN:-}" ]; then
    url="$(GH_TOKEN="$tok" gh pr create --repo "$REPO_RESOLVED" --base "$base" --head "$branch" --title "$title" --body-file "$bodyf" 2>&1)" || rc=1
  else
    url="$(gh pr create --repo "$REPO_RESOLVED" --base "$base" --head "$branch" --title "$title" --body-file "$bodyf" 2>&1)" || rc=1
  fi
  unset tok
  pr_cleanup_wt
  rm -f "$cap" "$bodyf"
  if [ "$rc" != "0" ]; then
    echo "pr-mode: branch $branch pushed but PR create FAILED: $url"
    return 1
  fi
  echo "pr-mode: PR opened (left OPEN for tech-lead review): $url"
  echo "summary: mode=--pr branch=$branch pr=$url"
  return 0
}

# ================= main =================
APPLY=0; [ "$MODE" = "--apply" ] && APPLY=1
if [ "$MODE" = "--pr" ]; then pr_mode_main; exit $?; fi
echo "mode: $MODE"

# 1. local upstream (installed CLI config)
resolve_upstream_root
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
