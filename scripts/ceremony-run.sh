#!/data/data/com.termux/files/usr/bin/bash
# ceremony-run.sh — detached ceremony driver (v3, 2026-08-04).
# MENTION-DRIVEN conversation loop (founder architecture):
#   - context file = the shared session log md (agents append, may tag @peer)
#   - "@agentName" = pending reply token; "@agentName#" = consumed (already triggered)
#   - loop: scan context -> mark pending @agent as consumed -> trigger that agent
#           (full context file as input, append allowed) -> rescan -> until none
#   - then leader decides: ceremony plan complete? all talked? -> append more OR CLOSE
#   - after CLOSE: dispatch each participant -> pull ceremony info into own RAM
# Usage: ceremony-run.sh <project_root> <name>
# Env: OPENCODE_DRY_RUN=1 -> simulate sub-agent replies (no token spend).
# Env: OPENCODE_BIN=<path> -> opencode binary override (first in resolution chain).
# Env: CEREMONY_BUDGET_S=<n> -> global deadline budget seconds (default 2400, the
# generated-wrapper timeout in schedule-ceremonies.sh; TASK-C7-21). CEREMONY_RESERVE_S
# overrides the closure reserve (default budget/8, clamped to <=300s).
# Env: CEREMONY_INVOKE_LEDGER=<path> -> per-invoke metrics JSONL (TASK-C7-46,
# default $PROJECT/.agile_system/events/invoke-ledger.jsonl; schema v1, see the
# ledger block above invoke_agent). CEREMONY_INVOKE_LEDGER_FAILURES=<path> ->
# write-failure counter file (default $PROJECT/.agile_system/invoke_ledger_write_failures).
# CEREMONY_TRIGGER_REASON=<reason> -> validated trigger_reason override for rows.
# Env: CEREMONY_FLOCK_SKIP_LOG=<path> -> flock-skip append-only log (TASK-C7-48,
# default $PROJECT/.agile_system/ceremony_flock_skips.log; one
# `SKIP <ceremony> holder=<pid|unknown> at <ts>` line per skipped firing,
# counter = wc -l).
# Env: CEREMONY_GUARD_PULL_TIMEOUT_S=<n> -> guard-v2 sync-pull fetch bound
# (TASK-C7-47, default 120). CEREMONY_GUARD_MODE=<shadow|enforce> (default
# shadow; enforce only after SM's 72h shadow flip criteria are met).
# Env: CEREMONY_NOTIFY=<findings|full|off> -> notification policy
# (TASK-C7-53, default findings; see scripts/lib/notify-policy.sh header
# for the full policy table). In this script it gates ONLY the
# missing-binary CEREMONY ABORTED notices, which notify in every mode
# (including off) by design; GATE4/BUDGET/ENGINE markers surface via the
# single ceremony.sh end notification, not from here.
# Env: CEREMONY_NOTIFY_TIMEOUT_S=<n> -> per-notification execution bound
# (TASK-C7-54, default 10s; both ABORTED notices execute via the bounded
# notify_send helper, so a wedged handshake can never stall an abort).
set -u
PROJECT="${1:?usage: ceremony-run.sh <project_root> <name>}"
# TASK-C7-34 (audit R-2, docs/strategy/p1-p2-completeness-audit-2026-12-12.md):
# absolutize $PROJECT at startup, BEFORE any derived path (STATE/LOCK_FILE/
# TMPSTATE/LOG/BOARD), node require() resolution, hook sourcing, or
# ledger/event writes. A relative root makes Node's
# require(path.join(root, 'src/engine/...')) collapse to a bare specifier
# ('src/engine/dag-validator.js'), so the DAG guard and the CEREMONY_CLOSED
# audit silently logged "skipped: Cannot find module ..." and never fired.
# One absolutization here fixes every downstream $PROJECT use — no per-call
# patches. Idiom mirrors scripts/check-updates.sh; the cd runs in a subshell
# and does not change this script's cwd (all existing relative-to-launch-cwd
# resolutions, e.g. parse-reply.py via dirname "$0", are unaffected).
PROJECT="$(cd "$PROJECT" 2>/dev/null && pwd)" || { echo "project not found: $1" >&2; exit 1; }
NAME="${2:?}"
STATE="$PROJECT/.agile_system/ceremony_state.json"
# ---- CEREMONY_NOTIFY policy (TASK-C7-53) ------------------------------
# Sourced HERE (before the flock + binary resolution below) so the
# missing-binary ABORTED notice can consult the policy. Resolution mirrors
# ceremony.sh: sibling lib copy first, else the project copy, else an
# inline fallback mirroring the lib's mode resolution + decide — the
# findings default lives in code, so a policy-unaware wrapper env can
# never re-enable notify-on-every-ceremony. The lib uses bash builtins
# only at source time, so this is safe on a stripped scheduler PATH.
NOTIFY_LIB=""
_cn_src="${BASH_SOURCE[0]:-$0}"
case "$_cn_src" in */*) _cn_dir="${_cn_src%/*}" ;; *) _cn_dir="." ;; esac
for _cn_try in "$(cd -- "$_cn_dir" 2>/dev/null && pwd)/lib/notify-policy.sh" "$PROJECT/scripts/lib/notify-policy.sh"; do
  if [ -f "$_cn_try" ]; then NOTIFY_LIB="$_cn_try"; break; fi
done
if [ -n "$NOTIFY_LIB" ]; then
  # shellcheck disable=SC1090
  . "$NOTIFY_LIB"
else
  echo "[ceremony-run] WARN notify-policy.sh not found — inline CEREMONY_NOTIFY fallback (TASK-C7-53)" >&2
  CEREMONY_NOTIFY_EFFECTIVE="findings"
  _cn_raw="${CEREMONY_NOTIFY:-findings}"; _cn_lower="${_cn_raw,,}"
  case "$_cn_lower" in
    findings|full|off) CEREMONY_NOTIFY_EFFECTIVE="$_cn_lower" ;;
    *) echo "[ceremony-notify] WARN invalid CEREMONY_NOTIFY='${_cn_raw}' — defaulting to findings (TASK-C7-53)" >&2 ;;
  esac
  unset _cn_raw _cn_lower
  ceremony_notify_decide() {
    local _e="${1:-}" _n="${2:-}" _v="${3:-}" _m="${4:-}"
    case "${CEREMONY_NOTIFY_EFFECTIVE:-findings}" in
      off) [ "$_e" = "aborted" ] && return 0; return 1 ;;
      full) case "$_e" in start|end|anomaly|critical|aborted) return 0 ;; *) return 1 ;; esac ;;
      *) case "$_e" in
          start) return 1 ;;
          anomaly|critical|aborted) return 0 ;;
          end) [ -n "$_m" ] && return 0; [ "$_n" = "micro_sync" ] && [ "${_v,,}" = "fire" ] && return 0; [ "$_n" = "micro_sync" ] && return 1; return 0 ;;
          *) return 1 ;;
        esac ;;
    esac
  }
  # Inline fallback copy of notify_send (scripts/lib/notify-policy.sh,
  # TASK-C7-54) — keep in sync with the lib body.
  notify_send() {
    local _tmo="${CEREMONY_NOTIFY_TIMEOUT_S:-10}" _rc=0
    case "$_tmo" in
      ''|*[!0-9]*|???????*) _tmo=10 ;;
    esac
    case "$_tmo" in
      *[!0]*) ;;
      *) _tmo=10 ;;
    esac
    if ! command -v termux-notification >/dev/null 2>&1; then
      echo "[ceremony-notify] WARN termux-notification not found — skipping notification (ceremony continues, TASK-C7-54)" >&2
      return 0
    fi
    if command -v timeout >/dev/null 2>&1; then
      timeout "$_tmo" termux-notification "$@" >/dev/null 2>&1
      _rc=$?
      if [ "$_rc" != "0" ]; then
        echo "[ceremony-notify] WARN termux-notification timed out or failed rc=${_rc} after ${_tmo}s — notification skipped, ceremony continues (TASK-C7-54)" >&2
      fi
      return 0
    fi
    echo "[ceremony-notify] WARN timeout(1) unavailable — bounded-poll fallback (${_tmo}s) for termux-notification (TASK-C7-54)" >&2
    termux-notification "$@" >/dev/null 2>&1 &
    local _bg=$!
    coproc _ns_poll { while read -r _l; do :; done; } 2>/dev/null || _ns_poll_PID=""
    case "${_ns_poll_PID:-}" in ''|*[!0-9]*) _ns_poll_PID="" ;; esac
    case "${_ns_poll[0]:-}" in ''|*[!0-9]*) _ns_poll_PID="" ;; esac
    if [ -z "${_ns_poll_PID:-}" ]; then
      disown "$_bg" 2>/dev/null || true
      return 0
    fi
    local _fd="" _steps=0 _max_steps=$((_tmo * 4)) _done="" _timed_out="" _line="" _rest="" _st=""
    exec {_fd}<&${_ns_poll[0]}
    while [ "$_steps" -lt "$_max_steps" ]; do
      if [ ! -d "/proc/$_bg" ]; then _done=1; break; fi
      _line=""
      read -r _line 2>/dev/null < "/proc/$_bg/stat" || _line=""
      if [ -n "$_line" ]; then
        _rest="${_line##*) }"
        _st="${_rest%% *}"
        [ "$_st" = "Z" ] && { _done=1; break; }
      fi
      read -t 0.25 -u "$_fd" _line 2>/dev/null || true
      _steps=$((_steps + 1))
    done
    if [ "${_done:-}" != "1" ]; then
      _timed_out=1
      kill "$_bg" 2>/dev/null || true
      _steps=0
      while [ "$_steps" -lt 4 ]; do
        [ ! -d "/proc/$_bg" ] && { _done=1; break; }
        _line=""
        read -r _line 2>/dev/null < "/proc/$_bg/stat" || _line=""
        if [ -n "$_line" ]; then
          _rest="${_line##*) }"
          _st="${_rest%% *}"
          [ "$_st" = "Z" ] && { _done=1; break; }
        fi
        read -t 0.25 -u "$_fd" _line 2>/dev/null || true
        _steps=$((_steps + 1))
      done
      [ "${_done:-}" = "1" ] || kill -9 "$_bg" 2>/dev/null || true
      echo "[ceremony-notify] WARN termux-notification timed out after ${_tmo}s (bounded-poll fallback) — notification skipped, ceremony continues (TASK-C7-54)" >&2
    fi
    wait "$_bg" 2>/dev/null; _rc=$?
    if [ -z "${_timed_out:-}" ] && [ "$_rc" != "0" ]; then
      echo "[ceremony-notify] WARN termux-notification failed rc=${_rc} (bounded-poll fallback) — notification skipped, ceremony continues (TASK-C7-54)" >&2
    fi
    exec {_fd}<&-
    kill "$_ns_poll_PID" 2>/dev/null || true
    wait "$_ns_poll_PID" 2>/dev/null || true
    return 0
  }
fi
unset _cn_src _cn_dir _cn_try
# ---- scheduler-proof env normalization (TASK-C7-16) ------------------
# Termux job-scheduler env is stripped (PATH=/usr/bin, no HOME/PREFIX in
# some launches): opencode/python3/node discovery must not depend on it.
_def_prefix="${PREFIX:-/data/data/com.termux/files/usr}"
export HOME="${HOME:-${_def_prefix%/*}}"
case ":$PATH:" in
  *":${PREFIX:-/data/data/com.termux/files/usr}/bin:"*) ;;
  *) export PATH="${PREFIX:-/data/data/com.termux/files/usr}/bin:$PATH" ;;
esac
# C7-16: the PATH `opencode` is a glibc-runner shim needing ld.so by name —
# append (never prepend: glibc python3/node must not shadow Termux builds,
# they break under the termux-exec preload) the glibc bin dir if present.
_glibc_bin="${PREFIX:-/data/data/com.termux/files/usr}/glibc/bin"
if [ -d "$_glibc_bin" ]; then
  case ":$PATH:" in
    *":$_glibc_bin:"*) ;;
    *) export PATH="$PATH:$_glibc_bin" ;;
  esac
fi
# ---- single-instance lock (TASK-C7-16) --------------------------------
# Overlapping firings (registration bursts / >1h runs) raced on board/state
# writes and the opencode DB. Hold an flock for the whole run; a second
# instance skips cleanly (exit 0). FD 9 is released on process exit.
# TASK-C7-48: a losing firing is no longer silent — it appends ONE line to
# $CEREMONY_FLOCK_SKIP_LOG (default
# $PROJECT/.agile_system/ceremony_flock_skips.log):
#   SKIP <ceremony> holder=<pid|unknown> at <ts-utc-iso>
# and still exits 0 (a skipped overlapping firing is correct behaviour, not a
# failure). The counter for weekly evals is simply `wc -l` of that
# append-only log — no separate counter file to drift out of sync. NO
# notification (the CEREMONY_NOTIFY findings policy governs user-visible
# alerts; at a residual collision minute a skip is expected). Holder pid is
# read best-effort from ceremony-run.pid next to the lock, written by the
# winner right after it takes FD 9; a missing/stale/dead pid reads "unknown".
LOCK_FILE="$PROJECT/.agile_system/ceremony-run.lock"
FLOCK_SKIP_LOG="${CEREMONY_FLOCK_SKIP_LOG:-$PROJECT/.agile_system/ceremony_flock_skips.log}"
mkdir -p "${LOCK_FILE%/*}" 2>/dev/null || true
exec 9>"$LOCK_FILE"
if [ -e /proc/self/fd/9 ] && command -v flock >/dev/null 2>&1; then
  if ! flock -n 9 2>/dev/null; then
    _skip_holder="unknown"
    _skip_pid_file="$PROJECT/.agile_system/ceremony-run.pid"
    if [ -f "$_skip_pid_file" ]; then
      _skip_pid="$(cat "$_skip_pid_file" 2>/dev/null || true)"
      case "$_skip_pid" in
        ''|*[!0-9]*) ;;
        *) [ -e "/proc/$_skip_pid" ] && _skip_holder="$_skip_pid" ;;
      esac
    fi
    _skip_name="${NAME//[^A-Za-z0-9_-]/}"
    [ -n "$_skip_name" ] || _skip_name="unknown"
    _skip_ts="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || printf '1970-01-01T00:00:00Z')"
    _skip_line="SKIP ${_skip_name} holder=${_skip_holder} at ${_skip_ts}"
    mkdir -p "$(dirname -- "$FLOCK_SKIP_LOG")" 2>/dev/null || true
    printf '%s\n' "$_skip_line" >> "$FLOCK_SKIP_LOG" 2>/dev/null \
      || echo "[ceremony-run] WARN flock-skip log append failed: $FLOCK_SKIP_LOG" >&2
    echo "[ceremony-run] another ceremony instance holds $LOCK_FILE — skipping this firing (single-instance guard, TASK-C7-48 flock-skip logged: ${_skip_line})" >&2
    exit 0
  fi
  printf '%s\n' "$$" > "$PROJECT/.agile_system/ceremony-run.pid" 2>/dev/null || true
fi
# ---- opencode binary resolution (TASK-C7-15) ---------------------
# Chain: $OPENCODE_BIN override -> `command -v opencode` ->
# $HOME/.opencode/bin/opencode -> $PREFIX/bin/opencode. The binary path
# was previously hardcoded to a device path that does not exist on this
# install, so every armed ceremony aborted with ENGINE ERROR and produced
# no agent replies. Resolution uses shell builtins only, so it still fails
# clearly on a stripped scheduler PATH (no external commands needed).
OPENCODE=""
OPENCODE_SEARCHED=""
_oc_try() { # candidate -> 0 iff an executable regular file
  [ -n "${1:-}" ] || return 1
  OPENCODE_SEARCHED="${OPENCODE_SEARCHED:+$OPENCODE_SEARCHED, }$1"
  [ -f "$1" ] && [ -x "$1" ]
}
if [ "${OPENCODE_DRY_RUN:-0}" != "1" ]; then
  _oc_home_cand=""
  [ -n "${HOME:-}" ] && _oc_home_cand="$HOME/.opencode/bin/opencode"
  _oc_prefix_cand="${PREFIX-/data/data/com.termux/files/usr}/bin/opencode"
  if [ -n "${OPENCODE_BIN:-}" ] && _oc_try "$OPENCODE_BIN"; then
    OPENCODE="$OPENCODE_BIN"
  else
    _oc_cmd="$(command -v opencode 2>/dev/null || true)"
    if [ -n "$_oc_cmd" ] && _oc_try "$_oc_cmd"; then
      OPENCODE="$_oc_cmd"
    elif [ -n "$_oc_home_cand" ] && _oc_try "$_oc_home_cand"; then
      OPENCODE="$_oc_home_cand"
    elif _oc_try "$_oc_prefix_cand"; then
      OPENCODE="$_oc_prefix_cand"
    fi
  fi
  if [ -z "$OPENCODE" ]; then
    _oc_msg="**Agent launch core binary missing. Ceremony ABORTED — this session has NO agent replies. Searched: ${OPENCODE_SEARCHED:-<none>}. Set OPENCODE_BIN to a working opencode binary.**"
    # Best-effort copy into the live session log (existing ENGINE ERROR
    # abort format, builtin-only so a PATH-less env still records it);
    # the stderr copy below is the authoritative failure signal.
    if [ -f "$STATE" ]; then
      _oc_state_content="$(<"$STATE")"
      if [[ "$_oc_state_content" =~ \"log\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]]; then
        { echo ""; echo "### [ENGINE ERROR] (auto)"; echo ""; echo "$_oc_msg"; } \
          >> "$PROJECT/${BASH_REMATCH[1]}" 2>/dev/null || true
      fi
    fi
    {
      echo ""
      echo "### [ENGINE ERROR] (auto)"
      echo ""
      echo "$_oc_msg"
    } >&2
    echo "[ceremony-run] FATAL: opencode binary not found — aborting ceremony (searched: ${OPENCODE_SEARCHED:-<none>})" >&2
    # TASK-C7-53: ABORTED notifies in every mode (incl. off) per policy.
    # TASK-C7-54: bounded notify_send (missing binary => warn-only no-op).
    if ceremony_notify_decide aborted "$NAME" "" ""; then
      notify_send --title "CEREMONY ABORTED: opencode binary missing" \
        --content "Searched: ${OPENCODE_SEARCHED:-<none>} — set OPENCODE_BIN"
    fi
    exit 2
  fi
fi
# Bootstrap env for termux-job-scheduler (minimal env: PATH=/usr/bin, no BUN_INSTALL/LD_PRELOAD).
# Without these, bun-termux cannot find its shim -> opencode exits with
# "bun-termux: shim not found" -> empty reply -> "(no reply)" in the session log.
# BUN_INSTALL is derived from the resolved binary's parent dir only when
# that dir exists; otherwise it is left untouched (never fabricated).
if [ "${OPENCODE_DRY_RUN:-0}" != "1" ] && [ -n "$OPENCODE" ]; then
  _oc_bin_dir="$(dirname -- "$OPENCODE" 2>/dev/null || true)"
  _oc_parent="$(dirname -- "$_oc_bin_dir" 2>/dev/null || true)"
  if [ -n "$_oc_parent" ] && [ -d "$_oc_parent" ]; then
    export BUN_INSTALL="${BUN_INSTALL:-$_oc_parent}"
    case ":$PATH:" in
      *:"$BUN_INSTALL/bin":*) ;;
      *) export PATH="$BUN_INSTALL/bin:$PATH" ;;
    esac
  fi
fi
case ":${LD_PRELOAD:-}:" in
  *:/data/data/com.termux/files/usr/lib/libtermux-exec-ld-preload.so:*) ;;
  *) export LD_PRELOAD="${LD_PRELOAD:+$LD_PRELOAD:}/data/data/com.termux/files/usr/lib/libtermux-exec-ld-preload.so" ;;
esac
# ROOT CAUSE #8: stripped scheduler env has NO TMPDIR -> bun/opencode defaults to
# /tmp -> "EACCES: permission denied, mkdir '/tmp/opencode'" (Android blocks /tmp)
# -> opencode crashes instantly -> empty reply -> "(no reply)". Point TMPDIR at a
# writable Termux path (same one my interactive env uses) BEFORE invoking opencode.
export TMPDIR="${TMPDIR:-/data/data/com.termux/files/usr/tmp}"
export TMP="${TMPDIR}"
if [ "${OPENCODE_DRY_RUN:-0}" = "1" ]; then OPENCODE="echo [DRY]"; fi
MAX_TOTAL_TURNS="${CEREMONY_MAX_TURNS:-30}"
MAX_PER_AGENT="${CEREMONY_MAX_PER_AGENT:-3}"
MAX_LEADER_ROUNDS="${CEREMONY_MAX_LEADER_ROUNDS:-4}"
AGENT_TIMEOUT="${CEREMONY_AGENT_TIMEOUT:-120}"  # per-agent CLI timeout (s); 120s = model startup ~50s + reply, keeps retries inside wrapper budget. 420s previously let ONE attempt eat the entire wrapper timeout -> runner killed -> "(no reply)"
# Force a working model. C7-16 live diagnosis (2026-12-11): the current
# opencode `run` has NO --pure flag (335 "Unrecognized flag: --pure" in
# ceremony-run.err) AND the old default route
# opencode/deepseek-v4-flash-free returns provider.no-route — either alone
# guarantees "(no reply)". Default is now the verified successor route
# opencode/deepseek-v4.1-flash-free (probe returned "pong"); --pure is gone
# (MCP skip no longer available on run — accepted, availability first).
# Override with CEREMONY_MODEL / CEREMONY_OPENCODE_EXTRA if needed.
MODEL="${CEREMONY_MODEL:-opencode/deepseek-v4.1-flash-free}"
OPENCODE_EXTRA="${CEREMONY_OPENCODE_EXTRA:---model $MODEL}"

# ---- global ceremony deadline budget (TASK-C7-21) --------------------------
# Generated wrappers hard-cap the whole run at 2400s (`timeout 2400`, see
# schedule-ceremonies.sh). Before this guard the worst case was unbounded by
# the deadline: 3 attempts x 120s + locked backoff (25s+40s) = 425s per
# invoke, x 30 turn-loop invokes = 12,750s (>5x the wrapper cap) — a retry
# storm got SIGTERMed mid-dispatch, before the closure summary, and the
# wrapper's `ceremony end` closed the session over an empty/partial log.
# Fix: ONE global deadline computed at start. Every attempt timeout is
# clamped to the remaining window and every retry/backoff sleep counts
# against it (elapsed tracked with the SECONDS builtin — no python/date in
# the hot path; the scheduler env's glibc-python preload trap from C7-16
# must stay out of invoke paths). The last CEREMONY_RESERVE_S (>=300s at the
# default 2400s budget) is reserved for the close-out summary path: normal
# invokes hard-stop at deadline-reserve, the closure invoke may run inside
# the reserve down to deadline-tail_reserve, after which only cheap local
# hooks (estimation/telemetry/workload) run. Participant-count allocation
# (ESTIMATED_MAX_INVOKES / FAIR_SHARE_S, computed once participants are
# known below and recorded in the run marker) sizes the worst-case invoke
# count; pre-clamping the per-attempt timeout to that fair share (~56s at
# defaults) was rejected — it would cut attempts below the proven model
# startup+reply margin and break locked-DB retry recovery (ceremony-launch
# case 8: fail, fail, succeed on attempt 3). The dynamic clamp is the hard
# guarantee: wall-clock can never exceed the budget by construction.
RUN_START_S=$SECONDS
RUN_START_EPOCH="$(date +%s 2>/dev/null || echo 0)"
CEREMONY_BUDGET_S="${CEREMONY_BUDGET_S:-2400}"
case "$CEREMONY_BUDGET_S" in
  ''|*[!0-9]*) CEREMONY_BUDGET_S=2400 ;;
esac
[ "$CEREMONY_BUDGET_S" -lt 1 ] && CEREMONY_BUDGET_S=2400
CEREMONY_RESERVE_S="${CEREMONY_RESERVE_S:-$((CEREMONY_BUDGET_S / 8))}"
case "$CEREMONY_RESERVE_S" in
  ''|*[!0-9]*) CEREMONY_RESERVE_S=$((CEREMONY_BUDGET_S / 8)) ;;
esac
[ "$CEREMONY_RESERVE_S" -gt 300 ] && CEREMONY_RESERVE_S=300
[ "$CEREMONY_RESERVE_S" -lt 1 ] && CEREMONY_RESERVE_S=1
[ "$CEREMONY_RESERVE_S" -ge "$CEREMONY_BUDGET_S" ] && CEREMONY_RESERVE_S=$((CEREMONY_BUDGET_S / 2))
[ "$CEREMONY_RESERVE_S" -lt 1 ] && CEREMONY_RESERVE_S=1
# Tail kept after the closure invoke for cheap local hooks/board writes.
CEREMONY_TAIL_RESERVE_S=$((CEREMONY_RESERVE_S / 5))
[ "$CEREMONY_TAIL_RESERVE_S" -lt 1 ] && CEREMONY_TAIL_RESERVE_S=1
[ "$CEREMONY_TAIL_RESERVE_S" -gt "$CEREMONY_RESERVE_S" ] && CEREMONY_TAIL_RESERVE_S="$CEREMONY_RESERVE_S"
RUN_DEADLINE_EPOCH=$((RUN_START_EPOCH + CEREMONY_BUDGET_S))
CEREMONY_INVOKE_MODE="normal"   # normal | closure (closure allowed inside reserve)
BUDGET_EXHAUSTED_LOGGED=0
budget_remaining_s() { printf '%s' $((CEREMONY_BUDGET_S - (SECONDS - RUN_START_S))); }
budget_window_remaining() { # seconds until new attempts hard-stop for current mode
  local _rem=$((CEREMONY_BUDGET_S - (SECONDS - RUN_START_S)))
  if [ "${CEREMONY_INVOKE_MODE:-normal}" = "closure" ]; then
    printf '%s' $((_rem - CEREMONY_TAIL_RESERVE_S))
  else
    printf '%s' $((_rem - CEREMONY_RESERVE_S))
  fi
}
budget_log_exhausted() { # context — first caller (per process/subshell) logs the line
  [ "${BUDGET_EXHAUSTED_LOGGED:-0}" = "1" ] && return 0
  BUDGET_EXHAUSTED_LOGGED=1
  local _line="[ceremony-run] BUDGET_EXHAUSTED: $1 — remaining=$(budget_remaining_s)s budget=${CEREMONY_BUDGET_S}s reserve=${CEREMONY_RESERVE_S}s mode=${CEREMONY_INVOKE_MODE:-normal}; stopping new invokes, going to closure/skip-dispatch"
  echo "$_line" >&2
  if [ -n "${LOG:-}" ]; then
    { echo ""; echo "### [BUDGET_EXHAUSTED] (auto)"; echo ""; echo "$_line"; } >> "$LOG" 2>/dev/null || true
  fi
}

# ---- leader mapping by ceremony (must match ceremony.sh) ---------
# micro/sprint leader = sm-agent in its Delivery Orchestrator role (dispatch/state
# only — no standup/greeting facilitation); exec_review leader = ceo-agent.
LEADER="sm-agent"
case "$NAME" in
  micro_sync) LEADER="sm-agent" ;;
  sprint_cycle) LEADER="sm-agent" ;;
  exec_review) LEADER="ceo-agent" ;;
esac

# ---- read ceremony_state (must be IN_SESSION) -------------------
TMPSTATE="$PROJECT/.agile_system/.cer_tmp_$$.json"
if [ ! -f "$STATE" ]; then echo "no ceremony_state — skip"; exit 0; fi
if ! python3 - "$STATE" "$TMPSTATE" <<'PYST'
import json,sys
s=json.load(open(sys.argv[1]))
if s.get("status")!="IN_SESSION":
    sys.exit(3)  # not in session -> exit quietly
json.dump(s,open(sys.argv[2],"w"))
PYST
then
  echo "ceremony_state not IN_SESSION — skip (already ended/idle)"
  rm -f "$TMPSTATE"
  exit 0
fi

INTERNAL="$(python3 - "$TMPSTATE" <<'PY'
import json,sys
s=json.load(open(sys.argv[1]))
print(s.get("name","unknown"))
print("|".join(s.get("participants",[])))
print(s.get("log",""))
PY
)"
CEREM="$(echo "$INTERNAL" | sed -n '1p')"
PARTICIPANTS="$(echo "$INTERNAL" | sed -n '2p')"
LOG="$(echo "$INTERNAL" | sed -n '3p')"
[ -n "$LOG" ] || LOG="docs/meetings/$(date +%Y-%m-%d_%H%M)_${CEREM}_session.md"
LOG="$PROJECT/$LOG"
mkdir -p "$(dirname "$LOG")" "$PROJECT/.agile_system/meetings"
rm -f "$TMPSTATE"

# ---- TASK-C7-21 participant allocation + run marker -----------------------
# Worst-case invoke count from the actual participant count: turn-loop cap
# (MAX_TOTAL_TURNS, incl. leader rounds) + one dispatch invoke per
# participant + open + closure. FAIR_SHARE_S is the per-invoke slice of the
# dispatch window — recorded here/marker for observability and budget
# arithmetic (see deadline block above for why it does not pre-clamp the
# per-attempt timeout). Counting is builtin-only (IFS split, no python).
PARTICIPANT_COUNT=0
if [ -n "$PARTICIPANTS" ]; then
  IFS='|' read -ra _par_arr <<< "$PARTICIPANTS"
  for _p in "${_par_arr[@]}"; do
    [ -n "$_p" ] && PARTICIPANT_COUNT=$((PARTICIPANT_COUNT + 1))
  done
fi
ESTIMATED_MAX_INVOKES=$((MAX_TOTAL_TURNS + PARTICIPANT_COUNT + 2))
FAIR_SHARE_S=$(((CEREMONY_BUDGET_S - CEREMONY_RESERVE_S) / ESTIMATED_MAX_INVOKES))
# Run marker (advisory): written at start, overwritten by the next run (a
# stale marker from a crashed run is simply replaced). The loop consumes
# the same in-memory SECONDS deadline mirrored here; the file itself is a
# cross-process observability signal for operators/dashboards. It is NOT
# the single-instance authority — the flock on FD 9 above (TASK-C7-16) is:
# a skipped concurrent firing exits before this point and never touches
# the holder's marker.
{
  printf '{"started_at":%s,"budget_s":%s,"deadline_at":%s,"ceremony":"%s","reserve_s":%s,"tail_reserve_s":%s,"participants":%s,"estimated_max_invokes":%s,"fair_share_s":%s}\n' \
    "$RUN_START_EPOCH" "$CEREMONY_BUDGET_S" "$RUN_DEADLINE_EPOCH" "$CEREM" \
    "$CEREMONY_RESERVE_S" "$CEREMONY_TAIL_RESERVE_S" "$PARTICIPANT_COUNT" \
    "$ESTIMATED_MAX_INVOKES" "$FAIR_SHARE_S"
} > "$PROJECT/.agile_system/ceremony_run_marker.json" 2>/dev/null || true
echo "[ceremony-run] budget: budget_s=${CEREMONY_BUDGET_S} reserve_s=${CEREMONY_RESERVE_S} tail_reserve_s=${CEREMONY_TAIL_RESERVE_S} participants=${PARTICIPANT_COUNT} estimated_max_invokes=${ESTIMATED_MAX_INVOKES} fair_share_s=${FAIR_SHARE_S} deadline_at=${RUN_DEADLINE_EPOCH}" >&2

# ---- binary self-heal guard (prevents silent empty meetings) ----
# If the resolved opencode binary (opencode.exe) is missing, attempt one
# repair via the package postinstall; if that fails, abort the ceremony with
# a visible [ENGINE ERROR] log entry instead of writing "(no reply)" forever.
# NOTE: placed after $LOG is fully resolved (LOG="$PROJECT/$LOG" above), and
# skipped in OPENCODE_DRY_RUN mode where $OPENCODE is a fake "echo [DRY]"
# command, not a real binary.
if [ "${OPENCODE_DRY_RUN:-0}" != "1" ]; then
  BIN_REAL="$(readlink -f "$OPENCODE" 2>/dev/null)"
  if [ -n "$BIN_REAL" ] && [ ! -f "$BIN_REAL" ]; then
    PKG_DIR="$(dirname "$(dirname "$BIN_REAL")")"   # .../node_modules/opencode-ai
    echo "[ceremony-run] WARNING: opencode binary missing at $BIN_REAL — attempting postinstall repair"
    if [ -f "$PKG_DIR/postinstall.mjs" ] && command -v node >/dev/null 2>&1; then
      ( cd "$PKG_DIR" && node postinstall.mjs ) >/dev/null 2>&1
      [ -f "$BIN_REAL" ] && echo "[ceremony-run] REPAIRED: $BIN_REAL restored"
    fi
    if [ ! -f "$BIN_REAL" ]; then
      {
        echo ""
        echo "### [ENGINE ERROR] (auto)"
        echo ""
        echo "**Agent launch core binary missing at $BIN_REAL. Ceremony ABORTED — this session has NO agent replies. Repair run: node postinstall.mjs in $PKG_DIR.**"
      } >> "${LOG:-$PROJECT/docs/meetings/undefined_ceremony.md}" 2>/dev/null || true
      # TASK-C7-53: ABORTED notifies in every mode (incl. off) per policy.
      # TASK-C7-54: executed via bounded notify_send.
      if ceremony_notify_decide aborted "$CEREM" "" ""; then
        notify_send --title "CEREMONY ABORTED: opencode binary missing" --content "$BIN_REAL missing — fix with: node $PKG_DIR/postinstall.mjs"
      fi
      echo "[ceremony-run] FATAL: binary missing — aborting ceremony"
      exit 2
    fi
  fi
fi

# ---- board file (machine record) ----------------------------------
TS="$(date +%Y-%m-%d_%H%M)"
BOARD="$PROJECT/.agile_system/meetings/${TS}_${CEREM}_board.json"
if [ ! -f "$BOARD" ]; then
python3 - "$BOARD" "$CEREM" "$LEADER" "$PARTICIPANTS" "$TS" "$LOG" <<'PY'
import json,sys
p=sys.argv[1]
board={"meeting":sys.argv[2],"meeting_state":"OPEN","facilitator":sys.argv[3],
       "participants":[x for x in sys.argv[4].split("|") if x],
       "opened_at":sys.argv[5],"closed_at":None,"agenda":"","entries":[],
       "actions":[],"summary":"","log":sys.argv[6]}
json.dump(board,open(p,"w"),indent=2)
PY
fi

# ---- helpers -----------------------------------------------------
append_entry() { # agent type body
  python3 - "$BOARD" "$1" "$2" "$3" "$(date +%Y-%m-%d_%H%M)" <<'PY'
import json,sys
p,a,t,b,ts=sys.argv[1:6]
try:
    board=json.load(open(p))
except Exception:
    board={"meeting":"","meeting_state":"OPEN","participants":[],"entries":[],"actions":[],"log":""}
board["entries"].append({"agent":a,"ts":ts,"type":t,"body":b,"tags":[]})
json.dump(board,open(p,"w"),indent=2)
print(len(board["entries"]))
PY
}

# append message text to the shared context (log) file
ctx_append() { # speaker body
  {
    echo ""
    echo "### $1 ($(date '+%H:%M'))"
    echo ""
    echo "$2"
  } >> "$LOG"
}

# ---- TASK-C7-38 Gate-4 subsystem halt (audit R-5, CEO ruling) ------------
# Distinct invoke_agent return code for a Gate-4 halt. Callers capture the
# reply via $(...) and continue dispatching other agents on an empty/
# "(no reply)" reply (existing behavior — no dispatch restructuring); the
# participant dispatch sites below also log rc==GATE4_HALTED_RC explicitly
# as "agent unavailable, continue with others". It is NOT a ceremony
# failure: the ceremony continues and closes normally.
GATE4_HALTED_RC=86

# Append ONE Gate-4 entry per ceremony+agent to the intervention file
# (append-only: prior gates are never overwritten). Idempotency key is the
# leading HTML-comment marker line `gate4_halt ceremony=<name> agent=<id>`
# — file-based (not a shell variable) because invoke_agent always runs in
# a $(...) subshell, so in-memory state cannot survive between turns.
# Args: agent ceremony task failures sanitized_err_excerpt
gate4_append_intervention() {
  local _g_agent="$1" _g_cerem="$2" _g_task="$3" _g_fail="$4" _g_err="$5"
  local _g_file="$PROJECT/docs/strategy/user_intervention_needed.md"
  local _g_marker="<!-- gate4_halt ceremony=${_g_cerem} agent=${_g_agent} -->"
  mkdir -p "$(dirname -- "$_g_file")" 2>/dev/null || return 0
  if [ -f "$_g_file" ] && grep -Fq -- "$_g_marker" "$_g_file" 2>/dev/null; then
    return 0
  fi
  if [ ! -f "$_g_file" ]; then
    printf '# Human Intervention Required\n' > "$_g_file" 2>/dev/null || return 0
  fi
  {
    echo ""
    echo "---"
    echo ""
    echo "## Gate 4 — EMERGENCY DEADLOCK (subsystem halt) — $(date '+%Y-%m-%d')"
    echo ""
    echo "$_g_marker"
    echo ""
    echo "- **Gate type:** EMERGENCY_DEADLOCK_5_LOOPS (Gate 4, specs.md §7; TASK-C7-38 CEO subsystem-halt ruling)"
    echo "- **Date:** $(date '+%Y-%m-%d_%H%M')"
    echo "- **Ceremony:** $_g_cerem"
    echo "- **Agent:** $_g_agent"
    echo "- **Task:** $_g_task"
    echo "- **Failures:** $_g_fail (failures=$_g_fail)"
    echo "- **Last error (sanitized, ≤200 chars):** $_g_err"
    echo ""
    echo "## Context"
    echo "- $_g_agent reached failures=$_g_fail consecutive failures in ceremony $_g_cerem (task=$_g_task); Gate-4 subsystem halt: this agent/task invocation stopped retrying. Subsystem paused, ceremony continued — other agents were dispatched and the ceremony closed normally (no full-ceremony halt, TASK-C7-38 CEO ruling)."
    echo ""
    echo "## How to Resume"
    echo "- Founder/SM clears this Gate-4 entry after fixing the underlying failure (provider/model/agent configuration), then re-dispatches $_g_agent for $_g_task. No ceremony-wide restart is required; the paused subsystem resumes on re-dispatch."
  } >> "$_g_file" 2>/dev/null || true
}

# ---- TASK-C7-46 invoke ledger (schema v1; council ruling 2026-12-13 §7 fleet-cost gate) ----
# ONE JSONL row per invoke_agent ATTEMPT (retries included) at
# $CEREMONY_INVOKE_LEDGER (default $PROJECT/.agile_system/events/invoke-ledger.jsonl
# — a DIFFERENT stream from the UUID8 .json event ledger in the same dir:
# event-ledger readers load only *.json, so this file is invisible to them, and
# it inherits the .agile_system/* gitignore rule (runtime state, never source)).
# Row (exact field order): {schema:1, ts, invoke_id, ceremony_run_id, ceremony,
# phase, agent, attempt, trigger_reason, model_tier, wall_s, cpu_s, tokens,
# result, reply_present}. SEC-03: metadata ONLY — ids/counts/durations/result
# classes; NEVER prompt/reply/reporter text or secrets (every string field is
# charset-sanitized; ceremony-launch §22 proves a poison reply string cannot
# reach a row).
# Semantics:
#  - ts = attempt completion time (UTC ISO, result known). invoke_id is stable
#    across the retries of ONE invoke_agent call (`<run>:inv-<subshell-pid>` —
#    BASHPID differs per $(invoke_agent) subshell) so attempts group by invoke.
#  - trigger_reason: validated CEREMONY_TRIGGER_REASON env wins; else
#    sprint_cycle->sprint, exec_review->exec, micro_sync guard FIRE ->
#    guard_finding:<first-finding-class> (heartbeat-6h-active -> floor_6h),
#    micro_sync shadow would-skip -> shadow_would_skip, anything else manual.
#    The C7-45 guard persists CEREMONY_GUARD_TRIGGER before unsetting locals.
#  - model_tier = the exact --model route passed to `opencode run` ($MODEL);
#    ceremony-run applies no tier remapping (escalation-router tiers are
#    advisory log tags only, TASK-C7-42), so nothing else here is honest.
#  - cpu_s/tokens are null-not-invented in v1: tokens would be parsed from the
#    raw --format json NDJSON before parse-reply.py discards it, but no usage
#    shape is verified on this install (capture point = `$out` in invoke_agent,
#    pre-parse; a v2 concern), and child rusage is not reliably obtainable for
#    a timeout+command-substitution child in portable bash. telemetry-derive
#    propagates nulls (coverage counts + null sums), never zero-fills silently.
#  - result ∈ reply|no_reply|error_locked|error_other|timeout|gate4_halt|
#    skipped_budget (timeout = `timeout` rc 124, checked first; error_locked
#    = the existing "database is locked" stderr predicate; gate4_halt
#    overrides error_* on the halting attempt). reply_present uses the same
#    predicate callers apply to the parsed reply (non-empty, != "(no reply)"),
#    computed read-only per attempt from that attempt's raw output.
#  - Skipped dispatches: ONLY the in-invoke terminal case writes a row — when
#    the C7-21 deadline prevents an attempt inside invoke_agent, one
#    skipped_budget row (wall_s=0, attempt=<would-be>) is written. Caller-level
#    pre-dispatch skips (per-agent cap, non-participant, RAM-missing, turn-loop
#    and dispatch budget breaks) are NOT invokes and write NO row in v1: they
#    have no opencode attempt to measure, and inventing attempt=0 rows at those
#    sites would corrupt spawns/day. Guard SKIP ticks (C7-45 enforce, zero
#    invokes) therefore write ZERO rows — the AgentOps invariant, test-asserted.
#    OPENCODE_DRY_RUN returns before this path and writes nothing (explicit
#    exclusion: no spend, no attempt).
#  - Fail-soft: a failed append NEVER fails the ceremony — stderr WARN
#    `[invoke-ledger] WARN ...` + increment of the single-integer counter file
#    $CEREMONY_INVOKE_LEDGER_FAILURES (default
#    $PROJECT/.agile_system/invoke_ledger_write_failures; read-modify-write is
#    safe under the FD9 whole-ceremony flock + sequential invokes). Retention
#    v1: none enforced — append-only local file (gitignored); telemetry
#    derivation recomputes aggregates idempotently from all rows, operators
#    prune/archive manually if ever needed.
CEREMONY_INVOKE_LEDGER="${CEREMONY_INVOKE_LEDGER:-$PROJECT/.agile_system/events/invoke-ledger.jsonl}"
CEREMONY_INVOKE_LEDGER_FAILURES="${CEREMONY_INVOKE_LEDGER_FAILURES:-$PROJECT/.agile_system/invoke_ledger_write_failures}"
CEREMONY_RUN_ID="run-${RUN_START_EPOCH:-0}-$$"
CEREMONY_INVOKE_PHASE="${CEREMONY_INVOKE_PHASE:-invoke}"
CEREMONY_GUARD_TRIGGER="${CEREMONY_GUARD_TRIGGER:-}"
# TASK-C7-47: fenced guard-findings note for leader prompts — reset here
# (never inherited stale from a wrapper env); the micro_sync guard block
# below populates it, sprint/exec leave it empty.
CEREMONY_GUARD_FINDINGS_NOTE=""
case "${CEREMONY_TRIGGER_REASON:-}" in
  ''|floor_6h|sprint|exec|manual|shadow_would_skip|guard_finding:[a-z0-9]*) ;;
  *) echo "[ceremony-run] WARN invalid CEREMONY_TRIGGER_REASON='${CEREMONY_TRIGGER_REASON:-}' — deriving trigger_reason instead (TASK-C7-46)" >&2 ;;
esac

_ledger_clean() { # value -> charset-safe token (bash pattern substitution, no fork)
  local _v="${1:-}"
  _v="${_v//[^A-Za-z0-9_.:@\/-]/_}"
  printf '%s' "$_v"
}

invoke_trigger_reason() { # -> trigger_reason for ledger rows (validated env wins)
  local _t="${CEREMONY_TRIGGER_REASON:-}"
  case "$_t" in
    floor_6h|sprint|exec|manual|shadow_would_skip) printf '%s' "$_t"; return 0 ;;
    guard_finding:[a-z0-9]*)
      case "${_t#guard_finding:}" in
        [a-z0-9]*) printf '%s' "$_t"; return 0 ;;
      esac
      ;;
  esac
  case "${CEREM:-$NAME}" in
    sprint_cycle) printf 'sprint' ;;
    exec_review) printf 'exec' ;;
    micro_sync)
      case "${CEREMONY_GUARD_TRIGGER:-}" in
        '') printf 'manual' ;;
        *) printf '%s' "$CEREMONY_GUARD_TRIGGER" ;;
      esac
      ;;
    *) printf 'manual' ;;
  esac
}

_now_us() { # -> epoch microseconds (EPOCHREALTIME when available, else SECONDS)
  local _e="${EPOCHREALTIME:-}"
  case "$_e" in
    *.*)
      local _sec="${_e%%.*}" _frac="${_e##*.}"
      case "$_frac" in ''|*[!0-9]*) _frac=0 ;; esac
      while [ "${#_frac}" -lt 6 ]; do _frac="${_frac}0"; done
      _frac="${_frac:0:6}"
      printf '%s' $((_sec * 1000000 + 10#${_frac:-0}))
      ;;
    *) printf '%s' $((SECONDS * 1000000)) ;;
  esac
}

_invoke_wall_s() { # t0_us t1_us -> wall seconds as decimal string (ms precision)
  local _d=$(($2 - $1))
  [ "$_d" -lt 0 ] && _d=0
  printf '%d.%03d' $((_d / 1000000)) $(((_d % 1000000) / 1000))
}

invoke_ledger_note_failure() { # increment the single-integer write-failure counter (fail-soft)
  local _cf="${CEREMONY_INVOKE_LEDGER_FAILURES:-}" _n=0
  [ -n "$_cf" ] || return 0
  if [ -f "$_cf" ]; then _n="$(cat "$_cf" 2>/dev/null || echo 0)"; fi
  case "$_n" in ''|*[!0-9]*) _n=0 ;; esac
  while [ "${#_n}" -gt 1 ] && [ "${_n#0}" != "$_n" ]; do _n="${_n#0}"; done
  printf '%s\n' $((_n + 1)) > "$_cf" 2>/dev/null || true
  return 0
}

invoke_ledger_write() { # agent attempt result reply_present wall_s invoke_id (always rc 0)
  local _agent="${1:-unknown}" _attempt="${2:-0}" _result="${3:-no_reply}" _rp="${4:-0}" _wall="${5:-0}" _inv="${6:-${CEREMONY_RUN_ID}:inv-${BASHPID:-0}}"
  case "$_attempt" in ''|*[!0-9]*) _attempt=0 ;; esac
  case "$_rp" in 1) _rp=true ;; *) _rp=false ;; esac
  case "$_wall" in ''|*[!0-9.]*) _wall=0 ;; esac
  local _ts _line
  _ts="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || printf '1970-01-01T00:00:00Z')"
  _line="$(printf '{"schema":1,"ts":"%s","invoke_id":"%s","ceremony_run_id":"%s","ceremony":"%s","phase":"%s","agent":"%s","attempt":%s,"trigger_reason":"%s","model_tier":"%s","wall_s":%s,"cpu_s":null,"tokens":null,"result":"%s","reply_present":%s}' \
    "$_ts" \
    "$(_ledger_clean "$_inv")" \
    "$(_ledger_clean "$CEREMONY_RUN_ID")" \
    "$(_ledger_clean "${CEREM:-$NAME}")" \
    "$(_ledger_clean "${CEREMONY_INVOKE_PHASE:-invoke}")" \
    "$(_ledger_clean "$_agent")" \
    "$_attempt" \
    "$(_ledger_clean "$(invoke_trigger_reason)")" \
    "$(_ledger_clean "${MODEL:-unknown}")" \
    "$_wall" \
    "$(_ledger_clean "$_result")" \
    "$_rp")" || _line=""
  [ -n "$_line" ] || return 0
  mkdir -p "$(dirname -- "$CEREMONY_INVOKE_LEDGER")" 2>/dev/null || true
  if ! printf '%s\n' "$_line" >> "$CEREMONY_INVOKE_LEDGER" 2>/dev/null; then
    echo "[invoke-ledger] WARN write failed (ceremony continues): ledger=$CEREMONY_INVOKE_LEDGER agent=$(printf '%s' "$_agent" | tr -cd 'A-Za-z0-9_-') attempt=$_attempt result=$_result" >&2
    invoke_ledger_note_failure || true
  fi
  return 0
}

# invoke one agent via CLI, capture reply text (retries transient provider 503s)
invoke_agent() { # agent prompt -> prints reply text; rc=GATE4_HALTED_RC on Gate-4 halt
  local agent="$1" prompt="$2"
  if [ "${OPENCODE_DRY_RUN:-0}" = "1" ]; then
    echo "[dry-run:$agent] Acknowledged. Done: reviewed shared context. Doing: aligned with ceremony plan. Blocked: none."
    return 0
  fi
  # TASK-C7-46: one invoke_id per invoke_agent CALL, stable across its retries
  # (expanded here, in this subshell's body — BASHPID is this call's subshell).
  local _ledger_invoke_id="${CEREMONY_RUN_ID}:inv-${BASHPID:-$$}"
  # Log stderr so provider/network errors (e.g. socket closed) are visible instead of hidden.
  local errlog="${CEREMONY_ERRLOG:-$PROJECT/.agile_system/ceremony-run.err}"
  local out="" attempt=0
  local _gate4_halted=0 _gate_decision="" _gate_task="" _gate_err="" _scr_dir=""
  _scr_dir="${_CER_SCRIPT_DIR:-}"
  [ -n "$_scr_dir" ] || _scr_dir="$(dirname "$0")"
  # Default retries 5 (was 3): the Gate-4 threshold is 5 consecutive
  # failures, so a default of 3 could never reach it (TASK-C7-38). The
  # C7-21 deadline clamp still bounds wall-clock per attempt/backoff, and
  # transient recovery (locked-DB case: succeeds on attempt 3) is
  # unchanged — halt only fires when failures actually reach 5, and then
  # stops any retries beyond the threshold immediately.
  local _retries="${CEREMONY_AGENT_RETRIES:-5}"
  while [ "$attempt" -lt "$_retries" ]; do
    attempt=$((attempt+1))
    # TASK-C7-21 deadline: never start an attempt that cannot finish inside
    # the window (normal invokes: deadline-reserve; the closure invoke:
    # deadline-tail). The attempt timeout is clamped to what is actually
    # left, and backoff sleeps below count against the same SECONDS window
    # — elapsed is never reset by a retry.
    local _win="$(budget_window_remaining)"
    if [ "$_win" -le 0 ]; then
      budget_log_exhausted "$agent attempt=$attempt"
      # TASK-C7-46: terminal in-invoke skip row (attempt never dispatched).
      invoke_ledger_write "$agent" "$attempt" "skipped_budget" 0 "0" "$_ledger_invoke_id" || true
      break
    fi
    local _attempt_timeout="$AGENT_TIMEOUT"
    [ "$_attempt_timeout" -gt "$_win" ] && _attempt_timeout="$_win"
    local _err_before=0
    [ -f "$errlog" ] && _err_before=$(wc -c < "$errlog" 2>/dev/null || echo 0)
    local _t0_us="$(_now_us)"
    out="$(timeout "$_attempt_timeout" env -u LD_PRELOAD $OPENCODE run $OPENCODE_EXTRA --agent "$agent" --format json --auto "$prompt" 2>>"$errlog")"
    local _call_rc=$?
    local _t1_us="$(_now_us)"
    local _wall_s="$(_invoke_wall_s "$_t0_us" "$_t1_us")"
    local _seg=""
    if [ -f "$errlog" ]; then _seg="$(tail -c +$((_err_before+1)) "$errlog" 2>/dev/null || true)"; fi
    # TASK-C7-46: per-attempt parsed-reply predicate (identical to the caller
    # predicate on the final reply; read-only — stdout parse below unchanged)
    # + preliminary result class. The ledger row itself is written once per
    # attempt at the branch points below (gate4_halt overrides error_* there).
    local _att_reply="$(printf '%s\n' "$out" | python3 "$(dirname "$0")/parse-reply.py" 2>/dev/null || true)"
    local _reply_present=0
    if [ -n "$_att_reply" ] && [ "$_att_reply" != "(no reply)" ]; then _reply_present=1; fi
    local _result="error_other"
    if [ "$_call_rc" = "124" ]; then
      _result="timeout"
    elif [ -n "$out" ] && [ "$_reply_present" = "1" ]; then
      case "$out" in *'"type":"error"'*) _result="error_other" ;; *) _result="reply" ;; esac
    elif [ -n "$out" ]; then
      case "$out" in *'"type":"error"'*) _result="error_other" ;; *) _result="no_reply" ;; esac
    else
      case "$_seg" in *"database is locked"*) _result="error_locked" ;; *) _result="error_other" ;; esac
    fi
    # (--auto above: non-interactive bash perms would otherwise be auto-rejected -> agents error -> no reply)
    case "$out" in
      *'"type":"error"'*|"") 
        echo "[ceremony-run] $agent attempt $attempt yielded no text (provider busy/network/locked) — retrying" >&2
        # TASK-P2-02 escalation wiring: at 2/4/5 consecutive failures, log the
        # cognitive tier tag resolved by the escalation-router so an operator sees
        # "ESCALATION: ..." in the session log. Retry limits are NOT changed.
        case "$attempt" in
          2|4|5)
            ESC_TIER="$(node -e '
              const m = require(process.argv[1]);
              process.stdout.write(m.resolveModelTier(process.argv[2], Number(process.argv[3])));
            ' "$PROJECT/src/engine/escalation-router.js" "$agent" "$attempt" 2>/dev/null || true)"
            if [ -n "$ESC_TIER" ]; then
              echo "[ceremony-run] ESCALATION: $agent consecutive_failures=$attempt -> tier $ESC_TIER" >&2
              { echo ""; echo "### [ESCALATION] (auto)"; echo ""; echo "**$agent failed $attempt consecutive times — cognitive tier escalated to \`$ESC_TIER\` (TASK-P2-02).**"; } >> "$LOG" 2>/dev/null || true
            fi
            ;;
        esac
        # TASK-C7-38 Gate-4 subsystem halt (CEO ruling, audit R-5): consult
        # the escalation-router halt decision at EVERY failure count. On
        # halt: stop retrying THIS invocation (break — cheaper than the
        # backoff/retries it replaces, and inside the C7-21 deadline by
        # construction), log [GATE4_HALTED] to the session log, append the
        # (idempotent) Gate-4 entry to user_intervention_needed.md, and
        # return GATE4_HALTED_RC after parse-reply below. The ceremony
        # continues with other agents; warn-only escalation above at
        # 2/4 is preserved unchanged. Router resolution: project copy
        # first (absolutized $PROJECT, C7-34), else the sibling copy next
        # to this script; if neither yields a decision (node/router
        # unavailable), fall back to the specs §7 threshold attempt>=5.
        _gate_decision="$(node -e '
          const fs = require("fs");
          const cands = [process.argv[1], process.argv[2]];
          const p = cands.find(c => { try { return !!(c && fs.existsSync(c)); } catch (e) { return false; } });
          if (!p) { process.stdout.write(""); process.exit(0); }
          const m = require(p);
          if (typeof m.gate4Halt !== "function") { process.stdout.write(""); process.exit(0); }
          const d = m.gate4Halt(process.argv[3], Number(process.argv[4]));
          process.stdout.write(d && d.halt ? "1" : "0");
        ' "$PROJECT/src/engine/escalation-router.js" "$_scr_dir/../src/engine/escalation-router.js" "$agent" "$attempt" 2>/dev/null || true)"
        if [ -z "$_gate_decision" ] && [ "$attempt" -ge 5 ]; then _gate_decision="1"; fi
        if [ "$_gate_decision" = "1" ]; then
          _gate4_halted=1
          # Task id if known: explicit caller env wins; else the first
          # non-CLOSED board task assigned to this agent; else "unknown".
          if [ -n "${CEREMONY_GATE4_TASK_ID:-}" ]; then
            _gate_task="$CEREMONY_GATE4_TASK_ID"
          else
            _gate_task="$(node -e '
              const fs = require("fs");
              let out = "unknown";
              try {
                const b = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
                const ag = process.argv[2];
                const t = (b.tasks || []).find(x => x && x.id && (x.assignee || x.assigned_agent || "") === ag && String(x.state || x.status || "").toUpperCase() !== "CLOSED");
                if (t) out = String(t.id);
              } catch (e) { /* board unreadable -> unknown */ }
              process.stdout.write(out);
            ' "$PROJECT/.agile_system/board.json" "$agent" 2>/dev/null || true)"
          fi
          [ -n "$_gate_task" ] || _gate_task="unknown"
          _gate_task="$(printf '%s' "$_gate_task" | sed -E 's/[^A-Za-z0-9_.-]/_/g')"
          # Last error excerpt: this attempt's captured stderr segment only,
          # flattened, token-shaped material redacted, capped at 200 chars.
          _gate_err="$(printf '%s' "${_seg:-}" | tr '\n\r\t' '   ' | sed -E 's/(gho_|github_pat_|ghp_|Bearer[[:space:]]+)[A-Za-z0-9_.-]+/\1<redacted>/g; s/[A-Za-z0-9_-]{40,}/<redacted>/g' | cut -c1-200)"
          [ -n "$_gate_err" ] || _gate_err="(no stderr captured for failing attempt)"
          echo "[ceremony-run] GATE4_HALTED: $agent task=$_gate_task failures=$attempt — subsystem halt (TASK-C7-38): stopping retries for this invocation, ceremony continues with other agents" >&2
          { echo ""; echo "### [GATE4_HALTED] $agent task=$_gate_task failures=$attempt"; echo ""; echo "**Gate-4 subsystem halt (TASK-C7-38): $agent stopped retrying after $attempt consecutive failures — subsystem paused, ceremony continued with other agents. See docs/strategy/user_intervention_needed.md.**"; } >> "$LOG" 2>/dev/null || true
          gate4_append_intervention "$agent" "${CEREM:-$NAME}" "$_gate_task" "$attempt" "$_gate_err"
          # TASK-C7-46: the halting attempt's row is gate4_halt (overrides error_*)
          _result="gate4_halt"
          invoke_ledger_write "$agent" "$attempt" "$_result" "$_reply_present" "$_wall_s" "$_ledger_invoke_id" || true
          break
        fi
        local _slp="${CEREMONY_RETRY_SLEEP:-15}"
        case "$_seg" in *"database is locked"*) echo "[ceremony-run] $agent attempt $attempt database is locked — extended backoff" >&2; _slp=$((_slp * attempt + 10));; esac
        # TASK-C7-21: the backoff sleep counts against the deadline — if it
        # would cross the window, abandon retries now (BUDGET_EXHAUSTED)
        # instead of sleeping into the closure reserve (#66 locked backoff
        # arithmetic itself is unchanged while budget remains).
        if [ "$attempt" -lt "$_retries" ]; then
          if [ "$(budget_window_remaining)" -le "$_slp" ]; then
            budget_log_exhausted "$agent retry-backoff attempt=$attempt"
            # TASK-C7-46: this failed attempt still gets its row (error_*);
            # budget only stops FURTHER retries (no skipped_budget row here).
            invoke_ledger_write "$agent" "$attempt" "$_result" "$_reply_present" "$_wall_s" "$_ledger_invoke_id" || true
            break
          fi
          sleep "$_slp"
        fi
        # TASK-C7-46: failed attempt row (retry continues or retries exhausted)
        invoke_ledger_write "$agent" "$attempt" "$_result" "$_reply_present" "$_wall_s" "$_ledger_invoke_id" || true
        ;;
      *)
        # TASK-C7-46: dispatched attempt row (reply / no_reply / timeout w/ text)
        invoke_ledger_write "$agent" "$attempt" "$_result" "$_reply_present" "$_wall_s" "$_ledger_invoke_id" || true
        break
        ;;
    esac
  done
  printf '%s\n' "$out" | python3 "$(dirname "$0")/parse-reply.py"
  local _inv_rc=$?
  # TASK-C7-38: a Gate-4 halt returns the distinct GATE4_HALTED_RC (agent
  # unavailable — dispatch continues with other agents; the printed reply
  # above is "(no reply)" for the failed invocation). Any other outcome
  # keeps parse-reply's own status, exactly as before.
  if [ "$_gate4_halted" = "1" ]; then return "$GATE4_HALTED_RC"; fi
  return "$_inv_rc"
}

# scan context file: print unconsumed mentions @agent (one per line)
scan_mentions() { # -> lines of agent ids
  python3 - "$LOG" <<'PY'
import sys,re
try:
    t=open(sys.argv[1]).read()
except Exception:
    sys.exit(0)
# unconsumed: @name where name is NOT followed by another name-char or '#'
# (prevents matching prefixes inside already-consumed @name# tokens)
m=re.findall(r'@([A-Za-z0-9_-]+)(?![A-Za-z0-9_#-])', t)
for a in dict.fromkeys(m):
    print(a)
PY
}

# mark ALL unconsumed mentions of a given agent as consumed (@agent -> @agent#)
mark_consumed() { # agent
  python3 - "$LOG" "$1" <<'PY'
import sys,re
f,a=sys.argv[1],sys.argv[2]
t=open(f).read()
n=re.sub(r'@'+re.escape(a)+r'(?![A-Za-z0-9_#-])', '@'+a+'#', t)
if n!=t:
    open(f,'w').write(n)
    print("marked %s#" % a)
else:
    print("no pending %s" % a)
PY
}

# ---- TASK-C7-45/C7-47 IDLE-CEREMONY GUARD v2 (micro_sync only) ----------
# Hourly micro_sync on an empty queue used to spawn full opencode agent
# invocations (battery). Guard v2 (council ruling 2026-12-13 §1-7,
# docs/strategy/council-chat-2026-12-13.md; deterministic core in
# scripts/lib/guard-v2.js):
#   1. sync-pull-first: `github-project-sync.js --pull` DRY-RUN fetch,
#      timeout-bounded (CEREMONY_GUARD_PULL_TIMEOUT_S, default 120s),
#      stdout/stderr captured to .agile_system/guard_pull.log. DEVIATION
#      (STOP condition, documented in guard-v2.js): pull-APPLY sits behind
#      the adapter's Gate-2 --apply double-gate, which an unattended tick
#      must not self-grant — so the guard fetches (dry-run) and compares
#      fetched_hash vs the board hash re-read after the pull; divergence
#      is a finding that fires the full ceremony. Pull failure/timeout/
#      missing fetched_hash => pull_failed finding => FIRE (fail-open).
#   2. Typed findings (guard-v2 evaluate; thresholds documented there):
#      active/acceptance/blocked-on-po/starved/revenue/board+PR hashes/
#      inbox_delta/churn_spike/pull/dag/quota/telemetry/6h-floor.
#      Bare SPRINT_BACKLOG_REFINEMENT backlog NEVER triggers by itself.
#   3. Durable queue: findings append to .agile_system/guard_findings.jsonl
#      (metadata+ids only, SEC-03); guard baselines + the 6h clock advance
#      ONLY in the phase-3 ceremony_ack (guard-v2 ack) after a full
#      ceremony closes. Unacked findings re-fire next tick.
#   4. Hooks EVERY tick (incl. SKIP): DAG (in evaluate), telemetry-derive,
#      workload-continuity, record-close watermark sweep, mission regen.
#   5. Positive receipt: .agile_system/guard_receipt.json written every
#      tick {ts, mode, pull_ok, fetched_board_hash, findings[], hooks_ran[],
#      verdict: fire|would_skip, ...}. Enforce-mode SKIP is allowed ONLY
#      when the final receipt is writable AND pull_ok AND fetched hash ==
#      board hash re-read AND findings (incl. unacked) are empty AND every
#      hook ran ok. Any missing/failed piece => full ceremony.
#   6. Mission freshness: every tick regenerates dashboard/mission.html
#      (status strip from the receipt); generator failure overwrites it
#      with a minimal STALE/FAIL page — never retain the last green page.
#   7. Shadow semantics preserved (C7-45): default CEREMONY_GUARD_MODE=
#      shadow logs would-fire/would-skip + runs hooks + writes the
#      receipt, but the full ceremony STILL fires. Enforce only after
#      SM flips post-72h shadow criteria (never flipped by this code).
# Placement: after flock (top of file) + $LOG resolved, before Phase-0/1.
# sprint_cycle NOT guarded this run (its work definition differs).
if [ "$CEREM" = "micro_sync" ] && [ "${OPENCODE_DRY_RUN:-0}" != "1" ]; then
  _g_script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd)"
  _g_mode="${CEREMONY_GUARD_MODE:-shadow}"
  case "$_g_mode" in
    shadow|enforce) ;;
    *) echo "[guard] WARN unknown CEREMONY_GUARD_MODE=$_g_mode — defaulting shadow" >>"$LOG"; _g_mode="shadow" ;;
  esac
  _g_guard_js=""
  if [ -n "$_g_script_dir" ] && [ -f "$_g_script_dir/lib/guard-v2.js" ]; then
    _g_guard_js="$_g_script_dir/lib/guard-v2.js"
  elif [ -f "$PROJECT/scripts/lib/guard-v2.js" ]; then
    _g_guard_js="$PROJECT/scripts/lib/guard-v2.js"
  fi
  _g_pr_hash="null"
  if command -v gh >/dev/null 2>&1; then
    _g_pr_out="$(cd "$PROJECT" 2>/dev/null && timeout 20 gh pr list --state open --json number,headRefName,title --limit 50 2>/dev/null || true)"
    if [ -n "$_g_pr_out" ]; then
      _g_pr_hash="$(printf '%s' "$_g_pr_out" | sha256sum 2>/dev/null | cut -d' ' -f1)"
      [ -n "$_g_pr_hash" ] || _g_pr_hash="null"
    fi
  fi
  # --- 1. sync-pull-first (dry-run fetch; deviation documented above) ---
  _g_pull_ok=0; _g_fetched_hash=""
  _g_sync_js=""
  if [ -f "$PROJECT/scripts/github-project-sync.js" ]; then
    _g_sync_js="$PROJECT/scripts/github-project-sync.js"
  elif [ -n "$_g_script_dir" ] && [ -f "$_g_script_dir/github-project-sync.js" ]; then
    _g_sync_js="$_g_script_dir/github-project-sync.js"
  fi
  _g_pull_timeout="${CEREMONY_GUARD_PULL_TIMEOUT_S:-120}"
  case "$_g_pull_timeout" in ''|*[!0-9]*) _g_pull_timeout=120 ;; esac
  [ "$_g_pull_timeout" -lt 1 ] && _g_pull_timeout=120
  if [ -n "$_g_sync_js" ] && command -v node >/dev/null 2>&1; then
    _g_pull_out="$(timeout "$_g_pull_timeout" node "$_g_sync_js" --project-root "$PROJECT" --pull 2>&1)"
    _g_pull_rc=$?
    { echo "--- guard pull $(date -u +%Y-%m-%dT%H:%M:%SZ) rc=$_g_pull_rc ---"; printf '%s\n' "$_g_pull_out"; } >>"$PROJECT/.agile_system/guard_pull.log" 2>/dev/null || true
    if [ "$_g_pull_rc" = "0" ]; then
      _g_fetched_hash="$(printf '%s' "$_g_pull_out" | grep -o 'fetched_hash=[0-9a-f]*' | head -n 1 | cut -d= -f2)"
      if [ -n "$_g_fetched_hash" ]; then _g_pull_ok=1; fi
    fi
    unset _g_pull_out _g_pull_rc
  fi
  # --- 2. typed findings (guard-v2 evaluate; appends durable queue) ---
  _g_out=""
  if [ -n "$_g_guard_js" ]; then
    _g_out="$(GUARD_PULL_OK="$_g_pull_ok" GUARD_FETCHED_HASH="$_g_fetched_hash" GUARD_PR_HASH="$_g_pr_hash" CEREMONY_RUN_ID="$CEREMONY_RUN_ID" node "$_g_guard_js" evaluate --project-root "$PROJECT" --script-dir "${_g_script_dir:-$PROJECT/scripts}" 2>>"$LOG")"
  fi
  _g_kv() { printf '%s' "$_g_out" | grep "^$1=" | head -1 | cut -d= -f2-; }
  _g_candidate="$(_g_kv VERDICT)"; _g_findings="$(_g_kv FINDINGS)"; _g_classes="$(_g_kv CLASSES)"
  _g_dag="$(_g_kv DAG)"; _g_board="$(_g_kv BOARD_HASH)"; _g_pr_out_hash="$(_g_kv PR_HASH)"
  _g_inbox="$(_g_kv INBOX)"; _g_now="$(_g_kv NOW)"; _g_active="$(_g_kv ACTIVE_N)"
  _g_next_floor="$(_g_kv NEXT_FLOOR_DUE)"; _g_ids="$(_g_kv IDS)"
  [ -n "$_g_pr_out_hash" ] && _g_pr="$_g_pr_out_hash" || _g_pr="$_g_pr_hash"
  [ -n "$_g_next_floor" ] || _g_next_floor="none"
  _g_eval_failed=0
  case "$_g_candidate" in would_skip|fire) ;; *) _g_eval_failed=1 ;; esac
  if [ "$_g_eval_failed" = "1" ]; then
    echo "[guard] WARN guard-v2 evaluate failed — fail-open (full ceremony)" | tee -a "$LOG" >&2
    _g_candidate="fire"; _g_findings="failopen_guard_program_failed:"; _g_classes="pull_failed"
    _g_dag="error"; _g_board="none"; _g_inbox="0"; _g_active="0"; _g_ids=""
    _g_next_floor="none"; _g_pull_ok=0; _g_fetched_hash=""
    _g_now="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
  fi
  _g_would="would-fire"; [ "$_g_candidate" = "would_skip" ] && _g_would="would-skip"
  _g_verdict_display="FIRE"; [ "$_g_candidate" = "would_skip" ] && _g_verdict_display="SKIP"
  echo "[guard] micro_sync verdict=$_g_verdict_display mode=$_g_mode would=$_g_would findings=$_g_findings dag=$_g_dag active=$_g_active pull_ok=$_g_pull_ok" >>"$LOG"
  # --- 4. deterministic hooks (every tick, warn-only individually) ---
  _g_hooks=""
  _g_add_hook() { _g_hooks="${_g_hooks:+$_g_hooks,}$1"; }
  _g_hook_has() { case ",$_g_hooks," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }
  if [ "$_g_eval_failed" != "1" ] && [ -n "$_g_dag" ]; then _g_add_hook dag; fi
  echo "[guard] idle hook: telemetry derive" >>"$LOG"
  if node "$_g_script_dir/telemetry-derive.js" --project-root "$PROJECT" >>"$LOG" 2>&1; then
    echo "[guard] idle hook telemetry-derive: ok" >>"$LOG"
    _g_add_hook telemetry_derive
    G_STATE="$PROJECT/.agile_system/micro_guard_state.json" G_NOW="$_g_now" python3 - <<'PY' 2>/dev/null || true
import json, os
path = os.environ["G_STATE"]
try:
    st = json.load(open(path)); st["last_derive_at"] = os.environ["G_NOW"]
    tmp = path + ".tmp"; open(tmp, "w").write(json.dumps(st, indent=1) + "\n"); os.rename(tmp, path)
except Exception: pass
PY
  else
    echo "[guard] idle hook telemetry-derive: WARN failed (warn-only)" >>"$LOG"
  fi
  echo "[guard] idle hook: workload-continuity" >>"$LOG"
  if node "$_g_script_dir/workload-continuity.js" --project-root "$PROJECT" >>"$LOG" 2>&1; then
    _g_add_hook workload_continuity
  else
    echo "[guard] idle hook workload-continuity: WARN failed (warn-only)" >>"$LOG"
  fi
  if [ -n "$_g_guard_js" ]; then
    if node "$_g_guard_js" sweep --project-root "$PROJECT" >>"$LOG" 2>&1; then
      _g_add_hook record_close_sweep
    else
      echo "[guard] idle hook record-close sweep: WARN failed (warn-only)" >>"$LOG"
    fi
  fi
  # --- 5. positive receipt (2-phase: provisional pre-mission, final) ---
  _g_write_receipt() { # $1=verdict(would_skip|fire) $2=action(skip|fire) $3=strip_verdict
    G_RECEIPT="$PROJECT/.agile_system/guard_receipt.json" \
    G_PENDING="$PROJECT/.agile_system/guard_pending.json" \
    G_MODE="$_g_mode" G_NOW="$_g_now" G_PULL_OK="$_g_pull_ok" \
    G_FETCHED="${_g_fetched_hash:-}" G_BOARD="${_g_board:-none}" G_DAG="${_g_dag:-error}" \
    G_HOOKS="$_g_hooks" G_VERDICT="$1" G_ACTION="$2" G_STRIP="$3" \
    G_NEXT_FLOOR="$_g_next_floor" G_RUN="$CEREMONY_RUN_ID" \
    G_ACTIVE="${_g_active:-0}" G_INBOX="${_g_inbox:-0}" \
    python3 - <<'PY'
import json, os, sys
path = os.environ["G_RECEIPT"]
findings = []
try:
    pend = json.load(open(os.environ["G_PENDING"]))
    for f in pend.get("findings") or []:
        if not isinstance(f, dict): continue
        row = {"id": f.get("id"), "class": f.get("class"), "source": f.get("source"),
               "entity_refs": f.get("entity_refs") or []}
        if f.get("escalation"): row["escalation"] = f["escalation"]
        findings.append(row)
except Exception:
    findings = []
try:
    hooks = [h for h in os.environ.get("G_HOOKS", "").split(",") if h]
except Exception:
    hooks = []
try:
    active = int(os.environ.get("G_ACTIVE") or 0)
except Exception:
    active = 0
try:
    inbox = int(os.environ.get("G_INBOX") or 0)
except Exception:
    inbox = 0
receipt = {
    "ts": os.environ.get("G_NOW", ""),
    "mode": os.environ.get("G_MODE", "shadow"),
    "pull_ok": os.environ.get("G_PULL_OK") == "1",
    "fetched_board_hash": os.environ.get("G_FETCHED") or None,
    "board_hash": os.environ.get("G_BOARD"),
    "findings": findings,
    "hooks_ran": hooks,
    "verdict": os.environ.get("G_VERDICT", "fire"),
    "action": os.environ.get("G_ACTION", "fire"),
    "strip_verdict": os.environ.get("G_STRIP", "FULL"),
    "next_floor_due": None if os.environ.get("G_NEXT_FLOOR") in ("", "none") else os.environ.get("G_NEXT_FLOOR"),
    "ceremony_run_id": os.environ.get("G_RUN", ""),
    "dag": os.environ.get("G_DAG", "error"),
    "active_n": active,
    "inbox_total": inbox,
}
os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
open(tmp, "w").write(json.dumps(receipt, indent=1) + "\n")
os.rename(tmp, path)
PY
  }
  _g_hooks_pre_ok=0
  if _g_hook_has dag && _g_hook_has telemetry_derive && _g_hook_has workload_continuity && _g_hook_has record_close_sweep; then
    _g_hooks_pre_ok=1
  fi
  if [ "$_g_candidate" = "would_skip" ] && [ "$_g_mode" = "enforce" ] && [ "$_g_hooks_pre_ok" = "1" ]; then
    _g_strip="SKIP"
  elif [ "$_g_candidate" = "would_skip" ]; then
    _g_strip="FULL"
  else
    _g_strip="FINDING"
  fi
  _g_receipt_prov_ok=0
  _g_write_receipt "$_g_candidate" "fire" "$_g_strip" && _g_receipt_prov_ok=1
  # --- 6. mission regeneration (failure => FAIL page, never stale green) ---
  _g_mission_js=""
  if [ -f "$PROJECT/scripts/generate-mission-page.js" ]; then
    _g_mission_js="$PROJECT/scripts/generate-mission-page.js"
  elif [ -n "$_g_script_dir" ] && [ -f "$_g_script_dir/generate-mission-page.js" ]; then
    _g_mission_js="$_g_script_dir/generate-mission-page.js"
  fi
  if [ -n "$_g_mission_js" ] && node "$_g_mission_js" --project-root "$PROJECT" >>"$LOG" 2>&1; then
    _g_add_hook mission_regen
    echo "[guard] idle hook mission-regen: ok" >>"$LOG"
  else
    echo "[guard] idle hook mission-regen: WARN failed — overwriting mission.html with STALE/FAIL page (warn-only)" >>"$LOG"
    mkdir -p "$PROJECT/dashboard" 2>/dev/null || true
    {
      echo '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>mission — STALE/FAIL</title></head><body id="mission">'
      echo "<section id=\"guard-strip\"><p>Guard: generated_at=${_g_now} · verdict=<strong>FAIL</strong> · findings=unavailable · pull=$( [ "$_g_pull_ok" = "1" ] && echo OK || echo FAIL ) · next_floor_due=${_g_next_floor} · STALE/FAIL — mission regeneration failed this guard tick; do not trust this snapshot.</p></section>"
      echo '</body></html>'
    } > "$PROJECT/dashboard/mission.html" 2>/dev/null || true
  fi
  # --- final verdict: positive-receipt SKIP gate ---
  _g_final_would_skip=0
  if [ "$_g_candidate" = "would_skip" ] && [ "$_g_hooks_pre_ok" = "1" ] && _g_hook_has mission_regen; then
    _g_final_would_skip=1
  fi
  if [ "$_g_final_would_skip" = "1" ]; then
    _g_final_verdict="would_skip"
    if [ "$_g_mode" = "enforce" ]; then _g_final_action="skip"; _g_strip="SKIP"; else _g_final_action="fire"; _g_strip="FULL"; fi
  else
    _g_final_verdict="fire"; _g_final_action="fire"
    if [ "$_g_candidate" = "would_skip" ]; then _g_strip="FULL"; else _g_strip="FINDING"; fi
  fi
  _g_receipt_ok=0
  _g_write_receipt "$_g_final_verdict" "$_g_final_action" "$_g_strip" && _g_receipt_ok=1
  if [ "$_g_receipt_ok" != "1" ]; then
    echo "[guard] WARN guard_receipt not writable — positive-receipt gate fails open (full ceremony)" | tee -a "$LOG" >&2
    _g_final_would_skip=0; _g_final_action="fire"; _g_final_verdict="fire"
  fi
  if [ "$_g_final_would_skip" = "1" ]; then _g_would="would-skip"; else _g_would="would-fire"; fi
  # Guard bookkeeping (baselines + 6h clock advance ONLY via phase-3 ack).
  G_STATE="$PROJECT/.agile_system/micro_guard_state.json" G_NOW="$_g_now" G_MODE="$_g_mode" \
  G_WOULD="$_g_would" G_PULL_OK="$_g_pull_ok" G_FETCHED="${_g_fetched_hash:-}" \
  python3 - <<'PY' 2>/dev/null || true
import json, os
path = os.environ["G_STATE"]; st = {}
try: st = json.load(open(path))
except Exception: st = {}
st["last_check_at"] = os.environ["G_NOW"]
st["guard_mode"] = os.environ.get("G_MODE", "shadow")
st["last_would_verdict"] = os.environ.get("G_WOULD", "")
st["last_pull_ok"] = os.environ.get("G_PULL_OK") == "1"
st["last_fetched_hash"] = os.environ.get("G_FETCHED") or None
os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
open(tmp, "w").write(json.dumps(st, indent=1) + "\n"); os.rename(tmp, path)
PY
  _g_heartbeat() { # $1 = SKIP|WOULD-SKIP heartbeat token
    echo "$_g_now $1 dag=$_g_dag board=${_g_board:0:12} pr=${_g_pr:0:12} inbox=$_g_inbox active=$_g_active pull_ok=$_g_pull_ok" \
      >>"$PROJECT/.agile_system/micro_guard_heartbeat.log" 2>/dev/null || true
  }
  _g_ts="$(date +%Y-%m-%d_%H%M)"
  if [ "$_g_final_would_skip" = "1" ] && [ "$_g_mode" = "enforce" ]; then
    {
      echo ""
      echo "### [SKIP-CEREMONY] micro_sync guard-idle ($_g_ts) mode=enforce findings=none dag=$_g_dag board_hash=${_g_board:0:12} pr_hash=${_g_pr:0:12} inbox=$_g_inbox active=$_g_active pull_ok=$_g_pull_ok hooks=$_g_hooks receipt=guard_receipt.json"
      echo "[guard] idle: deterministic hooks only — zero agent invocations"
    } >>"$LOG"
    _g_heartbeat SKIP
    echo "[ceremony-run] micro_sync guard-idle — skipped agent invocations (findings=none, dag=$_g_dag)" >&2
    exit 0
  fi
  if [ "$_g_final_would_skip" = "1" ]; then
    {
      echo ""
      echo "### [GUARD-SHADOW] micro_sync would-skip ($_g_ts) mode=shadow findings=none dag=$_g_dag board_hash=${_g_board:0:12} pr_hash=${_g_pr:0:12} inbox=$_g_inbox active=$_g_active (enforcing nothing — full ceremony fires)"
    } >>"$LOG"
    _g_heartbeat WOULD-SKIP
    echo "[ceremony-run] micro_sync guard shadow would-skip logged — full ceremony fires (shadow mode)" >&2
  fi
  # Targeted-dispatch note for leader prompts (fenced UNTRUSTED; CEREMONY_
  # GUARD_FINDINGS_NOTE is a global reset at the ledger block, never unset).
  if [ -n "$_g_guard_js" ] && [ "$_g_eval_failed" != "1" ]; then
    CEREMONY_GUARD_FINDINGS_NOTE="$(node "$_g_guard_js" note --project-root "$PROJECT" 2>/dev/null || true)"
  fi
  # TASK-C7-46 trigger_reason classification (persisted for ledger rows):
  # FIRE -> guard_finding:<first-finding-class> (heartbeat_6h_active ->
  # floor_6h); shadow would-skip -> shadow_would_skip. Enforce SKIP exits
  # above and never reaches this — zero invokes, zero ledger rows.
  if [ "$_g_final_would_skip" = "1" ]; then
    CEREMONY_GUARD_TRIGGER="shadow_would_skip"
  else
    _g_first="$(printf '%s' "$_g_classes" | cut -d, -f1)"
    case "$_g_first" in
      heartbeat_6h_active) CEREMONY_GUARD_TRIGGER="floor_6h" ;;
      ''|none) CEREMONY_GUARD_TRIGGER="manual" ;;
      *) CEREMONY_GUARD_TRIGGER="guard_finding:$_g_first" ;;
    esac
    unset _g_first
  fi
  unset _g_script_dir _g_mode _g_guard_js _g_pr_hash _g_pr_out _g_out _g_candidate _g_final_would_skip _g_final_verdict _g_final_action \
    _g_findings _g_classes _g_ids _g_dag _g_board _g_pr _g_inbox _g_now _g_active _g_ts _g_pull_ok _g_fetched_hash _g_sync_js \
    _g_pull_timeout _g_hooks _g_hooks_pre_ok _g_strip _g_receipt_prov_ok _g_receipt_ok _g_mission_js _g_next_floor _g_eval_failed \
    _g_would _g_verdict_display _g_pr_out_hash
  unset -f _g_kv _g_add_hook _g_hook_has _g_write_receipt _g_heartbeat 2>/dev/null || true
fi

# ---- phase 0: DAG PRE-RUN GUARD (TASK-C7-37, audit R-3; CEO ruling: ADVISORY) ----
# CEO Cycle-10 ruling (binding): the DAG guard is ADVISORY, never hard-fail.
# Rationale: 24/7 unattended ceremonies must never halt wholesale on a
# board-data error. Failure mode = loud [DAG_INVALID] log section +
# structured marker (.agile_system/dag_dispatch_plan.json) + DAG_INVALID
# audit event (event-store appendEvent) + skip ONLY tasks in/under the
# invalid component (cycle members, dangling-dependent tasks, and their
# transitive dependents) this ceremony; the ceremony proceeds for the rest.
# Dangling depends_on (missing task id): that edge is unsatisfied, so the
# dependent task is skipped this ceremony (not the whole board).
# topologicalSort is consumed here (first production consumer): ready tasks
# are ordered dependencies-first (stable board-order traversal) and the
# order is injected into leader/participant/closure/dispatch prompts below
# and used to sequence the Phase-4 participant dispatch (assignees of
# earlier ready tasks dispatch first). Runs BEFORE the leader open (true
# pre-run) so the plan exists for every prompt; replaces the old post-loop
# warning-only Phase 2.5 (TASK-P1-02). All failures are warn-and-continue:
# no node/module/board error may abort the ceremony. Event choice: the
# event-store exposes a generic async appendEvent(type, agent, payload,
# {baseDir}) (CEREMONY_CLOSED precedent below), so DAG_INVALID uses it
# directly — no sync-adapter copy needed. Engine modules resolve project
# copy first ($PROJECT/src/engine, absolutized by C7-34), else the sibling
# copy next to this script (mirrors the estimation/telemetry hook sourcing).
DAG_PLAN_FILE="$PROJECT/.agile_system/dag_dispatch_plan.json"
DAG_VALID=1
DAG_ORDER_TEXT="none"
DAG_SKIPPED_TEXT="none"
_CER_SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"
node - "$PROJECT" "$CEREM" "$_CER_SCRIPT_DIR" "${OPENCODE_DRY_RUN:-0}" "$DAG_PLAN_FILE" <<'NODE' >>"$LOG" 2>&1 || true
const fs = require('fs');
const path = require('path');
const root = process.argv[2];
const ceremony = process.argv[3] || 'ceremony';
const scriptDir = process.argv[4] || '';
const dryRun = process.argv[5] === '1';
const planFile = process.argv[6];
function loadEngine(name) {
  const cands = [path.join(root, 'src/engine', name)];
  if (scriptDir) cands.push(path.join(scriptDir, '..', 'src/engine', name));
  for (const c of cands) { if (fs.existsSync(c)) return require(c); }
  throw new Error('module not found: ' + name + ' (tried ' + cands.join(', ') + ')');
}
function writePlan(plan) {
  try {
    fs.mkdirSync(path.dirname(planFile), { recursive: true });
    fs.writeFileSync(planFile, JSON.stringify(plan, null, 2) + '\n');
  } catch (e) { /* structured marker is best-effort */ }
}
(async () => {
  try {
    const { validateTaskDAG, topologicalSort } = loadEngine('dag-validator.js');
    // Unreadable board -> throws to the outer catch (loud "DAG guard skipped",
    // ceremony still continues) rather than masquerading as an empty graph.
    const board = JSON.parse(fs.readFileSync(path.join(root, '.agile_system/board.json'), 'utf8'));
    const tasks = (board.tasks || []).map(t => ({ id: t.id, depends_on: t.depends_on || [] })).filter(t => t.id);
    const present = new Map(tasks.map(t => [t.id, t]));
    const dangling = [];
    const danglingSet = new Set();
    for (const t of tasks) {
      const missing = (t.depends_on || []).filter(d => !present.has(d));
      if (missing.length) { dangling.push({ task: t.id, missing }); danglingSet.add(t.id); }
    }
    // Cycle members via the validator's documented error path, iterated so
    // disjoint cycles are all collected (each pass removes >=1 member).
    const cycleMembers = new Set();
    const cycles = [];
    let remaining = tasks.map(t => ({ id: t.id, depends_on: t.depends_on || [] }));
    for (;;) {
      try { validateTaskDAG(remaining); break; }
      catch (e) {
        const m = /detected:\s*(.+)$/m.exec(e.message || '');
        const pathIds = m ? m[1].split('→').map(s => s.trim()).filter(Boolean) : [];
        const uniq = [...new Set(pathIds)].filter(id => present.has(id));
        if (!uniq.length) {
          remaining.forEach(t => cycleMembers.add(t.id));
          cycles.push(pathIds.join(' → ') || e.message);
          remaining = [];
          break;
        }
        cycles.push(uniq.join(' → '));
        uniq.forEach(id => cycleMembers.add(id));
        const rm = new Set(uniq);
        remaining = remaining.filter(t => !rm.has(t.id));
        if (!remaining.length) break;
      }
    }
    // Transitive dependents of any seed (cycle member or dangling-dependent)
    // are "in/under the invalid component" and skipped with it.
    const dependents = new Map();
    for (const t of tasks) for (const d of (t.depends_on || [])) {
      if (!present.has(d)) continue;
      if (!dependents.has(d)) dependents.set(d, []);
      dependents.get(d).push(t.id);
    }
    const skippedSet = new Set([...cycleMembers, ...danglingSet]);
    const queue = [...skippedSet];
    while (queue.length) {
      const cur = queue.pop();
      for (const dep of (dependents.get(cur) || [])) {
        if (!skippedSet.has(dep)) { skippedSet.add(dep); queue.push(dep); }
      }
    }
    const skipped = tasks.filter(t => skippedSet.has(t.id)).map(t => t.id);
    const ready = tasks.filter(t => !skippedSet.has(t.id));
    let order = [];
    let topoError = null;
    try { order = topologicalSort(ready); }
    catch (e) {
      topoError = e.message;
      console.log('### [DAG_INVALID] (auto) — ADVISORY (TASK-C7-37)\n\n**[DAG GUARD WARNING] ' + e.message + ' — ceremony continues (advisory, not hard-fail).**');
      order = [];
    }
    const invalid = cycleMembers.size > 0 || dangling.length > 0 || !!topoError;
    const plan = {
      version: 1,
      policy: 'advisory-skip-affected-only (TASK-C7-37 CEO ruling)',
      generated_at: new Date().toISOString(),
      ceremony,
      valid: !invalid,
      task_count: tasks.length,
      cycles,
      cycle_members: tasks.filter(t => cycleMembers.has(t.id)).map(t => t.id),
      dangling,
      skipped,
      order,
      topo_error: topoError
    };
    writePlan(plan);
    if (!invalid) {
      console.log('### [DAG GUARD] (auto)\n\nDependency graph valid — no cycles across ' + tasks.length + ' board tasks. (TASK-P1-02; TASK-C7-37 advisory pre-run)\n- Dispatch order (topologicalSort, dependencies first): ' + (order.join(' → ') || 'none') + '\n- Skipped this ceremony: none');
    } else {
      const cyc = cycles.length ? cycles.join('; ') : 'none';
      const dang = dangling.length ? dangling.map(d => d.task + ' → missing [' + d.missing.join(', ') + ']').join('; ') : 'none';
      console.log('### [DAG_INVALID] (auto) — ADVISORY (TASK-C7-37)\n\n**[DAG GUARD WARNING] Invalid board dependency graph — ceremony continues (ADVISORY per CEO ruling, not hard-fail). Skipping ONLY affected tasks this ceremony; all other tasks dispatch normally.**\n- Cycles: ' + cyc + '\n- Dangling depends_on: ' + dang + '\n- SKIPPED_THIS_CEREMONY: ' + (skipped.join(', ') || 'none') + '\n- Dispatch order (remaining ready tasks): ' + (order.join(' → ') || 'none'));
      if (!dryRun) {
        try {
          const { appendEvent } = loadEngine('event-store.js');
          await appendEvent('DAG_INVALID', 'ceremony-run', { ceremony, cycles, cycle_members: plan.cycle_members, dangling, skipped, order }, { baseDir: root });
          console.error('[ceremony-run] audit: DAG_INVALID event appended');
        } catch (e) {
          console.error('[ceremony-run] audit skipped (DAG_INVALID): ' + e.message);
        }
      }
    }
  } catch (e) {
    writePlan({ version: 1, policy: 'advisory-skip-affected-only (TASK-C7-37 CEO ruling)', generated_at: new Date().toISOString(), ceremony, valid: true, guard_skipped: e.message, cycles: [], cycle_members: [], dangling: [], skipped: [], order: [] });
    console.log('### [DAG GUARD] (auto)\n\nDAG guard skipped: ' + e.message + ' (TASK-C7-37 advisory — ceremony continues)');
  }
})();
NODE
if [ -f "$DAG_PLAN_FILE" ]; then
  DAG_EXTRACT="$(python3 - "$DAG_PLAN_FILE" 2>/dev/null <<'PY' || true
import json,sys
try:
    p=json.load(open(sys.argv[1]))
except Exception:
    p={}
def clean(x):
    return ''.join(c if (c.isalnum() or c in '._:-') else '_' for c in str(x))
order=[clean(x) for x in (p.get('order') or [])]
skipped=[clean(x) for x in (p.get('skipped') or [])]
print('0' if p.get('valid') is False else '1')
print(' -> '.join(order) if order else 'none')
print(', '.join(skipped) if skipped else 'none')
PY
)"
  if [ -n "${DAG_EXTRACT:-}" ]; then
    DAG_VALID="$(printf '%s\n' "$DAG_EXTRACT" | sed -n '1p')"
    DAG_ORDER_TEXT="$(printf '%s\n' "$DAG_EXTRACT" | sed -n '2p')"
    DAG_SKIPPED_TEXT="$(printf '%s\n' "$DAG_EXTRACT" | sed -n '3p')"
    [ -n "$DAG_ORDER_TEXT" ] || DAG_ORDER_TEXT="none"
    [ -n "$DAG_SKIPPED_TEXT" ] || DAG_SKIPPED_TEXT="none"
  fi
fi
DAG_DISPATCH_NOTE="DAG dispatch plan (TASK-C7-37 advisory): dispatch ready tasks in this dependency order: ${DAG_ORDER_TEXT}. SKIPPED_THIS_CEREMONY (do NOT dispatch this ceremony): ${DAG_SKIPPED_TEXT}."
if [ "${DAG_VALID:-1}" != "1" ]; then
  echo "[ceremony-run] DAG_INVALID (advisory): invalid board dependency graph — skipping only affected tasks this ceremony (see [DAG_INVALID] section in $LOG and $DAG_PLAN_FILE); ceremony continues" >&2
fi

# ---- phase 1: TRIGGER — leader reads PLAN, opens with greeting + tag
echo "[ceremony-run] TRIGGER: $LEADER reads ceremony plan and opens"
PLAN_CTX=".agile_system/board.json (task board) and docs/strategy/okrs.md (OKRs) if present"
case "$CEREM" in
  exec_review) PLAN_CTX="docs/strategy/okrs.md, .agile_system/telemetry.json, docs/strategy/user_intent_raw.md" ;;
  sprint_cycle) PLAN_CTX=".agile_system/board.json (sprint tasks), docs/strategy/okrs.md" ;;
esac
QA_GAMES="1. The Press Conference (absurd event; speaker hands off by assigning a fake title like 'National Minister of Bird Affairs').
2. The Suspect Lineup (absurd crime; fake alibi, then blame another player with fabricated evidence).
3. Breaking News Broadcast (rolling news; on-scene reporter tosses to an 'expert').
4. The Startup Pitch (ridiculous product; CEO hands off to CTO/Marketing/Design)."

# ---- phase 0: MEETING PLAN — written into the session log ----------
if [ "${CEREMONY_QA:-0}" = "1" ]; then
  LEADER="qa-agent"
  PLAN_GOAL="QA TEST: verify agents communicate in real-time by playing a social game. Game roles are NOT tied to company roles — any agent plays any role."
else
  PLAN_GOAL="align on blockers, decisions, and assigned actions from $PLAN_CTX."
fi
{
  echo ""
  echo "## Meeting Plan"
  echo ""
  echo "- Ceremony: $CEREM"
  echo "- Leader (orchestrator): $LEADER"
  echo "- Participants: $(echo "$PARTICIPANTS" | tr '|' ' ')"
  echo "- Opened: $TS"
  echo "- Goal: $PLAN_GOAL"
  echo "- DAG dispatch order (TASK-C7-37 advisory): $DAG_ORDER_TEXT"
  echo "- DAG skipped this ceremony: $DAG_SKIPPED_TEXT"
  if [ "${CEREMONY_QA:-0}" = "1" ]; then
    echo "- Game pool (QA tests):"
    echo "$QA_GAMES" | sed 's/^/  - /'
  fi
  echo "- Rules: structured updates only (Done/Doing/Blocked); append under '### <name> (HH:MM)'; tag '@peer' to hand off."
} >> "$LOG"

# TASK-C7-46: ledger phase tags (inherited by invoke_agent subshells)
CEREMONY_INVOKE_PHASE="open"
if [ "${CEREMONY_QA:-0}" = "1" ]; then
OPEN="$(invoke_agent "$LEADER" "You are the qa-agent running a QA ceremony to test whether AutoAiStartup agents communicate in real-time. Pick ONE game from this pool:
$QA_GAMES
Game roles are NOT tied to company roles — every agent plays any role you assign. OPEN the game: invent the absurd premise, take the first role yourself in your opening message, and TAG the next participant with an @mention (assign them a fake title), e.g. '@dev-agent, as National Minister of Bird Affairs, what do you say?'. Return ONLY your opening message (must include an @mention to hand off).")"
else
OPEN="$(invoke_agent "$LEADER" "You are the $LEADER, leader/orchestrator of the $CEREM ceremony for the AutoAiStartup enterprise. FIRST read the ceremony plan: $PLAN_CTX. Then open the ceremony in the shared context file at $LOG with a STRUCTURED state summary (no greeting/social facilitation): session goal from the plan, current board/quota state, known blockers — then TAG the next participant to speak with an @mention — e.g. '@tech-lead-agent what do you think about that blocker?'. Return ONLY your opening message (may contain @mentions). $DAG_DISPATCH_NOTE $CEREMONY_GUARD_FINDINGS_NOTE")"
fi
if [ -n "$OPEN" ]; then
  ctx_append "$LEADER" "$OPEN"
  append_entry "$LEADER" "status" "$OPEN" >/dev/null
fi

# ---- phase 2: MENTION-DRIVEN LOOP --------------------------------
TURNS=0
declare -A AGENT_TURNS
LEADER_ROUNDS=0
CEREMONY_INVOKE_PHASE="turn"
while [ "$TURNS" -lt "$MAX_TOTAL_TURNS" ]; do
  TURNS=$((TURNS+1))
  # TASK-C7-21: at/past deadline-reserve stop dispatching NEW turns (incl.
  # leader-decide invokes) and go straight to closure — the reserve is for
  # the close-out summary path, not more discussion.
  if [ "$(budget_window_remaining)" -le 0 ]; then
    budget_log_exhausted "turn-loop"
    echo "[ceremony-run] BUDGET_EXHAUSTED: breaking turn loop to closure" >&2
    break
  fi
  PENDING="$(scan_mentions)"
  if [ -z "$PENDING" ]; then
    # no pending mentions -> leader decides next
    echo "[ceremony-run] no pending mentions (turn $TURNS) — leader decides"
    LEADER_ROUNDS=$((LEADER_ROUNDS+1))
    if [ "$LEADER_ROUNDS" -gt "$MAX_LEADER_ROUNDS" ]; then
      echo "[ceremony-run] leader round cap reached — forcing close"
      CLOSE_DECISION="CLOSED (forced after leader rounds cap)"
    else
      CLOSE_DECISION="$(invoke_agent "$LEADER" "You are the $LEADER, facilitator of $CEREM. Read the FULL shared context at $LOG and the board at $BOARD. Decide: (A) if the ceremony plan/goal is achieved AND all relevant participants have spoken -> reply exactly CLOSED, or (B) if more discussion is needed -> reply MORE followed by your next message (you may @tag a participant to continue). Return ONLY 'CLOSED' or 'MORE <message>'.")"
    fi
    case "$CLOSE_DECISION" in
      CLOSED*)
        echo "[ceremony-run] leader closed the ceremony"
        break
        ;;
      MORE*)
        MSG="${CLOSE_DECISION#MORE }"
        [ -z "$MSG" ] && MSG="(leader requested continuation)"
        ctx_append "$LEADER" "$MSG"
        append_entry "$LEADER" "interject" "$MSG" >/dev/null
        continue
        ;;
      *)
        echo "[ceremony-run] leader reply unparsed: $CLOSE_DECISION — treating as continue"
        ;;
    esac
  fi

  for AG in $PENDING; do
    # only participants may speak; external mention -> mark consumed, skip
    case "|$PARTICIPANTS|" in
      *"|$AG|"*) : ;;
      *) mark_consumed "$AG" >/dev/null; echo "[ceremony-run] skip non-participant @$AG"; continue ;;
    esac
    TURNS=$((TURNS+1))
    if [ "$TURNS" -gt "$MAX_TOTAL_TURNS" ]; then echo "[ceremony-run] total turn cap hit"; break 2; fi
    if [ "$(budget_window_remaining)" -le 0 ]; then
      budget_log_exhausted "turn-loop:@$AG"
      echo "[ceremony-run] BUDGET_EXHAUSTED: skipping remaining turn dispatches — breaking to closure" >&2
      break 2
    fi
    AC="${AGENT_TURNS[$AG]:-0}"
    if [ "$AC" -ge "$MAX_PER_AGENT" ]; then
      mark_consumed "$AG" >/dev/null
      echo "[ceremony-run] @$AG turn cap reached — marked consumed, skipped"
      continue
    fi
    AGENT_TURNS[$AG]=$((AC+1))
    echo "[ceremony-run] triggering @$AG (turn $TURNS, agent turn $((AC+1)))"
    mark_consumed "$AG"
    REPLY="$(invoke_agent "$AG" "You are the $AG agent in the $CEREM ceremony. Read the FULL shared context at $LOG (all previous messages + @mentions) and your domain files (board: .agile_system/board.json; your RAM: .agile_system/agent_workspaces/${AG//-/_}/context.md). Post your response: address what was asked of you, give your 3-point status (Done/Doing/Blocked) if relevant, and IF another participant should weigh in, tag them '@<peer> <question>' at the end. Concise, technical, no fluff. Return ONLY your message (may contain @mentions). $DAG_DISPATCH_NOTE")"; _inv_rc=$?
    # TASK-C7-38: Gate-4 halt = agent unavailable, NOT a ceremony failure — log and continue with other agents.
    if [ "$_inv_rc" = "$GATE4_HALTED_RC" ]; then echo "[ceremony-run] @$AG unavailable (GATE4_HALTED) — continuing with other agents" >&2; fi
    ctx_append "$AG" "$REPLY"
    append_entry "$AG" "status" "$REPLY" >/dev/null
  done
done

# ---- phase 2.5: DAG DEPENDENCY GUARD — MOVED TO PHASE 0 (TASK-C7-37) ------
# The TASK-P1-02 warning-only guard that used to live here now runs as the
# Phase-0 pre-run guard above (before the leader open), per the CEO advisory
# ruling: loud [DAG_INVALID] section + structured plan marker + DAG_INVALID
# audit event + skip-affected-only + topologicalSort dispatch ordering.
# Nothing to do here — closure proceeds for ready tasks only (prompts carry
# the DAG dispatch note).

# ---- phase 3: CLOSURE (always runs — idempotent: writes summary + closes board) ---
echo "[ceremony-run] CLOSURE: $LEADER synthesizes summary + actions"
# TASK-C7-21: the closure invoke runs INSIDE the reserve (window =
# deadline-tail_reserve) — it is the close-out summary this reserve exists
# for. Cheap local hooks below (estimation record-close, telemetry,
# workload) fire regardless of budget state, after this invoke returns.
CEREMONY_INVOKE_MODE="closure"
CEREMONY_INVOKE_PHASE="closure"
if [ "${CEREMONY_QA:-0}" = "1" ]; then
CLOSE="$(invoke_agent "$LEADER" "You are the qa-agent. Read the FULL shared context at $LOG (the social game just played). Assess the inter-agent communication: did each agent answer their @mention, stay in character, build on the previous message, and hand off cleanly to the next? Reply with EXACTLY one line: 'QA_VERDICT: WORKS' if the chain flowed well, or 'QA_VERDICT: FAIL <short reason>' if agents missed mentions, replied empty, or broke the chain.")"
else
CLOSE="$(invoke_agent "$LEADER" "You are the $NAME facilitator. Read the FULL shared context at $LOG. Produce a JSON object with exactly two keys: summary (concise synthesis of the ceremony) and actions (array of {owner, action, source}). Return ONLY the JSON. $DAG_DISPATCH_NOTE Do not create actions for SKIPPED_THIS_CEREMONY tasks. $CEREMONY_GUARD_FINDINGS_NOTE")"
fi
CEREMONY_INVOKE_MODE="normal"
CEREMONY_INVOKE_PHASE="invoke"
python3 - "$BOARD" "$CLOSE" "$(date +%Y-%m-%d_%H%M)" <<'PY'
import json,re,sys
p,close,closed=sys.argv[1:4]
b=json.load(open(p))
m=re.search(r'\{.*\}',close,re.S)
s={}
if m:
    try: s=json.loads(m.group(0))
    except Exception: s={}
if s.get("summary"): b["summary"]=s["summary"]
if isinstance(s.get("actions"),list): b["actions"]=s["actions"]
b["meeting_state"]="CLOSED"; b["closed_at"]=closed
json.dump(b,open(p,"w"),indent=2)
PY
# ALSO persist the ceremony outcome to the LIVE operating board. Agents read
# .agile_system/board.json as their source, so without this the meeting's
# actions stay trapped in the immutable snapshot and never reach downstream
# agents or the dashboard/PO. Keys are prefixed last_meeting_* to avoid clobbering
# the task board. (The snapshot in .agile_system/meetings/ stays the audit copy.)
python3 - "$PROJECT/.agile_system/board.json" "$BOARD" <<'PY'
import json,sys
live,snap=sys.argv[1:3]
try: l=json.load(open(live))
except Exception: l={"tasks":[]}
try: s=json.load(open(snap))
except Exception: s={}
if s.get("summary"): l["last_meeting_summary"]=s["summary"]
if isinstance(s.get("actions"),list) and s["actions"]: l["last_meeting_actions"]=s["actions"]
if s.get("closed_at"): l["last_meeting_closed_at"]=s["closed_at"]
l["last_meeting"]=snap.split("/")[-1].replace("_board.json","")
json.dump(l,open(live,"w"),indent=2)
print("[ceremony-run] live board updated: last_meeting_actions=%d" % len(s.get("actions") or []))
PY

# ---- TASK-P1-01 EVENT_STORE AUDIT — single CEREMONY_CLOSED event (best-effort) ----
# Non-blocking audit: append one immutable CEREMONY_CLOSED event per ceremony
# close, carrying the live board task count. Guarded exactly like the sibling
# hooks (node present and not in a dry-run), errors to the ceremony log only.
if command -v node >/dev/null 2>&1 && [ "${OPENCODE_DRY_RUN:-0}" != "1" ]; then
  ( node - "$PROJECT" "$CEREM" <<'NODE' >>"$LOG" 2>&1 || true
const fs = require('fs');
const path = require('path');
const root = process.argv[2];
const ceremony = process.argv[3] || 'ceremony';
let boardTaskCount = 0;
try {
  const b = JSON.parse(fs.readFileSync(path.join(root, '.agile_system/board.json'), 'utf8'));
  boardTaskCount = (b.tasks || []).length;
} catch (e) { /* board unreadable -> boardTaskCount stays 0 */ }
try {
  const { appendEvent } = require(path.join(root, 'src/engine/event-store.js'));
  appendEvent('CEREMONY_CLOSED', ceremony, { boardTaskCount }, { baseDir: root })
    .then(() => console.error('[ceremony-run] audit: CEREMONY_CLOSED event appended'))
    .catch(e => console.error('[ceremony-run] audit skipped: ' + e.message));
} catch (e) {
  console.error('[ceremony-run] audit skipped: ' + e.message);
}
NODE
  ) &
fi

# ---- T1 PR-3 ESTIMATION CLOSE HOOK (warn-only, never fails ceremony) ----
# Source the hook lib (sibling of this script, else project copy); it derives
# tasks closed during this ceremony from the TASK_STATUS_UPDATED ledger since
# ceremony_state.started_at and runs estimation-calibrate record-close per id
# (exec_review also recompute + report → docs/qa/estimation_report.md).
_eh_lib=""
for _eh_try in "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib/estimation-hook.sh" "$PROJECT/scripts/lib/estimation-hook.sh"; do
  if [ -f "$_eh_try" ]; then _eh_lib="$_eh_try"; break; fi
done
if [ -n "$_eh_lib" ]; then
  . "$_eh_lib"
  estimation_close_hook "$CEREM" "$PROJECT" "$LOG" || true
fi

# ---- TASK-C7-18 TELEMETRY DERIVATION (warn-only, never fails ceremony) ----
# Source the hook lib (sibling of this script, else project copy); it runs
# telemetry-derive.js at ceremony close (board/OKR/inbox/ledger-derived
# counters + live quota probe -> .agile_system/telemetry.json) and appends
# the one-line `[telemetry] derived ...` summary to the session log
# (exec_review included). Mirrors the estimation hook contract above.
_th_lib=""
for _th_try in "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib/telemetry-hook.sh" "$PROJECT/scripts/lib/telemetry-hook.sh"; do
  if [ -f "$_th_try" ]; then _th_lib="$_th_try"; break; fi
done
if [ -n "$_th_lib" ]; then
  . "$_th_lib"
  telemetry_close_hook "$CEREM" "$PROJECT" "$LOG" || true
fi

# ---- T3 WORKLOAD CONTINUITY (warn-only, never fails ceremony) ----
if [ -f "$PROJECT/scripts/workload-continuity.js" ] && command -v node >/dev/null 2>&1; then
  node "$PROJECT/scripts/workload-continuity.js" --project-root "$PROJECT" >>"$LOG" 2>&1 \
    || echo "[workload] WARN workload-continuity failed (warn-only, ceremony continues)" >>"$LOG"
fi

# ---- TASK-C7-47 GUARD ACK (phase-3, SM acknowledgement; warn-only) ----
# The ceremony has closed: consume this run's guard findings — append the
# ceremony_ack row referencing the consumed finding ids to
# guard_findings.jsonl and advance the guard baselines + 6h clock from the
# pending snapshot (guard-v2 ack). No matching pending snapshot (e.g.
# guard skipped) = no-op. A ceremony that never reaches phase 3 leaves
# findings unacked, so they re-fire next tick (never silently dropped).
if [ "$CEREM" = "micro_sync" ] && [ "${OPENCODE_DRY_RUN:-0}" != "1" ]; then
  _gack_js=""
  if [ -n "${_CER_SCRIPT_DIR:-}" ] && [ -f "$_CER_SCRIPT_DIR/lib/guard-v2.js" ]; then
    _gack_js="$_CER_SCRIPT_DIR/lib/guard-v2.js"
  elif [ -f "$PROJECT/scripts/lib/guard-v2.js" ]; then
    _gack_js="$PROJECT/scripts/lib/guard-v2.js"
  fi
  if [ -n "$_gack_js" ] && command -v node >/dev/null 2>&1; then
    node "$_gack_js" ack --project-root "$PROJECT" --run-id "$CEREMONY_RUN_ID" >>"$LOG" 2>&1 \
      || echo "[guard] WARN ceremony_ack append failed (warn-only, ceremony continues)" >>"$LOG"
  fi
  unset _gack_js
fi

# ---- TASK-C7-25 MERGE-ORCHESTRATOR CLOSE HOOK (warn-only, never fails ceremony) ----
# Source the hook lib (sibling of this script, else project copy); it derives
# tasks closed during this ceremony from the TASK_STATUS_UPDATED ledger since
# ceremony_state.started_at (estimation-hook pattern), logs
# `merge-orchestrator.js list --task <id>` per closed task, and — budget
# guard permitting (run-marker deadline/reserve; absent marker = list-only)
# — opens PRs unattended via `open --apply` for no-pr branches. Approval and
# merge stay outside the ceremony (tech-lead approves async; SM invokes
# orchestrator `merge` next ceremony or manually). Phase-3 only, after the
# estimation/telemetry/workload hooks above. See lib/orchestrator-hook.sh.
_oh_lib=""
for _oh_try in "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib/orchestrator-hook.sh" "$PROJECT/scripts/lib/orchestrator-hook.sh"; do
  if [ -f "$_oh_try" ]; then _oh_lib="$_oh_try"; break; fi
done
if [ -n "$_oh_lib" ]; then
  . "$_oh_lib"
  orchestrator_close_hook "$CEREM" "$PROJECT" "$LOG" || true
fi

ctx_append "$LEADER" "**[ceremony closed]** Summary: ${CLOSE}"

# ---- phase 3.5: QA GATE — record verdict; on FAIL delegate back to developer ----
if [ "${CEREMONY_QA:-0}" = "1" ]; then
  case "$CLOSE" in
    *"QA_VERDICT: WORKS"*|*"WORKS"*)
      QA_RESULT="WORKS"
      echo "[ceremony-run] QA VERDICT: WORKS"
      python3 - "$BOARD" <<'PY'
import json,sys
b=json.load(open(sys.argv[1])); b["qa_verdict"]="WORKS"; json.dump(b,open(sys.argv[1],"w"),indent=2)
PY
      ;;
    *)
      QA_RESULT="FAIL"
      echo "[ceremony-run] QA VERDICT: FAIL — delegating back to developer"
      CEREMONY_INVOKE_PHASE="qa_fix"
      FIX="$(invoke_agent "dev-agent" "You are the dev-agent. The qa-agent reports the ceremony FAILED: $CLOSE. Analyze the shared context at $LOG and the ceremony engine behavior; reply with CONCRETE fixes so agent-to-agent communication works (mention handling, reply quality, hand-offs). Return ONLY your fix recommendations, 3-5 bullet points.")"
      if [ -n "$FIX" ] && [ "$FIX" != "(no reply)" ]; then
        ctx_append "dev-agent" "**[qa fix]** $FIX"
        python3 - "$BOARD" "$FIX" <<'PY'
import json,sys
b=json.load(open(sys.argv[1])); b["qa_verdict"]="FAIL"; b["qa_fix"]=sys.argv[2]; json.dump(b,open(sys.argv[1],"w"),indent=2)
PY
      fi
      ;;
  esac
fi

# ---- phase 3.7: AUTOMATED STATE SNAPSHOT — P1-03 (background, non-blocking) ----
# After the ceremony closes (board writes done above), capture the workspace
# state as an isolated git snapshot under refs/auto-snapshots/ WITHOUT moving
# the branch pointer (git-snapshot.js uses write-tree/commit-tree only).
# Runs in a background subshell; any failure is logged, never fatal to the
# ceremony. Skipped in OPENCODE_DRY_RUN mode (no real state to snapshot).
if command -v node >/dev/null 2>&1 && [ "${OPENCODE_DRY_RUN:-0}" != "1" ]; then
  (
    cd "$PROJECT" || exit 0
    node -e "require('./src/recovery/git-snapshot.js').createIsolatedSnapshot(process.argv[1])" "task-${CEREM}" >/dev/null 2>&1
  ) &
  echo "[ceremony-run] snapshot triggered (async): task-${CEREM} -> refs/auto-snapshots/"
else
  echo "[ceremony-run] snapshot skipped (node unavailable or dry-run — non-fatal)"
fi

# ---- phase 4: DISPATCH — each participant pulls info into own RAM --
CEREMONY_INVOKE_PHASE="dispatch"
IFS='|' read -ra PARR <<< "$PARTICIPANTS"
# TASK-C7-37: sequence Phase-4 dispatch by the pre-run DAG plan — participants
# owning earlier ready tasks (topologicalSort order) dispatch first; ties and
# participants with no ready tasks keep their original order (stable).
if [ -f "$DAG_PLAN_FILE" ] && [ -n "$PARTICIPANTS" ]; then
  DAG_ORDERED_PARTICIPANTS="$(python3 - "$DAG_PLAN_FILE" "$PROJECT/.agile_system/board.json" "$PARTICIPANTS" 2>/dev/null <<'PY' || true
import json,sys
plan_path, board_path, participants = sys.argv[1:4]
parts=[p for p in participants.split('|') if p]
try:
    plan=json.load(open(plan_path))
except Exception:
    plan={}
try:
    board=json.load(open(board_path))
except Exception:
    board={}
assignee={t.get('id'):(t.get('assignee') or t.get('assigned_agent') or '') for t in (board.get('tasks') or [])}
seq=[]
for tid in (plan.get('order') or []):
    a=assignee.get(tid,'')
    if a in parts and a not in seq:
        seq.append(a)
seq.extend(p for p in parts if p not in seq)
print('|'.join(seq))
PY
)"
  if [ -n "${DAG_ORDERED_PARTICIPANTS:-}" ]; then
    IFS='|' read -ra PARR <<< "$DAG_ORDERED_PARTICIPANTS"
    echo "[ceremony-run] DAG dispatch order (TASK-C7-37): participants sequenced as $DAG_ORDERED_PARTICIPANTS (ready tasks: $DAG_ORDER_TEXT; skipped: $DAG_SKIPPED_TEXT)"
  fi
fi
for AG in "${PARR[@]}"; do
  [ -z "$AG" ] && continue
  # TASK-C7-21 graceful degradation: RAM-pull dispatches are optional post-
  # closure work. At/past deadline-reserve skip all remaining dispatches —
  # closure summary and the cheap local hooks have already fired by now.
  if [ "${BUDGET_EXHAUSTED_LOGGED:-0}" = "1" ] || [ "$(budget_window_remaining)" -le 0 ]; then
    budget_log_exhausted "dispatch:$AG"
    echo "[ceremony-run] BUDGET_EXHAUSTED: skipping remaining dispatches (closure summary + hooks already fired)" >&2
    break
  fi
  # agent id 'tech-lead-agent' -> workspace dir 'tech_lead_agent'
  WD="${AG//-/_}"
  RAM="$PROJECT/.agile_system/agent_workspaces/${WD}/context.md"
  [ -f "$RAM" ] || { echo "[ceremony-run] no RAM for $AG ($RAM) — skip"; continue; }
  echo "[ceremony-run] dispatch to $AG"
  if [ "${OPENCODE_DRY_RUN:-0}" = "1" ]; then
    python3 - "$RAM" "$LOG" "$CEREM" <<'PY'
import sys,datetime
ram,log,cerem=sys.argv[1:4]
try:
    t=open(log).read()
except Exception:
    t=""
rel="\n\n## Ceremony Digest (%s %s)\n- (dry-run) reviewed ceremony context; relevant items noted for follow-up.\n" % (cerem, datetime.date.today())
open(ram,'a').write(rel)
print("  ram digest appended (dry-run)")
PY
    continue
  fi
  DIGEST="$(invoke_agent "$AG" "You are $AG. The $CEREM ceremony just closed. Read the full ceremony context at $LOG. Extract ONLY the information relevant to YOUR role (decisions, actions assigned to you, dependencies, insights) and append a '## Ceremony Digest ($CEREM)' section to your RAM file at $RAM, and update 'Immediate Next Action' if it changed. Return the digest text you appended. $DAG_DISPATCH_NOTE Tasks assigned to you that are SKIPPED_THIS_CEREMONY must not be dispatched this ceremony.")"; _inv_rc=$?
  # TASK-C7-38: Gate-4 halt in dispatch = agent unavailable; continue with the remaining participants.
  if [ "$_inv_rc" = "$GATE4_HALTED_RC" ]; then echo "[ceremony-run] dispatch @$AG unavailable (GATE4_HALTED) — continuing with other agents" >&2; fi
  if [ -n "$DIGEST" ] && [ "$DIGEST" != "(no reply)" ]; then
    python3 - "$RAM" "$DIGEST" "$CEREM" <<'PY'
import sys,datetime
ram,dg,cerem=sys.argv[1:4]
open(ram,'a').write("\n\n## Ceremony Digest (%s %s)\n%s\n" % (cerem, datetime.date.today(), dg))
print("  ram digest appended")
PY
  else
    echo "  (no digest from $AG)"
  fi
done

# ---- render conversation into shared log (kept for dashboard) ----
{
  echo ""
  echo "## Sync Checkpoint ($(date '+%Y-%m-%d %H:%M'), auto)"
  python3 - "$PROJECT/.agile_system/board.json" <<'PY'
import json,collections,sys
try:
    b=json.load(open(sys.argv[1])); ts=b['tasks']
    open_n=sum(1 for t in ts if t.get('state')!='CLOSED'); closed_n=sum(1 for t in ts if t.get('state')=='CLOSED')
    print('- Board: %d tasks | open %d / closed %d' % (len(ts), open_n, closed_n))
    print('- States: %s' % dict(collections.Counter(t.get('state','?') for t in ts)))
except Exception as e:
    print('- board read failed: %s' % e)
PY
  echo "- ceremony_state: $(cat "$STATE" 2>/dev/null || echo n/a)"
  echo "- board: $BOARD"
} >> "$LOG" 2>&1

echo "conversation drove -> $LOG"
echo "board written -> $BOARD"
echo "turns used: $TURNS"
exit 0