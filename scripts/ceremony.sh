#!/data/data/com.termux/files/usr/bin/bash
# ceremony.sh — Termux:API ceremony state manager for the Startup Enterprise plugin.
# v2 (2026-08-03): added stale-session watchdog — a session stuck IN_SESSION longer than
# its staleness limit is auto-closed with an ANOMALY RECOVERY notification, so a crashed
# tick can NEVER deadlock the scheduler again (root cause of the 19:23 micro_sync stall).
# Usage: ceremony.sh <project_root> start|end|status [ceremony_name]
# Notifications (TASK-C7-53): governed by CEREMONY_NOTIFY (default findings)
# via scripts/lib/notify-policy.sh — see that file's header policy table.
# findings: start silent; end notifies once (micro only on guard-receipt
# verdict=fire or a GATE4_HALTED/BUDGET_EXHAUSTED/ENGINE ERROR log marker;
# sprint/exec always); anomaly auto-close always. full: start+end always.
# off: silent except missing-binary ABORTED (ceremony-run.sh).
# Execution (TASK-C7-54): every notification goes through notify_send
# (scripts/lib/notify-policy.sh, inline fallback below), bounded at
# CEREMONY_NOTIFY_TIMEOUT_S (default 10s) — a wedged termux-notification
# handshake can never wedge the start/end wrapper again.
set -u

PROJECT="${1:?usage: ceremony.sh <project_root> start|end|status [name]}"
# TASK-C7-43 (C7-34 sibling finding, PR #114): absolutize $PROJECT at startup,
# BEFORE any derived path (STATE, ACTIVE_AGENTS_FILE, log/mkdir targets). A
# relative root resolves against the caller's cwd, so start/end could write
# ceremony_state.json into the wrong tree when invoked (e.g. by a generated
# wrapper firing from an arbitrary cwd) with a relative path. One
# absolutization here fixes every downstream $PROJECT use — no per-call
# patches. Mirrors ceremony-run.sh exactly; the cd runs in a subshell, so
# this script's cwd is unaffected. A nonexistent root errors clearly
# instead of silently targeting a phantom relative tree.
PROJECT="$(cd "$PROJECT" 2>/dev/null && pwd)" || { echo "project not found: $1" >&2; exit 1; }
ACTION="${2:?action required}"
NAME="${3:-}"

STATE="$PROJECT/.agile_system/ceremony_state.json"

# TASK-C7-28 (AgentOps R4): cadence participants are DERIVED, not static
# lists — scripts/lib/ceremony-participants.sh implements the reconciled
# rule: participants = (cadence roster ∩ active_agents) ∪ (roster roles
# outside active_agents holding a READY/ACTIVE board task); empty
# active_agents = full roster; empty intersection = [] (no resurrection
# of the full roster, which the old inline filter fell back to).
# Resolution mirrors the ceremony-run.sh hook sourcing: sibling lib copy
# first, else the project copy. Missing lib => [] participants (the
# leader still opens/closes via ceremony-run.sh; never a stale roster).
PARTICIPANTS_LIB=""
for _cp_try in "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/lib/ceremony-participants.sh" "$PROJECT/scripts/lib/ceremony-participants.sh"; do
  if [ -f "$_cp_try" ]; then PARTICIPANTS_LIB="$_cp_try"; break; fi
done
if [ -n "$PARTICIPANTS_LIB" ]; then
  # shellcheck disable=SC1090
  . "$PARTICIPANTS_LIB"
  PARTICIPANTS="$(ceremony_participants "$PROJECT" "$NAME")"
else
  echo "ceremony.sh: WARN ceremony-participants.sh not found — participants=[] (TASK-C7-28)" >&2
  PARTICIPANTS="[]"
fi
[ -n "$PARTICIPANTS" ] || PARTICIPANTS="[]"

# TASK-C7-53: CEREMONY_NOTIFY policy (scripts/lib/notify-policy.sh).
# Resolution mirrors the participants lib above: sibling lib copy first,
# else the project copy. Missing lib => inline fallback definitions that
# mirror the lib (mode resolution + decide + receipt/marker helpers), so a
# standalone ceremony.sh copy still enforces findings-by-default and never
# reverts to notify-on-every-start/end.
NOTIFY_LIB=""
_np_src="${BASH_SOURCE[0]:-$0}"
case "$_np_src" in */*) _np_dir="${_np_src%/*}" ;; *) _np_dir="." ;; esac
for _np_try in "$(cd -- "$_np_dir" 2>/dev/null && pwd)/lib/notify-policy.sh" "$PROJECT/scripts/lib/notify-policy.sh"; do
  if [ -f "$_np_try" ]; then NOTIFY_LIB="$_np_try"; break; fi
done
if [ -n "$NOTIFY_LIB" ]; then
  # shellcheck disable=SC1090
  . "$NOTIFY_LIB"
else
  echo "ceremony.sh: WARN notify-policy.sh not found — inline CEREMONY_NOTIFY fallback (TASK-C7-53)" >&2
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
  ceremony_notify_receipt_verdict() {
    local _f="${1:-}/.agile_system/guard_receipt.json" _v=""
    [ -f "$_f" ] || { printf '%s' ""; return 0; }
    _v="$(sed -n 's/.*"verdict"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_f" 2>/dev/null | head -n 1)"
    printf '%s' "$_v"
  }
  ceremony_notify_log_marker() {
    local _f="${1:-}" _m=""
    [ -n "$_f" ] && [ -f "$_f" ] || { printf '%s' ""; return 0; }
    _m="$(grep -o -E 'GATE4_HALTED|BUDGET_EXHAUSTED|ENGINE ERROR' "$_f" 2>/dev/null | head -n 1)"
    printf '%s' "$_m"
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
unset _np_src _np_dir _np_try

case "$ACTION" in
  status)
    if [ -f "$STATE" ]; then cat "$STATE"; else echo '{"status":"IDLE"}'; fi
    ;;
  start)
    NOW="$(date +%Y-%m-%d_%H%M)"
    STALE_HOURS=3
    case "$NAME" in
      sprint_cycle) STALE_HOURS=14 ;;
      exec_review) STALE_HOURS=26 ;;
    esac
    if [ -f "$STATE" ] && grep -q '"status":"IN_SESSION"' "$STATE"; then
      STALE="$(python3 - "$STATE" "$STALE_HOURS" <<'PYAGE'
import json,sys,datetime
try:
    s=json.load(open(sys.argv[1]))
    d=datetime.datetime.strptime(s.get('started_at',''),'%Y-%m-%d_%H%M')
    age=(datetime.datetime.now()-d).total_seconds()/3600.0
    print('1' if age>float(sys.argv[2]) else '0')
except Exception:
    print('0')
PYAGE
)"
      if [ "$STALE" = "1" ]; then
        OLD_STARTED="$(python3 -c "import json,sys;print(json.load(open('$STATE')).get('started_at','?'))")"
        cat > "$STATE" <<EOF
{"status":"IDLE","last_ceremony":"${NAME}_STALE_AUTO_RECOVERED","ended_at":"$NOW"}
EOF
        # TASK-C7-53: anomaly notifies in findings/full, silent in off.
        # TASK-C7-54: executed via bounded notify_send (never wedges start).
        if ceremony_notify_decide anomaly "$NAME" "" ""; then
          notify_send --title "ANOMALY RECOVERY: stale $NAME session auto-closed" \
            --content "Stale since $OLD_STARTED — watchdog reset to IDLE; new session starting."
        fi
        echo "stale $NAME session (since $OLD_STARTED) auto-recovered by watchdog"
      else
        echo "ceremony already in session: $(cat "$STATE")"
        exit 0
      fi
    fi
    mkdir -p "$PROJECT/.agile_system" "$PROJECT/docs/meetings"
    LOG="docs/meetings/${NOW}_${NAME}_session.md"
    cat > "$STATE" <<EOF
{"status":"IN_SESSION","name":"$NAME","started_at":"$NOW","participants":$PARTICIPANTS,"log":"$LOG"}
EOF
    cat > "$PROJECT/$LOG" <<EOF
# Session Log — $(date '+%Y-%m-%d %H:%M') — ${NAME} (IMMUTABLE once closed)

## Approved Decisions
- (decision)

## Assigned Tasks
- (task / assignee)

## Hard Metrics
- (number only, no narrative)

## Conversation
- Shared space. Leader (Delivery Orchestrator sm-agent / ceo-agent) opens with a structured state summary (goal, board state, blockers, quota); participants append structured updates when addressed. No facilitation chat/greetings.
EOF
    # TASK-C7-53: start notifies only in full mode (silent in findings/off).
    # TASK-C7-54: executed via bounded notify_send (never wedges start).
    if ceremony_notify_decide start "$NAME" "" ""; then
      notify_send --title "MEETING STARTED: $NAME" \
        --content "Participants pause their current tasks now. Log: $LOG" \
        --action "termux-open-url ${CONTROL_TOWER_URL:-http://127.0.0.1:8080/dashboard}#/meetings"
    fi
    echo "ceremony $NAME started -> $LOG"
    ;;
  end)
    NOW="$(date +%Y-%m-%d_%H%M)"
    # TASK-C7-53: capture the session log path + guard verdict + critical
    # markers BEFORE overwriting STATE (the old end clobbered both the log
    # pointer and any chance to scan it). Receipt is source of truth for
    # micro_sync; the log-marker scan is the fallback critical signal.
    _old_log=""
    if [ -f "$STATE" ]; then
      _old_log="$(sed -n 's/.*"log"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$STATE" 2>/dev/null | head -n 1)"
    fi
    _verdict="$(ceremony_notify_receipt_verdict "$PROJECT")"
    _marker=""
    if [ -n "$_old_log" ]; then
      _marker="$(ceremony_notify_log_marker "$PROJECT/$_old_log")"
    fi
    cat > "$STATE" <<EOF
{"status":"IDLE","last_ceremony":"$NAME","ended_at":"$NOW"}
EOF
    # TASK-C7-53: ONE end-of-ceremony summary per policy (see lib table);
    # a log marker folds into this single call, never a second one.
    if ceremony_notify_decide end "$NAME" "$_verdict" "$_marker"; then
      _end_title="MEETING ENDED: $NAME"
      _end_content="Participants resume their paused tasks."
      if [ -n "$_marker" ]; then
        _end_title="MEETING ENDED: $NAME ($_marker in log)"
        _end_content="Participants resume their paused tasks. Critical marker $_marker in session log: $PROJECT/${_old_log:-docs/meetings/}"
      elif [ "$NAME" = "micro_sync" ] && [ "${_verdict,,}" = "fire" ]; then
        _end_content="Participants resume their paused tasks. Guard findings fired this micro_sync (verdict=fire). Log: $PROJECT/${_old_log:-docs/meetings/}"
      fi
      # TASK-C7-54: bounded notify_send — a wedged handshake can no longer
      # wedge the end wrapper after the ceremony has already closed.
      notify_send --title "$_end_title" \
        --content "$_end_content" \
        --action "termux-open-url ${CONTROL_TOWER_URL:-http://127.0.0.1:8080/dashboard}#/overview"
    fi
    echo "ceremony $NAME ended"
    ;;
  *)
    echo "usage: ceremony.sh <project_root> start|end|status [ceremony_name]" >&2
    exit 1
    ;;
esac
