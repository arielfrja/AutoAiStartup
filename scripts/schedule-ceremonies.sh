#!/data/data/com.termux/files/usr/bin/bash
# schedule-ceremonies.sh — register the AI-paced ceremonies with termux-job-scheduler.
# Usage: schedule-ceremonies.sh <project_root> [--dry-run]
# Periods (min job period on Android is 900,000 ms):
#   micro_sync   1h   -> 3,600,000 ms
#   sprint_cycle 8h   -> 28,800,000 ms
#   exec_review  24h  -> 86,400,000 ms
# (Optional research_spike_review cadence runs in-band with exec_review in the runner.)
#
# Phase de-alignment (TASK-C7-48, council ruling §8): termux-job-scheduler has
# NO phase/offset option — a periodic job's phase IS its registration instant
# (minute-of-hour), repeated every period from there. Registering 3001-3003 in
# one burst phase-locked them (micro/sprint collided every 8h, exec with both
# every 24h, and flock losers then skipped silently). So before registering
# EACH job this script waits until the next occurrence of its target minute,
# in chunked sleeps of at most 60s per sleep call (a re-arm stays
# interruptible and the waits are stubbable in tests):
#   micro_sync   job 3001  period 3600000   target :07
#   sprint_cycle job 3002  period 28800000  target :37
#   exec_review  job 3003  period 86400000  target :52
# Jobs register in next-target order (soonest first), so a re-arm finishes
# within one hour of starting; if the clock is already within ±5s of a target
# :MM:00 boundary that job registers immediately. Each job is cancelled and
# re-registered (same --job-id overwrites) at its own target instant, so jobs
# not yet re-armed keep their old registration during the wait — no
# all-jobs-unregistered gap. Phases are minute-of-hour targets: whole-hour UTC
# offsets (e.g. +02/+03) preserve minute-of-hour, which is what makes the
# pure-arithmetic wait below (epoch seconds mod 3600) correct on this device.
# Full phase plan incl. hand-registered 3004: :07 micro / :22 update /
# :37 sprint / :52 exec — every pair >=15m apart (circular minute distance).
# `--battery-not-low` is the scheduler default (true) and is what `-p` showed
# for 3001-3004 before this change; the 3001-3003 argv below is unchanged.
#
# Testability (TASK-C7-48): phase_wait_seconds() is a pure function of
# (now_epoch, target_minute) — ceremony-launch-test.sh §25 extracts and units
# it directly. Env overrides:
#   SCHEDULE_CEREMONIES_NOW_FILE=<file>  read "now" (epoch s) from this file
#     instead of `date +%s`; waits advance the file, so fixtures run entirely
#     in virtual time with a stubbed `sleep` (via PATH) that only records argv.
#   SCHEDULE_CEREMONIES_NO_WAIT=1  register immediately at whatever the
#     current minute is (legacy fixtures that do not exercise phases).
#   SCHEDULE_CEREMONIES_DRY_RUN=1  same as the --dry-run arg: print the phase
#     plan only — no sleeps, no wrappers written, no scheduler calls.
set -e

PROJECT="${1:?usage: schedule-ceremonies.sh <project_root> [--dry-run]}"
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

DRY_RUN=0
case "${2:-}" in
  ''|--dry-run) ;;
  *) echo "usage: schedule-ceremonies.sh <project_root> [--dry-run]" >&2; exit 1 ;;
esac
[ "${2:-}" = "--dry-run" ] && DRY_RUN=1
[ "${SCHEDULE_CEREMONIES_DRY_RUN:-0}" = "1" ] && DRY_RUN=1
NO_WAIT=0
[ "${SCHEDULE_CEREMONIES_NO_WAIT:-0}" = "1" ] && NO_WAIT=1

now_epoch() { # -> epoch seconds (NOW_FILE override for fixtures, else date +%s)
  local _n=""
  if [ -n "${SCHEDULE_CEREMONIES_NOW_FILE:-}" ] && [ -f "$SCHEDULE_CEREMONIES_NOW_FILE" ]; then
    _n="$(cat "$SCHEDULE_CEREMONIES_NOW_FILE" 2>/dev/null || true)"
  fi
  case "$_n" in
    ''|*[!0-9]*) _n="$(date +%s)" ;;
  esac
  printf '%s' "$_n"
}

phase_wait_seconds() { # now_epoch target_minute -> seconds until next :MM:00 (0 within ±5s of it)
  local _now="$1" _target="$2"
  local _cur_min=$(( (_now / 60) % 60 ))
  local _cur_sec=$(( _now % 60 ))
  local _delta_min=$(( (_target - _cur_min + 60) % 60 ))
  local _wait=$(( _delta_min * 60 - _cur_sec ))
  if [ "$_wait" -lt -5 ]; then _wait=$(( _wait + 3600 )); fi
  if [ "$_wait" -lt 0 ] || [ "$_wait" -le 5 ]; then _wait=0; fi
  printf '%s' "$_wait"
}

# Fixed job table (TASK-C7-48): ids and periods unchanged; targets are the
# de-aligned phases. 3004 (update, hand-registered) targets :22 — see NOTE.
JOB_NAMES=(micro_sync sprint_cycle exec_review)
JOB_PERIODS=(3600000 28800000 86400000)
JOB_IDS=(3001 3002 3003)
JOB_TARGETS=(7 37 52)
JOB_WAITS=()
JOB_ORDER=()

compute_phase_order() { # JOB_WAITS/JOB_ORDER from the current now, soonest target first
  local _now _i
  _now="$(now_epoch)"
  JOB_WAITS=()
  for _i in 0 1 2; do
    JOB_WAITS[$_i]="$(phase_wait_seconds "$_now" "${JOB_TARGETS[$_i]}")"
  done
  JOB_ORDER=()
  local _sorted
  _sorted="$(printf '%s %s\n%s %s\n%s %s\n' \
    "${JOB_WAITS[0]}" 0 "${JOB_WAITS[1]}" 1 "${JOB_WAITS[2]}" 2 | sort -n -k1,1)"
  while IFS=' ' read -r _w _i; do
    [ -n "${_i:-}" ] && JOB_ORDER+=("$_i")
  done <<EOF_SORTED
$_sorted
EOF_SORTED
  if [ "${#JOB_ORDER[@]}" -ne 3 ]; then JOB_ORDER=(0 1 2); fi
}

print_phase_plan() {
  local _idx _ord=0
  echo "phase plan (registration-order, soonest target first):"
  for _idx in "${JOB_ORDER[@]}"; do
    _ord=$((_ord + 1))
    printf 'phase plan: %s job=%s period_ms=%s target_minute=%02d wait_s=%s order=%s\n' \
      "${JOB_NAMES[$_idx]}" "${JOB_IDS[$_idx]}" "${JOB_PERIODS[$_idx]}" \
      "${JOB_TARGETS[$_idx]}" "${JOB_WAITS[$_idx]}" "$_ord"
  done
  echo "phase plan: update_check job=3004 period_ms=86400000 target_minute=22 (hand-registered — see header/NOTE manual command)"
}

wait_for_target_minute() { # target_minute label — chunked sleeps (<=60s each) until :MM:00 (±5s = now)
  local _target="$1" _label="$2" _now _wait _chunk _minute
  if [ "$NO_WAIT" = "1" ]; then
    _now="$(now_epoch)"
    _minute=$(( (_now / 60) % 60 ))
    echo "phase wait skipped (SCHEDULE_CEREMONIES_NO_WAIT=1): $label target_minute=$(printf '%02d' "$_target") current_minute=$(printf '%02d' "$_minute")"
    return 0
  fi
  while true; do
    _now="$(now_epoch)"
    _wait="$(phase_wait_seconds "$_now" "$_target")"
    [ "$_wait" = "0" ] && break
    _chunk="$_wait"
    [ "$_chunk" -gt 60 ] && _chunk=60
    sleep "$_chunk"
    # Fixtures advance virtual time here (stub sleep only records argv);
    # with the real clock, date +%s in now_epoch tracks the same advance.
    if [ -n "${SCHEDULE_CEREMONIES_NOW_FILE:-}" ]; then
      printf '%s\n' $((_now + _chunk)) > "$SCHEDULE_CEREMONIES_NOW_FILE" 2>/dev/null || true
    fi
  done
  _now="$(now_epoch)"
  _minute=$(( (_now / 60) % 60 ))
  printf 'phase reached: %s target_minute=%02d registered_minute=%02d epoch=%s\n' \
    "$_label" "$_target" "$_minute" "$_now"
}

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

compute_phase_order
print_phase_plan
if [ "$DRY_RUN" = "1" ]; then
  echo "dry-run: phase plan only — no wrappers written, no jobs registered."
  exit 0
fi

CER_DIR="$PROJECT/.agile_system/ceremonies"
mkdir -p "$CER_DIR"

schedule() {
  local name="$1" period_ms="$2" id="$3" target_minute="$4"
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
  # TASK-C7-48: wait for this job's target minute, THEN cancel+re-register
  # (per-job, at the target instant — not one cancel burst up front, which
  # would leave every job unregistered for the whole wait and re-phase-lock
  # any job that somehow registered early). Same --job-id overwrites.
  wait_for_target_minute "$target_minute" "$name"
  termux-job-scheduler --cancel "$id" >/dev/null 2>&1 || true
  termux-job-scheduler --job-id "$id" --script "$wrapper" --period-ms "$period_ms" --persisted true
  echo "scheduled $name every ${period_ms} ms (job $id) [phase :$(printf '%02d' "$target_minute")]"
}

# NOTE (TASK-C7-15, phase per TASK-C7-48): job 3004 (update_check, 24h) is
# intentionally NOT registered here. Its wrapper
# (.agile_system/ceremonies/update_check.sh, runtime-generated/hand-kept,
# running check-updates.sh --apply) pre-exists the script and is outside the
# generated-wrapper set, so it is LEFT AS-IS. Re-arming 3004 is a MANUAL
# registration of that existing wrapper at the distinct phase :22 (never
# regenerated by this script). Manual distinct-phase command — wait, in
# chunked sleeps of at most 60s, until the next :22:00 (registering within
# ±5s of :22:00 lands the phase), then run exactly:
#   termux-job-scheduler --job-id 3004 --script "<project_root>/.agile_system/ceremonies/update_check.sh" --period-ms 86400000 --persisted true --battery-not-low true
# (--battery-not-low is also the scheduler default; the explicit flag matches
# the pre-C7-48 `-p` record for 3004.) Phase plan with 3004 included:
# :07 micro_sync (3001) / :22 update_check (3004) / :37 sprint_cycle (3002) /
# :52 exec_review (3003). Wrapper timeout above is 2400s (the pre-rearm
# budget): the runner budget is 120s/agent with retries across participants,
# so the old 90s wrapper cut a live ceremony off mid-flight before any agent
# could reply.
for _idx in "${JOB_ORDER[@]}"; do
  schedule "${JOB_NAMES[$_idx]}" "${JOB_PERIODS[$_idx]}" "${JOB_IDS[$_idx]}" "${JOB_TARGETS[$_idx]}"
done

if command -v termux-notification >/dev/null 2>&1; then
  termux-notification --title "Ceremonies Scheduled" \
    --content "micro_sync(1h,:07) sprint_cycle(8h,:37) exec_review(24h,:52) -> $PROJECT (update_check 3004 manual :22)" 2>/dev/null || true
fi
echo "Done. Pending jobs:"
termux-job-scheduler -p 2>/dev/null || true
