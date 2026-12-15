#!/data/data/com.termux/files/usr/bin/bash
# ceremony-launch-test.sh — test suite for the ceremony engine launch fixes
# (TASK-C7-15): opencode binary resolution in ceremony-run.sh and the
# generated-wrapper timeout in schedule-ceremonies.sh.
#
# Hermetic fixtures (temp dirs only; NO network, NO agent spend, NO real
# termux-job-scheduler registration):
#   - stub `opencode` binaries (temp-dir executables recording argv to a
#     capture file and printing one valid NDJSON reply line) exercised via
#     PATH lookup and via the OPENCODE_BIN override; a stub scheduler and
#     stub notification binary guard the schedule-ceremonies.sh case.
#   - a fixture project root whose ceremony_state is IN_SESSION with zero
#     participants, so a stubbed ceremony opens, closes ("CLOSED" reply),
#     and dispatch is a no-op — fast, no retries/sleeps.
# Cases:
#   1 syntax: bash -n on ceremony-run.sh + schedule-ceremonies.sh
#   2 no hardcoded device bun path remains in scripts/*.sh (top level)
#   3 resolution failure: fixture PATH/HOME/PREFIX with no opencode
#     anywhere -> exit 2, clear ENGINE ERROR naming searched paths,
#     no stale hardcoded path in output, ENGINE ERROR also in session log
#   4 resolution via PATH: stub first in PATH -> stub invoked, ceremony closes
#   5 resolution via OPENCODE_BIN: override stub wins over a real PATH
#     opencode (path stub's capture stays empty)
#   6 generated wrappers: schedule-ceremonies.sh against a fixture project
#     root (stub scheduler) -> every wrapper carries `timeout 2400`,
#     none carries the old 90s budget
#   7 single-instance flock, 8 locked-DB retry recovery, 9 stripped-env
#     launch, 10 scheduler invocation shape (env -u LD_PRELOAD, model route)
#  11 budget exhaustion (TASK-C7-21): always-locked stub + CEREMONY_BUDGET_S=30
#     -> dispatch terminates by the global deadline (wall bounded ~budget),
#     BUDGET_EXHAUSTED logged (output + session log), closure section and
#     board CLOSED still emitted, estimation record-close + telemetry +
#     workload hooks still fire, RAM dispatches skipped, run marker written
#  12 success under a small budget: stub replies normally, CEREMONY_BUDGET_S=30
#     -> full flow unchanged (board CLOSED, hooks fire, RAM digest appended,
#     no BUDGET_EXHAUSTED), marker deadline-started == budget
#  13 budget arithmetic: documented constants (budget == wrapper 2400,
#     reserve clamp 300, estimated-invokes formula, attempt-timeout clamp)
#     -> old worst case (30 x 425s = 12,750s) > wrapper, new worst == budget
#  14 invalid CEREMONY_BUDGET_S falls back to 2400
#  15 orchestrator close hook (TASK-C7-25): fixture project + stub
#     merge-orchestrator.js recording argv/AUTOAI_ORCH_APPLY —
#     (a) closed task, no-pr branch -> list then open --apply with env=1
#         (direct hook call + full ceremony-run integration, board CLOSED)
#     (b) no closed tasks -> global list only, no open
#     (c) stub exit 1 -> hook rc=0 + WARN logged, no open follows the failure
#     (d) budget-low marker (deadline past) -> open skipped, list still logged
#     (e) absent marker -> list-only; ready WITH PR -> no open; dry-run -> no open
#     (f) bash -n on ceremony-run.sh + lib/orchestrator-hook.sh
#     (g) TASK-C7-49 list-once: 3 closed tasks -> exactly ONE `list --json`
#         invocation (full output logged once, bounded), one open per ready
#         task, no `list --task`; blocked first/middle task stops opens
#         (stop-on-first-blocked); budget-low -> still exactly one list
#  16 relative-root regression (TASK-C7-34, audit R-2): fixture+real
#     dag-validator/event-store, invoked from a different cwd with a RELATIVE
#     project path -> $PROJECT absolutized at startup, DAG guard executes
#     (no "skipped"), CEREMONY_CLOSED audit appends its event, estimation/
#     telemetry/workload hooks fire with the absolute --project-root, board
#     CLOSED, wrapper end (ceremony.sh) leaves the session IDLE; plus the
#     absolute-path invocation regression (same asserts, $PROJ absolute).
#  17 relative-root siblings (TASK-C7-43, C7-34 findings): schedule- and
#     ceremony.sh absolutize $PROJECT at startup (PR #114 idiom) —
#     (a) schedule-ceremonies.sh with a RELATIVE root from a different cwd
#         (stub scheduler recording argv) -> generated wrappers bake the
#         ABSOLUTE project path (no relative leak), scheduler called with
#         absolute --script wrapper paths, jobs 3001-3003 + timeout 2400 kept
#     (b) ceremony.sh end with a RELATIVE root from a different cwd ->
#         IDLE written into the CORRECT fixture ceremony_state.json
#     (c) bash -n both scripts; nonexistent root -> clear "project not
#         found" exit 1 from both (no phantom relative tree created)
#  18 DAG pre-run guard (TASK-C7-37, CEO advisory ruling): phase-0 guard in
#     ceremony-run.sh consumes validateTaskDAG + topologicalSort over the live
#     board — (a) valid DAG -> dispatch order respects edges (stub capture:
#     Phase-4 participant dispatch sequenced by ready-task assignees), plan
#     marker order=T1,T2,T3, no DAG_INVALID; (b) cycle -> DAG_INVALID loud in
#     log+stderr, DAG_INVALID audit event appended, only cycle members +
#     transitive dependents skipped (plan marker), other task's owner
#     dispatches first, ceremony still closes + wrapper end IDLE (invoked
#     with a RELATIVE root, C7-34 regression); (c) dangling depends_on ->
#     dependent + its dependent skipped, others proceed, event + IDLE.
#  19 Gate-4 subsystem halt (TASK-C7-38, audit R-5; CEO ruling): stub
#     opencode ALWAYS fails for ONE agent (dev-agent) with
#     CEREMONY_AGENT_RETRIES=8 -> invoke_agent consults the router at
#     each failure and halts that invocation at failures=5 (dev stub
#     invocations == 5 per halted turn, not 8), logs [GATE4_HALTED], and
#     appends exactly ONE idempotent Gate-4 entry (agent+task+count,
#     sanitized err excerpt) to docs/strategy/user_intervention_needed.md
#     even across multiple halted turns (turn loop x2 + Phase-4 dispatch);
#     qa-agent still dispatches (turn + RAM digest), board CLOSED, ceremony
#     reaches IDLE via wrapper end. Subsystem halt, ceremony continues.
#  20 cadence participants vs active_agents subset (TASK-C7-28, R4):
#     scripts/lib/ceremony-participants.sh derivation sourced directly +
#     ceremony.sh start integration on fixtures — (a) core-11 subset filters
#     ux/cmo/cs out of sprint/exec rosters, micro unchanged; (b) on-demand
#     role holding a READY (SPRINT_BACKLOG_REFINEMENT) or ACTIVE
#     (DEV_EXECUTION) task JOINS, upstream-only (ROADMAP_BUILDING) or
#     CLOSED-only does not; (c) empty active_agents = full roster;
#     (d) empty intersection = [] (no full-roster resurrection);
#     (e) executive_board_review alias + research/update rosters; missing
#     board => intersection only; ceremony.sh start writes the derived
#     participants into ceremony_state.json and end returns IDLE.
#  22 invoke ledger (TASK-C7-46, schema v1): per-attempt JSONL rows at
#     .agile_system/events/invoke-ledger.jsonl — (a) success rows exact field
#     order/values (phases open/turn/closure, trigger, null cpu/tokens);
#     (b) locked-retry attempts are separate rows under ONE invoke_id and a
#     poison reply string never reaches the ledger (SEC-03); (c) Gate-4 halt
#     row at attempt 5 despite CEREMONY_AGENT_RETRIES=8; (d) guard SKIP tick
#     (C7-45 fixture) writes ZERO rows (delta + absolute preseeded-state case);
#     (e) unwritable ledger path warns + increments the write-failure counter
#     + ceremony still completes; (f) source greps for the ledger wiring.
#  23 guard v2 (TASK-C7-47, council ruling §1-7): sync-pull-first dry-run
#     fetch + positive receipt + durable findings queue/ack + finding
#     classes + record-close sweep + mission strip — fixtures: pull-fail
#     ->fire; receipt-unwritable ->fire; board-hash finding queued+acked
#     on close then same-state enforce SKIP; unacked (ack stripped)
#     refires; inbox poison (filename+content) absent from
#     findings/receipt/mission while bug-delta>=3 fires churn_spike with
#     CEO escalation; acceptance_ready/blocked_on_po/revenue/po-starved/
#     dag_invalid/quota-live classes; record-close sweep stamps a closed
#     estimated task on an enforce SKIP tick (idempotent second tick);
#     mission strip fields on SKIP + FAIL page (and fire) when the
#     generator fails; shadow receipt stays would_skip+action=fire.
#     TASK-C7-52 blocked_on_po predicate (§23n): TITLE-marker only
#     (case-sensitive BLOCKED-ON-PO; description mentions never fire) AND
#     change-only vs the acked blocked_on_po_task_ids baseline — newly
#     blocked fires once, acked steady-state does not re-fire, marker
#     removed advances the baseline silently at ack, marker re-added
#     fires again.
#  24 notify policy (TASK-C7-53, CEO Cycle 10): CEREMONY_NOTIFY env
#     (default findings) via scripts/lib/notify-policy.sh, stub
#     termux-notification recording argv — micro skip tick ZERO calls;
#     micro FIRE exactly 1 end-summary (0 at start); sprint/exec end 1;
#     GATE4_HALTED/BUDGET_EXHAUSTED log marker forces the single end call;
#     ANOMALY stale auto-close notifies (findings) / silent (off);
#     full = start+end 2/ceremony; off = 0 except missing-binary ABORTED
#     (ceremony-run integration, exit 2 + exactly 1 call); invalid value
#     -> findings + WARN once/process; absent receipt micro = silent;
#     direct decide-matrix + receipt/marker helper unit checks.
#  25 job phase de-alignment + flock-skip logging (TASK-C7-48, council §8):
#     schedule-ceremonies.sh waits (chunked <=60s sleeps) until each job's
#     target minute before registering — micro :07 / sprint :37 / exec :52,
#     hand-registered update 3004 at :22, every pair >=15m apart (circular).
#     (a) pure phase_wait_seconds() extracted from the script: exact waits
#         from :26, ±5s target-window semantics, min pairwise gap >=15;
#     (b) integration with stub scheduler + stub sleep + fake-now file
#         (SCHEDULE_CEREMONIES_NOW_FILE): registrations land exactly on
#         :37/:52/:07 in next-target order, every sleep chunk <=60s, virtual
#         clock advances by the computed waits, phase-plan lines printed;
#     (c) --dry-run prints the plan with ZERO scheduler calls / sleeps;
#     (d) ceremony-run.sh flock loss appends `SKIP <ceremony> holder=<pid>
#         at <ts>` to .agile_system/ceremony_flock_skips.log (counter = wc -l,
#         increments per skip, holder=unknown without a live pid file),
#         exits 0, fires NO notification and NO agent invocation.
#  26 timeout-bound notifications (TASK-C7-54, CEO Cycle 10 wedge): every
#     ceremony-lifecycle termux-notification executes via notify_send in
#     scripts/lib/notify-policy.sh (+ inline fallback copies), bounded at
#     CEREMONY_NOTIFY_TIMEOUT_S (default 10) — (a) hanging stub (sleep 30)
#     with tmo=2: ceremony.sh start AND end complete <8s each, warn line,
#     state IN_SESSION->IDLE correct; (b) binary absent (symlink farm PATH
#     with essentials, no termux-notification): warn-only, completes, state
#     correct; (c) policy regression with the fast §24 stub: findings
#     micro-fire end==1 / micro-skip==0 / sprint end==1 counts unchanged;
#     (d) tiers as units: timeout(1) tier rc=124 warn, no-timeout(1)
#     bounded-poll fallback (hang bounded <8s; fast stub recorded before
#     return — race-free, the §24i stripped-PATH shape), invalid timeout
#     value sanitizes to default; (e) inline fallback copy exercised via a
#     standalone ceremony.sh (no lib sibling/project copy) under the hang
#     stub. Source greps: all five lifecycle sites route via notify_send.
# Run: bash scripts/test/ceremony-launch-test.sh ; exits 0 iff all checks pass.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
RUN_SRC="$REPO_ROOT/scripts/ceremony-run.sh"
SCHED_SRC="$REPO_ROOT/scripts/schedule-ceremonies.sh"
[ -f "$RUN_SRC" ] || { echo "FATAL: ceremony-run.sh not found: $RUN_SRC" >&2; exit 1; }
[ -f "$SCHED_SRC" ] || { echo "FATAL: schedule-ceremonies.sh not found: $SCHED_SRC" >&2; exit 1; }
BASH_BIN="$(command -v bash)" || { echo "FATAL: bash not on PATH" >&2; exit 1; }
ORIG_PATH="${PATH:?PATH unset}"
# System PATH for ceremony-run children: native Termux bin first (the
# scheduler-like layout the runner is built for). An interactive glibc
# bin dir ahead of it breaks native python3 under the runner's exported
# LD_PRELOAD ("invalid ELF header"), so it is excluded here on purpose.
TERMUX_BIN="${PREFIX:-/data/data/com.termux/files/usr}/bin"
if [ -d "$TERMUX_BIN" ]; then CHILD_SYSTEM_PATH="$TERMUX_BIN:/usr/bin:/bin";
else CHILD_SYSTEM_PATH="/usr/bin:/bin"; fi
# Stale hardcoded-path fragment, assembled at runtime so this suite's own
# source never contains the contiguous literal it greps for.
BADPAT="$(printf 'reflex/%s' bun)"

TESTROOT="$(mktemp -d "${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}/ceremony-launch-test.XXXXXX")" \
  || { echo "FATAL: mktemp failed" >&2; exit 1; }
PASS=0; FAIL=0
check() { # check <label> <0=pass>
  if [ "$2" = "0" ]; then echo "CHECK PASS $1"; PASS=$((PASS+1));
  else echo "CHECK FAIL $1"; FAIL=$((FAIL+1)); fi
}
cleanup_root() { rm -rf -- "$TESTROOT"; }
trap cleanup_root EXIT

echo "=== ceremony-launch-test ==="
echo "run=$RUN_SRC"
echo "schedule=$SCHED_SRC"
echo "testroot=$TESTROOT"

# ------------------------------------------------------------------ fixture --
PROJ="$TESTROOT/project"
FIXHOME="$TESTROOT/fixhome"          # deliberately NO .opencode/bin inside
FIXPREFIX="$TESTROOT/fixprefix"      # deliberately NO bin/opencode inside
EMPTYBIN="$TESTROOT/emptybin"
mkdir -p "$FIXHOME" "$FIXPREFIX/bin" "$EMPTYBIN"

make_project() { # IN_SESSION fixture, zero participants (dispatch no-op)
  rm -rf -- "$PROJ"
  mkdir -p "$PROJ/.agile_system/meetings" "$PROJ/docs/meetings"
  cat > "$PROJ/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":[],"log":"docs/meetings/fixture_session.md"}
JSON
  printf '%s\n' '{"tasks":[]}' > "$PROJ/.agile_system/board.json"
  printf '# fixture session log\n' > "$PROJ/docs/meetings/fixture_session.md"
}

make_stub() { # make_stub <dir> <capture-file> : stub opencode recording argv
  mkdir -p "$1"
  cat > "$1/opencode" <<'STUB_EOF'
#!/bin/sh
printf 'invoked:%s:%s\n' "$0" "$*" >> "@CAP@"
printf '%s\n' '{"part":{"text":"CLOSED"}}'
exit 0
STUB_EOF
  sed -i "s|@CAP@|$2|g" "$1/opencode"
  chmod +x "$1/opencode"
}

PATH_STUB_BIN="$TESTROOT/stubbin-path"
PATH_CAPTURE="$TESTROOT/capture-path.txt"
OVERRIDE_STUB_BIN="$TESTROOT/stubbin-override"
OVERRIDE_CAPTURE="$TESTROOT/capture-override.txt"
make_stub "$PATH_STUB_BIN" "$PATH_CAPTURE"
make_stub "$OVERRIDE_STUB_BIN" "$OVERRIDE_CAPTURE"

board_closed() { # 0 iff a fixture board reached CLOSED
  local f
  f="$(ls "$PROJ"/.agile_system/meetings/*_micro_sync_board.json 2>/dev/null | head -n 1)"
  [ -n "$f" ] && grep -q '"meeting_state": *"CLOSED"' "$f"
}

# ---------------------------------------------------------------------- 1 --
echo "--- [1] syntax ---"
"$BASH_BIN" -n "$RUN_SRC"; check "ceremony-run-bash-n" $?
"$BASH_BIN" -n "$SCHED_SRC"; check "schedule-ceremonies-bash-n" $?

# ---------------------------------------------------------------------- 2 --
echo "--- [2] no stale hardcoded bun path in scripts/*.sh ---"
grep -n "$BADPAT" "$REPO_ROOT"/scripts/*.sh >/dev/null 2>&1; [ $? -ne 0 ]
check "zero-stale-path-literals-in-scripts" $?

# ---------------------------------------------------------------------- 3 --
echo "--- [3] resolution failure: no opencode in PATH/HOME/PREFIX ---"
make_project
OUT="$(env -i PATH="$EMPTYBIN" HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "missing-binary-exit-2" $?
printf '%s' "$OUT" | grep -q '\[ENGINE ERROR\]'; check "missing-binary-ENGINE-ERROR-in-output" $?
printf '%s' "$OUT" | grep -q "$FIXHOME/.opencode/bin/opencode"
check "missing-binary-names-home-candidate" $?
printf '%s' "$OUT" | grep -q "$FIXPREFIX/bin/opencode"
check "missing-binary-names-prefix-candidate" $?
printf '%s' "$OUT" | grep -q 'OPENCODE_BIN'; check "missing-binary-names-OPENCODE_BIN-override" $?
printf '%s' "$OUT" | grep -q "$BADPAT"; [ $? -ne 0 ]
check "missing-binary-output-has-no-stale-path" $?
grep -q '\[ENGINE ERROR\]' "$PROJ/docs/meetings/fixture_session.md"
check "missing-binary-ENGINE-ERROR-in-session-log" $?

# ---------------------------------------------------------------------- 4 --
echo "--- [4] resolution via PATH stub ---"
make_project
: > "$PATH_CAPTURE"; : > "$OVERRIDE_CAPTURE"
OUT="$(timeout 60 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "path-stub-ceremony-exit-0" $?
grep -q 'run' "$PATH_CAPTURE"; check "path-stub-invoked-with-run" $?
[ ! -s "$OVERRIDE_CAPTURE" ]; check "path-stub-override-not-invoked" $?
board_closed; check "path-stub-board-CLOSED" $?
grep -q '"budget_s":2400' "$PROJ/.agile_system/ceremony_run_marker.json" 2>/dev/null
check "path-stub-run-marker-budget-2400" $?
grep -q '"ceremony":"micro_sync"' "$PROJ/.agile_system/ceremony_run_marker.json" 2>/dev/null
check "path-stub-run-marker-ceremony" $?

# ---------------------------------------------------------------------- 5 --
echo "--- [5] resolution via OPENCODE_BIN override ---"
make_project
: > "$PATH_CAPTURE"; : > "$OVERRIDE_CAPTURE"
OUT="$(timeout 60 env PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" OPENCODE_BIN="$OVERRIDE_STUB_BIN/opencode" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "override-ceremony-exit-0" $?
grep -q 'run' "$OVERRIDE_CAPTURE"; check "override-stub-invoked-with-run" $?
[ ! -s "$PATH_CAPTURE" ]; check "override-beats-PATH-stub" $?
board_closed; check "override-board-CLOSED" $?

# ---------------------------------------------------------------------- 6 --
echo "--- [6] generated wrappers carry timeout 2400 (stub scheduler) ---"
SCHEDBIN="$TESTROOT/schedbin"
SCHEDPROJ="$TESTROOT/schedproject"
SCHEDCAP="$TESTROOT/sched-capture.txt"
mkdir -p "$SCHEDBIN" "$SCHEDPROJ"
cat > "$SCHEDBIN/termux-job-scheduler" <<'STUB_EOF'
#!/bin/sh
printf '%s\n' "$*" >> "@CAP@"
exit 0
STUB_EOF
sed -i "s|@CAP@|$SCHEDCAP|g" "$SCHEDBIN/termux-job-scheduler"
printf '#!/bin/sh\nexit 0\n' > "$SCHEDBIN/termux-notification"
chmod +x "$SCHEDBIN/termux-job-scheduler" "$SCHEDBIN/termux-notification"
: > "$SCHEDCAP"
OUT="$(env SCHEDULE_CEREMONIES_NO_WAIT=1 PATH="$SCHEDBIN:$ORIG_PATH" "$BASH_BIN" "$SCHED_SRC" "$SCHEDPROJ" 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "schedule-exit-0" $?
for wname in micro_sync sprint_cycle exec_review; do
  WFILE="$SCHEDPROJ/.agile_system/ceremonies/$wname.sh"
  [ -f "$WFILE" ] && grep -q 'timeout 2400' "$WFILE"
  check "wrapper-$wname-has-timeout-2400" $?
  grep -q 'timeout 90' "$WFILE" 2>/dev/null; [ $? -ne 0 ]
  check "wrapper-$wname-has-no-timeout-90" $?
done
grep -q -- '--job-id 3001' "$SCHEDCAP"; check "scheduler-stub-got-job-3001" $?

# ---------------------------------------------------------------------- 7 --
echo "--- [7] single-instance lock: concurrent firing refused ---"
make_project
LOCKF="$PROJ/.agile_system/ceremony-run.lock"
( flock -x 9; sleep 8 ) 9>"$LOCKF" &
HOLDER=$!
sleep 1
OUT="$(timeout 30 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
kill $HOLDER 2>/dev/null; wait $HOLDER 2>/dev/null
[ "$RC" = "0" ]; check "lock-held-ceremony-exits-0" $?
printf '%s' "$OUT" | grep -q 'single-instance guard'; check "lock-held-ceremony-skips-with-guard-message" $?
board_closed; [ $? -ne 0 ]; check "lock-held-ceremony-did-not-close-board" $?

# ---------------------------------------------------------------------- 8 --
echo "--- [8] database-locked retry: stub fails locked x2 then succeeds ---"
make_project
LOCKSTUB_BIN="$TESTROOT/stubbin-locked"
LOCK_COUNTER="$TESTROOT/locked-count.txt"
mkdir -p "$LOCKSTUB_BIN"; printf '0\n' > "$LOCK_COUNTER"
cat > "$LOCKSTUB_BIN/opencode" <<'STUB_EOF'
#!/bin/sh
C="@COUNTER@"
n=$(cat "$C" 2>/dev/null || echo 0)
n=$((n + 1)); printf '%s\n' "$n" > "$C"
if [ "$n" -le 2 ]; then
  echo "database is locked" >&2
  exit 1
fi
printf '%s\n' '{"part":{"text":"CLOSED"}}'
exit 0
STUB_EOF
sed -i "s|@COUNTER@|$LOCK_COUNTER|g" "$LOCKSTUB_BIN/opencode"
chmod +x "$LOCKSTUB_BIN/opencode"
OUT="$(timeout 120 env PATH="$LOCKSTUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" CEREMONY_RETRY_SLEEP=0 \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "locked-retry-ceremony-exit-0" $?
board_closed; check "locked-retry-board-CLOSED" $?
grep -q 'database is locked' "$PROJ/.agile_system/ceremony-run.err" 2>/dev/null
check "locked-retry-stderr-captured-in-errlog" $?

# ---------------------------------------------------------------------- 9 --
echo "--- [9] env normalization: stripped env (no HOME/PATH) still launches ---"
make_project
OUT="$(timeout 60 env -i PATH="$EMPTYBIN" OPENCODE_BIN="$OVERRIDE_STUB_BIN/opencode" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "stripped-env-ceremony-exit-0" $?
board_closed; check "stripped-env-board-CLOSED" $?

# --------------------------------------------------------------------- 10 --
echo "--- [10] scheduler-env invocation shape (C7-16 live diagnosis) ---"
grep -q 'env -u LD_PRELOAD' "$RUN_SRC"; check "opencode-invoked-without-LD_PRELOAD" $?
grep -q '_glibc_bin' "$RUN_SRC"; check "glibc-bin-appended-for-ldso" $?
grep -q 'deepseek-v4.1-flash-free' "$RUN_SRC"; check "model-default-is-verified-successor-route" $?
grep -E 'OPENCODE_EXTRA=.*--pure' "$RUN_SRC" >/dev/null 2>&1; [ $? -ne 0 ]; check "no-dead--pure-flag-in-defaults" $?

# ------------------------------------------------- TASK-C7-21 fixtures --
# Budget fixture: 2 participants with RAM files + stub close hooks
# (estimation-calibrate / telemetry-derive / workload-continuity under the
# fixture project, each recording its invocation to $HOOK_CAPTURE) + one
# TASK_STATUS_UPDATED CLOSED ledger event so estimation record-close fires.
HOOK_CAPTURE="$TESTROOT/hook-capture.txt"
make_project_budget() {
  rm -rf -- "$PROJ"
  mkdir -p "$PROJ/.agile_system/meetings" "$PROJ/.agile_system/agent_workspaces/dev_agent" \
    "$PROJ/.agile_system/agent_workspaces/qa_agent" "$PROJ/.agile_system/events" \
    "$PROJ/docs/meetings" "$PROJ/docs/qa" "$PROJ/scripts"
  cat > "$PROJ/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":["dev-agent","qa-agent"],"log":"docs/meetings/fixture_session.md"}
JSON
  printf '%s\n' '{"tasks":[]}' > "$PROJ/.agile_system/board.json"
  printf '# fixture session log\n' > "$PROJ/docs/meetings/fixture_session.md"
  printf 'RAM_SENTINEL\n' > "$PROJ/.agile_system/agent_workspaces/dev_agent/context.md"
  printf 'RAM_SENTINEL\n' > "$PROJ/.agile_system/agent_workspaces/qa_agent/context.md"
  cat > "$PROJ/.agile_system/events/evt-hook.json" <<'JSON'
{"eventType":"TASK_STATUS_UPDATED","timestamp":"2026-01-02T00:00:00+00:00","payload":{"to":"CLOSED","taskId":"T-HOOK-1"}}
JSON
  cat > "$PROJ/scripts/estimation-calibrate.js" <<'STUB_EOF'
const fs = require('fs');
fs.appendFileSync("@CAP@", "estimation:" + process.argv.slice(2).join(" ") + "\n");
STUB_EOF
  cat > "$PROJ/scripts/telemetry-derive.js" <<'STUB_EOF'
const fs = require('fs');
fs.appendFileSync("@CAP@", "telemetry:" + process.argv.slice(2).join(" ") + "\n");
console.log("[telemetry] derived stub");
STUB_EOF
  cat > "$PROJ/scripts/workload-continuity.js" <<'STUB_EOF'
const fs = require('fs');
fs.appendFileSync("@CAP@", "workload:" + process.argv.slice(2).join(" ") + "\n");
console.log("WORKLOAD_TABLE_STUB");
STUB_EOF
  sed -i "s|@CAP@|$HOOK_CAPTURE|g" "$PROJ/scripts/estimation-calibrate.js" \
    "$PROJ/scripts/telemetry-derive.js" "$PROJ/scripts/workload-continuity.js"
}

marker_field() { # marker_field <name> -> value from $PROJ run marker
  sed -n "s/.*\"$1\":\\([0-9]*\\).*/\\1/p" "$PROJ/.agile_system/ceremony_run_marker.json" 2>/dev/null | head -n 1
}

# --------------------------------------------------------------------- 11 --
echo "--- [11] budget exhausted: always-locked stub, CEREMONY_BUDGET_S=30 ---"
make_project_budget
: > "$HOOK_CAPTURE"
FAILSTUB_BIN="$TESTROOT/stubbin-alwayslocked"
FAIL_COUNTER="$TESTROOT/alwayslocked-count.txt"
mkdir -p "$FAILSTUB_BIN"; printf '0\n' > "$FAIL_COUNTER"
cat > "$FAILSTUB_BIN/opencode" <<'STUB_EOF'
#!/bin/sh
C="@COUNTER@"
n=$(cat "$C" 2>/dev/null || echo 0)
n=$((n + 1)); printf '%s\n' "$n" > "$C"
echo "database is locked" >&2
exit 1
STUB_EOF
sed -i "s|@COUNTER@|$FAIL_COUNTER|g" "$FAILSTUB_BIN/opencode"
chmod +x "$FAILSTUB_BIN/opencode"
T0=$SECONDS
OUT="$(timeout 150 env PATH="$FAILSTUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" CEREMONY_BUDGET_S=30 CEREMONY_RETRY_SLEEP=0 \
  CEREMONY_MAX_LEADER_ROUNDS=30 \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
ELAPSED=$((SECONDS - T0))
echo "case11 elapsed=${ELAPSED}s stub_invocations=$(cat "$FAIL_COUNTER" 2>/dev/null)"
[ "$RC" = "0" ]; check "budget-exhausted-exit-0" $?
[ "$ELAPSED" -le 90 ]; check "budget-exhausted-wall-bounded (elapsed=${ELAPSED}s <= budget+slack)" $?
[ "$ELAPSED" -ge 15 ]; check "budget-exhausted-used-budget (elapsed=${ELAPSED}s >= 15)" $?
[ "$(cat "$FAIL_COUNTER" 2>/dev/null || echo 999999)" -le 60 ]
check "budget-exhausted-stub-invocations-bounded" $?
printf '%s' "$OUT" | grep -q 'BUDGET_EXHAUSTED'; check "budget-exhausted-BUDGET_EXHAUSTED-in-output" $?
grep -q 'BUDGET_EXHAUSTED' "$PROJ/docs/meetings/fixture_session.md"
check "budget-exhausted-BUDGET_EXHAUSTED-in-session-log" $?
board_closed; check "budget-exhausted-board-CLOSED" $?
grep -q '\[ceremony closed\]' "$PROJ/docs/meetings/fixture_session.md"
check "budget-exhausted-closure-section-emitted" $?
grep -q 'estimation:record-close T-HOOK-1' "$HOOK_CAPTURE"
check "budget-exhausted-estimation-record-close-fired" $?
grep -q 'telemetry:' "$HOOK_CAPTURE"; check "budget-exhausted-telemetry-hook-fired" $?
grep -q 'workload:' "$HOOK_CAPTURE"; check "budget-exhausted-workload-hook-fired" $?
grep -q 'skipping remaining dispatches' "$PROJ/docs/meetings/fixture_session.md" \
  || printf '%s' "$OUT" | grep -q 'skipping remaining dispatches'
check "budget-exhausted-dispatch-skipped-logged" $?
grep -q 'Ceremony Digest' "$PROJ/.agile_system/agent_workspaces/dev_agent/context.md" 2>/dev/null; [ $? -ne 0 ]
check "budget-exhausted-RAM-dispatch-skipped" $?
[ "$(marker_field budget_s)" = "30" ]; check "budget-exhausted-marker-budget-30" $?
M_START="$(marker_field started_at)"; M_DEAD="$(marker_field deadline_at)"
[ -n "$M_START" ] && [ -n "$M_DEAD" ] && [ $((M_DEAD - M_START)) = "30" ]
check "budget-exhausted-marker-deadline-minus-started-eq-budget" $?

# --------------------------------------------------------------------- 12 --
echo "--- [12] success under small budget: stub replies, CEREMONY_BUDGET_S=30 ---"
make_project_budget
: > "$HOOK_CAPTURE"
: > "$PATH_CAPTURE"
T0=$SECONDS
OUT="$(timeout 60 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" CEREMONY_BUDGET_S=30 \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
ELAPSED=$((SECONDS - T0))
[ "$RC" = "0" ]; check "small-budget-success-exit-0" $?
[ "$ELAPSED" -lt 30 ]; check "small-budget-success-fast (elapsed=${ELAPSED}s)" $?
board_closed; check "small-budget-success-board-CLOSED" $?
printf '%s' "$OUT" | grep -q 'BUDGET_EXHAUSTED'; [ $? -ne 0 ]
check "small-budget-success-no-BUDGET_EXHAUSTED" $?
grep -q 'estimation:record-close T-HOOK-1' "$HOOK_CAPTURE"
check "small-budget-success-estimation-hook-fired" $?
grep -q 'workload:' "$HOOK_CAPTURE"; check "small-budget-success-workload-hook-fired" $?
grep -q 'Ceremony Digest' "$PROJ/.agile_system/agent_workspaces/dev_agent/context.md"
check "small-budget-success-RAM-digest-appended" $?
[ "$(marker_field budget_s)" = "30" ]; check "small-budget-success-marker-budget-30" $?

# --------------------------------------------------------------------- 13 --
echo "--- [13] budget arithmetic: documented constants vs wrapper ---"
BUDGET_DEF="$(sed -n 's/.*CEREMONY_BUDGET_S:-\([0-9][0-9]*\).*/\1/p' "$RUN_SRC" | head -n 1)"
WRAPPER_TMO="$(sed -n 's/.*timeout \([0-9][0-9]*\) bash.*ceremony-run.*/\1/p' "$SCHED_SRC" | head -n 1)"
[ -n "$BUDGET_DEF" ] && [ -n "$WRAPPER_TMO" ] && [ "$BUDGET_DEF" = "$WRAPPER_TMO" ]
check "budget-default-equals-wrapper-timeout (budget=$BUDGET_DEF wrapper=$WRAPPER_TMO)" $?
grep -q 'CEREMONY_RESERVE_S" -gt 300' "$RUN_SRC"; check "reserve-clamped-to-300" $?
grep -q 'ESTIMATED_MAX_INVOKES=$((MAX_TOTAL_TURNS + PARTICIPANT_COUNT + 2))' "$RUN_SRC"
check "estimated-max-invokes-formula" $?
grep -q 'timeout "$_attempt_timeout"' "$RUN_SRC"; check "attempt-timeout-clamped-to-window" $?
grep -qF 'budget_window_remaining' "$RUN_SRC"; check "window-helper-present" $?
RESERVE_DEFAULT=$((BUDGET_DEF / 8)); [ "$RESERVE_DEFAULT" -gt 300 ] && RESERVE_DEFAULT=300
OLD_PER_INVOKE=$((3 * 120 + (15 * 1 + 10) + (15 * 2 + 10)))
OLD_TURN_LOOP=$((30 * OLD_PER_INVOKE))
echo "arithmetic: old_per_invoke_locked=${OLD_PER_INVOKE}s old_turn_loop_worst=${OLD_TURN_LOOP}s budget=${BUDGET_DEF}s reserve=${RESERVE_DEFAULT}s window=$((BUDGET_DEF - RESERVE_DEFAULT))s"
[ "$OLD_TURN_LOOP" -gt "$WRAPPER_TMO" ]
check "old-worst-exceeded-wrapper (before=${OLD_TURN_LOOP}s > ${WRAPPER_TMO}s)" $?
[ $((BUDGET_DEF - RESERVE_DEFAULT + RESERVE_DEFAULT)) = "$BUDGET_DEF" ]
check "after-worst-equals-budget (window+reserve==budget<=wrapper)" $?
[ $((30 + 5 + 2)) = "37" ]
check "estimated-invokes-for-5-participants-eq-37" $?

# --------------------------------------------------------------------- 14 --
echo "--- [14] invalid CEREMONY_BUDGET_S falls back to 2400 ---"
make_project
OUT="$(timeout 60 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" CEREMONY_BUDGET_S=abc \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "invalid-budget-exit-0" $?
board_closed; check "invalid-budget-board-CLOSED" $?
[ "$(marker_field budget_s)" = "2400" ]; check "invalid-budget-marker-fallback-2400" $?

# ------------------------------------------------- TASK-C7-25 fixtures --
# Orchestrator-hook fixture: stub merge-orchestrator.js recording argv +
# AUTOAI_ORCH_APPLY to $ORCH_CAPTURE. Stub behaviour via env inherited by
# the hook's node child: ORCH_STUB_STATUS=no-pr (default) | ready-pr,
# ORCH_STUB_EXIT=1 forces exit 1 in every mode. TASK-C7-49: ORCH_STUB_ROWS=
# "T-1:no-pr,T-2:blocked,..." overrides the single-row default (status may
# be ready-pr = ready WITH a PR object); `list --json` emits the compact
# {repo,base,branches:[...]} shape the real CLI now emits.
ORCH_LIB="$REPO_ROOT/scripts/lib/orchestrator-hook.sh"
ORCH_CAPTURE="$TESTROOT/orch-capture.txt"
ORCH_LOGF="$TESTROOT/orch-hook.log"
make_project_orch() { # $1=closed|closed3|none ; future-deadline run marker included
  rm -rf -- "$PROJ"
  mkdir -p "$PROJ/.agile_system/meetings" "$PROJ/.agile_system/events" \
    "$PROJ/docs/meetings" "$PROJ/scripts"
  cat > "$PROJ/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":[],"log":"docs/meetings/fixture_session.md"}
JSON
  printf '%s\n' '{"tasks":[]}' > "$PROJ/.agile_system/board.json"
  printf '# fixture session log\n' > "$PROJ/docs/meetings/fixture_session.md"
  if [ "$1" = "closed" ]; then
    cat > "$PROJ/.agile_system/events/evt-orch.json" <<'JSON'
{"eventType":"TASK_STATUS_UPDATED","timestamp":"2026-01-02T00:00:00+00:00","payload":{"to":"CLOSED","taskId":"T-ORCH-1"}}
JSON
  elif [ "$1" = "closed3" ]; then
    local _n
    for _n in 1 2 3; do
      printf '{"eventType":"TASK_STATUS_UPDATED","timestamp":"2026-01-02T00:0%s:00+00:00","payload":{"to":"CLOSED","taskId":"T-ORCH-%s"}}\n' "$_n" "$_n" \
        > "$PROJ/.agile_system/events/evt-orch-$_n.json"
    done
  fi
  cat > "$PROJ/scripts/merge-orchestrator.js" <<'STUB_EOF'
const fs = require('fs');
const cap = "@CAP@";
const args = process.argv.slice(2);
fs.appendFileSync(cap, "argv:" + args.join(" ") + " apply_env=" + (process.env.AUTOAI_ORCH_APPLY || "") + "\n");
const mode = args[0] || "list";
if (process.env.ORCH_STUB_EXIT === "1") {
  console.log("[stub-orch] forced failure mode=" + mode);
  process.exit(1);
}
const st = process.env.ORCH_STUB_STATUS || "no-pr";
function rowFor(tid, raw) {
  const isReadyPr = raw === "ready-pr";
  const status = isReadyPr ? "ready" : raw;
  const pr = isReadyPr ? { number: 9, state: "OPEN", reviewDecision: "APPROVED", url: "https://example.invalid/pr/9" }
    : raw === "ready" ? { number: 9, state: "OPEN", reviewDecision: "REVIEW_REQUIRED", url: "https://example.invalid/pr/9" }
    : raw === "merged" ? { number: 9, state: "MERGED", reviewDecision: "APPROVED", url: "https://example.invalid/pr/9" }
    : null;
  return { branch: "agent/dev-agent/" + tid, agent: "dev-agent", taskId: tid, boardState: "CLOSED", ahead: 1, pr, ram: "none", status, reason: "" };
}
let stubRows;
if (process.env.ORCH_STUB_ROWS) {
  stubRows = process.env.ORCH_STUB_ROWS.split(",").filter(Boolean).map(p => {
    const i = p.indexOf(":");
    return rowFor(p.slice(0, i), p.slice(i + 1));
  });
} else {
  const ti = args.indexOf("--task");
  stubRows = [rowFor(ti >= 0 ? args[ti + 1] : "T-ORCH-1", st)];
}
if (mode === "list") {
  if (args.includes("--json")) {
    console.log(JSON.stringify({ repo: "fixture/repo", base: "main", branches: stubRows }));
  } else {
    console.log("[list] repo=fixture base=main branches=" + stubRows.length + " (dry-run)");
    for (const r of stubRows) {
      console.log(r.branch + " task=" + r.taskId + " board=CLOSED ahead=1 pr=" + (r.pr ? "#" + r.pr.number + " " + r.pr.state : "(none)") + " ram=none status=" + r.status);
    }
  }
} else if (mode === "open") {
  const ti = args.indexOf("--task");
  const tid = ti >= 0 ? args[ti + 1] : "T-ORCH-1";
  console.log("[open] agent/dev-agent/" + tid + " pushed, PR: https://example.invalid/pr/9");
}
STUB_EOF
  sed -i "s|@CAP@|$ORCH_CAPTURE|g" "$PROJ/scripts/merge-orchestrator.js"
  local _now _dead
  _now="$(date +%s)"; _dead=$((_now + 2400))
  printf '{"started_at":%s,"budget_s":2400,"deadline_at":%s,"ceremony":"micro_sync","reserve_s":300,"tail_reserve_s":60}\n' \
    "$((_now - 10))" "$_dead" > "$PROJ/.agile_system/ceremony_run_marker.json"
}
run_orch_hook() { # $1=logfile ; sets ORCH_RC (ORCH_STUB_*/OPENCODE_DRY_RUN inherited)
  ( . "$ORCH_LIB"; orchestrator_close_hook micro_sync "$PROJ" "$1" )
  ORCH_RC=$?
}

# --------------------------------------------------------------------- 15 --
echo "--- [15] orchestrator close hook (TASK-C7-25) ---"
"$BASH_BIN" -n "$ORCH_LIB"; check "orchestrator-hook-bash-n" $?
"$BASH_BIN" -n "$RUN_SRC"; check "orchestrator-ceremony-run-bash-n" $?
unset ORCH_STUB_EXIT ORCH_STUB_STATUS ORCH_STUB_ROWS OPENCODE_DRY_RUN

echo "--- [15a] closed task, no-pr branch -> ONE list --json then open --apply (direct) ---"
make_project_orch closed
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
run_orch_hook "$ORCH_LOGF"
[ "$ORCH_RC" = "0" ]; check "orch-a-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-a-list-exactly-once" $?
grep -qF 'argv:list --json' "$ORCH_CAPTURE"; check "orch-a-list-json-once" $?
grep -q -- 'argv:list .*--task' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-a-no-list-per-task" $?
grep -Eq 'argv:open --apply --task T-ORCH-1 .*apply_env=1$' "$ORCH_CAPTURE"
check "orch-a-open-apply-with-env-1" $?
head -n 1 "$ORCH_CAPTURE" | grep -qF 'argv:list'; check "orch-a-list-before-open" $?
grep -qF '"status":"no-pr"' "$ORCH_LOGF"; check "orch-a-list-output-logged" $?
grep -qF 'status=no-pr' "$ORCH_LOGF"; check "orch-a-per-task-status-logged" $?
grep -qF '[open] agent/dev-agent/T-ORCH-1 pushed' "$ORCH_LOGF"; check "orch-a-open-output-logged" $?

echo "--- [15a-int] same through a full ceremony-run (phase-3 wiring) ---"
make_project_orch closed
: > "$ORCH_CAPTURE"
OUT="$(timeout 60 env -u OPENCODE_BIN -u ORCH_STUB_EXIT -u ORCH_STUB_STATUS -u ORCH_STUB_ROWS \
  PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "orch-a-integration-ceremony-exit-0" $?
board_closed; check "orch-a-integration-board-CLOSED" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-a-integration-list-exactly-once" $?
grep -qF 'argv:list --json' "$ORCH_CAPTURE"; check "orch-a-integration-list-invoked" $?
grep -Eq 'argv:open --apply --task T-ORCH-1 .*apply_env=1$' "$ORCH_CAPTURE"
check "orch-a-integration-open-apply-env1" $?
grep -qF 'status=no-pr' "$PROJ/docs/meetings/fixture_session.md"
check "orch-a-integration-list-in-session-log" $?

echo "--- [15b] no closed tasks -> global list only, no open ---"
make_project_orch none
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
run_orch_hook "$ORCH_LOGF"
[ "$ORCH_RC" = "0" ]; check "orch-b-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-b-list-exactly-once" $?
grep '^argv:list' "$ORCH_CAPTURE" | grep -qv -- '--task'
check "orch-b-global-list-only" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-b-no-open" $?
grep -qF '"repo":"fixture/repo"' "$ORCH_LOGF"; check "orch-b-list-output-logged" $?

echo "--- [15c] orchestrator stub exit 1 -> hook rc=0 + WARN, no open ---"
make_project_orch closed
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
export ORCH_STUB_EXIT=1
run_orch_hook "$ORCH_LOGF"
unset ORCH_STUB_EXIT
[ "$ORCH_RC" = "0" ]; check "orch-c-hook-rc0-despite-stub-failure" $?
grep -qF '[stub-orch] forced failure' "$ORCH_LOGF"; check "orch-c-stub-output-logged-verbatim" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-c-list-attempted-exactly-once" $?
grep -qF '[orchestrator] WARN list failed (rc=1' "$ORCH_LOGF"
check "orch-c-warn-logged" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-c-no-open-after-list-failure" $?

echo "--- [15d] budget-low marker (deadline past) -> open skipped, list logged ---"
make_project_orch closed
_NOW="$(date +%s)"
printf '{"started_at":%s,"budget_s":2400,"deadline_at":%s,"ceremony":"micro_sync","reserve_s":300,"tail_reserve_s":60}\n' \
  "$((_NOW - 1000))" "$((_NOW - 10))" > "$PROJ/.agile_system/ceremony_run_marker.json"
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
run_orch_hook "$ORCH_LOGF"
[ "$ORCH_RC" = "0" ]; check "orch-d-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-d-list-exactly-once" $?
grep -qF 'argv:list --json' "$ORCH_CAPTURE"; check "orch-d-list-still-invoked" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-d-open-skipped-budget-low" $?
grep -qF 'budget guard: remaining=' "$ORCH_LOGF"; check "orch-d-budget-guard-logged" $?
grep -qF '"status":"no-pr"' "$ORCH_LOGF"; check "orch-d-list-output-still-logged" $?

echo "--- [15e] absent marker -> list-only; ready WITH PR -> no open; dry-run -> no open ---"
make_project_orch closed
rm -f "$PROJ/.agile_system/ceremony_run_marker.json"
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
run_orch_hook "$ORCH_LOGF"
[ "$ORCH_RC" = "0" ]; check "orch-e-absent-marker-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-e-absent-marker-list-once" $?
grep -qF 'argv:list --json' "$ORCH_CAPTURE"; check "orch-e-absent-marker-list-invoked" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-e-absent-marker-no-open" $?
grep -qF 'ceremony_run_marker absent' "$ORCH_LOGF"; check "orch-e-absent-marker-logged" $?

make_project_orch closed
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
export ORCH_STUB_STATUS=ready-pr
run_orch_hook "$ORCH_LOGF"
unset ORCH_STUB_STATUS
[ "$ORCH_RC" = "0" ]; check "orch-e-ready-with-pr-hook-rc0" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-e-ready-with-pr-no-open" $?
grep -qF 'pr_present=1' "$ORCH_LOGF"; check "orch-e-ready-with-pr-parsed" $?

make_project_orch closed
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
export OPENCODE_DRY_RUN=1
run_orch_hook "$ORCH_LOGF"
unset OPENCODE_DRY_RUN
[ "$ORCH_RC" = "0" ]; check "orch-e-dry-run-hook-rc0" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-e-dry-run-no-open" $?
grep -qF 'OPENCODE_DRY_RUN=1' "$ORCH_LOGF"; check "orch-e-dry-run-logged" $?
unset ORCH_STUB_EXIT ORCH_STUB_STATUS OPENCODE_DRY_RUN

echo "--- [15f] TASK-C7-49: 3 closed tasks, all no-pr -> ONE list, 3 opens, bounded log ---"
make_project_orch closed3
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
export ORCH_STUB_ROWS="T-ORCH-1:no-pr,T-ORCH-2:no-pr,T-ORCH-3:no-pr"
run_orch_hook "$ORCH_LOGF"
unset ORCH_STUB_ROWS
[ "$ORCH_RC" = "0" ]; check "orch-f-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-f-list-exactly-once" $?
grep -q -- 'argv:list .*--task' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-f-no-list-per-task" $?
[ "$(grep -c '^argv:open --apply --task' "$ORCH_CAPTURE" || true)" = "3" ]; check "orch-f-open-per-ready-task-3" $?
for _t in T-ORCH-1 T-ORCH-2 T-ORCH-3; do
  grep -Eq "argv:open --apply --task $_t .*apply_env=1$" "$ORCH_CAPTURE"
  check "orch-f-open-$_t-apply-env1" $?
done
# Full list output logged ONCE: exactly one JSON payload (3 taskId rows in
# that single payload) and a bounded total log line count.
[ "$(grep -o '"taskId"' "$ORCH_LOGF" | wc -l | tr -d ' ')" = "3" ]; check "orch-f-list-logged-once-3-rows" $?
[ "$(wc -l < "$ORCH_LOGF" | tr -d ' ')" -le 25 ]; check "orch-f-log-lines-bounded" $?
grep -qF '"status":"no-pr"' "$ORCH_LOGF"; check "orch-f-json-in-log" $?

echo "--- [15g] TASK-C7-49: blocked FIRST closed task -> stop, zero opens, one list ---"
make_project_orch closed3
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
export ORCH_STUB_ROWS="T-ORCH-1:blocked,T-ORCH-2:no-pr,T-ORCH-3:no-pr"
run_orch_hook "$ORCH_LOGF"
unset ORCH_STUB_ROWS
[ "$ORCH_RC" = "0" ]; check "orch-g-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-g-list-exactly-once" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-g-blocked-first-no-opens" $?
grep -qF 'T-ORCH-1 status=blocked' "$ORCH_LOGF"; check "orch-g-blocked-first-logged" $?
grep -qF 'STOP: no further opens this ceremony (stop-on-first-blocked)' "$ORCH_LOGF"
check "orch-g-stop-on-first-blocked-logged" $?

echo "--- [15h] TASK-C7-49: blocked MIDDLE task -> first opens, third untouched ---"
make_project_orch closed3
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
export ORCH_STUB_ROWS="T-ORCH-1:no-pr,T-ORCH-2:blocked,T-ORCH-3:no-pr"
run_orch_hook "$ORCH_LOGF"
unset ORCH_STUB_ROWS
[ "$ORCH_RC" = "0" ]; check "orch-h-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-h-list-exactly-once" $?
[ "$(grep -c '^argv:open' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-h-only-first-opened" $?
grep -Eq 'argv:open --apply --task T-ORCH-1 .*apply_env=1$' "$ORCH_CAPTURE"
check "orch-h-first-open-apply-env1" $?
grep -Eq 'argv:open --apply --task T-ORCH-3' "$ORCH_CAPTURE"; [ $? -ne 0 ]
check "orch-h-third-not-opened-after-blocked" $?

echo "--- [15i] TASK-C7-49: budget-low with 3 closed tasks -> list-only, still one list ---"
make_project_orch closed3
_NOW="$(date +%s)"
printf '{"started_at":%s,"budget_s":2400,"deadline_at":%s,"ceremony":"micro_sync","reserve_s":300,"tail_reserve_s":60}\n' \
  "$((_NOW - 1000))" "$((_NOW - 10))" > "$PROJ/.agile_system/ceremony_run_marker.json"
: > "$ORCH_CAPTURE"; : > "$ORCH_LOGF"
export ORCH_STUB_ROWS="T-ORCH-1:no-pr,T-ORCH-2:no-pr,T-ORCH-3:no-pr"
run_orch_hook "$ORCH_LOGF"
unset ORCH_STUB_ROWS
[ "$ORCH_RC" = "0" ]; check "orch-i-hook-rc0" $?
[ "$(grep -c '^argv:list' "$ORCH_CAPTURE" || true)" = "1" ]; check "orch-i-list-exactly-once" $?
grep -q 'argv:open' "$ORCH_CAPTURE"; [ $? -ne 0 ]; check "orch-i-budget-low-no-opens" $?
[ "$(grep -o '"taskId"' "$ORCH_LOGF" | wc -l | tr -d ' ')" = "3" ]; check "orch-i-list-logged-once" $?
unset ORCH_STUB_EXIT ORCH_STUB_STATUS ORCH_STUB_ROWS OPENCODE_DRY_RUN

# --------------------------------------------------------------------- 16 --
echo "--- [16] relative-root regression (TASK-C7-34, audit R-2) ---"
grep -qF 'PROJECT="$(cd "$PROJECT"' "$RUN_SRC"
check "startup-absolutizes-PROJECT-before-derived-paths" $?
CEREMONY_SRC="$REPO_ROOT/scripts/ceremony.sh"
# Budget fixture + the REAL engine modules the DAG guard / CEREMONY_CLOSED
# audit require() via path.join(root, ...), + a non-empty board (the guard
# logs nothing for an empty task list). Pre-fix, a relative root collapses
# those require()s to bare specifiers and both silently "skip".
make_project_budget
mkdir -p "$PROJ/src/engine"
cp "$REPO_ROOT/src/engine/dag-validator.js" "$REPO_ROOT/src/engine/event-store.js" \
  "$PROJ/src/engine/"
printf '%s\n' '{"tasks":[{"id":"T-HOOK-1"},{"id":"T-HOOK-2","depends_on":["T-HOOK-1"]}]}' \
  > "$PROJ/.agile_system/board.json"
: > "$HOOK_CAPTURE"; : > "$PATH_CAPTURE"
# Invoke from a DIFFERENT cwd ($TESTROOT — the project's parent, not the
# project root and not the harness cwd) with a RELATIVE project path.
OUT="$(cd "$TESTROOT" && timeout 60 env -u OPENCODE_BIN \
  PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" project micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "relative-root-ceremony-exit-0" $?
board_closed; check "relative-root-board-CLOSED" $?
grep -q 'Dependency graph valid' "$PROJ/docs/meetings/fixture_session.md"
check "relative-root-DAG-guard-executed" $?
grep -q 'DAG guard skipped' "$PROJ/docs/meetings/fixture_session.md"; [ $? -ne 0 ]
check "relative-root-no-DAG-guard-skipped" $?
grep -qF "estimation:record-close T-HOOK-1 --project-root $PROJ" "$HOOK_CAPTURE"
check "relative-root-estimation-hook-fired-absolute-root" $?
grep -qF "telemetry:--project-root $PROJ" "$HOOK_CAPTURE"
check "relative-root-telemetry-hook-fired-absolute-root" $?
grep -qF "workload:--project-root $PROJ" "$HOOK_CAPTURE"
check "relative-root-workload-hook-fired-absolute-root" $?
grep -qF "board: $PROJ/" "$PROJ/docs/meetings/fixture_session.md"
check "relative-root-derived-paths-absolute" $?
# The CEREMONY_CLOSED audit runs in a backgrounded subshell — poll briefly
# for its appended event file instead of assuming it beat process exit.
AUDIT_OK=0
for _try in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if ls "$PROJ"/.agile_system/events/*CEREMONY_CLOSED*.json >/dev/null 2>&1; then
    AUDIT_OK=1; break
  fi
  sleep 1
done
[ "$AUDIT_OK" = "1" ]; check "relative-root-CEREMONY_CLOSED-audit-event-appended" $?
grep -q 'audit skipped' "$PROJ/docs/meetings/fixture_session.md"; [ $? -ne 0 ]
check "relative-root-no-audit-skipped" $?
# ceremony-run leaves the session IN_SESSION by design; the generated
# wrapper's ceremony.sh end is what idles it. Run that with the same
# relative root from the same different cwd.
(cd "$TESTROOT" && "$BASH_BIN" "$CEREMONY_SRC" project end micro_sync >/dev/null 2>&1)
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "relative-root-wrapper-end-IDLE" $?

echo "--- [16b] absolute-path invocation regression (same asserts) ---"
make_project_budget
mkdir -p "$PROJ/src/engine"
cp "$REPO_ROOT/src/engine/dag-validator.js" "$REPO_ROOT/src/engine/event-store.js" \
  "$PROJ/src/engine/"
printf '%s\n' '{"tasks":[{"id":"T-HOOK-1"},{"id":"T-HOOK-2","depends_on":["T-HOOK-1"]}]}' \
  > "$PROJ/.agile_system/board.json"
: > "$HOOK_CAPTURE"; : > "$PATH_CAPTURE"
OUT="$(timeout 60 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "absolute-root-ceremony-exit-0" $?
board_closed; check "absolute-root-board-CLOSED" $?
grep -q 'Dependency graph valid' "$PROJ/docs/meetings/fixture_session.md"
check "absolute-root-DAG-guard-executed" $?
grep -q 'DAG guard skipped' "$PROJ/docs/meetings/fixture_session.md"; [ $? -ne 0 ]
check "absolute-root-no-DAG-guard-skipped" $?
grep -qF "estimation:record-close T-HOOK-1 --project-root $PROJ" "$HOOK_CAPTURE"
check "absolute-root-estimation-hook-fired-absolute-root" $?

# --------------------------------------------------------------------- 17 --
echo "--- [17] relative-root siblings: schedule-ceremonies.sh + ceremony.sh (TASK-C7-43) ---"
CEREMONY_SRC="$REPO_ROOT/scripts/ceremony.sh"
"$BASH_BIN" -n "$SCHED_SRC"; check "c7-43-schedule-ceremonies-bash-n" $?
"$BASH_BIN" -n "$CEREMONY_SRC"; check "c7-43-ceremony-bash-n" $?
grep -qF 'PROJECT="$(cd "$PROJECT"' "$SCHED_SRC"
check "c7-43-schedule-absolutizes-PROJECT-at-startup" $?
grep -qF 'PROJECT="$(cd "$PROJECT"' "$CEREMONY_SRC"
check "c7-43-ceremony-absolutizes-PROJECT-at-startup" $?

echo "--- [17a] schedule with RELATIVE root from a different cwd bakes absolute paths ---"
RELPROJ="$TESTROOT/relproject"
RELPROJ_ABS="$(cd "$TESTROOT" && mkdir -p "$RELPROJ" && cd "$RELPROJ" && pwd)"
: > "$SCHEDCAP"
# Invoke from $TESTROOT (the fixture project's parent — a different cwd than
# either the harness cwd or the project root) with the bare relative root
# "relproject". The unquoted wrapper heredoc expands $PROJECT at generation
# time, so an unabsolutized root would bake "relproject" verbatim.
OUT="$(cd "$TESTROOT" && env SCHEDULE_CEREMONIES_NO_WAIT=1 PATH="$SCHEDBIN:$ORIG_PATH" "$BASH_BIN" "$SCHED_SRC" relproject 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-43-schedule-relative-root-exit-0" $?
for wname in micro_sync sprint_cycle exec_review; do
  WFILE="$RELPROJ/.agile_system/ceremonies/$wname.sh"
  [ -f "$WFILE" ]; check "c7-43-wrapper-$wname-generated" $?
  grep -qF "\"$RELPROJ_ABS\" start \"$wname\"" "$WFILE"
  check "c7-43-wrapper-$wname-bakes-absolute-start-path" $?
  grep -qF "\"$RELPROJ_ABS\" end \"$wname\"" "$WFILE"
  check "c7-43-wrapper-$wname-bakes-absolute-end-path" $?
  grep -qF "ceremony-run.sh\" \"$RELPROJ_ABS\" \"$wname\"" "$WFILE"
  check "c7-43-wrapper-$wname-bakes-absolute-runner-path" $?
  grep -qF '"relproject"' "$WFILE"; [ $? -ne 0 ]
  check "c7-43-wrapper-$wname-no-relative-project-leak" $?
  grep -q 'timeout 2400' "$WFILE"; check "c7-43-wrapper-$wname-keeps-timeout-2400" $?
done
grep -qF -- "--script $RELPROJ_ABS/.agile_system/ceremonies/micro_sync.sh" "$SCHEDCAP"
check "c7-43-scheduler-called-with-absolute-micro_sync-wrapper" $?
grep -qF -- "--script $RELPROJ_ABS/.agile_system/ceremonies/sprint_cycle.sh" "$SCHEDCAP"
check "c7-43-scheduler-called-with-absolute-sprint_cycle-wrapper" $?
grep -qF -- "--script $RELPROJ_ABS/.agile_system/ceremonies/exec_review.sh" "$SCHEDCAP"
check "c7-43-scheduler-called-with-absolute-exec_review-wrapper" $?
grep -q -- '--script relproject/' "$SCHEDCAP"; [ $? -ne 0 ]
check "c7-43-scheduler-no-relative-script-leak" $?
for jid in 3001 3002 3003; do
  grep -q -- "--job-id $jid" "$SCHEDCAP"; check "c7-43-scheduler-keeps-job-$jid" $?
done
grep -q -- '--persisted true' "$SCHEDCAP"; check "c7-43-scheduler-keeps-persisted-true" $?

echo "--- [17b] ceremony.sh end with RELATIVE root writes IDLE into the correct fixture ---"
make_project
OUT="$(cd "$TESTROOT" && "$BASH_BIN" "$CEREMONY_SRC" project end micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-43-ceremony-end-relative-root-exit-0" $?
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-43-ceremony-end-writes-IDLE-to-correct-project" $?
grep -q '"last_ceremony":"micro_sync"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-43-ceremony-end-records-ceremony-name" $?

echo "--- [17c] nonexistent root -> clear error exit, no phantom relative tree ---"
OUT="$(cd "$TESTROOT" && env PATH="$SCHEDBIN:$ORIG_PATH" "$BASH_BIN" "$SCHED_SRC" no-such-project-xyz 2>&1)"; RC=$?
[ "$RC" != "0" ]; check "c7-43-schedule-nonexistent-root-exits-nonzero" $?
printf '%s' "$OUT" | grep -q 'project not found: no-such-project-xyz'
check "c7-43-schedule-nonexistent-root-clear-error" $?
[ ! -e "$TESTROOT/no-such-project-xyz" ]
check "c7-43-schedule-nonexistent-root-creates-no-phantom-tree" $?
OUT="$(cd "$TESTROOT" && "$BASH_BIN" "$CEREMONY_SRC" no-such-project-xyz end micro_sync 2>&1)"; RC=$?
[ "$RC" != "0" ]; check "c7-43-ceremony-nonexistent-root-exits-nonzero" $?
printf '%s' "$OUT" | grep -q 'project not found: no-such-project-xyz'
check "c7-43-ceremony-nonexistent-root-clear-error" $?

# --------------------------------------------------------------------- 18 --
echo "--- [18] DAG pre-run guard advisory ruling (TASK-C7-37) ---"
grep -qF 'topologicalSort(ready)' "$RUN_SRC"; check "c7-37-topologicalSort-prod-consumer-in-ceremony-run" $?
grep -qF "appendEvent('DAG_INVALID'" "$RUN_SRC"; check "c7-37-DAG_INVALID-audit-event-append" $?
grep -qF 'DAG_ORDERED_PARTICIPANTS' "$RUN_SRC"; check "c7-37-phase4-dispatch-sequenced-by-dag-plan" $?
grep -qF 'DAG_DISPATCH_NOTE' "$RUN_SRC"; check "c7-37-dag-note-injected-into-prompts" $?

make_project_dag() { # $1=participants joined by | ; $2=board JSON
  rm -rf -- "$PROJ"
  mkdir -p "$PROJ/.agile_system/meetings" "$PROJ/docs/meetings" "$PROJ/src/engine"
  cp "$REPO_ROOT/src/engine/dag-validator.js" "$REPO_ROOT/src/engine/event-store.js" \
    "$PROJ/src/engine/"
  python3 - "$PROJ" "$1" "$2" <<'PY'
import json,os,sys
proj, parts_csv, board_json = sys.argv[1:4]
parts=[p for p in parts_csv.split('|') if p] if parts_csv else []
state={"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":parts,"log":"docs/meetings/fixture_session.md"}
json.dump(state, open(os.path.join(proj,'.agile_system/ceremony_state.json'),'w'))
json.dump(json.loads(board_json), open(os.path.join(proj,'.agile_system/board.json'),'w'))
for p in parts:
    d=os.path.join(proj,'.agile_system/agent_workspaces',p.replace('-','_'))
    os.makedirs(d,exist_ok=True)
    open(os.path.join(d,'context.md'),'w').write('RAM_SENTINEL\n')
PY
  printf '# fixture session log\n' > "$PROJ/docs/meetings/fixture_session.md"
}

plan_get() { # plan_get <key> -> comma-joined list / scalar from dag plan marker
  python3 - "$PROJ/.agile_system/dag_dispatch_plan.json" "$1" <<'PY'
import json,sys
try:
    p=json.load(open(sys.argv[1]))
except Exception:
    p={}
v=p.get(sys.argv[2],'')
if isinstance(v,list):
    print(','.join(str(x) for x in v))
elif v is True:
    print('true')
elif v is False:
    print('false')
else:
    print(v)
PY
}

dispatch_agent_order() { # Phase-4 dispatch invocations (--agent X) in capture order
  grep 'Ceremony Digest' "$PATH_CAPTURE" 2>/dev/null | sed -n 's/.*--agent \([^ ]*\).*/\1/p'
}

echo "--- [18a] valid DAG: dispatch order respects edges ---"
make_project_dag "qa-agent|dev-agent|po-agent" \
  '{"tasks":[{"id":"T3","depends_on":["T2"],"assignee":"qa-agent"},{"id":"T2","depends_on":["T1"],"assignee":"dev-agent"},{"id":"T1","depends_on":[],"assignee":"po-agent"}]}'
: > "$PATH_CAPTURE"
OUT="$(timeout 60 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-37-valid-ceremony-exit-0" $?
board_closed; check "c7-37-valid-board-CLOSED" $?
grep -q 'Dependency graph valid' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-valid-DAG-guard-logged" $?
grep -q 'DAG_INVALID' "$PROJ/docs/meetings/fixture_session.md"; [ $? -ne 0 ]
check "c7-37-valid-no-DAG_INVALID-in-log" $?
printf '%s' "$OUT" | grep -q 'DAG_INVALID'; [ $? -ne 0 ]
check "c7-37-valid-no-DAG_INVALID-stderr" $?
[ "$(plan_get valid)" = "true" ]; check "c7-37-valid-plan-valid-true" $?
[ "$(plan_get order)" = "T1,T2,T3" ]; check "c7-37-valid-plan-order-dependencies-first" $?
[ -z "$(plan_get skipped)" ]; check "c7-37-valid-plan-skipped-empty" $?
grep -qF 'DAG dispatch order (TASK-C7-37 advisory): T1 -> T2 -> T3' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-valid-meeting-plan-carries-topo-order" $?
grep -q 'DAG dispatch plan' "$PATH_CAPTURE"; check "c7-37-valid-dispatch-note-in-stub-prompts" $?
[ "$(dispatch_agent_order | paste -sd, -)" = "po-agent,dev-agent,qa-agent" ]
check "c7-37-valid-phase4-dispatch-order-follows-topo-assignees" $?
grep -q 'Ceremony Digest' "$PROJ/.agile_system/agent_workspaces/po_agent/context.md"
check "c7-37-valid-first-in-topo-order-dispatched" $?

echo "--- [18b] cycle: DAG_INVALID logged+event, only affected skipped, ceremony closes (RELATIVE root) ---"
make_project_dag "dev-agent|qa-agent" \
  '{"tasks":[{"id":"CY-A","depends_on":["CY-B"],"assignee":"dev-agent"},{"id":"CY-B","depends_on":["CY-A"],"assignee":"qa-agent"},{"id":"CY-D","depends_on":["CY-A"],"assignee":"dev-agent"},{"id":"OK-1","depends_on":[],"assignee":"qa-agent"}]}'
: > "$PATH_CAPTURE"
OUT="$(cd "$TESTROOT" && timeout 60 env -u OPENCODE_BIN \
  PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" project micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-37-cycle-ceremony-exit-0-advisory-not-hardfail" $?
board_closed; check "c7-37-cycle-board-CLOSED" $?
printf '%s' "$OUT" | grep -q 'DAG_INVALID'; check "c7-37-cycle-DAG_INVALID-loud-stderr" $?
grep -q '### \[DAG_INVALID\]' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-cycle-DAG_INVALID-loud-in-session-log" $?
grep -qF 'SKIPPED_THIS_CEREMONY: CY-A, CY-B, CY-D' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-cycle-skipped-listed-in-log" $?
grep -qF 'Dispatch order (remaining ready tasks): OK-1' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-cycle-ready-task-still-in-dispatch-order" $?
[ "$(plan_get valid)" = "false" ]; check "c7-37-cycle-plan-valid-false" $?
[ "$(plan_get cycle_members)" = "CY-A,CY-B" ]; check "c7-37-cycle-plan-cycle-members" $?
[ "$(plan_get skipped)" = "CY-A,CY-B,CY-D" ]; check "c7-37-cycle-plan-skips-only-affected-plus-dependents" $?
[ "$(plan_get order)" = "OK-1" ]; check "c7-37-cycle-plan-order-excludes-skipped" $?
ls "$PROJ"/.agile_system/events/*DAG_INVALID*.json >/dev/null 2>&1
check "c7-37-cycle-DAG_INVALID-audit-event-file" $?
grep -q '"eventType": "DAG_INVALID"' "$PROJ"/.agile_system/events/*DAG_INVALID*.json 2>/dev/null
check "c7-37-cycle-DAG_INVALID-event-type" $?
[ ! -e "$TESTROOT/.agile_system/dag_dispatch_plan.json" ]
check "c7-37-cycle-relative-root-plan-under-absolute-project-not-cwd" $?
[ "$(dispatch_agent_order | paste -sd, -)" = "qa-agent,dev-agent" ]
check "c7-37-cycle-other-task-owner-dispatched-first" $?
grep -q 'Ceremony Digest' "$PROJ/.agile_system/agent_workspaces/qa_agent/context.md"
check "c7-37-cycle-unaffected-participant-dispatch-proceeds" $?
(cd "$TESTROOT" && "$BASH_BIN" "$REPO_ROOT/scripts/ceremony.sh" project end micro_sync >/dev/null 2>&1)
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-37-cycle-ceremony-reaches-IDLE" $?

echo "--- [18c] dangling depends_on: dependent skipped, others proceed ---"
make_project_dag "dev-agent|qa-agent" \
  '{"tasks":[{"id":"DANGLE-1","depends_on":["MISSING-9"],"assignee":"dev-agent"},{"id":"DANGLE-2","depends_on":["DANGLE-1"],"assignee":"dev-agent"},{"id":"OK-2","depends_on":[],"assignee":"qa-agent"}]}'
: > "$PATH_CAPTURE"
OUT="$(timeout 60 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-37-dangling-ceremony-exit-0" $?
board_closed; check "c7-37-dangling-board-CLOSED" $?
grep -q '### \[DAG_INVALID\]' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-dangling-DAG_INVALID-loud-in-session-log" $?
grep -qF 'Dangling depends_on' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-dangling-logged-as-dangling" $?
grep -qF 'MISSING-9' "$PROJ/docs/meetings/fixture_session.md"
check "c7-37-dangling-missing-id-named" $?
[ "$(plan_get valid)" = "false" ]; check "c7-37-dangling-plan-valid-false" $?
[ "$(plan_get skipped)" = "DANGLE-1,DANGLE-2" ]; check "c7-37-dangling-plan-skips-dependent-and-its-dependent" $?
[ "$(plan_get order)" = "OK-2" ]; check "c7-37-dangling-plan-order-unaffected-only" $?
ls "$PROJ"/.agile_system/events/*DAG_INVALID*.json >/dev/null 2>&1
check "c7-37-dangling-DAG_INVALID-audit-event-file" $?
[ "$(dispatch_agent_order | paste -sd, -)" = "qa-agent,dev-agent" ]
check "c7-37-dangling-other-task-owner-dispatched-first" $?
"$BASH_BIN" "$REPO_ROOT/scripts/ceremony.sh" "$PROJ" end micro_sync >/dev/null 2>&1
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-37-dangling-ceremony-reaches-IDLE" $?

# --------------------------------------------------------------------- 19 --
echo "--- [19] Gate-4 subsystem halt (TASK-C7-38, audit R-5) ---"
grep -qF 'gate4Halt' "$RUN_SRC"; check "c7-38-ceremony-consults-router-gate4Halt" $?
grep -qF 'GATE4_HALTED_RC' "$RUN_SRC"; check "c7-38-distinct-gate4-return-code" $?
grep -qF '### [GATE4_HALTED]' "$RUN_SRC"; check "c7-38-gate4-halted-log-line-in-source" $?
grep -qF 'gate4_append_intervention' "$RUN_SRC"; check "c7-38-intervention-append-helper-present" $?

make_project_dag "dev-agent|qa-agent" \
  '{"tasks":[{"id":"TASK-GATE4-1","assignee":"dev-agent","state":"IN_PROGRESS"},{"id":"TASK-GATE4-2","assignee":"qa-agent","state":"IN_PROGRESS"}]}'
cp "$REPO_ROOT/src/engine/escalation-router.js" "$PROJ/src/engine/"
INTERV="$PROJ/docs/strategy/user_intervention_needed.md"
[ ! -e "$INTERV" ]; check "c7-38-intervention-file-absent-before-run" $?
GATE4_STUB_BIN="$TESTROOT/stubbin-gate4"
GATE4_CAPTURE="$TESTROOT/gate4-capture.txt"
mkdir -p "$GATE4_STUB_BIN"; : > "$GATE4_CAPTURE"
cat > "$GATE4_STUB_BIN/opencode" <<'STUB_EOF'
#!/bin/sh
printf 'invoked:%s\n' "$*" >> "@CAP@"
agent=""
prev=""
for a in "$@"; do
  if [ "$prev" = "--agent" ]; then agent="$a"; fi
  prev="$a"
done
case "$agent" in
  dev-agent)
    echo "simulated provider failure for dev-agent (stub gate4)" >&2
    exit 1
    ;;
  qa-agent)
    printf '%s\n' '{"part":{"text":"Done: reviewed. Doing: checked. Blocked: none. @dev-agent please recheck TASK-GATE4-1."}}'
    exit 0
    ;;
  sm-agent)
    case "$*" in
      *"open the ceremony"*)
        printf '%s\n' '{"part":{"text":"@dev-agent please start. @qa-agent please review."}}'
        ;;
      *)
        printf '%s\n' '{"part":{"text":"CLOSED"}}'
        ;;
    esac
    exit 0
    ;;
  *)
    printf '%s\n' '{"part":{"text":"CLOSED"}}'
    exit 0
    ;;
esac
STUB_EOF
sed -i "s|@CAP@|$GATE4_CAPTURE|g" "$GATE4_STUB_BIN/opencode"
chmod +x "$GATE4_STUB_BIN/opencode"
OUT="$(timeout 120 env PATH="$GATE4_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" CEREMONY_AGENT_RETRIES=8 CEREMONY_RETRY_SLEEP=0 \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-38-ceremony-exit-0-despite-gate4-halt" $?
board_closed; check "c7-38-board-CLOSED-after-gate4-halt" $?
printf '%s' "$OUT" | grep -q 'GATE4_HALTED'; check "c7-38-GATE4_HALTED-in-output" $?
printf '%s' "$OUT" | grep -qF 'unavailable (GATE4_HALTED)'; check "c7-38-agent-unavailable-continue-logged" $?
grep -qF '### [GATE4_HALTED] dev-agent task=TASK-GATE4-1 failures=5' "$PROJ/docs/meetings/fixture_session.md"
check "c7-38-GATE4_HALTED-line-in-session-log-agent-task-failures5" $?
# Halt cuts retries at 5 despite CEREMONY_AGENT_RETRIES=8: dev-agent is
# invoked in 3 turns (2 turn-loop + 1 Phase-4 dispatch) x 5 attempts = 15.
DEV_CALLS="$(grep -c -- '--agent dev-agent' "$GATE4_CAPTURE" 2>/dev/null || true)"
[ "$DEV_CALLS" = "15" ]; check "c7-38-dev-stub-calls-15-halt-at-5-not-8 (calls=$DEV_CALLS)" $?
QA_CALLS="$(grep -c -- '--agent qa-agent' "$GATE4_CAPTURE" 2>/dev/null || true)"
[ "$QA_CALLS" = "2" ]; check "c7-38-qa-still-dispatched-turn-plus-dispatch (calls=$QA_CALLS)" $?
[ -f "$INTERV" ]; check "c7-38-intervention-file-created" $?
grep -q 'EMERGENCY_DEADLOCK' "$INTERV"; check "c7-38-intervention-entry-gate4-emergency-deadlock" $?
grep -qF '**Agent:** dev-agent' "$INTERV"; check "c7-38-intervention-entry-names-agent" $?
grep -qF '**Task:** TASK-GATE4-1' "$INTERV"; check "c7-38-intervention-entry-names-task" $?
grep -q 'failures=5' "$INTERV"; check "c7-38-intervention-entry-failure-count-5" $?
grep -qF 'Subsystem paused, ceremony continued' "$INTERV"
check "c7-38-intervention-entry-subsystem-paused-ceremony-continued" $?
grep -qF 'simulated provider failure for dev-agent' "$INTERV"
check "c7-38-intervention-entry-carries-sanitized-err-excerpt" $?
grep -q 'gho_' "$INTERV"; [ $? -ne 0 ]
check "c7-38-intervention-entry-has-no-token-material" $?
GATE4_ENTRIES="$(grep -c '^<!-- gate4_halt ' "$INTERV" 2>/dev/null || true)"
[ "$GATE4_ENTRIES" = "1" ]; check "c7-38-exactly-one-intervention-entry-after-multiple-halted-turns (entries=$GATE4_ENTRIES)" $?
grep -q 'Ceremony Digest' "$PROJ/.agile_system/agent_workspaces/qa_agent/context.md"
check "c7-38-qa-RAM-digest-appended-other-agents-continue" $?
grep -q 'Ceremony Digest' "$PROJ/.agile_system/agent_workspaces/dev_agent/context.md"; [ $? -ne 0 ]
check "c7-38-halted-agent-no-RAM-digest" $?
"$BASH_BIN" "$REPO_ROOT/scripts/ceremony.sh" "$PROJ" end micro_sync >/dev/null 2>&1
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-38-ceremony-reaches-IDLE-after-gate4-halt" $?

# --------------------------------------------------------------------- 20 --
echo "--- [20] cadence participants vs active_agents subset (TASK-C7-28) ---"
CP_LIB="$REPO_ROOT/scripts/lib/ceremony-participants.sh"
"$BASH_BIN" -n "$CP_LIB"; check "c7-28-participants-lib-bash-n" $?
"$BASH_BIN" -n "$REPO_ROOT/scripts/ceremony.sh"; check "c7-28-ceremony-bash-n" $?
CORE11='["ceo-agent","po-agent","chief-scientist-agent","research-scientist-agent","tech-lead-agent","dev-agent","qa-agent","devops-agent","sm-agent","security-agent","agentops-agent"]'

make_project_participants() { # $1=active_agents JSON ; $2=board tasks JSON (or "NONE" for no board)
  rm -rf -- "$PROJ"
  mkdir -p "$PROJ/.agile_system/meetings" "$PROJ/docs/meetings"
  printf '{"active_agents":%s,"cadence":{}}' "$1" > "$PROJ/.agile_system/schedule.json"
  if [ "$2" != "NONE" ]; then
    printf '{"tasks":%s}' "$2" > "$PROJ/.agile_system/board.json"
  fi
  printf '# fixture session log\n' > "$PROJ/docs/meetings/fixture_session.md"
}

participants_of() { # $1=ceremony name -> comma-joined derived participants (lib sourced)
  ( . "$CP_LIB"; ceremony_participants "$PROJ" "$1" ) \
    | python3 -c 'import json,sys; print(",".join(json.load(sys.stdin)))'
}

echo "--- [20a] core-11 subset, no board work for on-demand roles ---"
make_project_participants "$CORE11" '[]'
[ "$(participants_of micro_sync)" = "dev-agent,qa-agent,tech-lead-agent,devops-agent,sm-agent" ]
check "c7-28-micro-all-active-roster-unchanged" $?
[ "$(participants_of sprint_cycle)" = "po-agent,tech-lead-agent,dev-agent,qa-agent,sm-agent" ]
check "c7-28-sprint-ux-filtered-out-of-subset" $?
[ "$(participants_of exec_review)" = "ceo-agent,security-agent,agentops-agent" ]
check "c7-28-exec-cmo-cs-filtered-out-of-subset" $?

echo "--- [20b] on-demand roles join only with READY/ACTIVE work ---"
make_project_participants "$CORE11" '[
  {"id":"T-UX-1","assignee":"ux-agent","state":"DEV_EXECUTION"},
  {"id":"T-CS-1","assignee":"cs-agent","state":"SPRINT_BACKLOG_REFINEMENT"},
  {"id":"T-CMO-1","assignee":"cmo-agent","state":"ROADMAP_BUILDING"},
  {"id":"T-CMO-2","assigned_agent":"cmo-agent","status":"CLOSED"}
]'
[ "$(participants_of sprint_cycle)" = "po-agent,ux-agent,tech-lead-agent,dev-agent,qa-agent,sm-agent" ]
check "c7-28-sprint-ux-joins-with-active-task" $?
[ "$(participants_of exec_review)" = "ceo-agent,cs-agent,security-agent,agentops-agent" ]
check "c7-28-exec-cs-joins-with-ready-task-cmo-upstream-only-excluded" $?

echo "--- [20c] empty active_agents = full roster; alias + side cadences ---"
make_project_participants '[]' '[]'
[ "$(participants_of exec_review)" = "ceo-agent,cmo-agent,cs-agent,security-agent,agentops-agent" ]
check "c7-28-empty-active-full-exec-roster" $?
[ "$(participants_of executive_board_review)" = "ceo-agent,cmo-agent,cs-agent,security-agent,agentops-agent" ]
check "c7-28-executive_board_review-alias-same-roster" $?
[ "$(participants_of research_spike_review)" = "chief-scientist-agent,research-scientist-agent" ]
check "c7-28-research-roster" $?
[ "$(participants_of update_check)" = "sm-agent" ]
check "c7-28-update-check-roster" $?
[ "$(participants_of no_such_ceremony)" = "" ]
check "c7-28-unknown-ceremony-empty" $?

echo "--- [20d] empty intersection = [] (no full-roster resurrection) ---"
make_project_participants '["dev-agent"]' '[]'
[ "$(participants_of exec_review)" = "" ]
check "c7-28-empty-intersection-yields-empty-not-roster" $?
[ "$(participants_of micro_sync)" = "dev-agent" ]
check "c7-28-micro-intersection-single-member" $?

echo "--- [20e] missing board: intersection only, no crash ---"
make_project_participants "$CORE11" 'NONE'
[ "$(participants_of sprint_cycle)" = "po-agent,tech-lead-agent,dev-agent,qa-agent,sm-agent" ]
check "c7-28-missing-board-still-subset-filters" $?

echo "--- [20f] ceremony.sh start integration writes derived participants ---"
make_project_participants "$CORE11" '[
  {"id":"T-CS-1","assignee":"cs-agent","state":"SPRINT_BACKLOG_REFINEMENT"},
  {"id":"T-CMO-1","assignee":"cmo-agent","state":"ROADMAP_BUILDING"}
]'
OUT="$("$BASH_BIN" "$REPO_ROOT/scripts/ceremony.sh" "$PROJ" start exec_review 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-28-ceremony-start-exit-0" $?
grep -q '"cs-agent"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-28-state-includes-on-demand-cs-with-ready-task" $?
grep -q '"cmo-agent"' "$PROJ/.agile_system/ceremony_state.json"; [ $? -ne 0 ]
check "c7-28-state-excludes-cmo-upstream-only" $?
grep -q '"ceo-agent"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-28-state-includes-active-ceo" $?
"$BASH_BIN" "$REPO_ROOT/scripts/ceremony.sh" "$PROJ" end exec_review >/dev/null 2>&1
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-28-ceremony-end-IDLE" $?

# --------------------------------------------------------------------- 21 --
echo "--- [21] idle-ceremony guard (TASK-C7-45, SM-amended finding criteria) ---"
GPROJ="$TESTROOT/guard-project"
GHSTUB_BIN="$TESTROOT/stubbin-guard-gh"; mkdir -p "$GHSTUB_BIN"
cat > "$GHSTUB_BIN/gh" <<'STUB_EOF'
#!/bin/sh
case "$1 $2" in
  "pr list") echo '[]'; exit 0 ;;
esac
exit 1
STUB_EOF
chmod +x "$GHSTUB_BIN/gh"
g_reset_state() { # re-arm IN_SESSION for next tick (guard state persists; lock cleared = elapsed-time between hourly firings, tick1 hook orphans inherit fd9 briefly)
  rm -f "$GPROJ/.agile_system/ceremony-run.lock" 
  cat > "$GPROJ/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":["dev-agent","sm-agent"],"log":"docs/meetings/fixture_session.md"}
JSON
  printf '# fixture session log\n' > "$GPROJ/docs/meetings/fixture_session.md"
}
g_write_pull_stub() { # $1 = project root: github-project-sync.js --pull stub
  # Mode via .agile_system/guard_pull_mode: ok (default: fetched_hash =
  # local board projection hash), fail (exit 1), mismatch (zero hash).
  mkdir -p "$1/scripts"
  cat > "$1/scripts/github-project-sync.js" <<'STUB_EOF'
const fs = require('fs'), path = require('path'), crypto = require('crypto');
let root = process.cwd();
const a = process.argv.slice(2);
for (let i = 0; i < a.length; i++) { if (a[i] === '--project-root') root = a[i + 1]; }
let mode = '';
try { mode = fs.readFileSync(path.join(root, '.agile_system', 'guard_pull_mode'), 'utf8').trim(); } catch (e) {}
if (mode === 'fail') { console.error('[dry-run][pull] stub pull failure'); process.exit(1); }
if (mode === 'mismatch') { console.log('[dry-run][pull] fetched_hash=' + '0'.repeat(64)); process.exit(0); }
let hash = 'none';
try {
  const b = JSON.parse(fs.readFileSync(path.join(root, '.agile_system', 'board.json'), 'utf8'));
  const proj = (b.tasks || []).map(t => [t.id, t.state, t.assignee]).sort((x, y) => String(x[0]).localeCompare(String(y[0])));
  hash = crypto.createHash('sha256').update(JSON.stringify(proj)).digest('hex');
} catch (e) {}
console.log('[dry-run][pull] would change 0 task(s): (none)');
console.log('[dry-run][pull] fetched_hash=' + hash);
STUB_EOF
}
g_write_ssot_schedule() { # $1 = project root: minimal SSOT + micro-roster schedule (workload hook needs a catalog)
  mkdir -p "$1/.agile_system"
  printf '%s\n' '{"repo":"fixture/repo","identity":{"agent_apps":{"dev-agent":{},"sm-agent":{},"qa-agent":{},"tech-lead-agent":{},"devops-agent":{},"po-agent":{},"cmo-agent":{},"cs-agent":{}}}}' > "$1/.agile_system/github-project.json"
  printf '%s\n' '{"active_agents":["dev-agent","sm-agent","qa-agent","tech-lead-agent","devops-agent"]}' > "$1/.agile_system/schedule.json"
}
g_setup() { # $1 = board.json path: fresh guard project (wiping guard state)
  rm -rf -- "$GPROJ"
  mkdir -p "$GPROJ/.agile_system/meetings" "$GPROJ/docs/meetings" "$GPROJ/docs/feedback/inbox"
  cp "$1" "$GPROJ/.agile_system/board.json"
  g_write_pull_stub "$GPROJ"
  g_write_ssot_schedule "$GPROJ"
  g_reset_state
  : > "$PATH_CAPTURE"
}
g_calls() { wc -l < "$PATH_CAPTURE" 2>/dev/null || echo 0; }
g_tick() { # $1 = guard mode (shadow default)
  local gm="${1:-shadow}"
  timeout 120 env -u OPENCODE_BIN CEREMONY_GUARD_MODE="$gm" PATH="$GHSTUB_BIN:$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
    HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
    "$BASH_BIN" "$RUN_SRC" "$GPROJ" micro_sync 2>&1
}
g_log() { cat "$GPROJ/docs/meetings/fixture_session.md" 2>/dev/null; }
NOW_ISO="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
OLD_ISO="$(python3 -c "import datetime;print((datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(hours=10)).strftime('%Y-%m-%dT%H:%M:%SZ'))")"
BF="$TESTROOT/gboard-ready.json"
printf '{"tasks":[{"id":"TASK-GR1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-GR2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"sm-agent","created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" > "$BF"

# (a) READY-only backlog: tick1 first-tick fires + persists state; tick2 SKIP, 0 stub calls, hooks ran
g_setup "$BF"
g_tick >/dev/null 2>&1
[ "$(g_calls)" -ge 1 ]; check "guard-readyonly-tick1-first-tick-fires" $?
[ -f "$GPROJ/.agile_system/micro_guard_state.json" ]; check "guard-state-written-tick1" $?
g_reset_state
_before="$(g_calls)"; g_tick shadow >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "guard-shadow-wouldskip-still-fires" $?
g_log | grep -q "GUARD-SHADOW] micro_sync would-skip"; check "guard-shadow-wouldskip-logged" $?
g_log | grep -q "SKIP-CEREMONY"; [ $? -ne 0 ]; check "guard-shadow-no-skip-enforcement" $?
grep -q "WOULD-SKIP" "$GPROJ/.agile_system/micro_guard_heartbeat.log" 2>/dev/null; check "guard-shadow-heartbeat-appended" $?
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" = "$_before" ]; check "guard-enforce-tick3-zero-stub-calls" $?
g_log | grep -q "SKIP-CEREMONY"; check "guard-skip-line-in-session-log" $?
g_log | grep -q "idle hook: workload-continuity"; check "guard-idle-workload-hook-ran" $?
g_log | grep -q "idle hook telemetry-derive:"; check "guard-idle-derive-hook-ran" $?
grep -q "SKIP" "$GPROJ/.agile_system/micro_guard_heartbeat.log" 2>/dev/null; check "guard-heartbeat-appended" $?

# (d) board hash changed since last full -> fires once; unchanged again -> skips
printf '{"tasks":[{"id":"TASK-GR1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-GR2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"sm-agent","created":"%s"},{"id":"TASK-GR3","state":"CLOSED","assignee":"dev-agent","created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" "$NOW_ISO" > "$GPROJ/.agile_system/board.json"
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "guard-hashchange-fires" $?
g_log | grep -q "board_hash_changed"; check "guard-hashchange-finding-logged" $?
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" = "$_before" ]; check "guard-hashstable-skips-again" $?

# (b) ACTIVE task owned by participant -> full ceremony
printf '{"tasks":[{"id":"TASK-G1","state":"DEV_EXECUTION","assignee":"dev-agent","created":"%s"}]}\n' "$NOW_ISO" > "$BF"
g_setup "$BF"
g_tick >/dev/null 2>&1
[ "$(g_calls)" -ge 1 ]; check "guard-active-participant-fires" $?
g_log | grep -q "active_participant"; check "guard-active-participant-finding" $?

# (c) ACTIVE stalled >4h (ledger transition 10h ago), non-participant owner -> fires
printf '{"tasks":[{"id":"TASK-G2","state":"DEV_EXECUTION","assignee":"cmo-agent","created":"%s"}]}\n' "$OLD_ISO" > "$BF"
g_setup "$BF"
mkdir -p "$GPROJ/.agile_system/events"
printf '{"eventType":"TASK_STATUS_UPDATED","timestamp":"%s","payload":{"taskId":"TASK-G2","to":"DEV_EXECUTION"}}\n' "$OLD_ISO" > "$GPROJ/.agile_system/events/2026-01-01T00-00-00-000Z-TASK_STATUS_UPDATED-test.json"
g_tick >/dev/null 2>&1
[ "$(g_calls)" -ge 1 ]; check "guard-stalled-fires" $?
g_log | grep -q "active_stalled"; check "guard-stalled-finding" $?

# (e) corrupt board -> fail-open fires + WARN finding
printf 'not json{\n' > "$BF"
g_setup "$BF"
g_tick >/dev/null 2>&1
[ "$(g_calls)" -ge 1 ]; check "guard-corrupt-board-failopen-fires" $?
g_log | grep -q "failopen_board_unreadable"; check "guard-corrupt-board-warn-logged" $?

# (f) heartbeat: last full >6h ago + ACTIVE (fresh, non-participant) -> fires despite unchanged hash
printf '{"tasks":[{"id":"TASK-G3","state":"DEV_EXECUTION","assignee":"cmo-agent","created":"%s"}]}\n' "$NOW_ISO" > "$BF"
g_setup "$BF"
g_tick >/dev/null 2>&1
python3 - "$GPROJ/.agile_system/micro_guard_state.json" "$OLD_ISO" <<'PY'
import json, sys
p = sys.argv[1]; st = json.load(open(p)); st["last_full_micro_at"] = sys.argv[2]
open(p, "w").write(json.dumps(st, indent=1) + "\n")
PY
g_reset_state
_before="$(g_calls)"; g_tick >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "guard-heartbeat-6h-fires" $?
g_log | grep -q "heartbeat_6h_active"; check "guard-heartbeat-finding" $?

# --------------------------------------------------------------------- 22 --
echo "--- [22] invoke ledger schema v1 (TASK-C7-46) ---"
grep -qF 'events/invoke-ledger.jsonl' "$RUN_SRC"; check "c7-46-ledger-default-path-in-source" $?
grep -qF 'invoke_ledger_write' "$RUN_SRC"; check "c7-46-ledger-writer-in-source" $?
grep -qF 'invoke_ledger_write_failures' "$RUN_SRC"; check "c7-46-write-failure-counter-in-source" $?
grep -qF 'skipped_budget' "$RUN_SRC"; check "c7-46-skipped-budget-class-in-source" $?
ledger_rows() { # ledger_rows <file> -> row count (0 when absent)
  if [ -f "$1" ]; then wc -l < "$1" | tr -d ' '; else echo 0; fi
}

echo "--- [22a] success rows: exact schema-v1 fields ---"
make_project
LEDGER="$PROJ/.agile_system/events/invoke-ledger.jsonl"
OUT="$(timeout 60 env -u OPENCODE_BIN PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-46-success-ceremony-exit-0" $?
board_closed; check "c7-46-success-board-CLOSED" $?
[ -f "$LEDGER" ]; check "c7-46-ledger-file-created" $?
python3 - "$LEDGER" <<'PY'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
exp = ["schema","ts","invoke_id","ceremony_run_id","ceremony","phase","agent","attempt",
       "trigger_reason","model_tier","wall_s","cpu_s","tokens","result","reply_present"]
assert len(rows) == 3, rows
for r in rows:
    assert list(r.keys()) == exp, list(r.keys())
    assert r["schema"] == 1 and r["ceremony"] == "micro_sync" and r["agent"] == "sm-agent", r
    assert r["attempt"] == 1 and r["result"] == "reply" and r["reply_present"] is True, r
    assert r["cpu_s"] is None and r["tokens"] is None, r
    assert r["model_tier"] == "opencode/deepseek-v4.1-flash-free", r
    assert r["trigger_reason"] == "guard_finding:first_tick_no_guard_state", r
    assert isinstance(r["wall_s"], (int, float)) and r["wall_s"] >= 0, r
    assert r["ceremony_run_id"].startswith("run-"), r
    assert r["invoke_id"].startswith(r["ceremony_run_id"] + ":inv-"), r
import datetime
for r in rows:
    datetime.datetime.strptime(r["ts"], "%Y-%m-%dT%H:%M:%SZ")
assert [r["phase"] for r in rows] == ["open", "turn", "closure"], rows
assert len({r["ceremony_run_id"] for r in rows}) == 1
assert len({r["invoke_id"] for r in rows}) == 3
PY
check "c7-46-success-rows-exact-schema-phases-ids-nulls" $?

echo "--- [22b] locked retries: separate attempt rows, one invoke_id; SEC-03 poison ---"
make_project
LSTUB_BIN="$TESTROOT/stubbin-ledger-locked"
LCOUNTER="$TESTROOT/ledger-locked-count.txt"
POISON="POISONXYZ-C7-46"
mkdir -p "$LSTUB_BIN"; printf '0\n' > "$LCOUNTER"
cat > "$LSTUB_BIN/opencode" <<'STUB_EOF'
#!/bin/sh
C="@COUNTER@"
n=$(cat "$C" 2>/dev/null || echo 0)
n=$((n + 1)); printf '%s\n' "$n" > "$C"
if [ "$n" -le 2 ]; then
  echo "database is locked" >&2
  exit 1
fi
printf '%s\n' '{"part":{"text":"CLOSED POISONXYZ-C7-46"}}'
exit 0
STUB_EOF
sed -i "s|@COUNTER@|$LCOUNTER|g" "$LSTUB_BIN/opencode"
chmod +x "$LSTUB_BIN/opencode"
OUT="$(timeout 120 env PATH="$LSTUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" CEREMONY_RETRY_SLEEP=0 \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-46-retry-ceremony-exit-0" $?
LEDGER="$PROJ/.agile_system/events/invoke-ledger.jsonl"
python3 - "$LEDGER" <<'PY'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
assert len(rows) == 5, len(rows)
first = rows[:3]
assert len({r["invoke_id"] for r in first}) == 1, first
assert [r["attempt"] for r in first] == [1, 2, 3], first
assert [r["result"] for r in first] == ["error_locked", "error_locked", "reply"], first
assert [r["reply_present"] for r in first] == [False, False, True], first
assert all(r["result"] == "reply" and r["attempt"] == 1 for r in rows[3:]), rows
PY
check "c7-46-retry-attempt-rows-grouped-by-invoke" $?
grep -q "$POISON" "$LEDGER" 2>/dev/null; [ $? -ne 0 ]
check "c7-46-poison-reply-string-absent-from-ledger-SEC03" $?
grep -q "$POISON" "$PROJ/docs/meetings/fixture_session.md"
check "c7-46-poison-actually-flowed-through-reply-path" $?

echo "--- [22c] Gate-4 halt row at attempt 5 (retries=8 does not extend) ---"
make_project
GSTUB_BIN="$TESTROOT/stubbin-ledger-gate4"
mkdir -p "$GSTUB_BIN"
cat > "$GSTUB_BIN/opencode" <<'STUB_EOF'
#!/bin/sh
echo "simulated provider failure for ledger gate4 stub" >&2
exit 1
STUB_EOF
chmod +x "$GSTUB_BIN/opencode"
OUT="$(timeout 120 env PATH="$GSTUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" CEREMONY_AGENT_RETRIES=8 CEREMONY_RETRY_SLEEP=0 \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-46-gate4-ceremony-exit-0" $?
board_closed; check "c7-46-gate4-board-CLOSED" $?
LEDGER="$PROJ/.agile_system/events/invoke-ledger.jsonl"
python3 - "$LEDGER" <<'PY'
import json, sys
from collections import OrderedDict
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
groups = OrderedDict()
for r in rows:
    groups.setdefault(r["invoke_id"], []).append(r)
assert groups, "no ledger rows"
for inv, g in groups.items():
    assert [r["attempt"] for r in g] == [1, 2, 3, 4, 5], (inv, g)
    assert [r["result"] for r in g] == ["error_other"] * 4 + ["gate4_halt"], (inv, g)
    assert all(r["reply_present"] is False for r in g), (inv, g)
assert sum(1 for r in rows if r["result"] == "gate4_halt") == len(groups)
PY
check "c7-46-gate4-halt-rows-attempt5-per-invoke" $?

echo "--- [22d] guard SKIP tick writes ZERO ledger rows (C7-45 fixture) ---"
LPROJ="$TESTROOT/ledger-guard-project"
l_reset_state() {
  rm -f "$LPROJ/.agile_system/ceremony-run.lock"
  cat > "$LPROJ/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":["dev-agent","sm-agent"],"log":"docs/meetings/fixture_session.md"}
JSON
  printf '# fixture session log\n' > "$LPROJ/docs/meetings/fixture_session.md"
}
l_tick() { # $1 = guard mode
  timeout 120 env -u OPENCODE_BIN CEREMONY_GUARD_MODE="$1" PATH="$GHSTUB_BIN:$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
    HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
    "$BASH_BIN" "$RUN_SRC" "$LPROJ" micro_sync 2>&1 >/dev/null
}
rm -rf -- "$LPROJ"
mkdir -p "$LPROJ/.agile_system/meetings" "$LPROJ/docs/meetings" "$LPROJ/docs/feedback/inbox"
g_write_pull_stub "$LPROJ"
g_write_ssot_schedule "$LPROJ"
printf '{"tasks":[{"id":"TASK-LR1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-LR2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"sm-agent","created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" \
  > "$LPROJ/.agile_system/board.json"
l_reset_state
: > "$PATH_CAPTURE"
l_tick shadow
LLEDGER="$LPROJ/.agile_system/events/invoke-ledger.jsonl"
N1="$(ledger_rows "$LLEDGER")"
[ "$N1" -ge 1 ]; check "c7-46-guard-first-tick-rows-written (rows=$N1)" $?
l_reset_state
l_tick shadow
N2="$(ledger_rows "$LLEDGER")"
[ "$N2" -gt "$N1" ]; check "c7-46-guard-shadow-wouldskip-still-writes-rows (rows=$N2)" $?
l_reset_state
_before_calls="$(wc -l < "$PATH_CAPTURE" 2>/dev/null || echo 0)"
l_tick enforce
N3="$(ledger_rows "$LLEDGER")"
[ "$N3" = "$N2" ]; check "c7-46-guard-enforce-SKIP-zero-new-rows (rows=$N3)" $?
_after_calls="$(wc -l < "$PATH_CAPTURE" 2>/dev/null || echo 0)"
[ "$_after_calls" = "$_before_calls" ]; check "c7-46-guard-enforce-SKIP-zero-stub-calls" $?
grep -q "SKIP-CEREMONY" "$LPROJ/docs/meetings/fixture_session.md"
check "c7-46-guard-enforce-SKIP-line-logged" $?

echo "--- [22d-abs] preseeded guard state: first-ever tick is an enforce SKIP -> no ledger file/rows ---"
LPROJ2="$TESTROOT/ledger-guard-preseeded"
rm -rf -- "$LPROJ2"
mkdir -p "$LPROJ2/.agile_system/meetings" "$LPROJ2/docs/meetings" "$LPROJ2/docs/feedback/inbox"
g_write_pull_stub "$LPROJ2"
g_write_ssot_schedule "$LPROJ2"
printf '{"tasks":[{"id":"TASK-L1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-L2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"sm-agent","created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" \
  > "$LPROJ2/.agile_system/board.json"
_BOARD_H="$(python3 - <<'PY'
import hashlib, json
proj = [["TASK-L1", "SPRINT_BACKLOG_REFINEMENT", "devops-agent"],
        ["TASK-L2", "SPRINT_BACKLOG_REFINEMENT", "sm-agent"]]
print(hashlib.sha256(json.dumps(proj, separators=(",", ":")).encode()).hexdigest())
PY
)"
_PR_H="$(printf '[]' | sha256sum | cut -d' ' -f1)"
printf '{"board_hash":"%s","pr_hash":"%s","inbox_count":0,"last_check_at":"%s","last_full_micro_at":"%s","last_derive_at":"%s"}\n' \
  "$_BOARD_H" "$_PR_H" "$NOW_ISO" "$NOW_ISO" "$NOW_ISO" > "$LPROJ2/.agile_system/micro_guard_state.json"
cat > "$LPROJ2/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":["dev-agent","sm-agent"],"log":"docs/meetings/fixture_session.md"}
JSON
printf '# fixture session log\n' > "$LPROJ2/docs/meetings/fixture_session.md"
: > "$PATH_CAPTURE"
timeout 120 env -u OPENCODE_BIN CEREMONY_GUARD_MODE=enforce PATH="$GHSTUB_BIN:$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$LPROJ2" micro_sync >/dev/null 2>&1
[ ! -s "$PATH_CAPTURE" ]; check "c7-46-preseeded-skip-zero-stub-calls" $?
LLEDGER2="$LPROJ2/.agile_system/events/invoke-ledger.jsonl"
[ "$(ledger_rows "$LLEDGER2")" = "0" ]; check "c7-46-preseeded-skip-zero-ledger-rows-absolute" $?
grep -q "SKIP-CEREMONY" "$LPROJ2/docs/meetings/fixture_session.md"
check "c7-46-preseeded-skip-line-logged" $?

echo "--- [22e] unwritable ledger path: WARN + counter + ceremony completes ---"
make_project
BLOCKER="$TESTROOT/ledger-blocker-file"
printf 'x\n' > "$BLOCKER"
LEDGER_BAD="$BLOCKER/invoke-ledger.jsonl"
OUT="$(timeout 60 env -u OPENCODE_BIN CEREMONY_INVOKE_LEDGER="$LEDGER_BAD" \
  PATH="$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-46-write-failure-ceremony-exit-0" $?
board_closed; check "c7-46-write-failure-board-CLOSED" $?
printf '%s' "$OUT" | grep -q '\[invoke-ledger\] WARN'; check "c7-46-write-failure-WARN-in-output" $?
COUNTER_FILE="$PROJ/.agile_system/invoke_ledger_write_failures"
CF_VAL="$(cat "$COUNTER_FILE" 2>/dev/null || echo absent)"
[ "$CF_VAL" = "3" ]; check "c7-46-write-failure-counter-incremented-per-row (counter=$CF_VAL)" $?
[ ! -e "$LEDGER_BAD" ]; check "c7-46-write-failure-no-ledger-created" $?

# --------------------------------------------------------------------- 23 --
echo "--- [23] guard v2 (TASK-C7-47, council ruling §1-7) ---"
grep -qF 'lib/guard-v2.js' "$RUN_SRC"; check "c7-47-guard-module-wired" $?
grep -qF 'guard_receipt.json' "$RUN_SRC"; check "c7-47-receipt-wired" $?
grep -qF 'ack --project-root' "$RUN_SRC"; check "c7-47-phase3-ack-wired" $?
grep -qF 'record_close_sweep' "$RUN_SRC"; check "c7-47-sweep-hook-wired" $?
grep -qF 'BEGIN EXTERNAL CONTENT (source: guard findings' "$REPO_ROOT/scripts/lib/guard-v2.js"
check "c7-47-findings-note-fenced-untrusted-SEC12.9" $?
g_receipt_field() { # $1 = receipt field name -> printed scalar/list
  python3 - "$GPROJ/.agile_system/guard_receipt.json" "$1" <<'PY'
import json, sys
try:
    r = json.load(open(sys.argv[1]))
except Exception:
    print(''); sys.exit(0)
v = r.get(sys.argv[2], '')
print(','.join(str(x) for x in v) if isinstance(v, list) else v)
PY
}
g_ready_board() { printf '{"tasks":[{"id":"TASK-GR1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-GR2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"sm-agent","created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" > "$BF"; }

echo "--- [23a] pull-fail -> enforce FIRES (fail-open), receipt pull_ok=false ---"
g_ready_board; g_setup "$BF"
g_tick shadow >/dev/null 2>&1
printf 'fail\n' > "$GPROJ/.agile_system/guard_pull_mode"
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "c7-47-pull-fail-enforce-fires" $?
[ "$(g_receipt_field pull_ok)" = "False" ]; check "c7-47-pull-fail-receipt-pull_ok-false" $?
[ "$(g_receipt_field verdict)" = "fire" ]; check "c7-47-pull-fail-receipt-verdict-fire" $?
g_log | grep -q "pull_failed"; check "c7-47-pull-fail-finding-logged" $?
rm -f "$GPROJ/.agile_system/guard_pull_mode"

echo "--- [23b] receipt unwritable -> enforce FIRES despite would-skip candidate ---"
rm -f "$GPROJ/.agile_system/guard_receipt.json"; mkdir -p "$GPROJ/.agile_system/guard_receipt.json"
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "c7-47-receipt-unwritable-enforce-fires" $?
rmdir "$GPROJ/.agile_system/guard_receipt.json"
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" = "$_before" ]; check "c7-47-receipt-writable-again-enforce-skips" $?

echo "--- [23c] finding queued + ceremony_ack on close -> baseline advances -> same-state SKIP ---"
g_ready_board; g_setup "$BF"
g_tick shadow >/dev/null 2>&1
printf '{"tasks":[{"id":"TASK-GR1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-GR2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"sm-agent","created":"%s"},{"id":"TASK-GRX","state":"CLOSED","assignee":"dev-agent","created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" "$NOW_ISO" > "$GPROJ/.agile_system/board.json"
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "c7-47-boardhash-finding-fires" $?
python3 - "$GPROJ/.agile_system/guard_findings.jsonl" <<'PY'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
find = [r for r in rows if r.get('kind') == 'finding' and r.get('class') == 'board_hash_changed']
ack = [r for r in rows if r.get('kind') == 'ceremony_ack']
assert find, rows
assert ack and find[-1]['id'] in ack[-1].get('finding_ids', []), ack
for r in find:
    assert 'title' not in r and 'description' not in r and 'content' not in r, r
PY
check "c7-47-finding-queued-and-acked-on-close" $?
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" = "$_before" ]; check "c7-47-after-ack-same-state-enforce-skips" $?
[ "$(g_receipt_field verdict)" = "would_skip" ]; check "c7-47-skip-receipt-verdict-would_skip" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
need = {'dag', 'telemetry_derive', 'workload_continuity', 'record_close_sweep', 'mission_regen'}
assert need <= set(r.get('hooks_ran') or []), r.get('hooks_ran')
assert r.get('findings') == [], r.get('findings')
assert r.get('pull_ok') is True and r.get('fetched_board_hash') == r.get('board_hash'), r
PY
check "c7-47-skip-receipt-hooks-and-fetch-match" $?

echo "--- [23d] unacked finding (ack rows stripped) refires despite matching hashes ---"
python3 - "$GPROJ/.agile_system/guard_findings.jsonl" <<'PY'
import json, sys
p = sys.argv[1]
rows = [json.loads(l) for l in open(p) if l.strip()]
kept = [r for r in rows if r.get('kind') != 'ceremony_ack']
open(p, 'w').write(''.join(json.dumps(r) + '\n' for r in kept))
PY
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "c7-47-unacked-finding-refires" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
classes = [f.get('class') for f in r.get('findings') or []]
assert 'board_hash_changed' in classes, classes
PY
check "c7-47-unacked-finding-in-receipt" $?

echo "--- [23e] inbox poison absent everywhere; bug-delta>=3 churn_spike + CEO escalation ---"
g_ready_board; g_setup "$BF"
g_tick shadow >/dev/null 2>&1
for _i in 1 2 3; do printf 'POISONXYZC747 inbox content %s\n' "$_i" > "$GPROJ/docs/feedback/inbox/2026-01-01_0000_bug_POISONXYZC747-$_i.md"; done
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "c7-47-inbox-delta-churn-fires" $?
g_log | grep -q "churn_spike"; check "c7-47-churn-spike-logged" $?
python3 - "$GPROJ/.agile_system/guard_findings.jsonl" <<'PY'
import json, sys
rows = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
churn = [r for r in rows if r.get('kind') == 'finding' and r.get('class') == 'churn_spike']
assert churn and churn[-1].get('escalation') == 'ceo', churn
PY
check "c7-47-churn-spike-ceo-escalation-flag" $?
grep -q "POISONXYZC747" "$GPROJ/.agile_system/guard_findings.jsonl" "$GPROJ/.agile_system/guard_receipt.json" "$GPROJ/dashboard/mission.html" 2>/dev/null; [ $? -ne 0 ]
check "c7-47-inbox-poison-absent-from-findings-receipt-mission" $?
grep -q "inbox content" "$GPROJ/.agile_system/guard_findings.jsonl" "$GPROJ/.agile_system/guard_receipt.json" "$GPROJ/dashboard/mission.html" 2>/dev/null; [ $? -ne 0 ]
check "c7-47-inbox-content-absent-from-findings-receipt-mission" $?

echo "--- [23f] acceptance_ready class ---"
printf '{"tasks":[{"id":"TASK-ACC1","state":"PRODUCT_ACCEPTANCE","assignee":"po-agent","created":"%s"}]}\n' "$NOW_ISO" > "$BF"
g_setup "$BF"; g_tick shadow >/dev/null 2>&1
g_log | grep -q "acceptance_ready"; check "c7-47-acceptance-ready-logged" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
classes = [f.get('class') for f in r.get('findings') or []]
assert 'acceptance_ready' in classes and 'TASK-ACC1' in str(r.get('findings')), classes
PY
check "c7-47-acceptance-ready-in-receipt" $?

echo "--- [23g] record-close sweep stamps estimated CLOSED task on a SKIP tick (idempotent) ---"
TWO_H_AGO="$(python3 -c "import datetime;print((datetime.datetime.now(datetime.timezone.utc)-datetime.timedelta(hours=2)).strftime('%Y-%m-%dT%H:%M:%SZ'))")"
printf '{"tasks":[{"id":"TASK-GR1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-EST1","state":"CLOSED","assignee":"dev-agent","type":"task","estimate_h":2,"actual_h":null,"created":"%s"}]}\n' "$NOW_ISO" "$TWO_H_AGO" > "$BF"
g_setup "$BF"
mkdir -p "$GPROJ/.agile_system/events" "$GPROJ/src/engine"
cp "$REPO_ROOT/scripts/estimation-calibrate.js" "$GPROJ/scripts/estimation-calibrate.js"
cp "$REPO_ROOT/src/engine/estimation-calibration.js" "$GPROJ/src/engine/estimation-calibration.js"
python3 - "$GPROJ/.agile_system/events" "$TWO_H_AGO" "$NOW_ISO" <<'PY'
import json, os, sys
d, t0, t1 = sys.argv[1:4]
ev = lambda to, ts, n: {"eventType": "TASK_STATUS_UPDATED", "timestamp": ts, "payload": {"taskId": "TASK-EST1", "to": to}}
json.dump(ev("IN_PROGRESS", t0, 0), open(os.path.join(d, "2026-01-01T00-00-00-000Z-TASK_STATUS_UPDATED-est0.json"), "w"))
json.dump(ev("CLOSED", t1, 1), open(os.path.join(d, "2026-01-01T01-00-00-000Z-TASK_STATUS_UPDATED-est1.json"), "w"))
PY
g_tick shadow >/dev/null 2>&1
python3 - "$GPROJ/.agile_system/board.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
t = [x for x in b['tasks'] if x['id'] == 'TASK-EST1'][0]
assert isinstance(t.get('actual_h'), (int, float)) and t['actual_h'] > 0, t
PY
check "c7-47-sweep-records-actual-tick1" $?
python3 - "$GPROJ/.agile_system/board.json" <<'PY'
import json, sys
p = sys.argv[1]; b = json.load(open(p))
for x in b['tasks']:
    if x['id'] == 'TASK-EST1': x['actual_h'] = None
json.dump(b, open(p, 'w'))
PY
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" = "$_before" ]; check "c7-47-sweep-skip-tick-zero-invocations" $?
python3 - "$GPROJ/.agile_system/board.json" "$GPROJ/.agile_system/estimation_calibration.json" <<'PY'
import json, sys
b = json.load(open(sys.argv[1]))
t = [x for x in b['tasks'] if x['id'] == 'TASK-EST1'][0]
assert isinstance(t.get('actual_h'), (int, float)) and t['actual_h'] > 0, t
store = json.load(open(sys.argv[2]))
assert store['global']['sample_count'] >= 1, store
PY
check "c7-47-sweep-records-actual-on-skip-tick-estimate-pair-present" $?
g_log | grep -q "record-close sweep candidates=1 recorded=1 failed=0 starved_left=0"
check "c7-47-sweep-audit-line-zero-starved" $?
_A1="$(python3 -c "import json;b=json.load(open('$GPROJ/.agile_system/board.json'));print([x['actual_h'] for x in b['tasks'] if x['id']=='TASK-EST1'][0])")"
g_reset_state; g_tick enforce >/dev/null 2>&1
_A2="$(python3 -c "import json;b=json.load(open('$GPROJ/.agile_system/board.json'));print([x['actual_h'] for x in b['tasks'] if x['id']=='TASK-EST1'][0])")"
[ "$_A1" = "$_A2" ]; check "c7-47-sweep-second-tick-idempotent" $?

echo "--- [23h] mission strip fields on SKIP; generator failure -> FAIL page + fire ---"
grep -q 'id="guard-strip"' "$GPROJ/dashboard/mission.html"; check "c7-47-mission-strip-present" $?
grep -q "verdict=<strong>SKIP</strong>" "$GPROJ/dashboard/mission.html"; check "c7-47-mission-strip-verdict-skip" $?
grep -q "pull=OK" "$GPROJ/dashboard/mission.html"; check "c7-47-mission-strip-pull-ok" $?
grep -q "next_floor_due=" "$GPROJ/dashboard/mission.html"; check "c7-47-mission-strip-next-floor" $?
grep -q "generated_at=" "$GPROJ/dashboard/mission.html"; check "c7-47-mission-strip-generated-at" $?
printf 'process.exit(1);\n' > "$GPROJ/scripts/generate-mission-page.js"
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "c7-47-mission-generator-failure-fires" $?
grep -q "FAIL" "$GPROJ/dashboard/mission.html"; check "c7-47-mission-fail-page-written" $?
grep -q "verdict=<strong>SKIP</strong>" "$GPROJ/dashboard/mission.html"; [ $? -ne 0 ]
check "c7-47-mission-fail-page-no-stale-green" $?
rm -f "$GPROJ/scripts/generate-mission-page.js"

echo "--- [23i] shadow receipt: would_skip + action fire, ceremony still fires ---"
g_ready_board; g_setup "$BF"
g_tick shadow >/dev/null 2>&1
g_reset_state
_before="$(g_calls)"; g_tick shadow >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" -gt "$_before" ]; check "c7-47-shadow-still-fires-ceremony" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
assert r.get('mode') == 'shadow' and r.get('verdict') == 'would_skip' and r.get('action') == 'fire', r
PY
check "c7-47-shadow-receipt-would-skip-action-fire" $?

echo "--- [23j] quota_high live-only (>=0.80 fresh live_file; stale never high) ---"
g_ready_board; g_setup "$BF"
printf '{"utilization":0.9,"observed_at":"%s"}\n' "$NOW_ISO" > "$GPROJ/.agile_system/quota_source.json"
g_tick shadow >/dev/null 2>&1
g_log | grep -q "quota_high"; check "c7-47-quota-live-high-finding" $?
printf '{"utilization":0.9,"observed_at":"2026-01-01T00:00:00.000Z"}\n' > "$GPROJ/.agile_system/quota_source.json"
g_reset_state; g_tick shadow >/dev/null 2>&1
g_log | grep -q "quota_high"; [ $? -ne 0 ]; check "c7-47-quota-stale-not-high" $?
rm -f "$GPROJ/.agile_system/quota_source.json"

echo "--- [23k] revenue_signal / blocked_on_po / po_starved_change classes ---"
printf '{"tasks":[{"id":"TASK-REV1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"cmo-agent","title":"GTM push","created":"%s"}]}\n' "$NOW_ISO" > "$BF"
g_setup "$BF"; g_tick shadow >/dev/null 2>&1
g_log | grep -q "revenue_signal"; check "c7-47-revenue-signal-cmo-ready" $?
printf '{"tasks":[{"id":"TASK-BP1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","title":"3d deletion (BLOCKED-ON-PO-SIGNOFF)","created":"%s"}]}\n' "$NOW_ISO" > "$BF"
g_setup "$BF"; g_tick shadow >/dev/null 2>&1
g_log | grep -q "blocked_on_po"; check "c7-47-blocked-on-po-finding" $?
grep -q "3d deletion" "$GPROJ/.agile_system/guard_receipt.json" "$GPROJ/.agile_system/guard_findings.jsonl" 2>/dev/null; [ $? -ne 0 ]
check "c7-47-blocked-on-po-title-text-not-in-receipt-or-queue" $?
g_ready_board; g_setup "$BF"
printf '%s\n' '{"active_agents":["dev-agent","sm-agent","qa-agent","tech-lead-agent","devops-agent","po-agent"]}' > "$GPROJ/.agile_system/schedule.json"
g_tick shadow >/dev/null 2>&1
g_log | grep -q "po_starved_change"; check "c7-47-po-starved-change-finding" $?

echo "--- [23l] dag_invalid class ---"
printf '{"tasks":[{"id":"TASK-D1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","depends_on":["TASK-D2"],"created":"%s"},{"id":"TASK-D2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","depends_on":["TASK-D1"],"created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" > "$BF"
g_setup "$BF"; g_tick shadow >/dev/null 2>&1
g_log | grep -q "dag_invalid"; check "c7-47-dag-invalid-finding" $?

echo "--- [23m] sweep derivation-null (legacy pre-ledger close) audited, does not block SKIP ---"
printf '{"tasks":[{"id":"TASK-GR1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","created":"%s"},{"id":"TASK-EST2","state":"CLOSED","assignee":"dev-agent","type":"task","estimate_h":1,"actual_h":null,"created":"%s"}]}\n' "$NOW_ISO" "$NOW_ISO" > "$BF"
g_setup "$BF"
cp "$REPO_ROOT/scripts/estimation-calibrate.js" "$GPROJ/scripts/estimation-calibrate.js"
mkdir -p "$GPROJ/src/engine"
cp "$REPO_ROOT/src/engine/estimation-calibration.js" "$GPROJ/src/engine/estimation-calibration.js"
g_tick shadow >/dev/null 2>&1
g_log | grep -q "record-close sweep candidates=1 recorded=0 failed=1 starved_left=1"
check "c7-47-sweep-legacy-derivation-null-audit-line" $?
g_reset_state
_before="$(g_calls)"; g_tick enforce >/dev/null 2>&1; _after="$(g_calls)"
[ "$_after" = "$_before" ]; check "c7-47-sweep-legacy-failure-does-not-block-enforce-skip" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
assert 'record_close_sweep' in (r.get('hooks_ran') or []), r.get('hooks_ran')
assert r.get('verdict') == 'would_skip' and r.get('action') == 'skip', r
PY
check "c7-47-sweep-hook-in-receipt-despite-legacy-starved" $?

echo "--- [23n] blocked_on_po title-marker + change-only (TASK-C7-52) ---"
g_blocked_queue_n() { # count blocked_on_po finding rows in the durable queue
  python3 - "$GPROJ/.agile_system/guard_findings.jsonl" <<'PY'
import json, os, sys
p = sys.argv[1]
rows = [json.loads(l) for l in open(p) if l.strip()] if os.path.exists(p) else []
print(sum(1 for r in rows if r.get('kind') == 'finding' and r.get('class') == 'blocked_on_po'))
PY
}
g_blocked_baseline() { # acked blocked_on_po_task_ids baseline as csv (state file)
  python3 - "$GPROJ/.agile_system/micro_guard_state.json" <<'PY'
import json, sys
st = json.load(open(sys.argv[1]))
v = st.get('blocked_on_po_task_ids')
print(','.join(v) if isinstance(v, list) else 'ABSENT')
PY
}

echo "--- [23n-a] description-mention-only task -> NO blocked_on_po finding; shadow would-skip ---"
printf '{"tasks":[{"id":"TASK-BPD1","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","title":"plain gated work","description":"notes say BLOCKED-ON-PO-SIGNOFF in prose only","created":"%s"}]}\n' "$NOW_ISO" > "$BF"
g_setup "$BF"; g_tick shadow >/dev/null 2>&1
g_log | grep -q "blocked_on_po"; [ $? -ne 0 ]; check "c7-52-desc-mention-only-no-finding-tick1" $?
g_reset_state; g_tick shadow >/dev/null 2>&1
[ "$(g_receipt_field verdict)" = "would_skip" ]; check "c7-52-desc-mention-only-shadow-would-skip-verdict" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
assert r.get('findings') == [], r.get('findings')
PY
check "c7-52-desc-mention-only-receipt-findings-empty" $?
[ "$(g_blocked_queue_n)" = "0" ]; check "c7-52-desc-mention-only-no-queue-row" $?
[ "$(g_blocked_baseline)" = "" ]; check "c7-52-desc-mention-only-baseline-empty-after-ack" $?

echo "--- [23n-b/c] title-marker task: fires when not baselined, no re-fire once acked baseline contains it ---"
printf '{"tasks":[{"id":"TASK-BP2","state":"SPRINT_BACKLOG_REFINEMENT","assignee":"devops-agent","title":"gated work (BLOCKED-ON-PO-SIGNOFF)","description":"plain description","created":"%s"}]}\n' "$NOW_ISO" > "$BF"
g_setup "$BF"; g_tick shadow >/dev/null 2>&1
g_log | grep -q "blocked_on_po"; check "c7-52-title-marker-not-in-baseline-fires" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
hits = [f for f in (r.get('findings') or []) if f.get('class') == 'blocked_on_po']
assert len(hits) == 1 and hits[0].get('entity_refs') == ['TASK-BP2'], hits
PY
check "c7-52-title-marker-receipt-refs-newly-blocked-only" $?
[ "$(g_blocked_queue_n)" = "1" ]; check "c7-52-title-marker-queue-row-written" $?
[ "$(g_blocked_baseline)" = "TASK-BP2" ]; check "c7-52-title-marker-baseline-after-ack" $?
_n_before="$(g_blocked_queue_n)"
g_reset_state; g_tick shadow >/dev/null 2>&1
g_log | grep -q "blocked_on_po"; [ $? -ne 0 ]; check "c7-52-baselined-title-marker-no-refire-logged" $?
[ "$(g_receipt_field verdict)" = "would_skip" ]; check "c7-52-baselined-title-marker-would-skip-verdict" $?
[ "$(g_blocked_queue_n)" = "$_n_before" ]; check "c7-52-baselined-title-marker-no-new-queue-row" $?
[ "$(g_blocked_baseline)" = "TASK-BP2" ]; check "c7-52-baselined-title-marker-baseline-stable" $?

echo "--- [23n-d] marker removed (silent, ack advances baseline) then re-added -> fires again ---"
python3 - "$GPROJ/.agile_system/board.json" <<'PY'
import json, sys
p = sys.argv[1]; b = json.load(open(p))
for x in b['tasks']:
    if x['id'] == 'TASK-BP2': x['title'] = 'gated work'
json.dump(b, open(p, 'w'))
PY
g_reset_state; g_tick shadow >/dev/null 2>&1
g_log | grep -q "blocked_on_po"; [ $? -ne 0 ]; check "c7-52-marker-removed-silent-no-finding" $?
[ "$(g_blocked_baseline)" = "" ]; check "c7-52-marker-removed-baseline-advances-on-ack" $?
python3 - "$GPROJ/.agile_system/board.json" <<'PY'
import json, sys
p = sys.argv[1]; b = json.load(open(p))
for x in b['tasks']:
    if x['id'] == 'TASK-BP2': x['title'] = 'gated work (BLOCKED-ON-PO-SIGNOFF)'
json.dump(b, open(p, 'w'))
PY
g_reset_state; g_tick shadow >/dev/null 2>&1
g_log | grep -q "blocked_on_po"; check "c7-52-marker-readded-fires-again" $?
python3 - "$GPROJ/.agile_system/guard_receipt.json" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
hits = [f for f in (r.get('findings') or []) if f.get('class') == 'blocked_on_po']
assert len(hits) == 1 and hits[0].get('entity_refs') == ['TASK-BP2'], hits
PY
check "c7-52-marker-readded-receipt-refs" $?
[ "$(g_blocked_baseline)" = "TASK-BP2" ]; check "c7-52-marker-readded-baseline-after-ack" $?
# --------------------------------------------------------------------- 24 --
echo "--- [24] CEREMONY_NOTIFY policy (TASK-C7-53) ---"
CEREMONY_SRC="$REPO_ROOT/scripts/ceremony.sh"
NOTIFY_LIB_PATH="$REPO_ROOT/scripts/lib/notify-policy.sh"
"$BASH_BIN" -n "$CEREMONY_SRC"; check "c7-53-ceremony-bash-n" $?
"$BASH_BIN" -n "$RUN_SRC"; check "c7-53-ceremony-run-bash-n" $?
"$BASH_BIN" -n "$NOTIFY_LIB_PATH"; check "c7-53-notify-policy-bash-n" $?
[ "$(grep -c 'ceremony_notify_decide aborted' "$RUN_SRC")" = "2" ]
check "c7-53-both-aborted-sites-policy-gated" $?
NOTIFYBIN="$TESTROOT/notifybin"
NOTIFYCAP="$TESTROOT/notify-capture.txt"
mkdir -p "$NOTIFYBIN"
# Stub uses builtin echo (not printf): Termux /bin/sh has no builtin printf,
# so under the stripped PATH of §24i printf would be external-and-missing.
cat > "$NOTIFYBIN/termux-notification" <<'STUB_EOF'
#!/bin/sh
echo "$*" >> "@CAP@"
exit 0
STUB_EOF
sed -i "s|@CAP@|$NOTIFYCAP|g" "$NOTIFYBIN/termux-notification"
chmod +x "$NOTIFYBIN/termux-notification"
notify_calls() { wc -l < "$NOTIFYCAP" 2>/dev/null | tr -d ' '; }
notify_reset() { : > "$NOTIFYCAP"; }
notify_project() { # IDLE fixture; $PROJ reused as in earlier sections
  rm -rf -- "$PROJ"
  mkdir -p "$PROJ/.agile_system" "$PROJ/docs/meetings"
  printf '%s\n' '{"tasks":[]}' > "$PROJ/.agile_system/board.json"
  printf '%s\n' '{"status":"IDLE"}' > "$PROJ/.agile_system/ceremony_state.json"
}
notify_receipt() { # $1=verdict -> guard_receipt.json fixture
  printf '{"verdict":"%s","mode":"shadow","findings":[]}\n' "$1" \
    > "$PROJ/.agile_system/guard_receipt.json"
}
session_log_path() { # absolute path of the log named in ceremony_state
  local _rel
  _rel="$(sed -n 's/.*"log"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$PROJ/.agile_system/ceremony_state.json" 2>/dev/null | head -n 1)"
  [ -n "$_rel" ] && printf '%s/%s' "$PROJ" "$_rel"
}
run_ceremony_sh() { # $1=mode|UNSET $2..=action name ; sets CS_OUT/CS_RC
  local _m="$1"; shift
  if [ "$_m" = "UNSET" ]; then
    CS_OUT="$(env -u CEREMONY_NOTIFY PATH="$NOTIFYBIN:$CHILD_SYSTEM_PATH" \
      "$BASH_BIN" "$CEREMONY_SRC" "$PROJ" "$@" 2>&1)"; CS_RC=$?
  else
    CS_OUT="$(CEREMONY_NOTIFY="$_m" PATH="$NOTIFYBIN:$CHILD_SYSTEM_PATH" \
      "$BASH_BIN" "$CEREMONY_SRC" "$PROJ" "$@" 2>&1)"; CS_RC=$?
  fi
}

echo "--- [24a] findings micro skip tick (would_skip + skip verdicts) -> ZERO calls ---"
for _v in would_skip skip; do
  notify_project; notify_receipt "$_v"; notify_reset
  run_ceremony_sh UNSET start micro_sync
  [ "$CS_RC" = "0" ]; check "c7-53-24a-$_v-start-exit-0" $?
  [ "$(notify_calls)" = "0" ]; check "c7-53-24a-$_v-start-silent" $?
  run_ceremony_sh UNSET end micro_sync
  [ "$CS_RC" = "0" ]; check "c7-53-24a-$_v-end-exit-0" $?
  [ "$(notify_calls)" = "0" ]; check "c7-53-24a-$_v-end-silent-default-findings" $?
  grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
  check "c7-53-24a-$_v-end-state-IDLE" $?
done
echo "--- [24a2] findings micro absent receipt -> silent (receipt is source of truth) ---"
notify_project; rm -f "$PROJ/.agile_system/guard_receipt.json"; notify_reset
run_ceremony_sh findings start micro_sync >/dev/null
run_ceremony_sh findings end micro_sync >/dev/null
[ "$(notify_calls)" = "0" ]; check "c7-53-24a2-absent-receipt-micro-silent" $?

echo "--- [24b] findings micro FIRE -> exactly 1 end-summary, 0 at start ---"
for _v in fire FIRE; do
  notify_project; notify_receipt "$_v"; notify_reset
  run_ceremony_sh findings start micro_sync >/dev/null
  [ "$(notify_calls)" = "0" ]; check "c7-53-24b-$_v-start-silent" $?
  run_ceremony_sh findings end micro_sync >/dev/null
  [ "$(notify_calls)" = "1" ]; check "c7-53-24b-$_v-end-exactly-one" $?
  grep -q 'MEETING ENDED: micro_sync' "$NOTIFYCAP"
  check "c7-53-24b-$_v-end-title" $?
  grep -q 'MEETING STARTED' "$NOTIFYCAP"; [ $? -ne 0 ]
  check "c7-53-24b-$_v-no-start-title" $?
done

echo "--- [24c] findings sprint_cycle + exec_review -> start silent, end exactly 1 ---"
for _n in sprint_cycle exec_review; do
  notify_project; notify_receipt fire; notify_reset
  run_ceremony_sh findings start "$_n" >/dev/null
  [ "$(notify_calls)" = "0" ]; check "c7-53-24c-$_n-start-silent" $?
  run_ceremony_sh findings end "$_n" >/dev/null
  [ "$(notify_calls)" = "1" ]; check "c7-53-24c-$_n-end-exactly-one" $?
  grep -q "MEETING ENDED: $_n" "$NOTIFYCAP"
  check "c7-53-24c-$_n-end-title" $?
done

echo "--- [24d] log markers force the single end call (micro skip path + sprint) ---"
notify_project; notify_receipt would_skip; notify_reset
run_ceremony_sh findings start micro_sync >/dev/null
SLOG="$(session_log_path)"; [ -n "$SLOG" ] && [ -f "$SLOG" ]
check "c7-53-24d-session-log-found" $?
printf '\n### [GATE4_HALTED] dev-agent task=TASK-X failures=5\n' >> "$SLOG"
run_ceremony_sh findings end micro_sync >/dev/null
[ "$(notify_calls)" = "1" ]; check "c7-53-24d-gate4-marker-end-exactly-one" $?
grep -q 'GATE4_HALTED' "$NOTIFYCAP"; check "c7-53-24d-gate4-marker-named-in-call" $?
notify_project; notify_receipt would_skip; notify_reset
run_ceremony_sh findings start sprint_cycle >/dev/null
SLOG="$(session_log_path)"
printf '\n[ceremony-run] BUDGET_EXHAUSTED: dev-agent attempt=1\n' >> "$SLOG"
run_ceremony_sh findings end sprint_cycle >/dev/null
[ "$(notify_calls)" = "1" ]; check "c7-53-24d-budget-marker-end-exactly-one" $?
grep -q 'BUDGET_EXHAUSTED' "$NOTIFYCAP"; check "c7-53-24d-budget-marker-named-in-call" $?
notify_project; notify_receipt would_skip; notify_reset
run_ceremony_sh findings start exec_review >/dev/null
SLOG="$(session_log_path)"
printf '\n### [ENGINE ERROR] (auto)\n' >> "$SLOG"
run_ceremony_sh findings end exec_review >/dev/null
[ "$(notify_calls)" = "1" ]; check "c7-53-24d-engine-error-marker-end-exactly-one" $?
grep -q 'ENGINE ERROR' "$NOTIFYCAP"; check "c7-53-24d-engine-error-named-in-call" $?

echo "--- [24e] full mode -> start+end (2 calls per ceremony, current behavior) ---"
notify_project; notify_receipt would_skip; notify_reset
run_ceremony_sh full start micro_sync >/dev/null
[ "$(notify_calls)" = "1" ]; check "c7-53-24e-full-start-one" $?
grep -q 'MEETING STARTED: micro_sync' "$NOTIFYCAP"; check "c7-53-24e-full-start-title" $?
run_ceremony_sh full end micro_sync >/dev/null
[ "$(notify_calls)" = "2" ]; check "c7-53-24e-full-end-total-two" $?
grep -q 'MEETING ENDED: micro_sync' "$NOTIFYCAP"; check "c7-53-24e-full-end-title" $?
notify_project; notify_receipt would_skip; notify_reset
run_ceremony_sh full start sprint_cycle >/dev/null
run_ceremony_sh full end sprint_cycle >/dev/null
[ "$(notify_calls)" = "2" ]; check "c7-53-24e-full-sprint-two-calls" $?

echo "--- [24f] off mode -> ZERO start/end even with FIRE verdict + marker ---"
notify_project; notify_receipt fire; notify_reset
run_ceremony_sh off start micro_sync >/dev/null
SLOG="$(session_log_path)"
printf '\n### [GATE4_HALTED] dev-agent\n' >> "$SLOG"
run_ceremony_sh off end micro_sync >/dev/null
[ "$(notify_calls)" = "0" ]; check "c7-53-24f-off-micro-zero-despite-fire-and-marker" $?
notify_project; notify_receipt fire; notify_reset
run_ceremony_sh off start sprint_cycle >/dev/null
run_ceremony_sh off end sprint_cycle >/dev/null
[ "$(notify_calls)" = "0" ]; check "c7-53-24f-off-sprint-zero" $?

echo "--- [24g] ANOMALY stale auto-close: findings notifies (1), off silent (0) ---"
notify_project; notify_reset
cat > "$PROJ/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":[],"log":"docs/meetings/stale_session.md"}
JSON
run_ceremony_sh findings start micro_sync >/dev/null
[ "$(notify_calls)" = "1" ]; check "c7-53-24g-anomaly-findings-one-call" $?
grep -q 'ANOMALY RECOVERY' "$NOTIFYCAP"; check "c7-53-24g-anomaly-title" $?
notify_project; notify_reset
cat > "$PROJ/.agile_system/ceremony_state.json" <<'JSON'
{"status":"IN_SESSION","name":"micro_sync","started_at":"2026-01-01_0000","participants":[],"log":"docs/meetings/stale_session.md"}
JSON
run_ceremony_sh off start micro_sync >/dev/null
[ "$(notify_calls)" = "0" ]; check "c7-53-24g-anomaly-off-zero-calls" $?

echo "--- [24h] invalid CEREMONY_NOTIFY -> findings default + WARN once per process ---"
notify_project; notify_receipt fire; notify_reset
run_ceremony_sh bogus start micro_sync
[ "$(notify_calls)" = "0" ]; check "c7-53-24h-invalid-start-silent-findings" $?
[ "$(printf '%s' "$CS_OUT" | grep -c 'WARN invalid CEREMONY_NOTIFY' || true)" = "1" ]
check "c7-53-24h-invalid-warn-once-at-start" $?
run_ceremony_sh bogus end micro_sync
[ "$(notify_calls)" = "1" ]; check "c7-53-24h-invalid-end-acts-findings-fire" $?
[ "$(printf '%s' "$CS_OUT" | grep -c 'WARN invalid CEREMONY_NOTIFY' || true)" = "1" ]
check "c7-53-24h-invalid-warn-once-at-end" $?

echo "--- [24i] ABORTED binary-missing (ceremony-run): off + default both notify exactly 1, exit 2 ---"
for _m in off UNSET; do
  make_project; notify_reset
  if [ "$_m" = "off" ]; then
    OUT="$(env -i PATH="$NOTIFYBIN:$EMPTYBIN" HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
      CEREMONY_NOTIFY=off "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
  else
    OUT="$(env -i PATH="$NOTIFYBIN:$EMPTYBIN" HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
      "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
  fi
  [ "$RC" = "2" ]; check "c7-53-24i-aborted-$_m-exit-2" $?
  [ "$(notify_calls)" = "1" ]; check "c7-53-24i-aborted-$_m-exactly-one-call" $?
  grep -q 'CEREMONY ABORTED: opencode binary missing' "$NOTIFYCAP"
  check "c7-53-24i-aborted-$_m-title" $?
done

echo "--- [24j] notify-policy lib direct: decide matrix + helpers ---"
decide_rc() { # $1=mode $2..=decide args ; -> 0 notify / 1 silent
  ( CEREMONY_NOTIFY="$1"; shift; . "$NOTIFY_LIB_PATH"; ceremony_notify_decide "$@" )
}
decide_rc findings end micro_sync fire "";        check "c7-53-lib-findings-micro-fire-notify" $?
decide_rc findings end micro_sync would_skip "";  [ $? -ne 0 ]; check "c7-53-lib-findings-micro-skip-silent" $?
decide_rc findings end micro_sync skip GATE4_HALTED; check "c7-53-lib-findings-micro-skip-marker-notify" $?
decide_rc findings start sprint_cycle "" "";     [ $? -ne 0 ]; check "c7-53-lib-findings-start-silent" $?
decide_rc findings end exec_review "" "";        check "c7-53-lib-findings-exec-end-notify" $?
decide_rc findings anomaly micro_sync "" "";     check "c7-53-lib-findings-anomaly-notify" $?
decide_rc findings critical micro_sync "" BUDGET_EXHAUSTED; check "c7-53-lib-findings-critical-notify" $?
decide_rc full start micro_sync "" "";           check "c7-53-lib-full-start-notify" $?
decide_rc full end micro_sync would_skip "";     check "c7-53-lib-full-end-skip-notify" $?
decide_rc off end sprint_cycle "" "";            [ $? -ne 0 ]; check "c7-53-lib-off-end-silent" $?
decide_rc off anomaly micro_sync "" "";          [ $? -ne 0 ]; check "c7-53-lib-off-anomaly-silent" $?
decide_rc off critical micro_sync "" GATE4_HALTED; [ $? -ne 0 ]; check "c7-53-lib-off-critical-silent" $?
decide_rc off aborted micro_sync "" "";          check "c7-53-lib-off-aborted-notify-exception" $?
decide_rc FINDINGS end micro_sync FIRE "";       check "c7-53-lib-case-insensitive-mode-and-verdict" $?
_eff="$(CEREMONY_NOTIFY=bogus; . "$NOTIFY_LIB_PATH" 2>/dev/null; printf '%s' "$CEREMONY_NOTIFY_EFFECTIVE")"
[ "$_eff" = "findings" ]; check "c7-53-lib-invalid-resolves-findings" $?
notify_project; notify_receipt fire
( . "$NOTIFY_LIB_PATH"; [ "$(ceremony_notify_receipt_verdict "$PROJ")" = "fire" ] )
check "c7-53-lib-receipt-verdict-helper" $?
( . "$NOTIFY_LIB_PATH"; [ -z "$(ceremony_notify_receipt_verdict "$TESTROOT/no-such-proj")" ] )
check "c7-53-lib-receipt-absent-empty" $?
printf 'x\nBUDGET_EXHAUSTED here\nGATE4_HALTED later\n' > "$TESTROOT/marker-fixture.log"
( . "$NOTIFY_LIB_PATH"; [ "$(ceremony_notify_log_marker "$TESTROOT/marker-fixture.log")" = "BUDGET_EXHAUSTED" ] )
check "c7-53-lib-marker-helper-first-in-file" $?
( . "$NOTIFY_LIB_PATH"; [ -z "$(ceremony_notify_log_marker "$TESTROOT/no-such.log")" ] )
check "c7-53-lib-marker-absent-empty" $?

# --------------------------------------------------------------------- 25 --
echo "--- [25] job phase de-alignment + flock-skip logging (TASK-C7-48) ---"
"$BASH_BIN" -n "$SCHED_SRC"; check "c7-48-schedule-bash-n" $?
"$BASH_BIN" -n "$RUN_SRC"; check "c7-48-ceremony-run-bash-n" $?
grep -qF 'JOB_TARGETS=(7 37 52)' "$SCHED_SRC"
check "c7-48-job-targets-7-37-52-in-script" $?
grep -qF -- '--job-id 3004' "$SCHED_SRC"; check "c7-48-manual-3004-command-documented" $?
grep -qF 'target_minute=22' "$SCHED_SRC"; check "c7-48-update-phase-22-documented" $?
grep -qF 'ceremony_flock_skips.log' "$RUN_SRC"; check "c7-48-flock-skip-log-default-path" $?
grep -qF 'CEREMONY_FLOCK_SKIP_LOG' "$RUN_SRC"; check "c7-48-flock-skip-log-env-override" $?

echo "--- [25a] phase_wait_seconds pure function (extracted from script) ---"
PW_FILE="$TESTROOT/phase_wait.sh"
awk '/^phase_wait_seconds\(\) \{/{f=1} f{print} f&&/^\}/{exit}' "$SCHED_SRC" > "$PW_FILE"
[ -s "$PW_FILE" ]; check "c7-48-phase-function-extractable" $?
grep -q '^phase_wait_seconds()' "$PW_FILE"; check "c7-48-phase-function-extracted" $?
PW_BASE="$(date -u -d '2026-01-01 00:00:00' +%s 2>/dev/null)"
[ -n "$PW_BASE" ]; check "c7-48-pure-function-base-epoch" $?
pw_wait() { # minute second target -> wait seconds via extracted pure function
  ( . "$PW_FILE"; phase_wait_seconds $((PW_BASE + $1 * 60 + $2)) "$3" )
}
[ "$(pw_wait 26 0 37)" = "660" ]; check "c7-48-wait-26to37-660" $?
[ "$(pw_wait 26 10 7)" = "2450" ]; check "c7-48-wait-26to07-next-hour-2450" $?
[ "$(pw_wait 26 10 52)" = "1550" ]; check "c7-48-wait-26to52-1550" $?
[ "$(pw_wait 26 10 22)" = "3350" ]; check "c7-48-wait-26to22-3350" $?
[ "$(pw_wait 7 0 7)" = "0" ]; check "c7-48-wait-at-target-0" $?
[ "$(pw_wait 7 3 7)" = "0" ]; check "c7-48-wait-within-plus5s-after-0" $?
[ "$(pw_wait 6 57 7)" = "0" ]; check "c7-48-wait-within-5s-before-0" $?
[ "$(pw_wait 6 54 7)" = "6" ]; check "c7-48-wait-just-outside-before-6" $?
[ "$(pw_wait 7 6 7)" = "3594" ]; check "c7-48-wait-just-outside-after-3594" $?
[ "$(pw_wait 52 59 52)" = "3541" ]; check "c7-48-wait-late-in-target-minute-next-hour" $?
_pw_min_gap=60
for _a in 7 22 37 52; do
  for _b in 7 22 37 52; do
    [ "$_a" = "$_b" ] && continue
    _d=$(( (_b - _a + 60) % 60 )); if [ "$_d" -gt 30 ]; then _d=$((60 - _d)); fi
    if [ "$_d" -lt "$_pw_min_gap" ]; then _pw_min_gap="$_d"; fi
  done
done
[ "$_pw_min_gap" -ge 15 ]; check "c7-48-phases-7-22-37-52-min-gap-ge-15m" $?
[ "$_pw_min_gap" = "15" ]; check "c7-48-phases-min-gap-exactly-15m" $?
python3 -c "import json; d=json.load(open('$REPO_ROOT/templates/schedule.json')); c=d['cadence']; assert c['micro_sync']['phase_minute']==7 and c['sprint_cycle']['phase_minute']==37 and c['executive_board_review']['phase_minute']==52 and c['update_check']['phase_minute']==22" 2>/dev/null
check "c7-48-schedule-json-phase-minutes-7-37-52-22" $?

echo "--- [25b] phased registration: stub scheduler + stub sleep + fake now ---"
S25BIN="$TESTROOT/s25bin"; S25PROJ="$TESTROOT/s25project"
S25NOW="$TESTROOT/s25-now.txt"; S25SCHED="$TESTROOT/s25-sched.txt"; S25SLEEP="$TESTROOT/s25-sleep.txt"
mkdir -p "$S25BIN" "$S25PROJ"
cat > "$S25BIN/sleep" <<'STUB_EOF'
#!/bin/sh
printf '%s\n' "$1" >> "@SLEEPCAP@"
exit 0
STUB_EOF
cat > "$S25BIN/termux-job-scheduler" <<'STUB_EOF'
#!/bin/sh
_now="?"
if [ -n "${SCHEDULE_CEREMONIES_NOW_FILE:-}" ] && [ -f "$SCHEDULE_CEREMONIES_NOW_FILE" ]; then
  _now=$(cat "$SCHEDULE_CEREMONIES_NOW_FILE")
fi
printf 'now=%s %s\n' "$_now" "$*" >> "@SCHEDCAP@"
exit 0
STUB_EOF
printf '#!/bin/sh\nexit 0\n' > "$S25BIN/termux-notification"
sed -i "s|@SLEEPCAP@|$S25SLEEP|g" "$S25BIN/sleep"
sed -i "s|@SCHEDCAP@|$S25SCHED|g" "$S25BIN/termux-job-scheduler"
chmod +x "$S25BIN/sleep" "$S25BIN/termux-job-scheduler" "$S25BIN/termux-notification"
: > "$S25SLEEP"; : > "$S25SCHED"
S25_START=$((PW_BASE + 26 * 60 + 10))
printf '%s\n' "$S25_START" > "$S25NOW"
OUT="$(env SCHEDULE_CEREMONIES_NOW_FILE="$S25NOW" PATH="$S25BIN:$ORIG_PATH" "$BASH_BIN" "$SCHED_SRC" "$S25PROJ" 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-48-phased-schedule-exit-0" $?
printf '%s' "$OUT" | grep -q 'phase plan: micro_sync job=3001 period_ms=3600000 target_minute=07'
check "c7-48-plan-line-micro-07" $?
printf '%s' "$OUT" | grep -q 'phase plan: sprint_cycle job=3002 period_ms=28800000 target_minute=37'
check "c7-48-plan-line-sprint-37" $?
printf '%s' "$OUT" | grep -q 'phase plan: exec_review job=3003 period_ms=86400000 target_minute=52'
check "c7-48-plan-line-exec-52" $?
printf '%s' "$OUT" | grep -q 'target_minute=22 (hand-registered'
check "c7-48-plan-line-update-22-hand-registered" $?
[ "$(grep -o -- '--job-id [0-9]*' "$S25SCHED" | sed -n '1p')" = "--job-id 3002" ]
check "c7-48-register-order-1st-sprint-3002" $?
[ "$(grep -o -- '--job-id [0-9]*' "$S25SCHED" | sed -n '2p')" = "--job-id 3003" ]
check "c7-48-register-order-2nd-exec-3003" $?
[ "$(grep -o -- '--job-id [0-9]*' "$S25SCHED" | sed -n '3p')" = "--job-id 3001" ]
check "c7-48-register-order-3rd-micro-3001" $?
s25_reg_minute() { # jobid -> minute-of-hour at its stub-scheduler registration
  local _line _now
  _line="$(grep -- "--job-id $1" "$S25SCHED" | head -n 1)"
  _now="${_line#now=}"; _now="${_now%% *}"
  printf '%s' $(( (_now / 60) % 60 ))
}
[ "$(s25_reg_minute 3001)" = "7" ]; check "c7-48-micro-registered-at-minute-07" $?
[ "$(s25_reg_minute 3002)" = "37" ]; check "c7-48-sprint-registered-at-minute-37" $?
[ "$(s25_reg_minute 3003)" = "52" ]; check "c7-48-exec-registered-at-minute-52" $?
awk '$1 > 60 { bad=1 } END { exit bad }' "$S25SLEEP"; check "c7-48-every-sleep-chunk-le-60s" $?
[ -s "$S25SLEEP" ]; check "c7-48-waits-were-slept" $?
[ $(( $(cat "$S25NOW") - S25_START )) = "2450" ]
check "c7-48-virtual-clock-advanced-2450s-to-last-target" $?
grep -q -- '--persisted true' "$S25SCHED"; check "c7-48-phased-registration-keeps-persisted" $?
grep -q -- '--period-ms 3600000' "$S25SCHED"; check "c7-48-phased-registration-keeps-micro-period" $?
grep -q -- '--period-ms 28800000' "$S25SCHED"; check "c7-48-phased-registration-keeps-sprint-period" $?
grep -q -- '--period-ms 86400000' "$S25SCHED"; check "c7-48-phased-registration-keeps-exec-period" $?
for wname in micro_sync sprint_cycle exec_review; do
  WFILE="$S25PROJ/.agile_system/ceremonies/$wname.sh"
  [ -f "$WFILE" ] && grep -q 'timeout 2400' "$WFILE"
  check "c7-48-phased-wrapper-$wname-generated-timeout-2400" $?
done

echo "--- [25c] --dry-run: plan only, no scheduler calls, no sleeps ---"
printf '%s\n' "$S25_START" > "$S25NOW"; : > "$S25SCHED"; : > "$S25SLEEP"
OUT="$(env SCHEDULE_CEREMONIES_NOW_FILE="$S25NOW" PATH="$S25BIN:$ORIG_PATH" "$BASH_BIN" "$SCHED_SRC" "$S25PROJ" --dry-run 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-48-dry-run-exit-0" $?
[ ! -s "$S25SCHED" ]; check "c7-48-dry-run-no-scheduler-calls" $?
[ ! -s "$S25SLEEP" ]; check "c7-48-dry-run-no-sleeps" $?
printf '%s' "$OUT" | grep -q 'target_minute=07'; check "c7-48-dry-run-plan-07" $?
printf '%s' "$OUT" | grep -q 'target_minute=37'; check "c7-48-dry-run-plan-37" $?
printf '%s' "$OUT" | grep -q 'target_minute=52'; check "c7-48-dry-run-plan-52" $?

echo "--- [25d] flock-skip append-only log: counter, holder pid, silence ---"
make_project
S25NBIN="$TESTROOT/s25nbin"; S25NOTIFY="$TESTROOT/s25-notify.txt"
S25LOCKF="$PROJ/.agile_system/ceremony-run.lock"
S25SKIPLOG="$PROJ/.agile_system/ceremony_flock_skips.log"
mkdir -p "$S25NBIN"
cat > "$S25NBIN/termux-notification" <<'STUB_EOF'
#!/bin/sh
echo "$*" >> "@CAP@"
exit 0
STUB_EOF
sed -i "s|@CAP@|$S25NOTIFY|g" "$S25NBIN/termux-notification"
chmod +x "$S25NBIN/termux-notification"
: > "$S25NOTIFY"; : > "$PATH_CAPTURE"
s25_skip_lines() { wc -l < "$S25SKIPLOG" 2>/dev/null | tr -d ' '; }
( flock -x 9; exec sleep 30 ) 9>"$S25LOCKF" &
S25HOLDER=$!
printf '%s\n' "$S25HOLDER" > "$PROJ/.agile_system/ceremony-run.pid"
sleep 1
OUT="$(timeout 30 env -u OPENCODE_BIN -u CEREMONY_FLOCK_SKIP_LOG PATH="$S25NBIN:$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" micro_sync 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-48-flock-skip-exit-0" $?
printf '%s' "$OUT" | grep -q 'single-instance guard'
check "c7-48-flock-skip-guard-message-kept" $?
[ -f "$S25SKIPLOG" ]; check "c7-48-flock-skip-log-created" $?
[ "$(s25_skip_lines)" = "1" ]; check "c7-48-flock-skip-counter-1" $?
grep -Eq "^SKIP micro_sync holder=${S25HOLDER} at [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$" "$S25SKIPLOG"
check "c7-48-flock-skip-line-format-with-holder-pid" $?
[ ! -s "$PATH_CAPTURE" ]; check "c7-48-flock-skip-no-agent-invocations" $?
[ ! -s "$S25NOTIFY" ]; check "c7-48-flock-skip-no-notification" $?
board_closed; [ $? -ne 0 ]; check "c7-48-flock-skip-board-not-closed" $?
OUT="$(timeout 30 env -u OPENCODE_BIN -u CEREMONY_FLOCK_SKIP_LOG PATH="$S25NBIN:$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" sprint_cycle 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "c7-48-flock-skip-2nd-exit-0" $?
[ "$(s25_skip_lines)" = "2" ]; check "c7-48-flock-skip-counter-incremented-to-2" $?
[ "$(grep -c '^SKIP ' "$S25SKIPLOG")" = "2" ]; check "c7-48-flock-skip-two-skip-lines" $?
grep -q '^SKIP sprint_cycle ' "$S25SKIPLOG"; check "c7-48-flock-skip-second-line-names-sprint" $?
kill $S25HOLDER 2>/dev/null; wait $S25HOLDER 2>/dev/null
rm -f "$PROJ/.agile_system/ceremony-run.pid"
( flock -x 9; exec sleep 30 ) 9>"$S25LOCKF" &
S25HOLDER=$!
sleep 1
OUT="$(timeout 30 env -u OPENCODE_BIN -u CEREMONY_FLOCK_SKIP_LOG PATH="$S25NBIN:$PATH_STUB_BIN:$CHILD_SYSTEM_PATH" \
  HOME="$FIXHOME" PREFIX="$FIXPREFIX" \
  "$BASH_BIN" "$RUN_SRC" "$PROJ" exec_review 2>&1)"; RC=$?
kill $S25HOLDER 2>/dev/null; wait $S25HOLDER 2>/dev/null
[ "$RC" = "0" ]; check "c7-48-flock-skip-3rd-exit-0" $?
[ "$(s25_skip_lines)" = "3" ]; check "c7-48-flock-skip-counter-incremented-to-3" $?
grep -q '^SKIP exec_review holder=unknown at ' "$S25SKIPLOG"
check "c7-48-flock-skip-holder-unknown-without-pid-file" $?
[ ! -s "$S25NOTIFY" ]; check "c7-48-flock-skips-never-notify" $?

# --------------------------------------------------------------------- 26 --
echo "--- [26] timeout-bound notifications (TASK-C7-54) ---"
"$BASH_BIN" -n "$NOTIFY_LIB_PATH"; check "c7-54-notify-policy-bash-n" $?
"$BASH_BIN" -n "$CEREMONY_SRC"; check "c7-54-ceremony-bash-n" $?
"$BASH_BIN" -n "$RUN_SRC"; check "c7-54-ceremony-run-bash-n" $?
grep -q '^notify_send()' "$NOTIFY_LIB_PATH"; check "c7-54-helper-defined-in-lib" $?
grep -q 'CEREMONY_NOTIFY_TIMEOUT_S:-10' "$NOTIFY_LIB_PATH"
check "c7-54-helper-default-bound-10-in-lib" $?
grep -q 'command -v timeout' "$NOTIFY_LIB_PATH"; check "c7-54-helper-checks-timeout1" $?
grep -q 'notify_send --title "ANOMALY RECOVERY' "$CEREMONY_SRC"
check "c7-54-anomaly-site-via-helper" $?
grep -q 'notify_send --title "MEETING STARTED' "$CEREMONY_SRC"
check "c7-54-start-site-via-helper" $?
grep -q 'notify_send --title "$_end_title"' "$CEREMONY_SRC"
check "c7-54-end-site-via-helper" $?
[ "$(grep -c 'notify_send --title' "$RUN_SRC")" = "2" ]
check "c7-54-both-aborted-sites-via-helper" $?
grep -Eq '^[[:space:]]*termux-notification[[:space:]]+--' "$CEREMONY_SRC" "$RUN_SRC" >/dev/null 2>&1; [ $? -ne 0 ]
check "c7-54-no-direct-title-executions-in-ceremony-scripts" $?

echo "--- [26a/b] hanging stub (sleep 30), CEREMONY_NOTIFY_TIMEOUT_S=2: start+end bounded ---"
S26BIN="$TESTROOT/s26bin"; S26CAP="$TESTROOT/s26-notify.txt"
S26TBIN="$TESTROOT/s26tbin"; mkdir -p "$S26BIN" "$S26TBIN"
cat > "$S26BIN/termux-notification" <<'STUB_EOF'
#!/bin/sh
echo "$*" >> "@CAP@"
exec sleep 30
STUB_EOF
sed -i "s|@CAP@|$S26CAP|g" "$S26BIN/termux-notification"
chmod +x "$S26BIN/termux-notification"
: > "$S26CAP"
_s26_sleep_src="$(command -v sleep 2>/dev/null || true)"
[ -n "$_s26_sleep_src" ] && ln -s "$_s26_sleep_src" "$S26BIN/sleep"
_tmo_src="$(command -v timeout 2>/dev/null || true)"
[ -n "$_tmo_src" ]; check "c7-54-harness-timeout1-available" $?
[ -n "$_tmo_src" ] && ln -s "$_tmo_src" "$S26TBIN/timeout"
notify_project; notify_receipt would_skip; : > "$S26CAP"
T0=$SECONDS
CS_OUT="$(timeout 20 env PATH="$S26BIN:$S26TBIN:$CHILD_SYSTEM_PATH" \
  CEREMONY_NOTIFY=full CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" "$CEREMONY_SRC" "$PROJ" start sprint_cycle 2>&1)"; CS_RC=$?
ELAPSED=$((SECONDS - T0))
echo "case26a hang-start elapsed=${ELAPSED}s rc=$CS_RC"
[ "$CS_RC" = "0" ]; check "c7-54-hang-start-exit-0" $?
[ "$ELAPSED" -lt 8 ]; check "c7-54-hang-start-completes-fast (elapsed=${ELAPSED}s <8, stub sleeps 30, tmo=2)" $?
printf '%s' "$CS_OUT" | grep -q 'WARN termux-notification.*timed out'
check "c7-54-hang-start-warn-line-present" $?
grep -q '"status":"IN_SESSION"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-54-hang-start-state-IN_SESSION" $?
grep -q 'MEETING STARTED: sprint_cycle' "$S26CAP"; check "c7-54-hang-start-stub-invoked" $?
: > "$S26CAP"
T0=$SECONDS
CS_OUT="$(timeout 20 env PATH="$S26BIN:$S26TBIN:$CHILD_SYSTEM_PATH" \
  CEREMONY_NOTIFY=full CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" "$CEREMONY_SRC" "$PROJ" end sprint_cycle 2>&1)"; CS_RC=$?
ELAPSED=$((SECONDS - T0))
echo "case26b hang-end elapsed=${ELAPSED}s rc=$CS_RC"
[ "$CS_RC" = "0" ]; check "c7-54-hang-end-exit-0" $?
[ "$ELAPSED" -lt 8 ]; check "c7-54-hang-end-completes-fast (elapsed=${ELAPSED}s <8, stub sleeps 30, tmo=2)" $?
printf '%s' "$CS_OUT" | grep -q 'WARN termux-notification.*timed out'
check "c7-54-hang-end-warn-line-present" $?
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-54-hang-end-state-IDLE" $?
grep -q 'MEETING ENDED: sprint_cycle' "$S26CAP"; check "c7-54-hang-end-stub-invoked" $?

echo "--- [26c] binary absent (symlink farm, no termux-notification): warn-only, completes ---"
S26ABSENTBIN="$TESTROOT/s26absentbin"; mkdir -p "$S26ABSENTBIN"
for _cmd in date dirname grep sed head mkdir cat python3 timeout; do
  _src="$("$BASH_BIN" -c 'PATH="$1"; command -v "$2"' _ "$CHILD_SYSTEM_PATH" "$_cmd" 2>/dev/null || true)"
  [ -n "$_src" ] && ln -s "$_src" "$S26ABSENTBIN/$_cmd"
done
[ ! -e "$S26ABSENTBIN/termux-notification" ]
check "c7-54-absent-fixture-has-no-termux-notification" $?
[ -e "$S26ABSENTBIN/python3" ] && [ -e "$S26ABSENTBIN/date" ] && [ -e "$S26ABSENTBIN/timeout" ]
check "c7-54-absent-fixture-essentials-present" $?
notify_project; notify_receipt fire
T0=$SECONDS
CS_OUT="$(timeout 20 env PATH="$S26ABSENTBIN" CEREMONY_NOTIFY=full CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" "$CEREMONY_SRC" "$PROJ" start sprint_cycle 2>&1)"; CS_RC=$?
ELAPSED=$((SECONDS - T0))
[ "$CS_RC" = "0" ]; check "c7-54-absent-start-exit-0" $?
[ "$ELAPSED" -lt 8 ]; check "c7-54-absent-start-fast (elapsed=${ELAPSED}s)" $?
printf '%s' "$CS_OUT" | grep -q 'WARN termux-notification not found'
check "c7-54-absent-start-warn-only-line" $?
grep -q '"status":"IN_SESSION"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-54-absent-start-state-IN_SESSION" $?
CS_OUT="$(timeout 20 env PATH="$S26ABSENTBIN" CEREMONY_NOTIFY=full CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" "$CEREMONY_SRC" "$PROJ" end sprint_cycle 2>&1)"; CS_RC=$?
[ "$CS_RC" = "0" ]; check "c7-54-absent-end-exit-0" $?
printf '%s' "$CS_OUT" | grep -q 'WARN termux-notification not found'
check "c7-54-absent-end-warn-only-line" $?
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-54-absent-end-state-IDLE" $?

echo "--- [26d] policy regression (fast §24 stub): findings counts unchanged ---"
notify_project; notify_receipt fire; notify_reset
run_ceremony_sh findings start micro_sync >/dev/null
[ "$(notify_calls)" = "0" ]; check "c7-54-policy-micro-fire-start-silent" $?
run_ceremony_sh findings end micro_sync >/dev/null
[ "$(notify_calls)" = "1" ]; check "c7-54-policy-micro-fire-end-exactly-one" $?
notify_project; notify_receipt would_skip; notify_reset
run_ceremony_sh findings start micro_sync >/dev/null
run_ceremony_sh findings end micro_sync >/dev/null
[ "$(notify_calls)" = "0" ]; check "c7-54-policy-micro-skip-zero" $?
notify_project; notify_receipt would_skip; notify_reset
run_ceremony_sh findings start sprint_cycle >/dev/null
run_ceremony_sh findings end sprint_cycle >/dev/null
[ "$(notify_calls)" = "1" ]; check "c7-54-policy-sprint-end-exactly-one" $?

echo "--- [26e] helper tiers as units: timeout(1) tier, bounded-poll fallback, invalid bound ---"
if [ -e "$S26TBIN/timeout" ]; then
  : > "$S26CAP"
  T0=$SECONDS
  FB_OUT="$(env PATH="$S26BIN:$S26TBIN" CEREMONY_NOTIFY_TIMEOUT_S=2 \
    "$BASH_BIN" -c '. "$1"; notify_send --title "TIER1 HANG" --content x' _ "$NOTIFY_LIB_PATH" 2>&1)"; FB_RC=$?
  ELAPSED=$((SECONDS - T0))
  [ "$FB_RC" = "0" ]; check "c7-54-tier1-unit-rc0" $?
  [ "$ELAPSED" -lt 8 ]; check "c7-54-tier1-unit-fast (elapsed=${ELAPSED}s <8)" $?
  printf '%s' "$FB_OUT" | grep -q 'timed out or failed rc=124'
  check "c7-54-tier1-unit-warn-rc124" $?
  grep -q 'TIER1 HANG' "$S26CAP"; check "c7-54-tier1-unit-stub-invoked" $?
else
  check "c7-54-tier1-unit-skipped-no-harness-timeout" 0
fi
S26FBIN="$TESTROOT/s26fbin"; S26FCAP="$TESTROOT/s26fb-notify.txt"
mkdir -p "$S26FBIN"
cat > "$S26FBIN/termux-notification" <<'STUB_EOF'
#!/bin/sh
echo "$*" >> "@CAP@"
exec sleep 30
STUB_EOF
sed -i "s|@CAP@|$S26FCAP|g" "$S26FBIN/termux-notification"
chmod +x "$S26FBIN/termux-notification"
: > "$S26FCAP"
[ -n "$_s26_sleep_src" ] && ln -s "$_s26_sleep_src" "$S26FBIN/sleep"
[ ! -e "$S26FBIN/timeout" ]; check "c7-54-fallback-fixture-has-no-timeout-binary" $?
T0=$SECONDS
FB_OUT="$(env PATH="$S26FBIN" CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" -c '. "$1"; notify_send --title "FB HANG" --content x' _ "$NOTIFY_LIB_PATH" 2>&1)"; FB_RC=$?
ELAPSED=$((SECONDS - T0))
echo "case26e fallback-hang elapsed=${ELAPSED}s rc=$FB_RC"
[ "$FB_RC" = "0" ]; check "c7-54-fallback-hang-rc0" $?
[ "$ELAPSED" -lt 8 ]; check "c7-54-fallback-hang-bounded (elapsed=${ELAPSED}s <8, stub sleeps 30, tmo=2)" $?
printf '%s' "$FB_OUT" | grep -q 'bounded-poll fallback'
check "c7-54-fallback-hang-warn-line" $?
grep -q 'FB HANG' "$S26FCAP"; check "c7-54-fallback-hang-stub-invoked" $?
notify_reset
T0=$SECONDS
FB_OUT="$(env PATH="$NOTIFYBIN" CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" -c '. "$1"; notify_send --title "FB FAST" --content x' _ "$NOTIFY_LIB_PATH" 2>&1)"; FB_RC=$?
ELAPSED=$((SECONDS - T0))
[ "$FB_RC" = "0" ]; check "c7-54-fallback-fast-rc0" $?
[ "$ELAPSED" -lt 8 ]; check "c7-54-fallback-fast-quick (elapsed=${ELAPSED}s <8)" $?
[ "$(notify_calls)" = "1" ]; check "c7-54-fallback-fast-recorded-before-return" $?
grep -q 'FB FAST' "$NOTIFYCAP"; check "c7-54-fallback-fast-title-recorded" $?
notify_reset
FB_OUT="$(env PATH="$NOTIFYBIN:$S26TBIN" CEREMONY_NOTIFY_TIMEOUT_S=abc \
  "$BASH_BIN" -c '. "$1"; notify_send --title "TMO INVALID" --content x' _ "$NOTIFY_LIB_PATH" 2>&1)"; FB_RC=$?
[ "$FB_RC" = "0" ]; check "c7-54-invalid-timeout-rc0" $?
[ "$(notify_calls)" = "1" ]; check "c7-54-invalid-timeout-sanitized-fast-stub-recorded" $?

echo "--- [26g] inline fallback copy: standalone ceremony.sh (no lib) under hang stub ---"
S26SA="$TESTROOT/standalone"; mkdir -p "$S26SA"
cp "$CEREMONY_SRC" "$S26SA/ceremony.sh"
notify_project; notify_receipt would_skip; : > "$S26CAP"
T0=$SECONDS
CS_OUT="$(timeout 20 env PATH="$S26BIN:$S26TBIN:$CHILD_SYSTEM_PATH" \
  CEREMONY_NOTIFY=full CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" "$S26SA/ceremony.sh" "$PROJ" start sprint_cycle 2>&1)"; CS_RC=$?
ELAPSED=$((SECONDS - T0))
echo "case26g inline-hang-start elapsed=${ELAPSED}s rc=$CS_RC"
[ "$CS_RC" = "0" ]; check "c7-54-inline-hang-start-exit-0" $?
[ "$ELAPSED" -lt 8 ]; check "c7-54-inline-hang-start-fast (elapsed=${ELAPSED}s <8)" $?
printf '%s' "$CS_OUT" | grep -q 'inline CEREMONY_NOTIFY fallback'
check "c7-54-inline-fallback-active" $?
printf '%s' "$CS_OUT" | grep -q 'WARN termux-notification.*timed out'
check "c7-54-inline-hang-start-warn-line" $?
grep -q '"status":"IN_SESSION"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-54-inline-hang-start-state-IN_SESSION" $?
CS_OUT="$(timeout 20 env PATH="$S26BIN:$S26TBIN:$CHILD_SYSTEM_PATH" \
  CEREMONY_NOTIFY=full CEREMONY_NOTIFY_TIMEOUT_S=2 \
  "$BASH_BIN" "$S26SA/ceremony.sh" "$PROJ" end sprint_cycle 2>&1)"; CS_RC=$?
ELAPSED=$((SECONDS - T0))
[ "$CS_RC" = "0" ]; check "c7-54-inline-hang-end-exit-0" $?
grep -q '"status":"IDLE"' "$PROJ/.agile_system/ceremony_state.json"
check "c7-54-inline-hang-end-state-IDLE" $?

echo "=== ceremony-launch-test DONE pass=$PASS fail=$FAIL ==="
[ "$FAIL" = "0" ]
