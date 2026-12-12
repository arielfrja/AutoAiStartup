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
OUT="$(env PATH="$SCHEDBIN:$ORIG_PATH" "$BASH_BIN" "$SCHED_SRC" "$SCHEDPROJ" 2>&1)"; RC=$?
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

echo "=== ceremony-launch-test DONE pass=$PASS fail=$FAIL ==="
[ "$FAIL" = "0" ]
