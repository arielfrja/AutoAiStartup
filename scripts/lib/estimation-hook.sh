#!/data/data/com.termux/files/usr/bin/bash
# estimation-hook.sh — T1 PR-3 ceremony close hook (sourceable, warn-only).
#
# estimation_close_hook <ceremony_name> <project_root> <log_file>
#   - Derives task ids closed during this ceremony from TASK_STATUS_UPDATED
#     ledger events at/after ceremony_state.started_at.
#   - Runs `node scripts/estimation-calibrate.js record-close <id>` per id.
#   - exec_review additionally runs `recompute` and regenerates
#     docs/qa/estimation_report.md via `report`.
#   - Warn-only contract: missing script/node/state, stub failures, or any
#     hook error append a WARN line to the ceremony log and return 0 —
#     the ceremony NEVER fails because of estimation recording.
# Spec: specs.md §6.2/§9.4 (PR-2), plan PR-3.

estimation_close_hook() {
  local cerem="$1" proj="$2" logf="$3"
  local calib="$proj/scripts/estimation-calibrate.js"
  [ -f "$calib" ] || return 0
  command -v node >/dev/null 2>&1 || return 0
  local state="$proj/.agile_system/ceremony_state.json"
  local ids=""
  ids=$(python3 - "$proj" "$state" <<'PYEOF' 2>/dev/null || true
import json, os, sys, datetime
proj, state_path = sys.argv[1], sys.argv[2]
start = None
try:
    s = json.load(open(state_path))
    raw = s.get("started_at") or ""
    try:
        start = datetime.datetime.strptime(raw, "%Y-%m-%d_%H%M").replace(tzinfo=datetime.timezone.utc)
    except Exception:
        try:
            start = datetime.datetime.fromisoformat(raw.replace("Z", "+00:00"))
        except Exception:
            start = None
except Exception:
    start = None
evdir = os.path.join(proj, ".agile_system", "events")
found = []
try:
    names = sorted(os.listdir(evdir))
except Exception:
    names = []
for name in names:
    if not name.endswith(".json"):
        continue
    try:
        e = json.load(open(os.path.join(evdir, name)))
    except Exception:
        continue
    p = e.get("payload") or {}
    if e.get("eventType") != "TASK_STATUS_UPDATED" or p.get("to") != "CLOSED" or not p.get("taskId"):
        continue
    try:
        ts = datetime.datetime.fromisoformat(str(e.get("timestamp", "")).replace("Z", "+00:00"))
    except Exception:
        continue
    if start is not None and ts < start:
        continue
    if p["taskId"] not in found:
        found.append(p["taskId"])
print(" ".join(found))
PYEOF
)
  local id
  for id in $ids; do
    if ! node "$calib" record-close "$id" --project-root "$proj" >>"$logf" 2>&1; then
      echo "[estimation] WARN record-close failed for $id (warn-only, ceremony continues)" >>"$logf"
    fi
  done
  if [ "$cerem" = "exec_review" ]; then
    node "$calib" recompute --project-root "$proj" >>"$logf" 2>&1 \
      || echo "[estimation] WARN recompute failed (warn-only)" >>"$logf"
    mkdir -p "$proj/docs/qa" 2>/dev/null || true
    node "$calib" report --project-root "$proj" > "$proj/docs/qa/estimation_report.md" 2>>"$logf" \
      || echo "[estimation] WARN report failed (warn-only)" >>"$logf"
  fi
  return 0
}
