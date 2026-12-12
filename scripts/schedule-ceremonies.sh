#!/data/data/com.termux/files/usr/bin/bash
# schedule-ceremonies.sh — register the AI-paced ceremonies with termux-job-scheduler.
# Usage: schedule-ceremonies.sh <project_root>
# Periods (min job period on Android is 900,000 ms):
#   micro_sync   1h   -> 3,600,000 ms
#   sprint_cycle 8h   -> 28,800,000 ms
#   exec_review  24h  -> 86,400,000 ms
# (Optional research_spike_review cadence runs in-band with exec_review in the runner.)
set -e

PROJECT="${1:?usage: schedule-ceremonies.sh <project_root>}"
# TASK-C7-43 (C7-34 sibling finding, PR #114): absolutize $PROJECT at startup,
# BEFORE CER_DIR derivation or any wrapper generation. The wrapper heredoc
# below is unquoted (EOF), so $PROJECT expands at generation time and is
# baked verbatim into the wrappers the scheduler later fires from an unknown
# cwd — a relative root would bake a relative path that resolves (or fails)
# against that later cwd. Absolutizing once here fixes every downstream use
# (CER_DIR, wrapper bodies, scheduler --script paths via $CER_DIR, the
# notification) — no per-call patches. A nonexistent root errors clearly
# here instead of mkdir -p silently creating a phantom relative tree.
# Mirrors ceremony-run.sh exactly; the cd runs in a subshell, so this
# script's cwd (and $PWD-based ceremony.sh fallback below) is unaffected.
PROJECT="$(cd "$PROJECT" 2>/dev/null && pwd)" || { echo "project not found: $1" >&2; exit 1; }

# Resolve the bundled ceremony.sh relative to this script (portable across CLI agents).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CEREMONY="$SCRIPT_DIR/ceremony.sh"
if [ ! -f "$CEREMONY" ]; then
  for cand in "$HOME/.config/opencode/scripts/ceremony.sh" "$HOME/.auto-ai-startup/scripts/ceremony.sh" "$PWD/.claude/scripts/ceremony.sh"; do
    if [ -f "$cand" ]; then CEREMONY="$cand"; break; fi
  done
fi
if [ ! -f "$CEREMONY" ]; then
  echo "ceremony.sh not found next to $0 or in known install roots."
  exit 1
fi

CER_DIR="$PROJECT/.agile_system/ceremonies"
mkdir -p "$CER_DIR"

# Cancel previous ceremonies by fixed job ids (avoid --cancel-all: it kills unrelated jobs).
for id in 3001 3002 3003; do
  termux-job-scheduler --cancel "$id" >/dev/null 2>&1 || true
done

schedule() {
  local name="$1" period_ms="$2" id="$3"
  local wrapper="$CER_DIR/${name}.sh"
  cat > "$wrapper" <<EOF
#!/data/data/com.termux/files/usr/bin/bash
bash "$CEREMONY" "$PROJECT" start "$name"
if command -v timeout >/dev/null 2>&1; then
  timeout 2400 bash "$SCRIPT_DIR/ceremony-run.sh" "$PROJECT" "$name" || true
else
  bash "$SCRIPT_DIR/ceremony-run.sh" "$PROJECT" "$name" || true
fi
bash "$CEREMONY" "$PROJECT" end "$name"
EOF
  chmod +x "$wrapper"
  termux-job-scheduler --job-id "$id" --script "$wrapper" --period-ms "$period_ms" --persisted true
  echo "scheduled $name every ${period_ms} ms (job $id)"
}

# NOTE (TASK-C7-15): job 3004 (update_check, 24h) is intentionally NOT
# registered here. Its wrapper (.agile_system/ceremonies/update_check.sh,
# runtime-generated/hand-kept, running check-updates.sh --apply) pre-exists
# the script and is outside the generated-wrapper set, so it is LEFT AS-IS:
# re-arming 3004 is a manual registration of that existing wrapper
# (termux-job-scheduler --job-id 3004 --script <wrapper> --period-ms
# 86400000 --persisted true), not a regeneration by this script. Wrapper
# timeout above is 2400s (the pre-rearm budget): the runner budget is
# 120s/agent with retries across participants, so the old 90s wrapper cut
# a live ceremony off mid-flight before any agent could reply.
schedule micro_sync 3600000 3001
schedule sprint_cycle 28800000 3002
schedule exec_review 86400000 3003

if command -v termux-notification >/dev/null 2>&1; then
  termux-notification --title "Ceremonies Scheduled" \
    --content "micro_sync(1h) sprint_cycle(8h) exec_review(24h) -> $PROJECT" 2>/dev/null || true
fi
echo "Done. Pending jobs:"
termux-job-scheduler -p 2>/dev/null || true
