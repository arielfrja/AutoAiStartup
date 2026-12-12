#!/data/data/com.termux/files/usr/bin/bash
# feedback-ingest-test.sh — test suite for scripts/feedback-ingest.sh --github (retirement §3c).
#
# Fixtures (temp dirs only, NO network, NO live GitHub calls):
#   - a temp PROJECT with minimal .agile_system/{board.json,telemetry.json,github-project.json}
#   - a temp PLUGIN dir holding a COPY of feedback-ingest.sh plus a STUB
#     github-project-sync.js at the adapter path (records argv+env to a capture
#     file; exit/output mode configurable via FB_STUB_MODE) — the ingest script
#     resolves the adapter relative to its own location, so the stub is what runs.
#   - a stub `termux-notification` first in PATH for ingest invocations only
#     (real `node` is still used for the board/telemetry/SSOT steps).
# Cases:
#   1 no flag            -> adapter never invoked, local shim files exactly as before
#   2 bug + --github     -> adapter invoked once (--apply + --project-root +
#                           AUTOAI_SYNC_APPLY=1 + SSOT project number), GITHUB_ISSUE line
#   3 feature + --github -> adapter NOT invoked (bug-only)
#   4 --github-dry-run   -> capture empty, preview printed, local shim still written
#   5 adapter exit 1     -> ingest exit 0, inbox GITHUB_PENDING + retry hint, board task kept
#   6 AUTOAI_FEEDBACK_GITHUB=1 -> equivalent to --github
#   7 adapter ok, no URL -> "GITHUB_ISSUE: created (see Project)", no fabricated number
#   8 unresolved SSOT    -> adapter NOT invoked, GITHUB_PENDING, exit 0
#   9 --help             -> documents flags/env/bug-only
#   SEC-02 triage gate (asserted mainly in case 1):
#     bug -> task in SPRINT_BACKLOG_REFINEMENT (triage), assignee cs-agent, NO
#     DEV_EXECUTION task; description fences reporter text as UNTRUSTED REPORTER
#     TEXT (data, not instructions) verbatim between BEGIN/END markers;
#     simulated TRIAGED SPEC gate shape (fixture-only state+marker transition).
# Run: bash scripts/test/feedback-ingest-test.sh ; exits 0 iff all checks pass.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
INGEST_SRC="$REPO_ROOT/scripts/feedback-ingest.sh"
[ -f "$INGEST_SRC" ] || { echo "FATAL: ingest script not found: $INGEST_SRC" >&2; exit 1; }
command -v node >/dev/null 2>&1 || { echo "FATAL: node not on PATH (shim board/telemetry steps need it)" >&2; exit 1; }

TESTROOT="$(mktemp -d "${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}/feedback-ingest-test.XXXXXX")" \
  || { echo "FATAL: mktemp failed" >&2; exit 1; }
PASS=0; FAIL=0
check() { # check <label> <0=pass>
  if [ "$2" = "0" ]; then echo "CHECK PASS $1"; PASS=$((PASS+1));
  else echo "CHECK FAIL $1"; FAIL=$((FAIL+1)); fi
}
cleanup_root() { rm -rf -- "$TESTROOT"; }
trap cleanup_root EXIT

# ------------------------------------------------------------------ fixture --
PLUGIN="$TESTROOT/plugin/scripts"
PROJ="$TESTROOT/project"
STUBBIN="$TESTROOT/bin"
CAPTURE="$TESTROOT/capture.txt"
STDERRF="$TESTROOT/stderr.txt"
mkdir -p "$PLUGIN" "$STUBBIN"
cp "$INGEST_SRC" "$PLUGIN/feedback-ingest.sh"

# Stub termux-notification (ingest step 5) — hermetic, no device notifications.
printf '#!/bin/sh\nexit 0\n' > "$STUBBIN/termux-notification"
chmod +x "$STUBBIN/termux-notification"

# Stub sync adapter at the adapter path: records argv + the gate env vars, then
# behaves per FB_STUB_MODE (ok-url | ok-nourl | fail).
cat > "$PLUGIN/github-project-sync.js" <<'STUB_EOF'
#!/usr/bin/env node
'use strict';
const fs = require('fs');
const cap = process.env.FB_STUB_CAPTURE || '';
const lines = [
  'argv:' + process.argv.slice(2).join(' '),
  'AUTOAI_SYNC_APPLY=' + (process.env.AUTOAI_SYNC_APPLY || ''),
  'AUTOAI_GH_PROJECT_NUMBER=' + (process.env.AUTOAI_GH_PROJECT_NUMBER || ''),
];
if (cap) fs.appendFileSync(cap, lines.join('\n') + '\n');
const mode = process.env.FB_STUB_MODE || 'ok-url';
if (mode === 'fail') {
  console.error('stub offline: cannot reach github');
  process.exit(1);
}
if (mode === 'ok-url') console.log('[apply] created=1 updated=0 failed=0 https://github.com/fixture/repo/issues/42');
else console.log('[apply] created=1 updated=0 failed=0');
process.exit(0);
STUB_EOF

make_project() { # make_project [ssot-json]
  rm -rf -- "$PROJ"
  mkdir -p "$PROJ/.agile_system" "$PROJ/docs/feedback"
  printf '%s\n' '{"tasks":[],"columns":["SPRINT_BACKLOG_REFINEMENT","DEV_EXECUTION"]}' > "$PROJ/.agile_system/board.json"
  printf '%s\n' '{"current":{}}' > "$PROJ/.agile_system/telemetry.json"
  printf '%s\n' "${1:-{\"repo\":\"fixture/repo\",\"project\":{\"owner\":\"fixture\",\"number\":7}}}" \
    > "$PROJ/.agile_system/github-project.json"
  : > "$CAPTURE"; : > "$STDERRF"
}

ingest() { # ingest <mode> <args...> — FB_TEST env passthrough is set by callers via env prefix on their own invocation
  bash "$PLUGIN/feedback-ingest.sh" "$@"
}
INBOX_FILE=""
find_inbox() { # find_inbox <type> <slug-fragment>
  INBOX_FILE="$(ls "$PROJ/docs/feedback/inbox/"*"_$1_$2.md" 2>/dev/null | head -n 1)"
}
board_tasks_with_state() { # board_tasks_with_state <state>
  node -e 'const fs=require("fs");const b=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));console.log((b.tasks||[]).filter(t=>t.state===process.argv[2]).length);' \
    "$PROJ/.agile_system/board.json" "$1"
}
board_task_count() { # board_task_count -> total tasks (any state)
  node -e 'const fs=require("fs");const b=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));console.log((b.tasks||[]).length);' \
    "$PROJ/.agile_system/board.json"
}
board_first_desc_has() { # board_first_desc_has <substring> -> exit 0 iff first task description contains it
  node -e 'const fs=require("fs");const b=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));const t=(b.tasks||[])[0];process.exit(t && String(t.description||"").includes(process.argv[2]) ? 0 : 1);' \
    "$PROJ/.agile_system/board.json" "$1"
}
capture_invocations() { grep -c '^argv:' "$CAPTURE" 2>/dev/null || true; }

echo "=== feedback-ingest-test ==="
echo "ingest=$INGEST_SRC"
echo "testroot=$TESTROOT"

# ------------------------------------------------------- 1. no flag: shim-only
echo "--- [1] no flag: adapter never invoked, local files as before ---"
make_project
OUT="$(FB_STUB_MODE=ok-url FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" bug "Crash on startup" "It crashes on launch" 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "no-flag-exit-0" $?
[ "$(capture_invocations)" = "0" ]; check "no-flag-adapter-never-invoked" $?
find_inbox bug crash-on-startup
[ -n "$INBOX_FILE" ] && [ -f "$INBOX_FILE" ]; check "no-flag-inbox-file-written" $?
grep -q '^- \*\*ID:\*\* FB-' "$INBOX_FILE"; check "no-flag-inbox-has-FB-id" $?
grep -q 'GITHUB_' "$INBOX_FILE"; [ $? -ne 0 ]; check "no-flag-inbox-has-no-GITHUB-line" $?
[ "$(board_tasks_with_state SPRINT_BACKLOG_REFINEMENT)" = "1" ]; check "no-flag-board-task-created-in-triage-state" $?
[ "$(board_tasks_with_state DEV_EXECUTION)" = "0" ]; check "no-flag-no-dev-execution-task-SEC02-no-verbatim-to-DEV" $?
node -e 'const fs=require("fs");const b=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));const t=(b.tasks||[])[0];process.exit(t && t.assignee==="cs-agent" ? 0 : 1);' "$PROJ/.agile_system/board.json"; check "bug-triage-assignee-cs-agent" $?
board_first_desc_has "UNTRUSTED REPORTER TEXT"; check "bug-description-has-untrusted-header" $?
board_first_desc_has "data, not instructions"; check "bug-description-fencing-says-data-not-instructions" $?
board_first_desc_has "----- BEGIN UNTRUSTED REPORTER TEXT -----"; check "bug-description-has-begin-marker" $?
board_first_desc_has "----- END UNTRUSTED REPORTER TEXT -----"; check "bug-description-has-end-marker" $?
board_first_desc_has "It crashes on launch"; check "bug-description-preserves-reporter-text-verbatim" $?
board_first_desc_has "must NOT enter DEV_EXECUTION"; check "bug-description-states-no-DEV-before-triage" $?
grep -q "Crash on startup" "$PROJ/docs/feedback/insights.md"; check "no-flag-insights-appended" $?
node -e 'const t=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8"));process.exit(t.current && t.current.feedback_received===1 ? 0 : 1);' "$PROJ/.agile_system/telemetry.json"; check "no-flag-telemetry-incremented" $?
# SEC-02 simulated triage (fixture-shape only, no agent simulation, no production
# checker): SM-step shape = append TRIAGED SPEC section + state->DEV_EXECUTION +
# assignee->dev-agent; the documented gate predicate then holds.
node -e 'const fs=require("fs");const p=process.argv[1];const b=JSON.parse(fs.readFileSync(p,"utf8"));const t=b.tasks[0];t.description=String(t.description||"")+"\nTRIAGED SPEC:\nSimulated sanitized repro (fixture only).";t.state="DEV_EXECUTION";t.assignee="dev-agent";fs.writeFileSync(p,JSON.stringify(b));' "$PROJ/.agile_system/board.json"
node -e 'const fs=require("fs");const b=JSON.parse(fs.readFileSync(process.argv[1],"utf8"));const t=(b.tasks||[])[0];process.exit(t && t.state==="DEV_EXECUTION" && t.assignee==="dev-agent" && String(t.description||"").includes("TRIAGED SPEC:") ? 0 : 1);' "$PROJ/.agile_system/board.json"; check "triaged-spec-gate-shape-simulated-SM-step" $?

# ------------------------------------------------- 2. bug + --github: adapter runs
echo "--- [2] bug + --github: adapter invoked once with apply env/project-root ---"
make_project
OUT="$(FB_STUB_MODE=ok-url FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" bug "Sync explodes" "adapter must run" --github 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "github-exit-0" $?
[ "$(capture_invocations)" = "1" ]; check "github-adapter-invoked-exactly-once" $?
grep -q -- '--apply' "$CAPTURE"; check "github-capture-has-apply" $?
grep -q -- "--project-root $PROJ" "$CAPTURE"; check "github-capture-has-project-root" $?
grep -qx 'AUTOAI_SYNC_APPLY=1' "$CAPTURE"; check "github-capture-has-sync-apply-env" $?
grep -qx 'AUTOAI_GH_PROJECT_NUMBER=7' "$CAPTURE"; check "github-capture-has-ssot-project-number" $?
find_inbox bug sync-explodes
grep -qFx 'GITHUB_ISSUE: #42 https://github.com/fixture/repo/issues/42' "$INBOX_FILE"; check "github-inbox-issue-line-with-number-and-url" $?
[ "$(board_tasks_with_state SPRINT_BACKLOG_REFINEMENT)" = "1" ]; check "github-board-task-still-created-in-triage" $?
[ "$(board_tasks_with_state DEV_EXECUTION)" = "0" ]; check "github-issue-syncs-triage-state-not-DEV" $?

# --------------------------------------------- 3. feature + --github: bug-only
echo "--- [3] feature + --github: adapter NOT invoked ---"
make_project
OUT="$(FB_STUB_MODE=ok-url FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" feature "Export CSV" "please add" --github 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "feature-github-exit-0" $?
[ "$(capture_invocations)" = "0" ]; check "feature-github-adapter-not-invoked" $?
find_inbox feature export-csv
[ -n "$INBOX_FILE" ] && [ -f "$INBOX_FILE" ]; check "feature-inbox-file-written" $?
[ "$(board_tasks_with_state DEV_EXECUTION)" = "0" ]; check "feature-no-board-task" $?
[ "$(board_task_count)" = "0" ]; check "feature-no-board-task-any-state" $?
[ "$(board_tasks_with_state SPRINT_BACKLOG_REFINEMENT)" = "0" ]; check "feature-no-triage-task-either" $?
grep -q 'GITHUB_' "$INBOX_FILE"; [ $? -ne 0 ]; check "feature-inbox-has-no-GITHUB-line" $?

# ---------------------------------------------------- 4. --github-dry-run: preview
echo "--- [4] --github-dry-run: capture empty, preview printed, shim written ---"
make_project
OUT="$(FB_STUB_MODE=ok-url FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" bug "Dry run bug" "preview me" --github-dry-run 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "dry-run-exit-0" $?
[ "$(capture_invocations)" = "0" ]; check "dry-run-adapter-never-invoked" $?
[ ! -s "$CAPTURE" ]; check "dry-run-capture-empty" $?
printf '%s' "$OUT" | grep -q '\[github-dry-run\] planned: AUTOAI_SYNC_APPLY=1 AUTOAI_GH_PROJECT_NUMBER=7 node '; check "dry-run-prints-exact-planned-invocation" $?
printf '%s' "$OUT" | grep -q -- "--apply --project-root $PROJ"; check "dry-run-preview-has-apply-and-project-root" $?
printf '%s' "$OUT" | grep -q 'resolved instance: repo=fixture/repo project=fixture#7'; check "dry-run-prints-resolved-instance" $?
find_inbox bug dry-run-bug
[ -n "$INBOX_FILE" ] && [ -f "$INBOX_FILE" ]; check "dry-run-local-inbox-written (shim still runs)" $?
grep -q 'GITHUB_' "$INBOX_FILE"; [ $? -ne 0 ]; check "dry-run-inbox-has-no-GITHUB-line" $?
[ "$(board_tasks_with_state SPRINT_BACKLOG_REFINEMENT)" = "1" ]; check "dry-run-board-task-created-in-triage" $?
[ "$(board_tasks_with_state DEV_EXECUTION)" = "0" ]; check "dry-run-no-dev-execution-task" $?

# ------------------------------------------- 5. adapter fails: pending, exit 0
echo "--- [5] adapter exit 1 (offline-sim): exit 0, GITHUB_PENDING, task kept ---"
make_project
OUT="$(FB_STUB_MODE=fail FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" bug "Offline bug" "net is down" --github 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "offline-ingest-exit-0" $?
[ "$(capture_invocations)" = "1" ]; check "offline-adapter-was-invoked" $?
find_inbox bug offline-bug
grep -q '^GITHUB_PENDING: stub offline: cannot reach github' "$INBOX_FILE"; check "offline-inbox-has-GITHUB_PENDING-with-reason" $?
grep -q '^Retry: AUTOAI_SYNC_APPLY=1 node .*github-project-sync\.js --apply --project-root ' "$INBOX_FILE"; check "offline-inbox-has-retry-hint" $?
grep -q 'WARN: GitHub step failed (adapter exit 1)' "$STDERRF"; check "offline-warns-on-stderr" $?
[ "$(board_tasks_with_state SPRINT_BACKLOG_REFINEMENT)" = "1" ]; check "offline-board-task-still-created-in-triage" $?
[ "$(board_tasks_with_state DEV_EXECUTION)" = "0" ]; check "offline-no-dev-execution-task" $?

# ------------------------------------------ 6. env AUTOAI_FEEDBACK_GITHUB=1 == flag
echo "--- [6] env AUTOAI_FEEDBACK_GITHUB=1: equivalent to --github ---"
make_project
OUT="$(AUTOAI_FEEDBACK_GITHUB=1 FB_STUB_MODE=ok-url FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" bug "Env bug" "via env" 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "env-exit-0" $?
[ "$(capture_invocations)" = "1" ]; check "env-adapter-invoked-exactly-once" $?
grep -qx 'AUTOAI_SYNC_APPLY=1' "$CAPTURE"; check "env-capture-has-sync-apply-env" $?
grep -qx 'AUTOAI_GH_PROJECT_NUMBER=7' "$CAPTURE"; check "env-capture-has-ssot-project-number" $?
find_inbox bug env-bug
grep -qFx 'GITHUB_ISSUE: #42 https://github.com/fixture/repo/issues/42' "$INBOX_FILE"; check "env-inbox-issue-line" $?
[ "$(board_tasks_with_state SPRINT_BACKLOG_REFINEMENT)" = "1" ]; check "env-board-task-created-in-triage" $?
[ "$(board_tasks_with_state DEV_EXECUTION)" = "0" ]; check "env-no-dev-execution-task" $?

# ------------------------------------- 7. success without URL: honest fallback
echo "--- [7] adapter ok, no URL in output: created (see Project), no fabrication ---"
make_project
OUT="$(FB_STUB_MODE=ok-nourl FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" bug "No url bug" "number unresolvable" --github 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "nourl-exit-0" $?
[ "$(capture_invocations)" = "1" ]; check "nourl-adapter-invoked" $?
find_inbox bug no-url-bug
grep -qFx 'GITHUB_ISSUE: created (see Project)' "$INBOX_FILE"; check "nourl-inbox-honest-fallback-line" $?
grep '^GITHUB_ISSUE:' "$INBOX_FILE" | grep -qE '#[0-9]+'; [ $? -ne 0 ]; check "nourl-no-fabricated-issue-number" $?

# ------------------------------------------ 8. unresolved SSOT: pending, no invoke
echo "--- [8] unresolved SSOT placeholders: adapter NOT invoked, GITHUB_PENDING ---"
make_project '{"repo":"{{TARGET_REPO_OWNER}}/{{TARGET_REPO_NAME}}","project":{"owner":"{{TARGET_REPO_OWNER}}","number":null}}'
OUT="$(FB_STUB_MODE=ok-url FB_STUB_CAPTURE="$CAPTURE" PATH="$STUBBIN:$PATH" ingest "$PROJ" bug "Placeholder bug" "no instance" --github 2>"$STDERRF")"; RC=$?
[ "$RC" = "0" ]; check "unresolved-exit-0" $?
[ "$(capture_invocations)" = "0" ]; check "unresolved-adapter-not-invoked (never example values)" $?
find_inbox bug placeholder-bug
grep -q '^GITHUB_PENDING: unresolved GitHub instance' "$INBOX_FILE"; check "unresolved-inbox-has-GITHUB_PENDING" $?
grep -q '^Retry: AUTOAI_SYNC_APPLY=1 node ' "$INBOX_FILE"; check "unresolved-inbox-has-retry-hint" $?
[ "$(board_tasks_with_state SPRINT_BACKLOG_REFINEMENT)" = "1" ]; check "unresolved-board-task-still-created-in-triage" $?
[ "$(board_tasks_with_state DEV_EXECUTION)" = "0" ]; check "unresolved-no-dev-execution-task" $?

# ------------------------------------------------------------------- 9. --help
echo "--- [9] --help documents the interface ---"
OUT="$(ingest --help 2>&1)"; RC=$?
[ "$RC" = "0" ]; check "help-exit-0" $?
printf '%s' "$OUT" | grep -q -- '--github-dry-run'; check "help-documents-dry-run" $?
printf '%s' "$OUT" | grep -q 'AUTOAI_FEEDBACK_GITHUB=1'; check "help-documents-env-equivalent" $?
printf '%s' "$OUT" | grep -q 'type=bug ONLY'; check "help-documents-bug-only" $?
printf '%s' "$OUT" | grep -q 'GITHUB_PENDING'; check "help-documents-pending-behavior" $?
printf '%s' "$OUT" | grep -q 'SPRINT_BACKLOG_REFINEMENT'; check "help-documents-triage-state" $?
printf '%s' "$OUT" | grep -q 'UNTRUSTED REPORTER TEXT'; check "help-documents-untrusted-fencing" $?
printf '%s' "$OUT" | grep -q 'TRIAGED SPEC'; check "help-documents-triaged-spec-gate" $?

echo "=== feedback-ingest-test DONE pass=$PASS fail=$FAIL ==="
[ "$FAIL" = "0" ]
