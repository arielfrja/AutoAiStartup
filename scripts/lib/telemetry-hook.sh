#!/data/data/com.termux/files/usr/bin/bash
# telemetry-hook.sh — TASK-C7-18 ceremony close hook (sourceable, warn-only).
#
# telemetry_close_hook <ceremony_name> <project_root> <log_file>
#   - Runs `node scripts/telemetry-derive.js --project-root <root>` appending
#     stdout+stderr to the ceremony session log. The derive script prints one
#     `[telemetry] derived ...` summary line, so every ceremony log (incl.
#     exec_review) gains the summary line required by TASK-C7-18.
#   - Warn-only contract (mirrors lib/estimation-hook.sh): missing script or
#     node -> silent return 0; derive failure -> WARN line appended to the
#     log and return 0. The ceremony NEVER fails because of telemetry.
# Spec: docs/agentops/weekly_eval_2026-12-12.md R2; quota thresholds in
# .agile_system/schedule.json (AgentOps forecasts, SM executes pauses).

telemetry_close_hook() {
  local cerem="$1" proj="$2" logf="$3"
  local derive="$proj/scripts/telemetry-derive.js"
  [ -f "$derive" ] || return 0
  command -v node >/dev/null 2>&1 || return 0
  if ! node "$derive" --project-root "$proj" >>"$logf" 2>&1; then
    echo "[telemetry] WARN derivation failed (warn-only, ceremony continues)" >>"$logf"
  fi
  return 0
}
