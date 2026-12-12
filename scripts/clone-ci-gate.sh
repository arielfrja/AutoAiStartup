#!/data/data/com.termux/files/usr/bin/bash
# clone-ci-gate.sh — Clone-CI standing gate (TASK-C7-24).
#
# Fresh-clone full-suite run: clones a ref (default origin/main) at depth 1
# into a temp dir, verifies the fresh clone carries NO runtime state
# (.agile_system/board.json et al. are gitignored/generated — absent in a
# fresh clone is EXPECTED, and a suite that needs them must use its fixture
# mode per TASK-C7-06), then runs EVERY suite under scripts/test/ in the
# clone (node for *.js, bash for *.sh) under a per-suite timeout, printing
# a per-suite PASS/FAIL line and a total. Exits non-zero if any suite
# fails/times out or a runtime-state absence assumption is violated.
#
# Usage: clone-ci-gate.sh [--ref <ref>] [--timeout <seconds>]
#                          [--keep] [--log-dir <dir>] [--help]
#   --ref <ref>      ref to clone: branch, origin/<branch>, or sha
#                    (default: origin/main). A missing branch ref is
#                    fetched into the source repo's remote-tracking refs
#                    first (git metadata only; working tree untouched).
#   --timeout <s>    per-suite timeout in seconds (default: 180).
#   --keep           leave the temp clone + logs in place and print paths.
#                    Without --keep the temp dir is removed on exit (trap),
#                    including on failure/interruption.
#   --log-dir <dir>  write per-suite logs here instead of the temp dir
#                    (logs then survive even without --keep; clone doesn't).
#
# Hermeticity / no-network contract:
#   - The clone is made from the local source checkout (the repo this
#     script lives in), so the gate itself needs no network once the ref
#     is present locally; the only tolerated network use is fetching a
#     missing --ref into the source repo, plus whatever a suite itself
#     (incorrectly) attempts.
#   - Suites inherit the caller's environment MINUS credential-shaped
#     variables (names matching *TOKEN*/*SECRET*/*PASSWORD*/*KEY*/GH_* /
#     *CREDENTIAL* are unset in the suite subshell), with TMPDIR confined
#     to the gate temp root and GIT_TERMINAL_PROMPT=0 so any surprise git
#     credential prompt fails fast instead of hanging. (A stricter
#     `env -i` allowlist was tried first and rejects itself: it breaks
#     Termux device binaries — under env -i, termux-notification's
#     termux-api broadcast handshake never returns, which hangs
#     ceremony-launch-test.sh §16 past any timeout. Device-runtime env
#     such as TERMUX_*/ANDROID_* must pass through.)
#   - The gate puts its own stubbin first in PATH with a no-op
#     `termux-notification` stub (device integration, not under test;
#     suites that stub it themselves prepend their own stub and win).
#     This also keeps test runs from posting real notifications.
#   - gh-dependent sections are expected to be stubbed by the suites
#     themselves (fixture modes, TASK-C7-06). A suite that cannot run
#     clone-clean FAILS here (non-zero exit, or the per-suite timeout ->
#     TIMEOUT) with its log tail printed — never a silent pass/skip.
#     Unknown suite file types are likewise FAIL, not skipped.
#   - Per-suite mode (fixture/live) is extracted from the suite's own
#     [mode] banner when printed (e.g. github-project-sync-test.js);
#     suites with no banner are hermetic-by-construction and reported as
#     mode=fixture-implicit. Pass "checks" counts are parsed from suite
#     output markers (CHECK PASS lines, then ✓ lines) and are diagnostic
#     only — the suite exit code is authoritative.
#
# Exit codes: 0 = all suites passed; 1 = a suite failed/timed out or a
# runtime-state assumption was violated; 2 = usage / clone / preflight
# error (nothing was gated).
set -u

REF="origin/main"
KEEP=0
TIMEOUT_S=180
LOG_DIR_ARG=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ref) [ $# -ge 2 ] || { echo "clone-ci-gate: --ref needs a value" >&2; exit 2; }; REF="$2"; shift 2 ;;
    --ref=*) REF="${1#--ref=}"; shift ;;
    --timeout) [ $# -ge 2 ] || { echo "clone-ci-gate: --timeout needs a value" >&2; exit 2; }; TIMEOUT_S="$2"; shift 2 ;;
    --timeout=*) TIMEOUT_S="${1#--timeout=}"; shift ;;
    --keep) KEEP=1; shift ;;
    --log-dir) [ $# -ge 2 ] || { echo "clone-ci-gate: --log-dir needs a value" >&2; exit 2; }; LOG_DIR_ARG="$2"; shift 2 ;;
    --log-dir=*) LOG_DIR_ARG="${1#--log-dir=}"; shift ;;
    --help|-h)
      awk 'NR==1 { next } /^set -u/ { exit } { sub(/^# ?/, ""); print }' "$0"
      exit 0 ;;
    *) echo "clone-ci-gate: unknown arg: $1 (try --help)" >&2; exit 2 ;;
  esac
done
case "$TIMEOUT_S" in
  ''|*[!0-9]*) echo "clone-ci-gate: --timeout must be a positive integer (got: $TIMEOUT_S)" >&2; exit 2 ;;
esac
[ "$TIMEOUT_S" -gt 0 ] || { echo "clone-ci-gate: --timeout must be > 0" >&2; exit 2; }

# --- preflight -------------------------------------------------------------
for tool in git node bash timeout; do
  command -v "$tool" >/dev/null 2>&1 || { echo "clone-ci-gate: required tool not found: $tool" >&2; exit 2; }
done

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)" || { echo "clone-ci-gate: cannot resolve script dir" >&2; exit 2; }
SRC_TOP="$(git -C "$SCRIPT_DIR/.." rev-parse --show-toplevel 2>/dev/null)" || SRC_TOP=""
if [ -z "$SRC_TOP" ]; then
  SRC_TOP="$(git -C "$PWD" rev-parse --show-toplevel 2>/dev/null)" || SRC_TOP=""
fi
[ -n "$SRC_TOP" ] && [ -d "$SRC_TOP/.git" -o -f "$SRC_TOP/.git" ] || {
  echo "clone-ci-gate: cannot resolve source repo (script must live in a git checkout)" >&2; exit 2; }

# --- temp root (clone + logs + suite tmp), cleaned by trap unless --keep --
TMPROOT=""
for base in "${TMPDIR:-}" "${PREFIX:-}/tmp" ""; do
  if [ -n "$base" ]; then
    TMPROOT="$(mktemp -d "$base/clone-ci-gate.XXXXXX" 2>/dev/null)" && break
  fi
done
[ -n "$TMPROOT" ] || TMPROOT="$(mktemp -d 2>/dev/null)" || { echo "clone-ci-gate: mktemp -d failed" >&2; exit 2; }
CLONE_DIR="$TMPROOT/clone"
if [ -n "$LOG_DIR_ARG" ]; then
  mkdir -p "$LOG_DIR_ARG" 2>/dev/null || { echo "clone-ci-gate: cannot create --log-dir $LOG_DIR_ARG" >&2; exit 2; }
  LOG_DIR="$(cd -- "$LOG_DIR_ARG" && pwd)"
else
  LOG_DIR="$TMPROOT/logs"
fi
mkdir -p "$LOG_DIR" "$TMPROOT/suite-tmp" || { echo "clone-ci-gate: cannot create temp dirs under $TMPROOT" >&2; exit 2; }

cleanup_tmp() {
  if [ "$KEEP" != "1" ]; then
    rm -rf "$TMPROOT" 2>/dev/null || true
  fi
}
trap cleanup_tmp EXIT INT TERM

GATE_START=$(date +%s)
echo "clone-ci-gate: ref=$REF timeout=${TIMEOUT_S}s keep=$KEEP"
echo "clone-ci-gate: source=$SRC_TOP"
echo "clone-ci-gate: clone=$CLONE_DIR"
echo "clone-ci-gate: log_dir=$LOG_DIR"

# --- resolve ref -> sha in the source repo (fetch missing ref if needed) ---
# A ref consisting solely of 7-40 hex chars is treated as a sha.
looks_like_sha() {
  case "$1" in
    ''|*[!0-9a-f]*) return 1 ;;
  esac
  [ "${#1}" -ge 7 ] && [ "${#1}" -le 40 ]
}
try_rev_parse() {
  git -C "$SRC_TOP" rev-parse --verify -q "$1^{commit}" 2>/dev/null
}
resolve_sha() {
  local cand sha
  sha="$(try_rev_parse "$REF")" && { printf '%s\n' "$sha"; return 0; }
  case "$REF" in
    origin/*) : ;;
    *) sha="$(try_rev_parse "origin/$REF")" && { printf '%s\n' "$sha"; return 0; } ;;
  esac
  sha="$(try_rev_parse "refs/remotes/origin/${REF#origin/}")" && { printf '%s\n' "$sha"; return 0; }
  sha="$(try_rev_parse "refs/heads/${REF#origin/}")" && { printf '%s\n' "$sha"; return 0; }
  for cand in "$REF" "origin/$REF" "refs/remotes/origin/${REF#origin/}" "refs/heads/${REF#origin/}"; do
    sha="$(try_rev_parse "$cand")" && { printf '%s\n' "$sha"; return 0; }
  done
  return 1
}

SHA="$(resolve_sha)" || SHA=""
if [ -z "$SHA" ]; then
  BRANCH=""
  if ! looks_like_sha "$REF"; then
    case "$REF" in origin/*) BRANCH="${REF#origin/}" ;; *) BRANCH="$REF" ;; esac
    echo "clone-ci-gate: ref $REF not present locally — fetching refs/heads/$BRANCH from origin into source repo (metadata only)..."
    timeout -k 10s 120s git -C "$SRC_TOP" fetch -q --depth 1 origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH" 2>/dev/null || true
    SHA="$(resolve_sha)" || SHA=""
  fi
fi
if [ -z "$SHA" ] && looks_like_sha "$REF"; then
  echo "clone-ci-gate: sha $REF not present locally — fetching it from origin (metadata only)..."
  timeout -k 10s 120s git -C "$SRC_TOP" fetch -q --depth 1 origin "$REF" 2>/dev/null || true
  SHA="$(resolve_sha)" || SHA=""
  [ -n "$SHA" ] || SHA="$(git -C "$SRC_TOP" rev-parse --verify -q FETCH_HEAD^{commit} 2>/dev/null)" || SHA=""
fi
[ -n "$SHA" ] || { echo "clone-ci-gate: FAIL cannot resolve ref '$REF' to a commit in source repo" >&2; exit 2; }
echo "clone-ci-gate: resolved sha=$SHA"

# --- fresh depth-1 clone of exactly that sha -------------------------------
git init -q "$CLONE_DIR" || { echo "clone-ci-gate: git init failed" >&2; exit 2; }
git -C "$CLONE_DIR" remote add origin "$SRC_TOP"
BRANCH=""
if ! looks_like_sha "$REF"; then
  case "$REF" in origin/*) BRANCH="${REF#origin/}" ;; *) BRANCH="$REF" ;; esac
fi
FETCHED=0
if [ -n "$BRANCH" ]; then
  git -C "$CLONE_DIR" fetch -q --depth 1 origin "+refs/heads/$BRANCH:refs/heads/$BRANCH" 2>/dev/null && FETCHED=1 || FETCHED=0
  if [ "$FETCHED" != "1" ]; then
    git -C "$CLONE_DIR" fetch -q --depth 1 origin "+refs/remotes/origin/$BRANCH:refs/heads/$BRANCH" 2>/dev/null && FETCHED=1 || FETCHED=0
  fi
fi
if [ "$FETCHED" != "1" ]; then
  git -C "$CLONE_DIR" fetch -q --depth 1 origin "$SHA" 2>/dev/null && FETCHED=1 || FETCHED=0
fi
[ "$FETCHED" = "1" ] || { echo "clone-ci-gate: FAIL clone fetch failed for sha $SHA" >&2; exit 2; }
git -C "$CLONE_DIR" checkout -q "$SHA" || { echo "clone-ci-gate: FAIL clone checkout of $SHA failed" >&2; exit 2; }
HEAD_SHA="$(git -C "$CLONE_DIR" rev-parse HEAD 2>/dev/null)"
[ "$HEAD_SHA" = "$SHA" ] || { echo "clone-ci-gate: FAIL clone HEAD $HEAD_SHA != resolved $SHA" >&2; exit 2; }
if [ -f "$CLONE_DIR/.git/shallow" ]; then
  echo "clone-ci-gate: clone ok sha=$SHA depth=1 (shallow)"
else
  echo "clone-ci-gate: clone ok sha=$SHA (NOTE: shallow marker absent)"
fi

# --- runtime-state absence assumptions -------------------------------------
# .agile_system/* is gitignored runtime state (the sole tracked exception is
# github-project.json, the instance SSOT config). A fresh clone must NOT
# carry board/telemetry/okrs/etc.; suites that read them must fall back to
# fixture mode (TASK-C7-06) — that fallback is what this gate proves.
RUNTIME_VIOLATIONS=0
for rel in \
  .agile_system/board.json \
  .agile_system/telemetry.json \
  .agile_system/okrs.json \
  .agile_system/prs-merged.json \
  .agile_system/ceremony_state.json \
  .agile_system/ceremony_run_marker.json \
  .agile_system/estimation_calibration.json \
  .agile_system/schedule.json \
  .agile_system/workflows.json
do
  if [ -e "$CLONE_DIR/$rel" ]; then
    echo "RUNTIME-STATE FAIL $rel present in fresh clone (expected absent — tracked runtime state?)"
    RUNTIME_VIOLATIONS=$((RUNTIME_VIOLATIONS+1))
  else
    echo "RUNTIME-STATE PASS $rel absent (expected)"
  fi
done
if [ -e "$CLONE_DIR/.agile_system/github-project.json" ]; then
  echo "RUNTIME-STATE NOTE .agile_system/github-project.json present (tracked SSOT exception, expected)"
else
  echo "RUNTIME-STATE NOTE .agile_system/github-project.json absent (tracked SSOT exception missing — suites must tolerate)"
fi
DIRTY="$(git -C "$CLONE_DIR" status --porcelain 2>/dev/null)"
if [ -n "$DIRTY" ]; then
  echo "RUNTIME-STATE FAIL clone working tree dirty at start:"; printf '%s\n' "$DIRTY"
  RUNTIME_VIOLATIONS=$((RUNTIME_VIOLATIONS+1))
else
  echo "RUNTIME-STATE PASS clone working tree clean at start"
fi

# --- suite discovery + execution -------------------------------------------
SUITE_DIR="$CLONE_DIR/scripts/test"
[ -d "$SUITE_DIR" ] || { echo "clone-ci-gate: FAIL no scripts/test/ in clone at $SHA" >&2; exit 2; }
SUITES="$(find "$SUITE_DIR" -maxdepth 1 -type f | LC_ALL=C sort)"
[ -n "$SUITES" ] || { echo "clone-ci-gate: FAIL scripts/test/ is empty in clone" >&2; exit 2; }

extract_mode() { # $1 = logfile
  local m
  m="$(grep -oiE '\[mode\][^:]*:[[:space:]]*(fixture|live|env)' "$1" 2>/dev/null | head -n 1 | grep -oiE '(fixture|live|env)[[:space:]]*$' | tr -d ' \r')"
  if [ -z "$m" ]; then
    m="$(grep -oiE 'mode=(fixture|live|env)' "$1" 2>/dev/null | head -n 1 | sed -E 's/.*=//' | tr -d ' \r')"
  fi
  if [ -z "$m" ]; then m="fixture-implicit"; fi
  printf '%s\n' "$m"
}
extract_checks() { # $1 = logfile -> diagnostic count or n/a
  local checkpass ticks summary
  checkpass="$(grep -c 'CHECK PASS' "$1" 2>/dev/null || true)"
  ticks="$(grep -c '✓' "$1" 2>/dev/null || true)"
  case "$checkpass" in ''|*[!0-9]*) checkpass=0 ;; esac
  case "$ticks" in ''|*[!0-9]*) ticks=0 ;; esac
  if [ "$checkpass" -gt 0 ]; then printf '%s\n' "$checkpass"; return; fi
  if [ "$ticks" -gt 0 ]; then printf '%s\n' "$ticks"; return; fi
  summary="$(grep -oiE '(pass|passed|checks?)[:= ]+[0-9]+' "$1" 2>/dev/null | tail -n 1 | grep -oE '[0-9]+$')"
  if [ -n "$summary" ]; then printf '%s\n' "$summary"; return; fi
  printf '%s\n' "n/a"
}

# Gate stubbin (first in PATH for suites): no-op termux-notification.
# Device integration is not under test; a real call posts a notification
# and can block indefinitely in a scrubbed env (termux-api handshake —
# see header). Suites that stub termux-notification themselves prepend
# their own stubbin, which therefore wins over this one.
STUBBIN="$TMPROOT/stubbin"
mkdir -p "$STUBBIN" || { echo "clone-ci-gate: cannot create stubbin" >&2; exit 2; }
printf '%s\n' '#!/bin/sh' '# clone-ci-gate stub: device notification is not under test' 'exit 0' > "$STUBBIN/termux-notification"
chmod +x "$STUBBIN/termux-notification"

TOTAL=0; PASSED=0; FAILED=0
FAILED_NAMES=""

# NOTE: the loop below is intentionally NOT in a pipeline subshell, so the
# counters survive (process substitution keeps it in the current shell).
while IFS= read -r suite_path; do
  [ -n "$suite_path" ] || continue
  name="$(basename "$suite_path")"
  TOTAL=$((TOTAL+1))
  log="$LOG_DIR/$name.log"
  case "$name" in
    *.js) runner="node" ;;
    *.sh) runner="bash" ;;
    *) runner="" ;;
  esac
  start_s="$(date +%s)"
  if [ -z "$runner" ]; then
    { echo "[clone-ci-gate] FINDING: unknown suite type (not .js/.sh) — cannot run clone-clean"; echo "suite=$name"; } >"$log" 2>&1
    rc=99
  else
    # Suite env: inherited minus credential-shaped vars (unset in this
    # subshell only), TMPDIR confined to the gate temp root, gate stubbin
    # first in PATH. No GH_TOKEN/*_TOKEN/*_KEY/*SECRET* values leak in;
    # suites stub gh themselves. Device-runtime env (TERMUX_*/ANDROID_*,
    # used by Termux binaries the suites legitimately spawn) passes
    # through — an env -i allowlist breaks those binaries (see header).
    # cwd = clone root (suites resolve their own repo root from
    # __dirname/$0, and relative fixtures expect this).
    ( cd "$CLONE_DIR"
      for _v in $(compgen -e); do
        case "$_v" in
          *TOKEN*|*SECRET*|*PASSWORD*|*KEY*|GH_*|*CREDENTIAL*) unset "$_v" ;;
        esac
      done
      export TMPDIR="$TMPROOT/suite-tmp" GIT_TERMINAL_PROMPT=0 \
             AUTOAI_CLONE_CI_GATE=1 PATH="$STUBBIN:$PATH"
      exec timeout -k 10s "${TIMEOUT_S}s" "$runner" "scripts/test/$name"
    ) >"$log" 2>&1
    rc=$?
  fi
  end_s="$(date +%s)"
  dur=$((end_s - start_s))
  mode="$(extract_mode "$log")"
  checks="$(extract_checks "$log")"
  if [ "$rc" = "0" ]; then
    PASSED=$((PASSED+1))
    echo "PASS $name mode=$mode checks=$checks duration=${dur}s"
  elif [ "$rc" = "124" ]; then
    FAILED=$((FAILED+1)); FAILED_NAMES="$FAILED_NAMES $name(TIMEOUT)"
    echo "FAIL $name mode=$mode checks=$checks duration=${dur}s reason=TIMEOUT after ${TIMEOUT_S}s (see log tail below)"
    tail -n 15 "$log" 2>/dev/null | sed 's/^/    | /'
  else
    FAILED=$((FAILED+1)); FAILED_NAMES="$FAILED_NAMES $name(rc=$rc)"
    echo "FAIL $name mode=$mode checks=$checks duration=${dur}s reason=exit:$rc (see log tail below)"
    tail -n 15 "$log" 2>/dev/null | sed 's/^/    | /'
  fi
done <<EOF_SUITES
$SUITES
EOF_SUITES

GATE_END="$(date +%s)"
TOTAL_DUR=$((GATE_END - GATE_START))
echo "clone-ci-gate: summary sha=$SHA suites_passed=$PASSED suites_total=$TOTAL failures=$FAILED runtime_violations=$RUNTIME_VIOLATIONS duration=${TOTAL_DUR}s"
if [ -n "$FAILED_NAMES" ]; then
  echo "clone-ci-gate: failed_suites:$FAILED_NAMES"
fi

if [ "$KEEP" = "1" ]; then
  echo "clone-ci-gate: KEEP clone=$CLONE_DIR log_dir=$LOG_DIR"
else
  echo "clone-ci-gate: temp clone/logs under $TMPROOT will be removed on exit (use --keep to retain)"
fi

if [ "$FAILED" -gt 0 ] || [ "$RUNTIME_VIOLATIONS" -gt 0 ]; then
  echo "clone-ci-gate: verdict=FAIL"
  exit 1
fi
echo "clone-ci-gate: verdict=PASS"
exit 0
