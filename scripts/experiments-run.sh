#!/usr/bin/env bash
# experiments-run.sh — canonical experiments runner (TASK-C7-12, P0-03 remaining).
#
# Routes a prototype script through scripts/lib/sandbox_exec.sh (the P0-03
# sandbox) instead of running it unconfined. sandbox_exec.sh's interface is
# `<script_path> [timeout_sec]` with NO argv forwarding and NO env scrubbing,
# so this runner is a thin adapter around it (its <script> [timeout]
# interface is unchanged; TASK-C7-27 fixed only its container-path mapping):
#   * it generates a small wrapper script in the work dir that execs the real
#     prototype with the caller's argv (extension dispatch mirrors
#     sandbox_exec.sh's fallback: .py -> python3, .sh -> bash, .js -> node,
#     other executable -> direct exec);
#   * it invokes sandbox_exec.sh under `env -i` with an allowlist env
#     (PATH, HOME=<workdir>/home, TMPDIR=<workdir>/tmp, plus PREFIX/LANG/
#     LC_ALL/TZ/TERM when set in the caller, plus any --pass-env names) so
#     parent secrets (AUTOAI_APP_KEY_*, GH_TOKEN/GITHUB_TOKEN, *_TOKEN, ...)
#     are absent from the prototype process by construction;
#   * it runs with cwd = the work dir, so relative-path writes land there
#     (see confinement honesty below) and prototype stdout/stderr pass
#     through untouched (sandbox notices go to stderr only);
#   * prototype exit codes propagate verbatim (124 = timeout).
#
# USAGE
#   experiments-run.sh [--timeout SEC] [--workdir DIR] [--pass-env NAME ...]
#                      [--rm-workdir] <script> [-- <args...>]
#
# OPTIONS
#   --timeout SEC    per-run timeout handed to sandbox_exec.sh (positive int;
#                    default: $EXPERIMENTS_RUN_TIMEOUT or 30). Timeout exits 124.
#   --workdir DIR    scratch/work dir (created if absent; HOME and TMPDIR for
#                    the prototype live under it). Default: a fresh mktemp dir
#                    under "${TMPDIR:-$PREFIX/tmp}", KEPT after the run and
#                    printed on stderr (caller cleans up).
#   --pass-env NAME  also pass NAME from the caller env into the scrubbed
#                    child env (repeatable). Never pass secrets this way
#                    unless the prototype genuinely needs them.
#   --rm-workdir     remove the work dir after the run (only honoured for
#                    runner-created mktemp dirs, never for an explicit
#                    --workdir).
#   --               separates prototype argv (everything after it is passed
#                    to the prototype, never parsed by this runner).
#
# FALLBACK / CONFINEMENT HONESTY (mirrors sandbox_exec.sh, P0-03 spec rule 5)
#   * Container mode (docker/podman/nerdctl daemon reachable): sandbox_exec
#     runs with --network none, memory/cpu limits, read-only rootfs.
#   * Fallback mode (no reachable container runtime — e.g. Termux/Android):
#     sandbox_exec warns on stderr and runs a timeout-bounded subprocess.
#     Network is then NOT blocked (no root to block it with); the timeout
#     still bounds any network attempt (no silent hang). cwd/HOME/TMPDIR
#     confinement is cooperative only (same UID): a prototype writing to an
#     absolute path outside the work dir can still do so in fallback mode.
#     Treat fallback confinement as accident-prevention, not a security
#     boundary (same Tier-0 honesty as scripts/agent-env.sh).
#   * Container-mode path translation (TASK-C7-27): sandbox_exec.sh maps a
#     host script path under the mounted repo root to its /repo/... container
#     path and REFUSES (exit 2) scripts outside the mount. This runner's
#     generated wrapper lives in the work dir, so with the default mktemp
#     work dir (outside the repo) container mode refuses at the wrapper —
#     pass a --workdir under the repo root for container mode, or rely on
#     the fallback path (operative on hosts without a daemon).
#   * If scripts/lib/sandbox_exec.sh is missing entirely, this runner REFUSES
#     (exit 2) rather than exec'ing the prototype unconfined.
#
# EXIT CODES
#   2  runner usage errors (missing script, bad timeout, bad --pass-env name,
#      sandbox_exec.sh not found, non-executable unknown-type script)
#   *  otherwise the prototype's own exit code, propagated verbatim
#      (124 on timeout).
set -uo pipefail

RUNNER_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
SANDBOX_EXEC="$RUNNER_DIR/lib/sandbox_exec.sh"

TIMEOUT_SEC="${EXPERIMENTS_RUN_TIMEOUT:-30}"
WORKDIR=""
WORKDIR_EXPLICIT=0
RM_WORKDIR=0
PASS_ENV=()
SCRIPT_PATH=""
PROTO_ARGS=()

die2() { echo "experiments-run: ERROR: $*" >&2; exit 2; }

# ------------------------------------------------------------------ parse --
while [ $# -gt 0 ]; do
  case "$1" in
    --timeout)
      [ $# -ge 2 ] || die2 "--timeout needs a value"
      TIMEOUT_SEC="$2"; shift 2 ;;
    --timeout=*) TIMEOUT_SEC="${1#--timeout=}"; shift ;;
    --workdir)
      [ $# -ge 2 ] || die2 "--workdir needs a value"
      WORKDIR="$2"; WORKDIR_EXPLICIT=1; shift 2 ;;
    --workdir=*) WORKDIR="${1#--workdir=}"; WORKDIR_EXPLICIT=1; shift ;;
    --pass-env)
      [ $# -ge 2 ] || die2 "--pass-env needs a variable name"
      PASS_ENV+=("$2"); shift 2 ;;
    --pass-env=*) PASS_ENV+=("${1#--pass-env=}"); shift ;;
    --rm-workdir) RM_WORKDIR=1; shift ;;
    --) shift; PROTO_ARGS=("$@"); break ;;
    -h|--help)
      awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "$0"; exit 0 ;;
    -*)
      if [ -z "$SCRIPT_PATH" ]; then die2 "unknown option: $1 (usage: experiments-run.sh [--timeout SEC] [--workdir DIR] [--pass-env NAME] [--rm-workdir] <script> [-- <args...>])"; fi
      PROTO_ARGS+=("$1"); shift ;;
    *)
      if [ -z "$SCRIPT_PATH" ]; then SCRIPT_PATH="$1"; shift;
      else PROTO_ARGS+=("$1"); shift; fi ;;
  esac
done

[ -n "$SCRIPT_PATH" ] || die2 "usage: experiments-run.sh [--timeout SEC] [--workdir DIR] [--pass-env NAME ...] [--rm-workdir] <script> [-- <args...>]"
case "$TIMEOUT_SEC" in
  ''|*[!0-9]*) die2 "invalid timeout: '$TIMEOUT_SEC'" ;;
esac
[ "$TIMEOUT_SEC" -ge 1 ] 2>/dev/null || die2 "timeout must be >= 1"
[ -f "$SCRIPT_PATH" ] || die2 "script not found: $SCRIPT_PATH"
[ -f "$SANDBOX_EXEC" ] || die2 "sandbox_exec.sh not found at $SANDBOX_EXEC — refusing to run prototype unconfined"
for _v in ${PASS_ENV[@]+"${PASS_ENV[@]}"}; do
  case "$_v" in
    ''|*[!A-Za-z0-9_]*|[0-9]*) die2 "invalid --pass-env name: '$_v'" ;;
  esac
done

SCRIPT_ABS="$(readlink -f "$SCRIPT_PATH" 2>/dev/null)" || SCRIPT_ABS=""
if [ -z "$SCRIPT_ABS" ]; then
  SCRIPT_DIR_ABS="$(cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)"
  SCRIPT_ABS="$SCRIPT_DIR_ABS/$(basename -- "$SCRIPT_PATH")"
fi

# ------------------------------------------------------------- interpreter --
# Mirror sandbox_exec.sh fallback dispatch, extended with .js -> node
# (estimation-simulation's simulate.js is invoked this way).
case "$SCRIPT_ABS" in
  *.py) INTERP=(python3) ;;
  *.sh) INTERP=(bash) ;;
  *.js) INTERP=(node) ;;
  *)    if [ -x "$SCRIPT_ABS" ]; then INTERP=();
        else die2 "cannot execute $SCRIPT_ABS (unknown type, not executable)"; fi ;;
esac

# ---------------------------------------------------------------- work dir --
TMP_PARENT="${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}"
if [ -z "$WORKDIR" ]; then
  WORKDIR="$(mktemp -d "$TMP_PARENT/experiments-run.XXXXXX")" || die2 "mktemp workdir failed under $TMP_PARENT"
else
  mkdir -p "$WORKDIR" || die2 "cannot create workdir: $WORKDIR"
  WORKDIR="$(cd -- "$WORKDIR" && pwd)"
fi
mkdir -p "$WORKDIR/home" "$WORKDIR/tmp" || die2 "cannot create workdir subdirs under $WORKDIR"

# ------------------------------------------------------------------ wrapper --
# sandbox_exec.sh takes only <script> [timeout] — no argv. The generated
# wrapper (inside the work dir) execs the real prototype with caller argv,
# %q-quoted so values with spaces/metacharacters stay single literal args.
WRAPPER="$WORKDIR/.experiments-run-wrapper.sh"
{
  printf '#!/bin/sh\n'
  printf '# generated by experiments-run.sh (TASK-C7-12) — do not edit; the work dir is scratch.\n'
  printf 'exec'
  for _t in ${INTERP[@]+"${INTERP[@]}"} "$SCRIPT_ABS"; do printf ' %q' "$_t"; done
  for _a in ${PROTO_ARGS[@]+"${PROTO_ARGS[@]}"}; do printf ' %q' "$_a"; done
  printf '\n'
} > "$WRAPPER" || die2 "cannot write wrapper: $WRAPPER"
chmod +x "$WRAPPER" || die2 "cannot chmod wrapper: $WRAPPER"

echo "experiments-run: script=$SCRIPT_ABS" >&2
echo "experiments-run: workdir=$WORKDIR timeout=${TIMEOUT_SEC}s via $SANDBOX_EXEC" >&2

# ------------------------------------------------------- scrubbed invocation --
# env -i allowlist: PATH + confined HOME/TMPDIR (+ a few benign caller vars
# when set) + explicit --pass-env names. Every other parent var — notably
# AUTOAI_APP_KEY_*, GH_TOKEN/GITHUB_TOKEN and *_TOKEN — is absent by
# construction. DEFAULT PATH if the caller somehow has none.
ENV_ASSIGN=(
  "PATH=${PATH:-/usr/bin:/bin}"
  "HOME=$WORKDIR/home"
  "TMPDIR=$WORKDIR/tmp"
)
for _v in PREFIX LANG LC_ALL TZ TERM; do
  if [ -n "${!_v:-}" ]; then ENV_ASSIGN+=("$_v=${!_v}"); fi
done
for _v in ${PASS_ENV[@]+"${PASS_ENV[@]}"}; do
  # shellcheck disable=SC2148 # indirect expansion, name validated above
  if [ -n "${!_v:-}" ]; then ENV_ASSIGN+=("$_v=${!_v}"); fi
done

cd "$WORKDIR" || die2 "cannot cd to workdir: $WORKDIR"
env -i "${ENV_ASSIGN[@]}" bash "$SANDBOX_EXEC" "$WRAPPER" "$TIMEOUT_SEC"
RC=$?

if [ "$WORKDIR_EXPLICIT" = "0" ] && [ "$RM_WORKDIR" = "1" ]; then
  rm -rf -- "$WORKDIR"
  echo "experiments-run: removed workdir $WORKDIR" >&2
else
  echo "experiments-run: workdir kept at $WORKDIR (remove manually when done)" >&2
fi
if [ "$RC" -eq 124 ]; then
  echo "experiments-run: prototype timed out after ${TIMEOUT_SEC}s (exit 124)" >&2
fi
exit "$RC"
