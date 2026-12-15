#!/data/data/com.termux/files/usr/bin/bash
# notify-policy.sh — CEREMONY_NOTIFY notification policy (sourceable;
# TASK-C7-53, CEO Cycle 10 2026-12-13: PO complaint "too many meeting
# notifications" — ceremony.sh fired termux-notification on EVERY ceremony
# start+end, so hourly micro_sync alone was 48/day, draining battery via
# Termux:Float). Sourced by scripts/ceremony.sh and scripts/ceremony-run.sh
# (sibling lib first, else $PROJECT/scripts/lib copy, else an inline
# fallback mirroring these definitions — policy default lives in CODE, never
# in a wrapper env, so both scripts enforce it independently).
#
# Env CEREMONY_NOTIFY: findings (default) | full | off, case-insensitive.
# An invalid value resolves to findings and WARNs once (at source time, so
# once per process) to stderr.
# Env CEREMONY_NOTIFY_TIMEOUT_S: positive integer seconds bounding every
# notify_send execution (TASK-C7-54, default 10; invalid/non-positive => 10).
#
# Policy table — ceremony_notify_decide <event> <ceremony> <verdict> <marker>
# returns 0 (notify) / 1 (silent):
#
#   event          findings                 full     off
#   -------------  -----------------------  -------  ------------------
#   start          silent                   notify   silent
#   end micro_sync notify iff guard        notify   silent
#                  verdict == fire OR a
#                  critical marker is in
#                  the session log
#   end (other)    notify (sprint_cycle,    notify   silent
#                  exec_review, any
#                  non-micro ceremony)
#   anomaly        notify                   notify   silent
#   critical       notify                   notify   silent
#   aborted        notify                   notify   NOTIFY (sole
#                  (binary missing)                   exception, below)
#
# Semantics:
#   - findings is the default: micro_sync guard-skip ticks stay completely
#     silent; a fired micro ceremony, and every sprint_cycle / exec_review
#     completion, emits exactly ONE end-of-ceremony summary (never a start
#     notification). The guard receipt (.agile_system/guard_receipt.json,
#     verdict field) is the source of truth for micro; an absent/unreadable
#     receipt or a non-fire verdict (would_skip / skip) means NO findings
#     notification. The session-log marker scan is the fallback signal:
#     GATE4_HALTED / BUDGET_EXHAUSTED / ENGINE ERROR in the log force the
#     single end notification (folded into it — never a second call).
#   - full = pre-TASK-C7-53 behavior (start+end on every ceremony); for
#     debug/testing only.
#   - off = no notifications EXCEPT aborted (opencode binary missing).
#     That sole exception is deliberate: a missing-binary abort means no
#     ceremony ran at all, so no end-of-ceremony scan will ever surface it —
#     silent there would deadlock operations invisibly. Every other event
#     under off (including GATE4_HALTED / BUDGET_EXHAUSTED / ENGINE ERROR
#     markers and ANOMALY RECOVERY stale-session auto-close) stays silent
#     by design: the operator opted out, and the session log + mission
#     strip still record those events.
#   - anomaly = ceremony.sh start-time stale-session auto-close
#     (ANOMALY RECOVERY). aborted = ceremony-run.sh missing-binary abort.
#     critical = standalone critical-event seam (findings/full only).
#
# Hot-path cost: bash builtins + grep/sed on two small files at ceremony
# start/end only — no python, no node.
#
# Execution bound (TASK-C7-54, CEO Cycle 10 2026-12-15): the policy above
# decides WHETHER to notify; notify_send (below) bounds HOW LONG the
# termux-notification call may take. Wedge evidence: on 2026-12-15 the
# sprint wrapper's `ceremony.sh end` (pid 3055) sat 42:44 at 0 CPU in the
# termux-notification handshake AFTER the ceremony itself had closed — the
# end notification sat OUTSIDE the wrapper's 2400s timeout segment, so one
# wedged handshake wedged the wrapper indefinitely (same root as the 23h
# tech-lead rerun hangs, C7-48 §17b / C7-52). Every ceremony-lifecycle call
# site goes through notify_send now; a wedged or missing binary degrades to
# a WARN line and the ceremony lifecycle proceeds. Operator one-shot sites
# outside the ceremony lifecycle (feedback-ingest.sh, serve-dashboard.sh,
# schedule-ceremonies.sh completion notice) intentionally do NOT use this
# helper — see the TASK-C7-54 PR audit table.

# --- mode resolution (runs once at source time) ---------------------------
CEREMONY_NOTIFY_EFFECTIVE="findings"
_ceremony_notify_raw="${CEREMONY_NOTIFY:-findings}"
_ceremony_notify_lower="${_ceremony_notify_raw,,}"
case "$_ceremony_notify_lower" in
  findings|full|off)
    CEREMONY_NOTIFY_EFFECTIVE="$_ceremony_notify_lower"
    ;;
  *)
    CEREMONY_NOTIFY_EFFECTIVE="findings"
    echo "[ceremony-notify] WARN invalid CEREMONY_NOTIFY='${_ceremony_notify_raw}' — defaulting to findings (TASK-C7-53)" >&2
    ;;
esac
unset _ceremony_notify_raw _ceremony_notify_lower

# ceremony_notify_decide <event> <ceremony_name> <guard_verdict> <log_marker>
#   -> 0 notify, 1 silent. Verdict/marker are empty for events that do not
#   consult them (start/anomaly/aborted). See policy table above.
ceremony_notify_decide() {
  local _event="${1:-}" _name="${2:-}" _verdict="${3:-}" _marker="${4:-}"
  local _mode="${CEREMONY_NOTIFY_EFFECTIVE:-findings}"
  case "$_mode" in
    off)
      [ "$_event" = "aborted" ] && return 0
      return 1
      ;;
    full)
      case "$_event" in
        start|end|anomaly|critical|aborted) return 0 ;;
        *) return 1 ;;
      esac
      ;;
    findings)
      case "$_event" in
        start) return 1 ;;
        anomaly|critical|aborted) return 0 ;;
        end)
          [ -n "$_marker" ] && return 0
          if [ "$_name" = "micro_sync" ]; then
            [ "${_verdict,,}" = "fire" ] && return 0
            return 1
          fi
          return 0
          ;;
        *) return 1 ;;
      esac
      ;;
    *)
      # Unreachable (mode resolved at source); findings semantics.
      [ "$_event" = "start" ] && return 1
      return 0
      ;;
  esac
}

# ceremony_notify_receipt_verdict <project_root> -> guard verdict or empty.
# Reads .agile_system/guard_receipt.json (source of truth for micro_sync);
# absent/unreadable/unparseable => empty (findings mode then stays silent
# unless a log marker fires — see table).
ceremony_notify_receipt_verdict() {
  local _f="${1:-}/.agile_system/guard_receipt.json" _v=""
  [ -f "$_f" ] || { printf '%s' ""; return 0; }
  _v="$(sed -n 's/.*"verdict"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_f" 2>/dev/null | head -n 1)"
  printf '%s' "$_v"
}

# ceremony_notify_log_marker <session_log_path> -> first critical marker
# (GATE4_HALTED | BUDGET_EXHAUSTED | ENGINE ERROR) in file order, or empty.
ceremony_notify_log_marker() {
  local _f="${1:-}" _m=""
  [ -n "$_f" ] && [ -f "$_f" ] || { printf '%s' ""; return 0; }
  _m="$(grep -o -E 'GATE4_HALTED|BUDGET_EXHAUSTED|ENGINE ERROR' "$_f" 2>/dev/null | head -n 1)"
  printf '%s' "$_m"
}

# notify_send <termux-notification args...> — bounded notification exec
# (TASK-C7-54). Single implementation used by ceremony.sh (start/end/
# anomaly) and ceremony-run.sh (both ABORTED sites); the inline fallback
# copies in those two scripts mirror this body — keep in sync. Bounds the
# call at CEREMONY_NOTIFY_TIMEOUT_S (default 10s, validated positive int):
#   - termux-notification missing => WARN to stderr, no-op, rc 0.
#   - timeout(1) present => `timeout <bound> termux-notification ...`;
#     nonzero rc (124 = killed at the bound) => one WARN line, rc 0.
#   - timeout(1) absent (coreutils-less layout) => bounded-poll fallback:
#     the call runs in the background while this shell polls in 0.25s
#     steps using bash builtins only (read -t on a coproc fd — no
#     sleep/timeout binaries needed, so the stripped-PATH scheduler
#     layout bounds it too) until the call exits (observed via
#     /proc/<pid>/stat zombie/gone state) or the same bound elapses, then
#     TERM + ~1s grace + KILL. Returns the moment the call finishes, so
#     the fast path is race-free (a completed notification is fully
#     recorded before notify_send returns) and never past bound+grace.
#     If even the coproc poll cannot spawn, the call is left
#     run-and-forget in the background (output to /dev/null, disowned) —
#     the ceremony lifecycle still never blocks.
# Never returns nonzero. The notification's own stdout/stderr are
# discarded (as the previous `2>/dev/null` call sites did); the only
# stderr emitted is this helper's WARN lines.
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
