#!/usr/bin/env bash
# sandbox_exec.sh — run an R&D prototype script in an isolated sandbox.
# (TASK-P0-03 — Containerized Prototype Execution Sandbox)
#
# Design pattern (environment-agnostic intent):
#   Runtime Detection -> Isolated Sandbox Execution -> Timeout Fallback.
#
# Behavior:
#   1. Detect the first available container runtime among: docker, podman, nerdctl.
#   2. If a runtime is found AND its daemon is reachable: execute the script inside
#      a lightweight container (--network none, --memory 512m, --cpus 1.0,
#      read-only rootfs, tmpfs, non-root user). Repo root is mounted read-only;
#      experiments/evaluations (if present) is mounted read-write. The host
#      script path is translated to its container path (/repo/<relative> for
#      a script under the mounted repo root — TASK-C7-27); a script outside
#      the mount is REFUSED (exit 2) instead of passing a host-absolute path
#      that cannot exist in the container.
#   3. If no runtime, or the daemon is unreachable (common on Termux/Android where
#      the docker CLIENT exists but no daemon can run): fall back to a
#      timeout-bounded subprocess: `timeout <sec> python3 <script>` for .py,
#      direct exec for other executables, `sh` for .sh files.
#   4. Default timeout 30s unless caller passes one. Timeout exit code = 124
#      (POSIX timeout convention) — propagated to the caller unchanged.
#   5. Network: inside a container it is blocked by --network none. In fallback
#      mode it CANNOT be blocked without root, so a visible warning is emitted
#      and the hard timeout still bounds the attempt (no silent escape / hang).
#
# Usage: sandbox_exec.sh <script_path> [timeout_sec]
# Env:
#   SANDBOX_IMAGE      image to use in container mode (default: python:3-alpine)
#   SANDBOX_REPO_ROOT  repo root to mount (default: auto-detected via git)
set -u

SCRIPT_PATH="${1:?usage: sandbox_exec.sh <script_path> [timeout_sec]}"
TIMEOUT_SEC="${2:-30}"
SANDBOX_IMAGE="${SANDBOX_IMAGE:-python:3-alpine}"

# ---- validate timeout (digits only, > 0) ---------------------------------
case "$TIMEOUT_SEC" in
  ''|*[!0-9]*) echo "sandbox_exec: invalid timeout: '$TIMEOUT_SEC'" >&2; exit 2 ;;
esac
[ "$TIMEOUT_SEC" -ge 1 ] 2>/dev/null || { echo "sandbox_exec: timeout must be >= 1" >&2; exit 2; }

# ---- validate script path --------------------------------------------------
[ -f "$SCRIPT_PATH" ] || { echo "sandbox_exec: script not found: $SCRIPT_PATH" >&2; exit 2; }
SCRIPT_ABS="$(readlink -f "$SCRIPT_PATH" 2>/dev/null || echo "$SCRIPT_PATH")"

# ---- 1. detect container runtime (docker -> podman -> nerdctl) ------------
RUNTIME=""
for CAND in docker podman nerdctl; do
  if command -v "$CAND" >/dev/null 2>&1; then RUNTIME="$CAND"; break; fi
done

RUNTIME_OK=0
if [ -n "$RUNTIME" ]; then
  # Probe daemon connectivity — a binary present does NOT mean a daemon can run
  # (e.g. Termux ships the docker client with no daemon). Short probe, defensive.
  if timeout 5 "$RUNTIME" info >/dev/null 2>&1; then
    RUNTIME_OK=1
  else
    echo "sandbox_exec: WARNING: '$RUNTIME' binary found but daemon unreachable — falling back to timeout-bounded subprocess (network NOT blocked)." >&2
  fi
fi

# --- 2. container path -------------------------------------------------------
if [ "$RUNTIME_OK" = 1 ]; then
  echo "sandbox_exec: sandbox mode = CONTAINER ($RUNTIME, image $SANDBOX_IMAGE)" >&2

  # Resolve repo root for mounts: env override -> git toplevel -> script's dir
  if [ -n "${SANDBOX_REPO_ROOT:-}" ]; then
    REPO_ROOT="$SANDBOX_REPO_ROOT"
  else
    REPO_ROOT="$(git -C "$(dirname "$SCRIPT_ABS")" rev-parse --show-toplevel 2>/dev/null || dirname "$(dirname "$SCRIPT_ABS")")"
  fi
  REPO_ROOT="$(readlink -f "$REPO_ROOT")"
  EVAL_DIR="$REPO_ROOT/experiments/evaluations"

  # Mounts: repo root read-only; experiments/evaluations read-write if present.
  MOUNTS=( -v "$REPO_ROOT:/repo:ro" )
  [ -d "$EVAL_DIR" ] && MOUNTS+=( -v "$EVAL_DIR:/repo/experiments/evaluations:rw" )

  # TASK-C7-27 (P0-03 follow-up): translate the host script path to its
  # container path. The repo is mounted at /repo, so a script under
  # REPO_ROOT maps to /repo/<path-relative-to-REPO_ROOT> (prefix match on
  # the directory boundary: "$REPO_ROOT"/* — a sibling like
  # "<root>-evil/..." does not match). A script outside the mount has no
  # container pathname: refuse clearly (exit 2, the sandbox usage-error
  # contract) instead of the pre-C7-27 behaviour of passing the
  # host-absolute path into the container, which only worked when host
  # and container paths coincided. The fallback branch below is unchanged.
  if [ "$REPO_ROOT" = "/" ]; then
    SCRIPT_CONTAINER="/repo$SCRIPT_ABS"
  else
    case "$SCRIPT_ABS" in
      "$REPO_ROOT"/*) SCRIPT_CONTAINER="/repo/${SCRIPT_ABS#"$REPO_ROOT"/}" ;;
      *) echo "sandbox_exec: refusing container mode: script '$SCRIPT_ABS' is outside mounted repo root '$REPO_ROOT' (mounted at /repo) — no container path exists for it; move the script under the repo root or use a host without a reachable container runtime (fallback)" >&2; exit 2 ;;
    esac
  fi

  # Interpreter inside the container (on the TRANSLATED path)
  case "$SCRIPT_ABS" in
    *.py) CMD=( python3 "$SCRIPT_CONTAINER" ) ;;
    *)    CMD=( "$SCRIPT_CONTAINER" ) ;;
  esac

  timeout "$TIMEOUT_SEC" "$RUNTIME" run --rm \
    --network none \
    --memory 512m \
    --cpus 1.0 \
    --read-only \
    --tmpfs /tmp:rw,noexec,nosuid,size=16m \
    --user 65534:65534 \
    "${MOUNTS[@]}" \
    -w /repo \
    "$SANDBOX_IMAGE" "${CMD[@]}"
else
  # --- 3. fallback: timeout-bounded subprocess ------------------------------
  if [ -n "$RUNTIME" ]; then
    echo "sandbox_exec: sandbox mode: FALLBACK (timeout subprocess; container runtime '$RUNTIME' unavailable)" >&2
  else
    echo "sandbox_exec: sandbox mode: FALLBACK (no container runtime detected; timeout-bounded subprocess, network NOT blocked)" >&2
  fi

  case "$SCRIPT_ABS" in
    *.py)     RUN=(python3 "$SCRIPT_ABS") ;;
    *.sh)     RUN=(sh "$SCRIPT_ABS") ;;
    *)        if [ -x "$SCRIPT_ABS" ]; then RUN=("$SCRIPT_ABS"); else
                echo "sandbox_exec: cannot execute $SCRIPT_ABS (unknown type, not executable)" >&2; exit 2
              fi ;;
  esac

  timeout "$TIMEOUT_SEC" "${RUN[@]}"
fi
RC=$?

# --- 3. exit-code contract (124 = timed out; otherwise preserve real code) ---
if [ "$RC" -eq 124 ]; then
  echo "sandbox_exec: TIMEOUT after ${TIMEOUT_SEC}s ($SCRIPT_ABS)" >&2
fi
exit "$RC"