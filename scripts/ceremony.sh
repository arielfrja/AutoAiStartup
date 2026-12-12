#!/data/data/com.termux/files/usr/bin/bash
# ceremony.sh — Termux:API ceremony state manager for the Startup Enterprise plugin.
# v2 (2026-08-03): added stale-session watchdog — a session stuck IN_SESSION longer than
# its staleness limit is auto-closed with an ANOMALY RECOVERY notification, so a crashed
# tick can NEVER deadlock the scheduler again (root cause of the 19:23 micro_sync stall).
# Usage: ceremony.sh <project_root> start|end|status [ceremony_name]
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

PARTICIPANTS_MICRO='["dev-agent","qa-agent","tech-lead-agent","devops-agent","sm-agent"]'
PARTICIPANTS_SPRINT='["po-agent","ux-agent","tech-lead-agent","dev-agent","qa-agent","sm-agent"]'
PARTICIPANTS_EXEC='["ceo-agent","cmo-agent","cs-agent","security-agent","agentops-agent"]'

case "$NAME" in
  micro_sync) PARTICIPANTS="$PARTICIPANTS_MICRO" ;;
  sprint_cycle) PARTICIPANTS="$PARTICIPANTS_SPRINT" ;;
  exec_review) PARTICIPANTS="$PARTICIPANTS_EXEC" ;;
esac

# Dogfood active-subset gate (specs §9.4): if the instance schedule.json sets a
# non-empty active_agents list, ceremonies invoke only that subset (catalog
# cadence lists above stay the default). Empty/absent = full catalog.
ACTIVE_AGENTS_FILE="$PROJECT/.agile_system/schedule.json"
if [ -f "$ACTIVE_AGENTS_FILE" ]; then
  FILTERED="$(python3 - "$ACTIVE_AGENTS_FILE" "$PARTICIPANTS" <<'PYFILTER'
import json,sys
try:
    active=json.load(open(sys.argv[1])).get("active_agents") or []
    parts=json.loads(sys.argv[2])
except Exception:
    print(sys.argv[2]); sys.exit(0)
if active:
    kept=[p for p in parts if p in active]
    print(json.dumps(kept) if kept else sys.argv[2])
else:
    print(sys.argv[2])
PYFILTER
)"
  [ -n "$FILTERED" ] && PARTICIPANTS="$FILTERED"
fi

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
        termux-notification --title "ANOMALY RECOVERY: stale $NAME session auto-closed" \
          --content "Stale since $OLD_STARTED — watchdog reset to IDLE; new session starting." 2>/dev/null || true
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
    termux-notification --title "MEETING STARTED: $NAME" \
      --content "Participants pause their current tasks now. Log: $LOG" \
      --action "termux-open-url ${CONTROL_TOWER_URL:-http://127.0.0.1:8080/dashboard}#/meetings" 2>/dev/null || true
    echo "ceremony $NAME started -> $LOG"
    ;;
  end)
    NOW="$(date +%Y-%m-%d_%H%M)"
    cat > "$STATE" <<EOF
{"status":"IDLE","last_ceremony":"$NAME","ended_at":"$NOW"}
EOF
    termux-notification --title "MEETING ENDED: $NAME" \
      --content "Participants resume their paused tasks." \
      --action "termux-open-url ${CONTROL_TOWER_URL:-http://127.0.0.1:8080/dashboard}#/overview" 2>/dev/null || true
    echo "ceremony $NAME ended"
    ;;
  *)
    echo "usage: ceremony.sh <project_root> start|end|status [ceremony_name]" >&2
    exit 1
    ;;
esac
