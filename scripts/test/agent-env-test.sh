#!/data/data/com.termux/files/usr/bin/bash
# agent-env-test.sh — test suite for scripts/agent-env.sh (Tier-0 launcher).
#
# Builds a temp fixture git repo (+ minimal SSOT), then exercises:
#   1 dry-run: plan only, zero side effects
#   2 sequential vs parallel mock agents (isolation: own HOME marker, own
#     branch, distinct commits on base, no cross-branch, scrubbed child env)
#   3 third concurrent run refused exit 3 (pool full, max_parallel=2)
#   4 env-dir-exists refusal exit 4; child exit-code propagation (7)
#   5 mint-path refusal for unregistered/unknown agents (no network, no mint)
#   6 env-root-inside-repo refusal; invalid source exit 6; path traversal exit 2
#   7 disk-gate refusal exit 5 (AUTOAI_AGENT_ENV_MIN_FREE_MB override)
#   8 cleanup removes env+worktree (branch retained for merge), idempotent
#     re-cleanup, cleanup --all-stale (dry-run then real)
# Live mint is NOT exercised (pilot track proved it; helpers dry-run prints
# claims only). Scrub is tested with --no-token + poisoned parent env.
# Run: bash scripts/test/agent-env-test.sh ; exits 0 iff all checks pass.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
LAUNCHER="$REPO_ROOT/scripts/agent-env.sh"
[ -f "$LAUNCHER" ] || { echo "FATAL: launcher not found: $LAUNCHER" >&2; exit 1; }

TESTROOT="$(mktemp -d "${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}/agent-env-test.XXXXXX")"
SRC="$TESTROOT/src"
ENVROOT="$TESTROOT/envs"
MOCK="$TESTROOT/mock-workload.sh"
PASS=0; FAIL=0
check() { # check <label> <0=pass>
  if [ "$2" = "0" ]; then echo "CHECK PASS $1"; PASS=$((PASS+1));
  else echo "CHECK FAIL $1"; FAIL=$((FAIL+1)); fi
}
now_ns() { date +%s%N; }
ms_between() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%d", (b-a)/1000000}'; }

cleanup_root() { rm -rf -- "$TESTROOT"; }
trap cleanup_root EXIT

export AUTOAI_AGENT_ENV_ROOT="$ENVROOT"
export AUTOAI_AGENT_ENV_MIN_FREE_MB=100
# Poisoned parent env — the child must NEVER see these (scrub asserts below).
# TASK-C7-32 (GitGuardian FP, issue #96): VALUES are low-entropy obvious
# dummies (entropy < 4.0, no secret-like substrings); NAMES unchanged so
# scrub semantics are identical.
export AUTOAI_APP_KEY_FAKE=dummy-not-real-1
export FAKE_APP_TOKEN=dummy-not-real-2
export GH_TOKEN=dummy-not-real-3
export GITHUB_TOKEN=dummy-not-real-4

echo "=== agent-env-test ==="
echo "launcher=$LAUNCHER"
echo "testroot=$TESTROOT"

# ---------------------------------------------------------------- fixture --
mkdir -p "$SRC/.agile_system"
git init -q -b main "$SRC" || { echo "FATAL: git init fixture failed" >&2; exit 1; }
git -C "$SRC" config user.name "agent-env-test"
git -C "$SRC" config user.email "test@autoai.invalid"
printf '# fixture repo\n' > "$SRC/README.md"
cat > "$SRC/.agile_system/github-project.json" <<'JSON'
{
  "repo": "fixture/repo",
  "identity": {
    "agent_apps": {
      "dev-agent": {"app_slug": "autoai-dev-agent", "app_id": 6165504, "client_id": "fixture-client",
                    "status": "verified", "installations": {"fixture/repo": 191615977},
                    "key_env": "AUTOAI_APP_KEY_DEV_AGENT", "key_file": "dev-agent.pem"},
      "qa-agent":  {"app_slug": "autoai-qa-agent", "app_id": null, "client_id": null,
                    "status": "not_registered", "installations": {"fixture/repo": null},
                    "key_env": "AUTOAI_APP_KEY_QA_AGENT", "key_file": "qa-agent.pem"}
    }
  }
}
JSON
git -C "$SRC" add README.md .agile_system/github-project.json
git -C "$SRC" commit -q -m "fixture: readme + ssot"
BASE_SHA="$(git -C "$SRC" rev-parse HEAD)"
echo "fixture=$SRC base=$BASE_SHA"

cat > "$MOCK" <<'MOCK_EOF'
#!/data/data/com.termux/files/usr/bin/bash
# mock workload: sleep $1 secs (pool-hold; via argv because the launcher's
# env -i scrub correctly drops MOCK_SLEEP-style vars), HOME marker, env-print,
# commit in worktree.
set -uo pipefail
sleep "${1:-0}"
mkdir -p "$HOME/.config/gh"
printf 'github.com:\n  git_protocol: https\n  user: %s\n' "$AUTOAI_AGENT_ID" > "$HOME/.config/gh/hosts.yml"
printf 'agent=%s task=%s home=%s\n' "$AUTOAI_AGENT_ID" "$AUTOAI_TASK_ID" "$HOME" > "$HOME/agent-marker.txt"
env | sort > "$HOME/env-print.txt"
printf 'agent=%s task=%s base=%s\n' "$AUTOAI_AGENT_ID" "$AUTOAI_TASK_ID" "$AUTOAI_BASE_SHA" > "work-$AUTOAI_AGENT_ID.txt"
git add "work-$AUTOAI_AGENT_ID.txt"
git commit -q -m "mock $AUTOAI_AGENT_ID $AUTOAI_TASK_ID"
echo "MOCK_DONE agent=$AUTOAI_AGENT_ID task=$AUTOAI_TASK_ID branch=$(git branch --show-current) commit=$(git rev-parse HEAD)"
MOCK_EOF

run_launcher() { bash "$LAUNCHER" "$@"; }

# ------------------------------------------------------------ 1. dry-run --
echo "--- [1] dry-run: plan only, no side effects ---"
OUT="$(run_launcher --dry-run run dev-agent DRY-T1 --no-token --source "$SRC" -- bash -c 'echo hi' 2>&1)"; RC=$?
printf '%s\n' "$OUT" | head -14
[ "$RC" = "0" ]; check "dry-run-exit-0" $?
printf '%s' "$OUT" | grep -q "DRY-RUN plan"; check "dry-run-prints-plan" $?
[ ! -e "$ENVROOT" ]; check "dry-run-creates-nothing (no env root at all)" $?
[ "$(git -C "$SRC" worktree list | wc -l)" = "1" ]; check "dry-run-no-worktree-added" $?

# ------------------------------------------- 2. sequential vs parallel ----
echo "--- [2] sequential mock runs (sleep 2 each) ---"
T0="$(now_ns)"
run_launcher run dev-agent SEQ-A --no-token --source "$SRC" -- bash "$MOCK" 2 >"$TESTROOT/seq-a.out" 2>&1; RCA=$?
run_launcher run qa-agent SEQ-B --no-token --source "$SRC" -- bash "$MOCK" 2 >"$TESTROOT/seq-b.out" 2>&1; RCB=$?
T1="$(now_ns)"; SEQ_MS="$(ms_between "$T0" "$T1")"
echo "sequential: A_exit=$RCA B_exit=$RCB total_ms=$SEQ_MS"
[ "$RCA" = "0" ] && [ "$RCB" = "0" ]; check "sequential-runs-exit-0" $?

echo "--- [2b] parallel mock runs (sleep 2) + pool-full refusal ---"
T0="$(now_ns)"
run_launcher run dev-agent PAR-A --no-token --source "$SRC" -- bash "$MOCK" 2 >"$TESTROOT/par-a.out" 2>&1 & PA=$!
run_launcher run qa-agent PAR-B --no-token --source "$SRC" -- bash "$MOCK" 2 >"$TESTROOT/par-b.out" 2>&1 & PB=$!
# wait until both slots are visibly held (worktrees exist), then try a 3rd run
for i in $(seq 1 50); do
  [ -e "$ENVROOT/dev-agent--PAR-A/worktree/.git" ] && [ -e "$ENVROOT/qa-agent--PAR-B/worktree/.git" ] && break
  sleep 0.2
done
OUT="$(run_launcher run dev-agent PAR-C --no-token --source "$SRC" -- bash "$MOCK" 2>&1)"; RC3=$?
echo "third-run exit=$RC3 out=$(printf '%s' "$OUT" | tail -1)"
wait "$PA"; RPA=$?
wait "$PB"; RPB=$?
T1="$(now_ns)"; PAR_MS="$(ms_between "$T0" "$T1")"
echo "parallel: A_exit=$RPA B_exit=$RPB total_ms=$PAR_MS (sequential was ${SEQ_MS}ms)"
[ "$RPA" = "0" ] && [ "$RPB" = "0" ]; check "parallel-runs-exit-0" $?
[ "$RC3" = "3" ]; check "third-concurrent-run-refused-exit-3" $?
printf '%s' "$OUT" | grep -q "pool full"; check "third-run-says-pool-full" $?
[ ! -e "$ENVROOT/dev-agent--PAR-C" ]; check "refused-third-run-created-no-env" $?
[ "$PAR_MS" -lt "$SEQ_MS" ]; check "parallel-faster-than-sequential (par=${PAR_MS}ms < seq=${SEQ_MS}ms)" $?

# ------------------------------------------------------- isolation asserts --
echo "--- [2c] isolation + scrub asserts (PAR-A dev-agent / PAR-B qa-agent) ---"
A_DIR="$ENVROOT/dev-agent--PAR-A"; B_DIR="$ENVROOT/qa-agent--PAR-B"
grep -q "agent=dev-agent" "$A_DIR/home/agent-marker.txt" && ! grep -q "qa-agent" "$A_DIR/home/agent-marker.txt"; check "A-home-marker-own-only" $?
grep -q "agent=qa-agent" "$B_DIR/home/agent-marker.txt" && ! grep -q "dev-agent" "$B_DIR/home/agent-marker.txt"; check "B-home-marker-own-only" $?
grep -q "^AUTOAI_AGENT_ID=dev-agent$" "$A_DIR/home/env-print.txt"; check "A-env-print-own-id" $?
grep -q "^AUTOAI_AGENT_ID=qa-agent$" "$B_DIR/home/env-print.txt"; check "B-env-print-own-id" $?
# scrub: poisoned parent secrets must appear NOWHERE in child printouts/logs/env.sh
LEAK=0
for f in "$A_DIR/home/env-print.txt" "$B_DIR/home/env-print.txt" "$A_DIR/env.sh" "$B_DIR/env.sh" "$A_DIR/logs/cmd.log" "$B_DIR/logs/cmd.log"; do
  grep -q "dummy-not-real-1\|dummy-not-real-2\|dummy-not-real-3\|dummy-not-real-4" "$f" && LEAK=1
done
[ "$LEAK" = "0" ]; check "parent-secrets-scrubbed-from-child-env-and-logs" $?
grep -q "^GH_TOKEN=" "$A_DIR/home/env-print.txt"; [ $? -ne 0 ]; check "no-GH_TOKEN-in-child-env-print (--no-token)" $?
grep -q "GH_TOKEN=.*\(gho_\|github_pat_\|eyJ\)" "$A_DIR/env.sh" "$A_DIR/logs/cmd.log" 2>/dev/null; [ $? -ne 0 ]; check "no-token-value-in-envsh-or-log" $?
# branches / commits
[ "$(git -C "$A_DIR/worktree" branch --show-current)" = "agent/dev-agent/PAR-A" ]; check "A-on-own-branch" $?
[ "$(git -C "$B_DIR/worktree" branch --show-current)" = "agent/qa-agent/PAR-B" ]; check "B-on-own-branch" $?
# NOTE worktree model (vs spike clone model): all worktrees SHARE the source
# .git refs, so sibling branches are VISIBLE in each worktree's branch list —
# what isolation means here is: checked-out branch + HEAD + files are per-task
# (asserted above/below), and branch NAMES cannot collide by construction.
[ "$(git -C "$A_DIR/worktree" branch --show-current)" != "$(git -C "$B_DIR/worktree" branch --show-current)" ]; check "A-and-B-checked-out-on-different-branches" $?
git -C "$A_DIR/worktree" status --porcelain | grep -q .; [ $? -ne 0 ]; check "A-worktree-clean-after-commit" $?
git -C "$B_DIR/worktree" status --porcelain | grep -q .; [ $? -ne 0 ]; check "B-worktree-clean-after-commit" $?
HA="$(git -C "$A_DIR/worktree" rev-parse HEAD)"; HB="$(git -C "$B_DIR/worktree" rev-parse HEAD)"
[ "$HA" != "$HB" ]; check "distinct-commit-hashes" $?
[ "$(git -C "$A_DIR/worktree" rev-parse HEAD^)" = "$BASE_SHA" ]; check "A-commit-parent-is-base" $?
[ "$(git -C "$B_DIR/worktree" rev-parse HEAD^)" = "$BASE_SHA" ]; check "B-commit-parent-is-base" $?
[ -f "$A_DIR/worktree/work-dev-agent.txt" ] && [ ! -f "$A_DIR/worktree/work-qa-agent.txt" ]; check "A-worktree-file-own-only" $?
grep -q "MOCK_DONE agent=dev-agent" "$A_DIR/logs/cmd.log"; check "A-cmd-log-has-output" $?
[ "$(stat -c %a "$A_DIR/env.sh")" = "600" ]; check "env.sh-mode-600" $?

# ----------------------------------------- 4. exists + exit propagation ---
echo "--- [3] existing-env refusal + child exit propagation ---"
OUT="$(run_launcher run dev-agent PAR-A --no-token --source "$SRC" -- bash -c 'true' 2>&1)"; RC=$?
echo "re-run-existing exit=$RC"
[ "$RC" = "4" ]; check "existing-env-refused-exit-4" $?
run_launcher run dev-agent EXIT-T --no-token --source "$SRC" -- bash -c 'exit 7' >/dev/null 2>&1; RC=$?
[ "$RC" = "7" ]; check "child-exit-7-propagated" $?
run_launcher cleanup dev-agent EXIT-T --source "$SRC" >/dev/null 2>&1

# ------------------------------------------------- 5. mint-path refusals ----
echo "--- [4] mint refusal: unregistered + unknown agent (no network) ---"
T0="$(now_ns)"
OUT="$(run_launcher run qa-agent MINT-T --source "$SRC" -- bash -c 'true' 2>&1)"; RC=$?
echo "qa-agent(not_registered) exit=$RC : $(printf '%s' "$OUT" | tail -1)"
[ "$RC" = "2" ]; check "unregistered-agent-refused-exit-2" $?
printf '%s' "$OUT" | grep -qi "not registered"; check "unregistered-msg-says-not-registered" $?
printf '%s' "$OUT" | grep -qi "github-apps-status"; check "unregistered-msg-points-to-status-tool" $?
[ ! -e "$ENVROOT/qa-agent--MINT-T" ]; check "unregistered-created-no-env" $?
OUT="$(run_launcher run nope-agent MINT-T2 --source "$SRC" -- bash -c 'true' 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "unknown-agent-refused-exit-2" $?
T1="$(now_ns)"; echo "mint-refusals took $(ms_between "$T0" "$T1")ms (instant => no mint/network attempted)"

# ------------------------------------------- 6. guards: repo/disk/ids -----
echo "--- [5] guards: env-root-in-repo, disk gate, traversal, bad source ---"
OUT="$(env AUTOAI_AGENT_ENV_ROOT="$SRC/envs" bash "$LAUNCHER" run dev-agent INREPO-T --no-token --source "$SRC" -- bash -c 'true' 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "env-root-inside-repo-refused-exit-2" $?
printf '%s' "$OUT" | grep -q "inside the source repo"; check "env-root-in-repo-msg" $?
OUT="$(env AUTOAI_AGENT_ENV_MIN_FREE_MB=999999999 bash "$LAUNCHER" run dev-agent DISK-T --no-token --source "$SRC" -- bash -c 'true' 2>&1)"; RC=$?
echo "disk-gate exit=$RC : $(printf '%s' "$OUT" | tail -1)"
[ "$RC" = "5" ]; check "disk-gate-refused-exit-5" $?
[ ! -e "$ENVROOT/dev-agent--DISK-T" ]; check "disk-gate-created-no-env" $?
OUT="$(run_launcher run '../evil' T-T --no-token --source "$SRC" -- bash -c 'true' 2>&1)"; RC=$?
[ "$RC" = "2" ]; check "path-traversal-agent-id-refused-exit-2" $?
mkdir -p "$TESTROOT/notrepo"
OUT="$(run_launcher run dev-agent SRC-T --no-token --source "$TESTROOT/notrepo" -- bash -c 'true' 2>&1)"; RC=$?
[ "$RC" = "6" ]; check "non-git-source-refused-exit-6" $?
OUT="$(run_launcher run dev-agent BASE-T --no-token --source "$SRC" --base no-such-ref -- bash -c 'true' 2>&1)"; RC=$?
[ "$RC" = "6" ]; check "unresolvable-base-refused-exit-6" $?

# ---------------------------------------------------------------- cleanup --
echo "--- [6] cleanup: env+worktree removed, branch retained, idempotent ---"
run_launcher cleanup dev-agent PAR-A --source "$SRC" >/dev/null 2>&1; RCA=$?
run_launcher cleanup qa-agent PAR-B --source "$SRC" >/dev/null 2>&1; RCB=$?
run_launcher cleanup dev-agent SEQ-A --source "$SRC" >/dev/null 2>&1
run_launcher cleanup qa-agent SEQ-B --source "$SRC" >/dev/null 2>&1
[ "$RCA" = "0" ] && [ "$RCB" = "0" ]; check "cleanup-exits-0" $?
[ ! -e "$A_DIR" ] && [ ! -e "$B_DIR" ]; check "cleanup-removed-env-dirs" $?
[ "$(git -C "$SRC" worktree list | wc -l)" = "1" ]; check "cleanup-removed-worktrees (git worktree list back to main only)" $?
git -C "$SRC" branch --list "agent/dev-agent/PAR-A" | grep -q .; check "branch-retained-for-merge-orchestrator" $?
OUT="$(run_launcher cleanup dev-agent PAR-A --source "$SRC" 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "cleanup-missing-is-idempotent-exit-0" $?

echo "--- [6b] cleanup --all-stale (fabricated stale dir) ---"
mkdir -p "$ENVROOT/dev-agent--OLD-T/home"
OLD_EPOCH=$(( $(date +%s) - 8 * 86400 ))
touch -d "@$OLD_EPOCH" "$ENVROOT/dev-agent--OLD-T" 2>/dev/null || touch "$ENVROOT/dev-agent--OLD-T"
OUT="$(run_launcher cleanup --all-stale --dry-run --source "$SRC" 2>&1)"; RC=$?
printf '%s' "$OUT" | grep -q "OLD-T"; check "all-stale-dry-run-lists-stale-dir" $?
run_launcher cleanup --all-stale --source "$SRC" >/dev/null 2>&1; RC=$?
[ "$RC" = "0" ] && [ ! -e "$ENVROOT/dev-agent--OLD-T" ]; check "all-stale-removes-stale-dir" $?

echo "--- [7] Cycle-3 regression: no hardcoded system-temp path in launcher ---"
# The Cycle-2 launcher smoke died at mint time ('/tmp/...: Permission denied'
# on Termux/Android). The mint temp file must live under the env root.
TMP_LITERAL_COUNT="$(grep -v '^[[:space:]]*#' "$LAUNCHER" | grep -c '/tmp/' || true)"
echo "non-comment '/tmp/' literals in agent-env.sh: $TMP_LITERAL_COUNT"
[ "$TMP_LITERAL_COUNT" = "0" ]; check "no-hardcoded-system-temp-path-in-launcher" $?
grep -q 'mktemp "$ENV_ROOT/.tmp/agent-env-mint' "$LAUNCHER"; check "mint-temp-is-env-root-local-mktemp" $?

echo "=== agent-env-test DONE pass=$PASS fail=$FAIL ==="
[ "$FAIL" = "0" ]
