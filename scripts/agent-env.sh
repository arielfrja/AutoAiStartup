#!/data/data/com.termux/files/usr/bin/bash
# agent-env.sh — Tier-0 per-agent isolated environment launcher (Cycle 2, 2026-12-11).
# (Termux shebang matches every sibling script in scripts/; elsewhere invoke
# explicitly as `bash scripts/agent-env.sh …`.)
#
# Runs ONE agent command in an isolated env: own HOME/XDG dirs, own git
# worktree on own branch (agent/<agent-id>/<task-id>) from a committed base,
# scrubbed child env, and (unless --no-token) only THIS agent's freshly minted
# 1-hour GitHub App installation token. Bounded concurrency: flock semaphore,
# max_parallel=2 HARD (3rd run refused exit 3 — queue = caller retries).
# Design: experiments/prototypes/agent-env-spike/LAUNCHER-DESIGN.md; CEO Cycle-2
# instruction overrides it where they differ (recorded in the feasibility
# report "Implementation (Cycle 2)" section).
#
# USAGE
#   agent-env.sh run <agent-id> <task-id> [--source DIR] [--base REF]
#                  [--no-token] [--dry-run] -- <cmd...>
#   agent-env.sh cleanup <agent-id> <task-id> [--source DIR] [--dry-run]
#   agent-env.sh cleanup --all [--dry-run]
#   agent-env.sh cleanup --all-stale [--dry-run]
#   agent-env.sh --dry-run run ...        (global --dry-run also accepted,
#                                          anywhere before the `--` separator)
#
# OPTIONS (run)
#   --source DIR   source git checkout (default: $AUTOAI_AGENT_SOURCE_REPO,
#                  else git toplevel of the caller's cwd). Must be a git
#                  worktree; base ref must resolve to a commit.
#   --base REF     base ref for the worktree (default: HEAD). Uncommitted or
#                  untracked source changes are NEVER included (worktree is
#                  created from the committed ref only); a dirty source warns.
#   --no-token     do not mint; child gets NO GH_TOKEN (mock/local runs).
#   --dry-run      print the full plan, exit 0, NO side effects (no dirs, no
#                  worktree, no lock files, no mint, no network).
#   cleanup --all       remove every env dir under the env root (refuses
#                  exit 3 while any pool slot is held by a live run).
#   cleanup --all-stale remove env dirs older than AUTOAI_AGENT_ENV_STALE_DAYS
#                  (default 7) by mtime; same pool-busy refusal.
#
# ENVIRONMENT
#   AUTOAI_AGENT_ENV_ROOT       env root (default $HOME/.autoai/agent-envs;
#                               NEVER inside the source repo — refused)
#   AUTOAI_AGENT_ENV_MIN_FREE_MB disk gate: refuse new envs when free space on
#                               the env-root filesystem is below this many MiB
#                               (default 1536 = 1.5 GiB)
#   AUTOAI_AGENT_ENV_TIMEOUT_S  if set (positive int), wrap child in
#                               `timeout <n>` (exit 124 on expiry, propagated)
#   AUTOAI_AGENT_ENV_STALE_DAYS --all-stale age threshold (default 7)
#   AUTOAI_AGENT_SOURCE_REPO    default --source
#   AUTOAI_AGENT_GIT_EMAIL      gitcommitter/author email seeded into the
#                               child HOME (default <agent-id>@autoai.invalid;
#                               set the machine-account noreply at setup)
#
# PER-TASK LAYOUT (<env-root>/<agent-id>--<task-id>/)
#   home/  xdg-config/  xdg-cache/  xdg-data/  worktree/  logs/cmd.log  env.sh
#   env.sh is mode 600 and records env NAMES + non-secret values only — it
#   NEVER contains a token value (tokens live only in the child process env).
#   After `run` exits, the env dir is RETAINED (inspect logs/worktree);
#   `cleanup` removes worktree (git worktree remove --force + prune) and the
#   env dir. The branch agent/<agent-id>/<task-id> intentionally SURVIVES
#   cleanup in the source repo for the merge orchestrator to fetch.
#
# CHILD ENV (spawned via `env -i` — scrubbed by construction)
#   HOME, XDG_CONFIG_HOME, XDG_CACHE_HOME, XDG_DATA_HOME -> per-task dirs
#   AUTOAI_AGENT_ID, AUTOAI_AGENT_ROLE, AUTOAI_TASK_ID, AUTOAI_BRANCH,
#   AUTOAI_BASE_SHA, WORKTREE
#   GIT_AUTHOR_NAME/GIT_COMMITTER_NAME = "<agent-id> (AutoAi)", *_EMAIL seeded
#   PATH inherited; TERM/LANG/LC_ALL/TZ passed through if set.
#   GH_TOKEN present ONLY when minted for this agent (see below).
#   Scrubbed (absent by construction): AUTOAI_APP_KEY_* (all agents),
#   *_TOKEN, GH_TOKEN/GITHUB_TOKEN from the parent, and every other variable
#   not listed above. Private keys are read ONLY by the mint helper in the
#   parent; they are never copied into env dirs/rootfs/worktrees and the
#   child HOME never binds the key custody dir.
#   NOTE (Tier-0 honesty): same Android UID ⇒ a sibling process can read
#   environ/cmdline of a running child. Tier 0 is cooperative accident
#   prevention, not a security boundary (spike-proven cross-read).
#
# TOKEN MINT (default; skip with --no-token)
#   Pre-flight (read-only): instance SSOT must exist at
#   <source>/.agile_system/github-project.json and
#   identity.agent_apps[<agent-id>].status must be "verified"; otherwise
#   refuse exit 2 with a "not registered — see github-apps-status" message
#   BEFORE creating anything. On pass, mint LAST (freshest token) via the
#   sibling helper: node <launcher-dir>/github-app-token.js --live
#   --agent <id> --config <SSOT> --installation-id <SSOT installations[repo]>
#   (Cycle-3 fix: the helper's --repo path first resolves the repo id via
#   GET /repos/<slug> with the bare App JWT, which GitHub 401s — the JWT is
#   authorized for /app/* only. Probe-verified 2026-12-11: GET /app 200 and
#   POST /app/installations/{id}/access_tokens 201 both succeed with the
#   same JWT/key. Passing the SSOT installation id directly skips the doomed
#   GET; the minted token is installation-scoped — for the single-repo
#   installations used here that is the same effective scope.)
#   (fallback: <source>/scripts/github-app-token.js). Helper stdout (token
#   only) is captured into the child env var; it is never echoed, logged, or
#   written to disk. Mint failure cleans up the partial env and exits 2.
#
# EXIT CODES (launcher's own; a CHILD exit code is propagated verbatim, so
# codes 1/3/4/5 from the child itself are possible and are distinguished by
# the "[agent-env]" stderr prefix on launcher refusals)
#   0 ok (run: child exited 0; cleanup: removed or nothing-to-clean)
#   1 generic launcher error
#   2 usage / invalid id / env-root-inside-repo / not-registered / mint refused
#   3 pool full (run) or pool busy (cleanup --all*) — caller retries later
#   4 already exists (env dir or branch) — cleanup the previous attempt first
#   5 disk gate (free space below AUTOAI_AGENT_ENV_MIN_FREE_MB)
#   6 source/base error (not a git checkout, unresolvable base ref, worktree fail)
#
# DEPENDENCIES: bash, git, node (mint path + SSOT parse), flock (util-linux),
# df, tee, realpath (python3 fallback), timeout (only if TIMEOUT set).

set -uo pipefail

MAX_PARALLEL=2
ENV_ROOT_RAW="${AUTOAI_AGENT_ENV_ROOT:-$HOME/.autoai/agent-envs}"
MIN_FREE_MB="${AUTOAI_AGENT_ENV_MIN_FREE_MB:-1536}"
STALE_DAYS="${AUTOAI_AGENT_ENV_STALE_DAYS:-7}"
TIMEOUT_S="${AUTOAI_AGENT_ENV_TIMEOUT_S:-}"
DRY_RUN=0
SLOT_FD_OPEN=0

err() { printf '[agent-env] %s\n' "$*" >&2; }
die() { local code="$1"; shift; err "$*"; exit "$code"; }

usage() {
  sed -n '2,110p' "$0" | sed 's/^# \{0,1\}//'
}

validate_id() { # validate_id <kind> <value>
  local kind="$1" v="$2"
  case "$v" in
    ''|.*|*..*|*/*|*\\*|*" "*)
      die 2 "invalid $kind id '$v' (must match [A-Za-z0-9][A-Za-z0-9._-]*, no '..', no slash)" ;;
  esac
  if ! printf '%s' "$v" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9._-]*$'; then
    die 2 "invalid $kind id '$v' (must match [A-Za-z0-9][A-Za-z0-9._-]*, no '..', no slash)"
  fi
  if [ "${#v}" -gt 100 ]; then die 2 "invalid $kind id (too long, >100 chars)"; fi
}

canon() { # canon <path> — absolute, . / .. resolved, need not exist
  if command -v realpath >/dev/null 2>&1; then realpath -m -- "$1" 2>/dev/null && return 0; fi
  python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' -- "$1"
}

is_inside() { # is_inside <path> <parent> — true if path == parent or under it
  local p pc
  p="$(canon "$1")"; pc="$(canon "$2")"
  [ "$p" = "$pc" ] && return 0
  case "$p" in "$pc"/*) return 0 ;; esac
  return 1
}

resolve_source() { # resolve_source [flag-value] -> prints toplevel or dies 6
  local src="${1:-${AUTOAI_AGENT_SOURCE_REPO:-$PWD}}"
  [ -d "$src" ] || die 6 "source repo '$src' is not a directory (pass --source or run inside a git checkout)"
  local top
  top="$(git -C "$src" rev-parse --show-toplevel 2>/dev/null)" \
    || die 6 "source '$src' is not a git checkout (refusing — worktrees need a committed base)"
  canon "$top"
}

free_mb_on() { # free_mb_on <existing-path> -> MiB free (df -Pm column 4)
  local f
  f="$(df -Pm -- "$1" 2>/dev/null | tail -1 | awk '{print $4}')"
  case "$f" in ''|*[!0-9]*) return 1 ;; esac
  printf '%s' "$f"
}

nearest_existing() { # nearest_existing <path> -> highest existing ancestor
  local p; p="$(canon "$1")"
  while [ ! -e "$p" ]; do
    local parent; parent="$(dirname "$p")"
    [ "$parent" = "$p" ] && break
    p="$parent"
  done
  printf '%s' "$p"
}

ssot_field() { # ssot_field <ssot-file> <agent-id> <field> -> value or empty
  node -e '
    const fs=require("fs");
    try {
      const cfg=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
      const e=(cfg.identity&&cfg.identity.agent_apps||{})[process.argv[2]];
      if (process.argv[3]==="__repo") { process.stdout.write(String(cfg.repo||"")); }
      else if (e) { const v=e[process.argv[3]]; process.stdout.write(v==null?"":String(v)); }
    } catch(_) { process.stdout.write(""); }
  ' -- "$1" "$2" "$3" 2>/dev/null
}

ssot_installation() { # ssot_installation <ssot-file> <agent-id> <repo-slug> -> id or empty
  node -e '
    const fs=require("fs");
    try {
      const cfg=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));
      const e=(cfg.identity&&cfg.identity.agent_apps||{})[process.argv[2]];
      const v=e&&e.installations&&e.installations[process.argv[3]];
      process.stdout.write(v==null?"":String(v));
    } catch(_) { process.stdout.write(""); }
  ' -- "$1" "$2" "$3" 2>/dev/null
}

pool_dir() { printf '%s/.pool' "$ENV_ROOT"; }

acquire_pool() { # flock slot 1..2 on fd 9; 0 acquired / 1 full
  local pool slot
  pool="$(pool_dir)"
  mkdir -p -- "$pool" || return 1
  for slot in 1 2; do
    eval "exec 9>\"$pool/slot-$slot.lock\""
    SLOT_FD_OPEN=1
    if flock -n 9; then POOL_SLOT=$slot; return 0; fi
    exec 9>&-
    SLOT_FD_OPEN=0
  done
  return 1
}

release_pool() {
  if [ "$SLOT_FD_OPEN" = "1" ]; then exec 9>&- 2>/dev/null; SLOT_FD_OPEN=0; fi
}

pool_peek() { # dry-run: report free slots WITHOUT creating lock files
  local pool slot free=0 held=0
  pool="$(pool_dir)"
  [ -d "$pool" ] || { printf '2 free (pool uninitialised)'; return 0; }
  for slot in 1 2; do
    local f="$pool/slot-$slot.lock"
    [ -e "$f" ] || { free=$((free+1)); continue; }
    if ( exec 9<>"$f"; flock -n 9 ) 2>/dev/null; then free=$((free+1)); else held=$((held+1)); fi
  done
  printf '%s free, %s held (max_parallel=%s)' "$free" "$held" "$MAX_PARALLEL"
  [ "${2:-}" = "free" ] && printf '%s' "$free"
}

remove_worktree_of() { # remove_worktree_of <source> <worktree> — best effort + prune
  local src="$1" wt="$2"
  if [ -n "$src" ] && [ -d "$src" ] && [ -e "$wt" ]; then
    git -C "$src" worktree remove --force -- "$wt" >/dev/null 2>&1 \
      || err "WARN: git worktree remove failed for $wt (dir will be rm -rf'd; run 'git -C $src worktree prune' later)"
  fi
  if [ -n "$src" ] && [ -d "$src" ]; then
    git -C "$src" worktree prune >/dev/null 2>&1 || true
  fi
}

# ---------------------------------------------------------------- run ------
cmd_run() {
  local agent="" task="" source_flag="" base="HEAD" no_token=0
  local -a cmd=()
  while [ $# -gt 0 ]; do
    case "$1" in
      --) shift; cmd=("$@"); break ;;
      --dry-run) DRY_RUN=1; shift ;;
      --no-token) no_token=1; shift ;;
      --source) [ $# -ge 2 ] || die 2 "--source needs a DIR argument"; source_flag="$2"; shift 2 ;;
      --source=*) source_flag="${1#--source=}"; shift ;;
      --base) [ $# -ge 2 ] || die 2 "--base needs a REF argument"; base="$2"; shift 2 ;;
      --base=*) base="${1#--base=}"; shift ;;
      -h|--help) usage; exit 0 ;;
      --*) die 2 "unknown run option '$1' (see usage; child args go after --)" ;;
      *)
        if [ -z "$agent" ]; then agent="$1";
        elif [ -z "$task" ]; then task="$1";
        else die 2 "unexpected argument '$1' (child command must follow --)"; fi
        shift ;;
    esac
  done
  [ -n "$agent" ] || { usage >&2; die 2 "run requires <agent-id> <task-id> -- <cmd...>"; }
  [ -n "$task" ] || { usage >&2; die 2 "run requires <task-id> (second argument)"; }
  [ "${#cmd[@]}" -gt 0 ] || { usage >&2; die 2 "run requires a child command after --"; }
  validate_id agent "$agent"
  validate_id task "$task"
  case "$MIN_FREE_MB" in ''|*[!0-9]*) die 2 "AUTOAI_AGENT_ENV_MIN_FREE_MB must be a non-negative integer (MiB), got '$MIN_FREE_MB'" ;; esac
  if [ -n "$TIMEOUT_S" ]; then
    case "$TIMEOUT_S" in *[!0-9]*|'') die 2 "AUTOAI_AGENT_ENV_TIMEOUT_S must be a positive integer (seconds), got '$TIMEOUT_S'" ;; esac
    [ "$TIMEOUT_S" -gt 0 ] || die 2 "AUTOAI_AGENT_ENV_TIMEOUT_S must be > 0"
    command -v timeout >/dev/null 2>&1 || die 2 "AUTOAI_AGENT_ENV_TIMEOUT_S set but 'timeout' (coreutils) not found"
  fi
  command -v flock >/dev/null 2>&1 || die 1 "flock (util-linux) not found — required for the pool semaphore"

  local source=""
  # NOTE: separate assignment (not `local x=$(...)`) so resolve_source's die
  # exit code is NOT masked by the `local` builtin.
  source="$(resolve_source "$source_flag")" || exit $?
  ENV_ROOT="$(canon "$ENV_ROOT_RAW")"
  if is_inside "$ENV_ROOT" "$source"; then
    die 2 "env root '$ENV_ROOT' is inside the source repo '$source' — refusing (set AUTOAI_AGENT_ENV_ROOT outside the checkout)"
  fi
  local base_sha
  base_sha="$(git -C "$source" rev-parse --verify "${base}^{commit}" 2>/dev/null)" \
    || die 6 "base ref '$base' does not resolve to a commit in $source (worktree is created from a committed ref only)"
  if [ -n "$(git -C "$source" status --porcelain 2>/dev/null)" ]; then
    err "WARN: source checkout has uncommitted/untracked changes — they are NOT included; worktree is created from committed $base_sha"
  fi

  local branch="agent/$agent/$task"
  local envdir="$ENV_ROOT/${agent}--${task}"
  local wt="$envdir/worktree" logfile="$envdir/logs/cmd.log"

  # Pre-flight registration (read-only, before anything is created).
  local ssot="$source/.agile_system/github-project.json" repo_slug="" inst_id="" token_mode="none (--no-token)"
  if [ "$no_token" = "0" ]; then
    if [ ! -f "$ssot" ]; then
      die 2 "instance config '$ssot' not found — cannot verify agent registration; use --no-token for mock/local runs"
    fi
    local status; status="$(ssot_field "$ssot" "$agent" status)"
    if [ "$status" != "verified" ]; then
      die 2 "agent '$agent' not registered in SSOT (status='${status:-missing}') — see: node scripts/github-apps-status.js (or run with --no-token)"
    fi
    repo_slug="$(ssot_field "$ssot" "$agent" __repo)"
    [ -n "$repo_slug" ] || die 2 "SSOT has no .repo slug — cannot scope the minted token (fix $ssot)"
    inst_id="$(ssot_installation "$ssot" "$agent" "$repo_slug")"
    [ -n "$inst_id" ] || die 2 "agent '$agent' has no installation for repo '$repo_slug' in SSOT — see: node scripts/github-apps-status.js (or run with --no-token)"
    token_mode="mint 1h token for $agent only (installation $inst_id for $repo_slug, via github-app-token.js --live --installation-id)"
  fi

  if [ -e "$envdir" ]; then
    die 4 "env dir already exists: $envdir (cleanup it first: agent-env.sh cleanup $agent $task)"
  fi
  if git -C "$source" rev-parse --verify "refs/heads/$branch" >/dev/null 2>&1; then
    die 4 "branch '$branch' already exists in $source (previous attempt not cleaned — delete the branch or pick a new task-id)"
  fi

  local df_path free_mb=""
  df_path="$(nearest_existing "$ENV_ROOT")"
  free_mb="$(free_mb_on "$df_path")"
  [ -n "$free_mb" ] || die 1 "could not determine free disk space on filesystem of $df_path (df)"

  if [ "$DRY_RUN" = "1" ]; then
    local gate="PASS"
    [ "$free_mb" -lt "$MIN_FREE_MB" ] && gate="WOULD-REFUSE (exit 5 in a real run)"
    printf '[agent-env] DRY-RUN plan (no side effects)\n'
    printf '  agent-id/task-id : %s / %s\n' "$agent" "$task"
    printf '  source repo      : %s\n' "$source"
    printf '  base ref/sha     : %s / %s\n' "$base" "$base_sha"
    printf '  branch           : %s\n' "$branch"
    printf '  env root/dir     : %s / %s\n' "$ENV_ROOT" "$envdir"
    printf '  dirs             : home/ xdg-config/ xdg-cache/ xdg-data/ worktree/ logs/ env.sh(600)\n'
    printf '  disk gate        : free %s MiB on %s, required >= %s MiB -> %s\n' "$free_mb" "$df_path" "$MIN_FREE_MB" "$gate"
    printf '  pool             : max_parallel=%s, %s\n' "$MAX_PARALLEL" "$(pool_peek)"
    printf '  token            : %s\n' "$token_mode"
    [ -n "$TIMEOUT_S" ] && printf '  timeout          : %ss (coreutils timeout, exit 124 propagated)\n' "$TIMEOUT_S"
    printf '  child cwd        : %s\n' "$wt"
    printf '  child env        : HOME/XDG_CONFIG_HOME/XDG_CACHE_HOME/XDG_DATA_HOME/AUTOAI_AGENT_ID/AUTOAI_AGENT_ROLE/AUTOAI_TASK_ID/AUTOAI_BRANCH/AUTOAI_BASE_SHA/WORKTREE/GIT_AUTHOR_*/GIT_COMMITTER_* (+GH_TOKEN if minted); parent AUTOAI_APP_KEY_*, *_TOKEN, GH_TOKEN scrubbed (env -i)\n'
    printf '  child command    :'
    printf ' %q' "${cmd[@]}"
    printf '\n'
    exit 0
  fi

  if [ "$free_mb" -lt "$MIN_FREE_MB" ]; then
    die 5 "disk gate: free space ${free_mb} MiB on ${df_path} is below required ${MIN_FREE_MB} MiB — free space, or lower AUTOAI_AGENT_ENV_MIN_FREE_MB (refusing to create env)"
  fi

  POOL_SLOT=""
  if ! acquire_pool; then
    die 3 "pool full (max_parallel=$MAX_PARALLEL) — queue = caller retries later (env root: $ENV_ROOT)"
  fi
  # cleanup of a partially-created env if anything below fails before spawn
  local mint_err=""
  partial_cleanup() {
    release_pool
    [ -n "${mint_err:-}" ] && rm -f -- "$mint_err" 2>/dev/null
    if [ -e "$wt/.git" ] || [ -e "$wt" ]; then remove_worktree_of "$source" "$wt"; fi
    rm -rf -- "$envdir" 2>/dev/null || true
  }

  mkdir -p -- "$envdir/home/.config/gh" "$envdir/xdg-config/gh" "$envdir/xdg-cache" "$envdir/xdg-data" "$envdir/logs" \
    || { partial_cleanup; die 1 "failed to create env dirs under $envdir"; }

  if ! git -C "$source" worktree add -b "$branch" -- "$wt" "$base_sha" >/dev/null 2>&1; then
    local werr; werr="$(git -C "$source" worktree add -b "$branch" -- "$wt" "$base_sha" 2>&1 >/dev/null | head -5)"
    partial_cleanup
    die 6 "git worktree add failed for branch '$branch' at $base_sha: $werr"
  fi

  # Per-agent HOME identity (git/gh config only — no credentials).
  local git_email="${AUTOAI_AGENT_GIT_EMAIL:-${agent}@autoai.invalid}"
  printf '[user]\n\tname = %s (AutoAi)\n\temail = %s\n' "$agent" "$git_email" > "$envdir/home/.gitconfig"
  printf 'github.com:\n  git_protocol: https\n  user: %s\n' "$agent" > "$envdir/home/.config/gh/hosts.yml"
  printf 'github.com:\n  git_protocol: https\n  user: %s\n' "$agent" > "$envdir/xdg-config/gh/hosts.yml"

  {
    printf '# agent-env: %s task %s — non-secret vars only (token VALUES never written here)\n' "$agent" "$task"
    printf 'export HOME=%q\n' "$envdir/home"
    printf 'export XDG_CONFIG_HOME=%q\n' "$envdir/xdg-config"
    printf 'export XDG_CACHE_HOME=%q\n' "$envdir/xdg-cache"
    printf 'export XDG_DATA_HOME=%q\n' "$envdir/xdg-data"
    printf 'export WORKTREE=%q\n' "$wt"
    printf 'export AUTOAI_AGENT_ID=%q\n' "$agent"
    printf 'export AUTOAI_AGENT_ROLE=%q\n' "$agent"
    printf 'export AUTOAI_TASK_ID=%q\n' "$task"
    printf 'export AUTOAI_BRANCH=%q\n' "$branch"
    printf 'export AUTOAI_BASE_SHA=%q\n' "$base_sha"
    if [ "$no_token" = "0" ]; then
      printf '# env names present in child: GH_TOKEN (minted 1h, %s) — value held only in the child process env\n' "$agent"
    else
      printf '# env names present in child: (no GH_TOKEN — --no-token)\n'
    fi
  } > "$envdir/env.sh"
  chmod 600 "$envdir/env.sh"

  # Mint LAST (freshest 1h token), parent-side only.
  local minted_token=""
  if [ "$no_token" = "0" ]; then
    local here helper=""
    here="$(cd -- "$(dirname -- "$0")" && pwd)"
    if [ -f "$here/github-app-token.js" ]; then helper="$here/github-app-token.js";
    elif [ -f "$source/scripts/github-app-token.js" ]; then helper="$source/scripts/github-app-token.js";
    else partial_cleanup; die 2 "github-app-token.js helper not found (looked in $here and $source/scripts) — cannot mint"; fi
    # Mint stderr goes to an env-root-local temp file (mode 700 dir, 600
    # file) — NEVER a bare system temp path: on Termux/Android that path is
    # unwritable (the Cycle-2 launcher-smoke failure, fixed Cycle 3). The
    # token itself is captured only in-process; this file holds helper
    # stderr (errors/diagnostics) only and is removed on both paths below
    # (and by partial_cleanup on any earlier failure).
    local mint_rc=0
    mkdir -p -- "$ENV_ROOT/.tmp" && chmod 700 "$ENV_ROOT/.tmp" \
      || { partial_cleanup; die 1 "cannot create mint temp dir $ENV_ROOT/.tmp"; }
    mint_err="$(mktemp "$ENV_ROOT/.tmp/agent-env-mint.XXXXXX.err")" \
      || { partial_cleanup; die 1 "mktemp failed under $ENV_ROOT/.tmp"; }
    chmod 600 "$mint_err" 2>/dev/null || true
    # NOTE: --installation-id, NOT --repo (see header): the helper's --repo
    # path GETs /repos/<slug> with the bare App JWT first, which GitHub
    # 401s (probe-verified Cycle 3). Installation id comes from the SSOT.
    minted_token="$(node "$helper" --live --agent "$agent" --config "$ssot" --installation-id "$inst_id" 2>"$mint_err")" || mint_rc=$?
    if [ "$mint_rc" != "0" ] || [ -z "$minted_token" ]; then
      err "mint failed for agent '$agent' (helper exit $mint_rc):"
      sed 's/^/[agent-env]   /' "$mint_err" >&2 2>/dev/null || true
      rm -f -- "$mint_err"; mint_err=""
      partial_cleanup
      die 2 "token mint refused/failed for '$agent' — agent NOT spawned, partial env removed (re-run after fixing mint; see helper stderr above)"
    fi
    rm -f -- "$mint_err"; mint_err=""
  fi

  local -a env_args=(
    "PATH=${PATH:-/usr/bin:/bin}"
    "HOME=$envdir/home"
    "XDG_CONFIG_HOME=$envdir/xdg-config"
    "XDG_CACHE_HOME=$envdir/xdg-cache"
    "XDG_DATA_HOME=$envdir/xdg-data"
    "WORKTREE=$wt"
    "AUTOAI_AGENT_ID=$agent"
    "AUTOAI_AGENT_ROLE=$agent"
    "AUTOAI_TASK_ID=$task"
    "AUTOAI_BRANCH=$branch"
    "AUTOAI_BASE_SHA=$base_sha"
    "GIT_AUTHOR_NAME=$agent (AutoAi)"
    "GIT_COMMITTER_NAME=$agent (AutoAi)"
    "GIT_AUTHOR_EMAIL=$git_email"
    "GIT_COMMITTER_EMAIL=$git_email"
  )
  local passthrough
  for passthrough in TERM LANG LC_ALL TZ; do
    if [ -n "${!passthrough:-}" ]; then env_args+=("$passthrough=${!passthrough}"); fi
  done
  if [ "$no_token" = "0" ]; then env_args+=("GH_TOKEN=$minted_token"); fi

  local -a timeout_prefix=()
  if [ -n "$TIMEOUT_S" ]; then timeout_prefix=(timeout -k 10s "${TIMEOUT_S}s"); fi

  err "run agent=$agent task=$task branch=$branch slot=$POOL_SLOT base=$base_sha token=$([ "$no_token" = "0" ] && echo minted || echo none) env=$envdir"
  # shellcheck disable=SC2068
  ( cd "$wt" && env -i "${env_args[@]}" ${timeout_prefix[@]+"${timeout_prefix[@]}"} "${cmd[@]}" 9>&- ) 2>&1 | tee "$logfile"
  local rc=${PIPESTATUS[0]}
  unset minted_token
  release_pool
  err "done agent=$agent task=$task exit=$rc log=$logfile (env retained; cleanup: agent-env.sh cleanup $agent $task)"
  exit "$rc"
}

# -------------------------------------------------------------- cleanup ----
cleanup_one() { # cleanup_one <source-or-empty> <envdir> <branch-label>
  local src="$1" dir="$2" branch_label="$3"
  if [ -e "$dir/worktree" ]; then remove_worktree_of "$src" "$dir/worktree"; fi
  rm -rf -- "$dir"
  err "removed env dir $dir (branch '$branch_label' retained in source repo for the merge orchestrator; delete manually if unwanted)"
}

cmd_cleanup() {
  local agent="" task="" source_flag="" mode="one"
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) DRY_RUN=1; shift ;;
      --all) mode="all"; shift ;;
      --all-stale) mode="stale"; shift ;;
      --source) [ $# -ge 2 ] || die 2 "--source needs a DIR argument"; source_flag="$2"; shift 2 ;;
      --source=*) source_flag="${1#--source=}"; shift ;;
      -h|--help) usage; exit 0 ;;
      --*) die 2 "unknown cleanup option '$1' (see usage)" ;;
      *)
        if [ -z "$agent" ]; then agent="$1";
        elif [ -z "$task" ]; then task="$1";
        else die 2 "unexpected argument '$1'"; fi
        shift ;;
    esac
  done
  ENV_ROOT="$(canon "$ENV_ROOT_RAW")"
  # Source is best-effort here (needed only for git worktree remove).
  local source=""
  if source="$(resolve_source "$source_flag" 2>/dev/null)"; then
    if is_inside "$ENV_ROOT" "$source"; then
      die 2 "env root '$ENV_ROOT' is inside the source repo '$source' — refusing (cleanup would rm inside a checkout)"
    fi
  else
    source=""
    err "WARN: could not resolve a source repo for worktree removal (env dirs will still be deleted; run 'git worktree prune' in the source repo)"
  fi

  if [ "$mode" = "one" ]; then
    [ -n "$agent" ] && [ -n "$task" ] || { usage >&2; die 2 "cleanup requires <agent-id> <task-id> (or --all / --all-stale)"; }
    validate_id agent "$agent"; validate_id task "$task"
    local envdir="$ENV_ROOT/${agent}--${task}"
    if [ "$DRY_RUN" = "1" ]; then
      printf '[agent-env] DRY-RUN cleanup plan: would remove env dir %s (worktree via git worktree remove --force; branch agent/%s/%s retained)\n' "$envdir" "$agent" "$task"
      [ -e "$envdir" ] || printf '[agent-env] DRY-RUN: env dir does not exist (real run: nothing-to-clean, exit 0)\n'
      exit 0
    fi
    if [ ! -e "$envdir" ]; then
      err "nothing to clean: $envdir does not exist (idempotent, exit 0)"
      exit 0
    fi
    cleanup_one "$source" "$envdir" "agent/$agent/$task"
    exit 0
  fi

  # --all / --all-stale
  case "$STALE_DAYS" in ''|*[!0-9]*) die 2 "AUTOAI_AGENT_ENV_STALE_DAYS must be a non-negative integer, got '$STALE_DAYS'" ;; esac
  local pool; pool="$(pool_dir)"
  if [ -d "$pool" ]; then
    local slot f
    for slot in 1 2; do
      f="$pool/slot-$slot.lock"
      [ -e "$f" ] || continue
      if ! ( exec 9<>"$f"; flock -n 9 ) 2>/dev/null; then
        die 3 "cleanup --$([ "$mode" = all ] && echo all || echo all-stale): pool slot $slot is held by a live run — refusing to delete envs under a running agent (exit 3)"
      fi
    done
  fi
  local now cutoff=0
  now="$(date +%s)"
  [ "$mode" = "stale" ] && cutoff=$(( now - STALE_DAYS * 86400 ))
  local removed=0 d mtime
  if [ -d "$ENV_ROOT" ]; then
    for d in "$ENV_ROOT"/*--*; do
      [ -d "$d" ] || continue
      is_inside "$d" "$ENV_ROOT" || { err "WARN: skipping suspicious path $d (outside env root)"; continue; }
      if [ "$mode" = "stale" ]; then
        mtime="$(stat -c %Y -- "$d" 2>/dev/null || echo 0)"
        [ "$mtime" -lt "$cutoff" ] || continue
      fi
      if [ "$DRY_RUN" = "1" ]; then
        printf '[agent-env] DRY-RUN cleanup plan: would remove %s\n' "$d"
        removed=$((removed+1)); continue
      fi
      local label="${d##*/}"
      cleanup_one "$source" "$d" "agent/${label%%--*}/${label#*--}"
      removed=$((removed+1))
    done
  fi
  err "cleanup --$([ "$mode" = all ] && echo all || echo all-stale): $removed env dir(s) removed (stale threshold: ${STALE_DAYS}d)"
  exit 0
}

# ----------------------------------------------------------------- main ----
trap 'err "interrupted (signal) — child runs in the same process group and receives it too; slot released, env dir retained for cleanup"; release_pool; exit 130' INT TERM

SUB="${1:-}"
case "$SUB" in
  --dry-run) DRY_RUN=1; shift; SUB="${1:-}" ;;
esac
case "$SUB" in
  run) shift; cmd_run "$@" ;;
  cleanup) shift; cmd_cleanup "$@" ;;
  -h|--help|help) usage; exit 0 ;;
  "") usage >&2; exit 2 ;;
  *) err "unknown subcommand '$SUB' (expected: run | cleanup)"; usage >&2; exit 2 ;;
esac
