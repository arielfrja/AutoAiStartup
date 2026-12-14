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
