#!/usr/bin/env bash
# sandbox-exec-test.sh — TASK-C7-12 (P0-03 remaining): sandbox_exec.sh +
# experiments-run.sh wiring.
#
# Exercises, with small fixtures only (no repo files are modified):
#   A sandbox_exec.sh direct: exists/executable, timeout -> 124, exit-code
#     propagation (its pre-existing P0-03 contract)
#   B runner happy path: trivial prototype produces expected output file,
#     stdout/stderr preserved separately
#   C runner timeout: long-running fixture killed at a 1s timeout -> 124,
#     bounded wall-clock
#   D runner env scrub: parent secret markers (AUTOAI_APP_KEY_*, *_TOKEN,
#     *SECRET*) absent from child env; PATH/HOME/TMPDIR confined; --pass-env
#     is opt-in only
#   E runner cwd confinement: relative writes land in the work dir (not the
#     caller cwd); parent-dir escape asserted PER ACTUAL MODE — in fallback
#     (same UID, cooperative confinement) the escape lands in the work dir's
#     parent, in container mode it must not. The test reads the mode from
#     sandbox_exec's stderr and asserts accordingly (never overclaims).
#   F runner exit-code propagation (child exit 7 -> runner 7), argv forwarding
#   G interpreter dispatch: .py and .js fixtures through the runner
#   H runner refusals: missing script / bad timeout exit 2; missing
#     sandbox_exec.sh refuses (exit 2) instead of running unconfined
#   I network-attempt probe (P0-03 AC / issue #54 acceptance): a fixture that
#     tries to connect to an unroutable TEST-NET address is bounded by the
#     runner timeout (124) in fallback mode — fallback cannot block network
#     without root (sandbox_exec warns), so the honest assertion is
#     "bounded + correctly labelled", never "blocked".
#   J container-branch path translation (TASK-C7-27): a stub `docker` on PATH
#     (info probe succeeds / fails per-case; `run` records argv, never
#     executes a container — no daemon exists on this device) proves the
#     argv handed to the runtime: host script path under the mounted repo
#     root -> translated /repo/<relative> token (never the host-absolute
#     script path); script outside the mount (incl. a sibling-prefix dir)
#     -> refused exit 2 with `docker run` never invoked; daemon-unreachable
#     stub -> fallback behaviour unchanged (exit-7 propagation).
# Run: bash scripts/test/sandbox-exec-test.sh ; exits 0 iff all checks pass.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
SANDBOX="$REPO_ROOT/scripts/lib/sandbox_exec.sh"
RUNNER="$REPO_ROOT/scripts/experiments-run.sh"
[ -f "$SANDBOX" ] || { echo "FATAL: sandbox_exec not found: $SANDBOX" >&2; exit 1; }
[ -f "$RUNNER" ] || { echo "FATAL: experiments runner not found: $RUNNER" >&2; exit 1; }

TESTROOT="$(mktemp -d "${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}/sandbox-exec-test.XXXXXX")"
PASS=0; FAIL=0
check() { # check <label> <0=pass>
  if [ "$2" = "0" ]; then echo "CHECK PASS $1"; PASS=$((PASS+1));
  else echo "CHECK FAIL $1"; FAIL=$((FAIL+1)); fi
}
now_ns() { date +%s%N; }
ms_between() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%d", (b-a)/1000000}'; }
cleanup_root() { rm -rf -- "$TESTROOT"; }
trap cleanup_root EXIT

# Poisoned parent env — scrubbed children must NEVER see these values/names.
# TASK-C7-32 (GitGuardian FP, issue #96): VALUES are low-entropy obvious
# dummies with no secret-like substrings, so entropy detectors do not trip
# on future diffs. Env var NAMES keep their scrub semantics (*_TOKEN,
# AUTOAI_APP_KEY_*, MY_SECRET_VALUE) — only the values changed.
export AUTOAI_APP_KEY_FAKE=dummy-not-real-1
export AUTOAI_APP_KEY_DEV_AGENT=dummy-not-real-2
export GH_TOKEN=dummy-not-real-3
export GITHUB_TOKEN=dummy-not-real-4
export FAKE_APP_TOKEN=dummy-not-real-5
export MY_SECRET_VALUE=dummy-not-real-6
export MY_NEEDED_VAR=dummy-not-real-7

# TASK-C7-32 regression guard: poisoned values must match the low-entropy
# dummy allowlist exactly (documents intent; prevents reintroduction of
# secret-like dummy values when this fixture is next edited).
DUMMY_ALLOWLIST=" dummy-not-real-1 dummy-not-real-2 dummy-not-real-3 dummy-not-real-4 dummy-not-real-5 dummy-not-real-6 dummy-not-real-7 "
GUARD_LEAK=0
for v in "$AUTOAI_APP_KEY_FAKE" "$AUTOAI_APP_KEY_DEV_AGENT" "$GH_TOKEN" "$GITHUB_TOKEN" "$FAKE_APP_TOKEN" "$MY_SECRET_VALUE" "$MY_NEEDED_VAR"; do
  case "$DUMMY_ALLOWLIST" in *" $v "*) ;; *) GUARD_LEAK=1 ;; esac
  case "$(printf '%s' "$v" | tr '[:upper:]' '[:lower:]')" in *secret*|*token*|*fake*) GUARD_LEAK=1 ;; esac
done
[ "$GUARD_LEAK" = "0" ]; check "poisoned-dummy-values-allowlisted" $?

FIX="$TESTROOT/fixtures"
CALLER="$TESTROOT/caller-cwd"
mkdir -p "$FIX" "$CALLER"

cat > "$FIX/ok.sh" <<'EOF'
#!/bin/sh
echo OK_STDOUT_LINE
echo OK_STDERR_LINE >&2
printf 'hello-from-prototype\n' > ./hello-out.txt
echo "pwd=$(pwd)" > ./pwd.txt
EOF
cat > "$FIX/exit7.sh" <<'EOF'
#!/bin/sh
echo BEFORE_EXIT_7
exit 7
EOF
cat > "$FIX/slow.sh" <<'EOF'
#!/bin/sh
sleep 10
echo NEVER_REACHED
EOF
cat > "$FIX/envprint.sh" <<'EOF'
#!/bin/sh
env | sort
EOF
cat > "$FIX/escape.sh" <<'EOF'
#!/bin/sh
printf 'inside\n' > ./inside.txt
printf 'escape\n' > ../escape.txt
pwd > ./pwd.txt
EOF
cat > "$FIX/argprint.sh" <<'EOF'
#!/bin/sh
printf 'argc=%s\n' "$#"
for a in "$@"; do printf 'arg=[%s]\n' "$a"; done
EOF
cat > "$FIX/trivial.py" <<'EOF'
print("PY_STDOUT_LINE")
EOF
cat > "$FIX/trivial.js" <<'EOF'
console.log("JS_STDOUT_LINE");
EOF
cat > "$FIX/netprobe.py" <<'EOF'
import socket, sys
# TEST-NET-1 (RFC 5734, unroutable): the connect attempt can only end via
# this socket timeout (30s) or the runner's timeout killing us first.
try:
    socket.create_connection(("192.0.2.1", 9), timeout=30)
    print("CONNECTED_UNEXPECTEDLY")
except OSError as e:
    print(f"CONNECT_FAILED {type(e).__name__}")
EOF
chmod +x "$FIX"/*.sh "$FIX"/*.py "$FIX"/*.js

run_runner() { # run_runner <workdir> <fixture> [runner-args...] ; caller cwd fixed
  local wd="$1"; shift
  (cd "$CALLER" && bash "$RUNNER" --workdir "$wd" "$@")
}

echo "=== sandbox-exec-test (TASK-C7-12) ==="
echo "repo=$REPO_ROOT"
echo "testroot=$TESTROOT"

# ------------------------------------------------- A. sandbox_exec direct --
echo "--- [A] sandbox_exec.sh direct contract ---"
[ -x "$SANDBOX" ]; check "sandbox-exec-exists-and-executable" $?
OUT="$(bash "$SANDBOX" "$FIX/exit7.sh" 5 2>"$TESTROOT/a-exit7.err")"; RC=$?
[ "$RC" = "7" ]; check "sandbox-direct-exit-7-propagated" $?
printf '%s' "$OUT" | grep -q "BEFORE_EXIT_7"; check "sandbox-direct-stdout-preserved" $?
T0="$(now_ns)"
bash "$SANDBOX" "$FIX/slow.sh" 1 >/dev/null 2>&1; RC=$?
T1="$(now_ns)"; EL_MS="$(ms_between "$T0" "$T1")"
[ "$RC" = "124" ]; check "sandbox-direct-timeout-exit-124" $?
[ "$EL_MS" -lt 8000 ]; check "sandbox-direct-timeout-bounded (${EL_MS}ms < 8000ms)" $?

# ---------------------------------------------------- B. runner happy path --
echo "--- [B] runner happy path ---"
W="$TESTROOT/w-happy"
run_runner "$W" "$FIX/ok.sh" --timeout 10 >"$TESTROOT/b.out" 2>"$TESTROOT/b.err"; RC=$?
[ "$RC" = "0" ]; check "runner-happy-exit-0" $?
[ -f "$W/hello-out.txt" ] && grep -q "hello-from-prototype" "$W/hello-out.txt"; check "runner-happy-expected-output-file-in-workdir" $?
grep -q "OK_STDOUT_LINE" "$TESTROOT/b.out"; check "runner-stdout-preserved" $?
grep -q "OK_STDERR_LINE" "$TESTROOT/b.err"; check "runner-stderr-preserved" $?
grep -q "pwd=$W" "$W/pwd.txt"; check "runner-cwd-is-workdir" $?
[ ! -e "$CALLER/hello-out.txt" ]; check "runner-no-write-in-caller-cwd" $?

# ---------------------------------------------------------- C. runner timeout --
echo "--- [C] runner timeout enforcement ---"
W="$TESTROOT/w-timeout"
T0="$(now_ns)"
run_runner "$W" "$FIX/slow.sh" --timeout 1 >"$TESTROOT/c.out" 2>"$TESTROOT/c.err"; RC=$?
T1="$(now_ns)"; EL_MS="$(ms_between "$T0" "$T1")"
[ "$RC" = "124" ]; check "runner-timeout-exit-124" $?
[ "$EL_MS" -lt 8000 ]; check "runner-timeout-bounded (${EL_MS}ms < 8000ms)" $?
grep -q "NEVER_REACHED" "$TESTROOT/c.out"; [ $? -ne 0 ]; check "runner-timeout-killed-before-completion" $?

# ------------------------------------------------------------ D. env scrub --
echo "--- [D] runner env scrub ---"
W="$TESTROOT/w-env"
run_runner "$W" "$FIX/envprint.sh" --timeout 10 >"$TESTROOT/d.out" 2>"$TESTROOT/d.err"; RC=$?
[ "$RC" = "0" ]; check "envprint-exit-0" $?
LEAK=0
for v in dummy-not-real-1 dummy-not-real-2 dummy-not-real-3 dummy-not-real-4 dummy-not-real-5 dummy-not-real-6 dummy-not-real-7; do
  grep -q "$v" "$TESTROOT/d.out" && LEAK=1
done
[ "$LEAK" = "0" ]; check "parent-secret-values-absent-from-child-env" $?
for n in AUTOAI_APP_KEY_FAKE AUTOAI_APP_KEY_DEV_AGENT GH_TOKEN GITHUB_TOKEN FAKE_APP_TOKEN MY_SECRET_VALUE MY_NEEDED_VAR; do
  grep -q "^$n=" "$TESTROOT/d.out" && LEAK=1
done
[ "$LEAK" = "0" ]; check "parent-secret-names-absent-from-child-env (incl. AUTOAI_APP_KEY_*)" $?
grep -q "^HOME=$W/home$" "$TESTROOT/d.out"; check "child-HOME-confined-to-workdir-home" $?
grep -q "^TMPDIR=$W/tmp$" "$TESTROOT/d.out"; check "child-TMPDIR-confined-to-workdir-tmp" $?
grep -q "^PATH=." "$TESTROOT/d.out"; check "child-PATH-present (allowlisted)" $?
# --pass-env is the only way a caller var crosses; opt-in per name
W="$TESTROOT/w-env-pass"
run_runner "$W" "$FIX/envprint.sh" --timeout 10 --pass-env MY_NEEDED_VAR >"$TESTROOT/d2.out" 2>"$TESTROOT/d2.err"; RC=$?
[ "$RC" = "0" ]; check "pass-env-run-exit-0" $?
grep -q "^MY_NEEDED_VAR=dummy-not-real-7$" "$TESTROOT/d2.out"; check "pass-env-var-crosses-when-named" $?
grep -qE "dummy-not-real-[1-6]" "$TESTROOT/d2.out"; [ $? -ne 0 ]; check "pass-env-does-not-widen-to-other-secrets" $?

# ------------------------------------------------------- E. cwd confinement --
echo "--- [E] cwd confinement (asserted per actual sandbox mode) ---"
W="$TESTROOT/w-escape"
run_runner "$W" "$FIX/escape.sh" --timeout 10 >"$TESTROOT/e.out" 2>"$TESTROOT/e.err"; RC=$?
[ "$RC" = "0" ]; check "escape-fixture-exit-0" $?
[ -f "$W/inside.txt" ] && grep -q "inside" "$W/inside.txt"; check "relative-write-lands-in-workdir" $?
[ ! -e "$CALLER/inside.txt" ] && [ ! -e "$CALLER/escape.txt" ]; check "no-relative-write-in-caller-cwd" $?
grep -q "^$W$" "$W/pwd.txt" 2>/dev/null; check "fixture-pwd-is-workdir" $?
if grep -q "FALLBACK" "$TESTROOT/e.err"; then
  MODE=fallback
  # Cooperative confinement only (same UID, no root): a ../ write escapes the
  # cwd into the work dir's parent. Assert the ACTUAL behaviour and label it
  # honestly — container mode (below) is the real boundary.
  [ -f "$TESTROOT/escape.txt" ]; check "fallback-escape-lands-in-workdir-parent (cooperative cwd confinement, documented)" $?
else
  MODE=container
  [ ! -f "$TESTROOT/escape.txt" ]; check "container-escape-blocked (no file in workdir parent)" $?
fi
echo "sandbox mode observed: $MODE"

# ---------------------------------------------- F. exit propagation + argv --
echo "--- [F] exit-code propagation + argv forwarding ---"
W="$TESTROOT/w-exit7"
run_runner "$W" "$FIX/exit7.sh" --timeout 10 >"$TESTROOT/f.out" 2>"$TESTROOT/f.err"; RC=$?
[ "$RC" = "7" ]; check "runner-exit-7-propagated" $?
W="$TESTROOT/w-args"
run_runner "$W" "$FIX/argprint.sh" --timeout 10 -- --flag "two words" plain >"$TESTROOT/f2.out" 2>"$TESTROOT/f2.err"; RC=$?
[ "$RC" = "0" ]; check "argv-run-exit-0" $?
grep -q "^argc=3$" "$TESTROOT/f2.out" && grep -q 'arg=\[--flag\]' "$TESTROOT/f2.out" && grep -q 'arg=\[two words\]' "$TESTROOT/f2.out" && grep -q 'arg=\[plain\]' "$TESTROOT/f2.out"
check "argv-forwarded-verbatim (incl. spaced arg)" $?

# ---------------------------------------------------- G. interpreter dispatch --
echo "--- [G] .py / .js dispatch through runner ---"
W="$TESTROOT/w-py"
run_runner "$W" "$FIX/trivial.py" --timeout 10 >"$TESTROOT/g-py.out" 2>"$TESTROOT/g-py.err"; RC=$?
[ "$RC" = "0" ] && grep -q "PY_STDOUT_LINE" "$TESTROOT/g-py.out"; check "python-fixture-runs-via-runner" $?
W="$TESTROOT/w-js"
run_runner "$W" "$FIX/trivial.js" --timeout 10 >"$TESTROOT/g-js.out" 2>"$TESTROOT/g-js.err"; RC=$?
[ "$RC" = "0" ] && grep -q "JS_STDOUT_LINE" "$TESTROOT/g-js.out"; check "node-fixture-runs-via-runner" $?

# ------------------------------------------------------------ H. refusals ----
echo "--- [H] runner refusals (explicit, never silent unconfined exec) ---"
OUT="$(bash "$RUNNER" --workdir "$TESTROOT/w-missing" "$FIX/no-such-script.sh" 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "missing-script-refused-exit-2" $?
OUT="$(bash "$RUNNER" --timeout nope "$FIX/ok.sh" 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "bad-timeout-refused-exit-2" $?
OUT="$(bash "$RUNNER" --pass-env 'BAD-NAME!' "$FIX/ok.sh" 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "bad-pass-env-name-refused-exit-2" $?
# sandbox missing: copy the runner alone into a fake layout without lib/
FAKE="$TESTROOT/fake-repo"
mkdir -p "$FAKE/scripts"
cp "$RUNNER" "$FAKE/scripts/experiments-run.sh"
printf 'print("SHOULD_NOT_RUN")\n' > "$FAKE/probe.py"
OUT="$(bash "$FAKE/scripts/experiments-run.sh" --timeout 5 "$FAKE/probe.py" 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "missing-sandbox-exec-refused-exit-2" $?
printf '%s' "$OUT" | grep -q "sandbox_exec.sh not found"; check "missing-sandbox-msg-says-refusing-unconfined" $?
printf '%s' "$OUT" | grep -q "SHOULD_NOT_RUN"; [ $? -ne 0 ]; check "prototype-not-run-when-sandbox-missing" $?

# --------------------------------------------- I. network-attempt probe ----
echo "--- [I] network-attempt probe bounded (P0-03 AC) ---"
W="$TESTROOT/w-net"
T0="$(now_ns)"
run_runner "$W" "$FIX/netprobe.py" --timeout 2 >"$TESTROOT/i.out" 2>"$TESTROOT/i.err"; RC=$?
T1="$(now_ns)"; EL_MS="$(ms_between "$T0" "$T1")"
[ "$EL_MS" -lt 20000 ]; check "network-probe-bounded (${EL_MS}ms < 20000ms, no hang)" $?
grep -q "CONNECTED_UNEXPECTEDLY" "$TESTROOT/i.out"; [ $? -ne 0 ]; check "network-probe-did-not-connect" $?
if grep -q "FALLBACK" "$TESTROOT/i.err"; then
  # Fallback cannot block network (documented in sandbox_exec.sh): the probe
  # must be stopped by the 2s timeout, i.e. 124.
  [ "$RC" = "124" ]; check "fallback-network-probe-stopped-by-timeout-124" $?
  grep -q "network NOT blocked" "$TESTROOT/i.err"; check "fallback-network-limit-warned-on-stderr" $?
else
  [ "$RC" != "0" ]; check "container-network-probe-failed-nonzero" $?
fi

# ------------------------------- J. container-path translation (stub docker) --
# No daemon exists on this device (and none is faked): the stub binary only
# (a) answers the `info` daemon probe and (b) records `run` argv, one arg per
# line, to $STUB_ARGV_LOG. Assertions are on that argv + exit codes + stderr
# labels — never on container execution (mode-aware honesty, cf. §E/§I).
echo "--- [J] container-branch path translation via stub docker (TASK-C7-27) ---"
STUBBIN="$TESTROOT/stubbin"
mkdir -p "$STUBBIN"
cat > "$STUBBIN/docker" <<'EOF'
#!/bin/sh
# stub docker for sandbox-exec-test §J: info -> ${STUB_INFO_EXIT:-0};
# run -> record argv (one per line) to $STUB_ARGV_LOG, exit ${STUB_RUN_EXIT:-0}.
case "${1:-}" in
  info) exit "${STUB_INFO_EXIT:-0}" ;;
  run)
    shift
    LOG="${STUB_ARGV_LOG:?STUB_ARGV_LOG required}"
    : >> "$LOG"
    for a in "$@"; do printf '%s\n' "$a" >> "$LOG"; done
    exit "${STUB_RUN_EXIT:-0}" ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$STUBBIN/docker"

# Fake mounted repo root + scripts under it (translation source tree).
FREPO="$TESTROOT/container-repo"
mkdir -p "$FREPO/scripts" "$FREPO/experiments/evaluations"
cat > "$FREPO/scripts/probe.sh" <<'EOF'
#!/bin/sh
echo STUB_CONTAINER_PROBE_SH
EOF
cat > "$FREPO/scripts/probe.py" <<'EOF'
print("STUB_CONTAINER_PROBE_PY")
EOF
chmod +x "$FREPO/scripts/probe.sh" "$FREPO/scripts/probe.py"
FREPO_REAL="$(readlink -f "$FREPO" 2>/dev/null || echo "$FREPO")"

run_sandbox_stub() { # run_sandbox_stub <log> <script> <info_exit> ; sets RC
  local logf="$1" script="$2" info_exit="$3"
  : > "$logf"
  PATH="$STUBBIN:$PATH" STUB_ARGV_LOG="$logf" STUB_INFO_EXIT="$info_exit" \
    SANDBOX_REPO_ROOT="$FREPO" bash "$SANDBOX" "$script" 10 \
    >"$logf.out" 2>"$logf.err"; RC=$?
}

# J1: .sh under the mount -> argv carries /repo/scripts/probe.sh, never the
# host-absolute script path as a token; the -v mount arg legitimately keeps
# the host repo-root path (that is the mount source, not the script path).
LOG="$TESTROOT/j1.argv"
run_sandbox_stub "$LOG" "$FREPO/scripts/probe.sh" 0
[ "$RC" = "0" ]; check "stub-container-sh-exit-0 (stub run exit propagated)" $?
grep -q "sandbox mode = CONTAINER (docker" "$LOG.err"; check "stub-container-mode-labelled-on-stderr" $?
grep -qx "/repo/scripts/probe.sh" "$LOG"; check "container-argv-has-translated-sh-path /repo/scripts/probe.sh" $?
grep -qx "$FREPO_REAL/scripts/probe.sh" "$LOG"; [ $? -ne 0 ]; check "container-argv-no-host-absolute-sh-leak (exact-token)" $?
grep -qx "$FREPO_REAL:/repo:ro" "$LOG"; check "container-argv-mount-source-is-host-repo-root:ro" $?

# J2: .py under the mount -> `python3 /repo/scripts/probe.py` (adjacent tokens)
LOG="$TESTROOT/j2.argv"
run_sandbox_stub "$LOG" "$FREPO/scripts/probe.py" 0
[ "$RC" = "0" ]; check "stub-container-py-exit-0" $?
awk 'prev=="python3" && $0=="/repo/scripts/probe.py" {ok=1} {prev=$0} END{exit !ok}' "$LOG"
check "container-argv-python3-adjacent-translated-py-path" $?
grep -qx "$FREPO_REAL/scripts/probe.py" "$LOG"; [ $? -ne 0 ]; check "container-argv-no-host-absolute-py-leak (exact-token)" $?

# J3: script OUTSIDE the mount -> refused exit 2, docker run never invoked
OUTSIDE="$TESTROOT/outside-probe.sh"
printf '#!/bin/sh\necho SHOULD_NOT_RUN_OUTSIDE\n' > "$OUTSIDE"; chmod +x "$OUTSIDE"
LOG="$TESTROOT/j3.argv"
run_sandbox_stub "$LOG" "$OUTSIDE" 0
[ "$RC" = "2" ]; check "outside-mount-script-refused-exit-2" $?
[ ! -s "$LOG" ]; check "outside-mount-docker-run-never-invoked (argv log empty)" $?
grep -q "outside mounted repo root" "$LOG.err"; check "outside-mount-refusal-message-clear-on-stderr" $?
grep -q "SHOULD_NOT_RUN_OUTSIDE" "$LOG.out"; [ $? -ne 0 ]; check "outside-mount-script-not-executed" $?

# J4: sibling-prefix dir ("<root>-evil/") must NOT satisfy the under-mount
# prefix test — translation requires a directory boundary, not a string prefix.
EVIL="$TESTROOT/container-repo-evil"
mkdir -p "$EVIL"
printf '#!/bin/sh\necho SHOULD_NOT_RUN_EVIL\n' > "$EVIL/probe.sh"; chmod +x "$EVIL/probe.sh"
LOG="$TESTROOT/j4.argv"
run_sandbox_stub "$LOG" "$EVIL/probe.sh" 0
[ "$RC" = "2" ]; check "sibling-prefix-script-refused-exit-2 (no prefix-boundary bypass)" $?
[ ! -s "$LOG" ]; check "sibling-prefix-docker-run-never-invoked" $?

# J5: stub daemon UNREACHABLE (binary present, info fails — the Termux case)
# -> fallback unchanged: host execution, exit-code propagation, warnings.
LOG="$TESTROOT/j5.argv"
PATH="$STUBBIN:$PATH" STUB_ARGV_LOG="$LOG" STUB_INFO_EXIT=1 \
  SANDBOX_REPO_ROOT="$FREPO" bash "$SANDBOX" "$FIX/exit7.sh" 5 \
  >"$TESTROOT/j5.out" 2>"$TESTROOT/j5.err"; RC=$?
[ "$RC" = "7" ]; check "stub-daemon-down-fallback-exit-7-propagated (unchanged)" $?
grep -q "BEFORE_EXIT_7" "$TESTROOT/j5.out"; check "stub-daemon-down-fallback-stdout-preserved" $?
grep -q "daemon unreachable" "$TESTROOT/j5.err"; check "stub-daemon-down-fallback-warned" $?
grep -q "FALLBACK" "$TESTROOT/j5.err"; check "stub-daemon-down-fallback-labelled" $?

echo "=== sandbox-exec-test DONE pass=$PASS fail=$FAIL ==="
[ "$FAIL" = "0" ]
