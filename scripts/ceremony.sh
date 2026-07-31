#!/data/data/com.termux/files/usr/bin/bash
# ceremony.sh — Termux:API ceremony state manager for the Startup Enterprise plugin.
# Usage: ceremony.sh <project_root> start|end|status [ceremony_name]
set -u

PROJECT="${1:?usage: ceremony.sh <project_root> start|end|status [name]}"
ACTION="${2:?action required}"
NAME="${3:-}"

STATE="$PROJECT/.agile_system/ceremony_state.json"

PARTICIPANTS_MICRO='["dev-agent","qa-agent","tech-lead-agent","devops-agent","sm-agent"]'
PARTICIPANTS_SPRINT='["po-agent","ux-agent","tech-lead-agent","dev-agent","qa-agent","sm-agent"]'
PARTICIPANTS_EXEC='["ceo-agent","cpo-agent","cmo-agent","cso-agent","cs-agent"]'

case "$NAME" in
  micro_sync) PARTICIPANTS="$PARTICIPANTS_MICRO" ;;
  sprint_cycle) PARTICIPANTS="$PARTICIPANTS_SPRINT" ;;
  exec_review) PARTICIPANTS="$PARTICIPANTS_EXEC" ;;
esac

case "$ACTION" in
  status)
    if [ -f "$STATE" ]; then cat "$STATE"; else echo '{"status":"IDLE"}'; fi
    ;;
  start)
    if [ -f "$STATE" ] && grep -q '"status":"IN_SESSION"' "$STATE"; then
      echo "ceremony already in session: $(cat "$STATE")"
      exit 0
    fi
    mkdir -p "$PROJECT/.agile_system" "$PROJECT/docs/meetings"
    NOW="$(date +%Y-%m-%d_%H%M)"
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
EOF
    termux-notification --title "MEETING STARTED: $NAME" \
      --content "Participants pause their current tasks now. Log: $LOG" \
      --action "termux-open-url ${CONTROL_TOWER_URL:-http://localhost:8080/dashboard}#/meetings" 2>/dev/null || true
    echo "ceremony $NAME started -> $LOG"
    ;;
  end)
    NOW="$(date +%Y-%m-%d_%H%M)"
    cat > "$STATE" <<EOF
{"status":"IDLE","last_ceremony":"$NAME","ended_at":"$NOW"}
EOF
    termux-notification --title "MEETING ENDED: $NAME" \
      --content "Participants resume their paused tasks." \
      --action "termux-open-url ${CONTROL_TOWER_URL:-http://localhost:8080/dashboard}#/overview" 2>/dev/null || true
    echo "ceremony $NAME ended"
    ;;
  *)
    echo "usage: ceremony.sh <project_root> start|end|status [ceremony_name]" >&2
    exit 1
    ;;
esac
