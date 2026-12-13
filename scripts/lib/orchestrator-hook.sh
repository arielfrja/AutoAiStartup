#!/data/data/com.termux/files/usr/bin/bash
# orchestrator-hook.sh — TASK-C7-25 ceremony close hook (sourceable, warn-only).
# TASK-C7-49: list ONCE per ceremony (see below) instead of re-listing per
# closed task (69x in one sprint_cycle log; 429 `[list]`/table lines).
#
# orchestrator_close_hook <ceremony_name> <project_root> <log_file>
#   Invoked from ceremony-run.sh phase 3 (closure), AFTER the estimation,
#   telemetry, and workload hooks. Design (T4 follow-up; spec
#   docs/product/specs/task_EPIC-1785776802709-02-T4-merge-orchestrator.md
#   defers ceremony invocation to this hook):
#   - Ceremony types: ALL (micro_sync / sprint_cycle / exec_review). The T4
#     spec restricts no ceremony type, so any ceremony that closes tasks
#     drives the orchestrator; a ceremony with no newly-closed tasks still
#     logs one global `list` (read-only observability) and never opens.
#   - Derivation: task ids CLOSED during this ceremony from TASK_STATUS_UPDATED
#     ledger events at/after ceremony_state.started_at — the exact derivation
#     pattern of lib/estimation-hook.sh.
#   - ONE list per ceremony (TASK-C7-49): a single
#     `node scripts/merge-orchestrator.js list --json --project-root <proj>`
#     (full output appended verbatim ONCE to the ceremony log — compact
#     single-line JSON, so the log stays bounded regardless of how many
#     tasks closed), parsed once into per-task rows. Each closed task is
#     then matched against those already-fetched rows — NO re-list per
#     task. Row classification decides openability (never human scraping):
#       status=no-pr                  -> ready to open (CLI reality: `no-pr`
#                                        is the classification for "ahead > 0,
#                                        board CLOSED, no PR yet")
#       status=ready with pr=null     -> ready to open (defensive mirror of
#                                        the task wording)
#       status=blocked                -> NO open, and STOP: no further opens
#                                        this ceremony (stop-on-first-blocked,
#                                        mirroring the orchestrator's own
#                                        sequential semantics — a blocked-first
#                                        closed task blocks later opens)
#       anything else (ready WITH a PR, merged, stale, no row)
#                                     -> NO open from this hook (continue).
#     Opening runs in APPLY mode internally, unattended as the devops bot:
#       AUTOAI_ORCH_APPLY=1 node scripts/merge-orchestrator.js open --apply --task <id>
#     (this pushes + creates the PR; its verbatim outcome is logged per
#     task. A non-zero open exit also stops further opens this ceremony.)
#     Approval and merge stay OUTSIDE the ceremony — tech-lead bot approves
#     async, `merge` mode is invoked by SM at the next ceremony close or
#     manually. This hook NEVER merges.
#   - Record-close scoping audit (TASK-C7-49, same hook family): the sibling
#     estimation-hook.sh derives its closed set ONCE (one python pass over
#     the ledger since ceremony_state.started_at, de-duplicated) and then
#     calls `record-close <id>` per id — that per-id call is the API itself
#     (it stamps that one task), NOT a re-derivation. No list-once waste
#     there; only this orchestrator hook re-listed per task, so only this
#     hook changed.
#   - `--project-root <proj>` is appended last so the loop is correct when
#     ceremony-run.sh is launched from a cwd other than the project root
#     (the orchestrator resolves board/SSOT/branches from that root).
#   - Budget guard (gates OPEN only; list always runs): open is allowed only
#     when the ceremony run marker (.agile_system/ceremony_run_marker.json,
#     written by ceremony-run.sh TASK-C7-21) proves time remains:
#       deadline_at - now >= reserve_s   (marker fields; fallbacks:
#       tail_reserve_s marker field, then the in-memory CEREMONY_RESERVE_S /
#       RUN_DEADLINE_EPOCH of the sourcing ceremony-run.sh shell).
#     Absent marker / unparseable deadline -> list-only this ceremony.
#     OPENCODE_DRY_RUN=1 -> list-only (a dry-run ceremony never mutates).
#   - Warn-only contract (mirrors estimation/telemetry hooks, hardened per
#     TASK-C7-25): orchestrator script missing, node missing, list/open
#     non-zero exit (gh errors, token-mint failure inside the orchestrator),
#     or any other failure -> WARN line(s) appended to the ceremony log and
#     return 0. The ceremony NEVER fails because of this hook and always
#     still closes. No secrets are printed by this hook; the orchestrator
#     mints/uses its devops token in-process and never prints it either.

orchestrator_close_hook() {
  local cerem="$1" proj="$2" logf="$3"
  local orch="$proj/scripts/merge-orchestrator.js"
  if [ ! -f "$orch" ]; then
    echo "[orchestrator] WARN merge-orchestrator.js not found at $orch (warn-only, ceremony continues)" >>"$logf"
    return 0
  fi
  if ! command -v node >/dev/null 2>&1; then
    echo "[orchestrator] WARN node not found — merge-orchestrator hook skipped (warn-only, ceremony continues)" >>"$logf"
    return 0
  fi

  # ---- budget guard: decides open-allowed once (list always runs) ----
  local allow_open=0 guard_reason=""
  local marker="$proj/.agile_system/ceremony_run_marker.json"
  local deadline="" reserve=""
  if [ -f "$marker" ]; then
    deadline="$(sed -n 's/.*"deadline_at"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$marker" 2>/dev/null | head -n 1)"
    reserve="$(sed -n 's/.*"reserve_s"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$marker" 2>/dev/null | head -n 1)"
    if [ -z "$reserve" ]; then
      reserve="$(sed -n 's/.*"tail_reserve_s"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$marker" 2>/dev/null | head -n 1)"
    fi
  fi
  # In-memory fallbacks from the sourcing ceremony-run.sh shell.
  if [ -z "$deadline" ] && [ -n "${RUN_DEADLINE_EPOCH:-}" ]; then deadline="$RUN_DEADLINE_EPOCH"; fi
  if [ -z "$reserve" ] && [ -n "${CEREMONY_RESERVE_S:-}" ]; then reserve="$CEREMONY_RESERVE_S"; fi
  case "$deadline" in ''|*[!0-9]*) deadline="" ;; esac
  case "$reserve" in ''|*[!0-9]*) reserve="" ;; esac
  if [ "${OPENCODE_DRY_RUN:-0}" = "1" ]; then
    guard_reason="OPENCODE_DRY_RUN=1 — open skipped (dry-run never mutates), list-only"
  elif [ ! -f "$marker" ] && [ -z "$deadline" ]; then
    guard_reason="ceremony_run_marker absent — list-only (open requires a provable deadline/reserve)"
  elif [ -z "$deadline" ]; then
    guard_reason="marker deadline_at absent — list-only"
  else
    local _now _remaining
    _now="$(date +%s 2>/dev/null || echo 0)"
    case "$_now" in ''|*[!0-9-]*) _now=0 ;; esac
    _remaining=$((deadline - _now))
    if [ -z "$reserve" ]; then reserve=0; fi
    if [ "$_remaining" -ge "$reserve" ]; then
      allow_open=1
      guard_reason="budget guard ok: remaining=${_remaining}s >= reserve=${reserve}s"
    else
      guard_reason="budget guard: remaining=${_remaining}s < reserve=${reserve}s — open skipped, list-only this ceremony"
    fi
  fi

  # ---- derive tasks CLOSED during this ceremony (estimation-hook pattern) ----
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

  echo "[orchestrator] ceremony-close hook: ceremony=$cerem closed=${ids:-<none>} open_allowed=$allow_open ($guard_reason)" >>"$logf"

  # ---- ONE list per ceremony (TASK-C7-49): always runs, logged once ----
  # (Even with no closed tasks / budget-low / dry-run: read-only observability,
  # never opens.) No `--task` filter and no per-task re-list: the full
  # machine-readable row set is fetched here and matched in memory below.
  local _list_out="" _lrc=0
  _list_out="$(node "$orch" list --json --project-root "$proj" 2>&1)" || _lrc=$?
  [ -n "$_list_out" ] && printf '%s\n' "$_list_out" >>"$logf"
  if [ "$_lrc" != "0" ]; then
    echo "[orchestrator] WARN list failed (rc=$_lrc; warn-only, ceremony continues)" >>"$logf"
    return 0
  fi

  # Parse the one JSON output once into TSV rows: taskId <TAB> status
  # <TAB> pr_present(0/1) <TAB> branch. Accepts {branches:[...]} (current
  # CLI) or a bare array; any other shape is unparseable -> warn-only stop.
  local _rows="" _prc=0
  _rows="$(ORCH_LIST_JSON="$_list_out" python3 - <<'PYEOF' 2>/dev/null
import json, os, sys
raw = os.environ.get("ORCH_LIST_JSON", "")
data = None
try:
    data = json.loads(raw)
except Exception:
    for line in raw.splitlines():
        line = line.strip()
        if line.startswith("{") or line.startswith("["):
            try:
                data = json.loads(line)
                break
            except Exception:
                continue
if data is None:
    sys.exit(1)
rows = data.get("branches") if isinstance(data, dict) else data
if not isinstance(rows, list):
    sys.exit(1)
for r in rows:
    if not isinstance(r, dict):
        continue
    tid = str(r.get("taskId") or "")
    if not tid:
        continue
    pr = r.get("pr")
    print("%s\t%s\t%d\t%s" % (tid, str(r.get("status") or ""), 1 if pr else 0, str(r.get("branch") or "")))
PYEOF
)" || _prc=$?
  if [ "$_prc" != "0" ]; then
    echo "[orchestrator] WARN list --json output unparseable (rc=$_prc; warn-only, ceremony continues)" >>"$logf"
    return 0
  fi

  # ---- no closed tasks: the one global list already ran; never open ----
  if [ -z "${ids// }" ]; then
    return 0
  fi

  # ---- per closed task: match fetched row -> maybe open (apply) ----
  # NO list invocation in this loop (TASK-C7-49). Stop-on-first-blocked:
  # a blocked row (or a failed open) stops all further opens this ceremony.
  local id
  for id in $ids; do
    local _status="" _has_pr="" _branch="" _found=0 _t _s _p _b
    while IFS=$'\t' read -r _t _s _p _b; do
      if [ "$_t" = "$id" ]; then
        _found=1; _status="$_s"; _has_pr="$_p"; _branch="$_b"; break
      fi
    done <<< "$_rows"
    if [ "$_found" != "1" ]; then
      echo "[orchestrator] $id: no retained-branch row in list output — no open" >>"$logf"
      continue
    fi

    local _openable=0
    if [ "$_status" = "no-pr" ]; then _openable=1; fi
    if [ "$_status" = "ready" ] && [ "$_has_pr" = "0" ]; then _openable=1; fi
    if [ "$_openable" != "1" ]; then
      echo "[orchestrator] $id status=${_status:-<unparsed>} pr_present=${_has_pr:-} branch=${_branch:-} — no open (open runs only for no-pr / ready-without-PR branches)" >>"$logf"
      if [ "$_status" = "blocked" ]; then
        echo "[orchestrator] $id blocked — STOP: no further opens this ceremony (stop-on-first-blocked)" >>"$logf"
        break
      fi
      continue
    fi
    if [ "$allow_open" != "1" ]; then
      echo "[orchestrator] $id status=$_status pr_present=$_has_pr ready to open but skipped: $guard_reason" >>"$logf"
      continue
    fi

    echo "[orchestrator] $id status=$_status pr_present=$_has_pr branch=${_branch:-} — opening" >>"$logf"
    local _open_out="" _orc=0
    _open_out="$(AUTOAI_ORCH_APPLY=1 node "$orch" open --apply --task "$id" --project-root "$proj" 2>&1)" || _orc=$?
    [ -n "$_open_out" ] && printf '%s\n' "$_open_out" >>"$logf"
    if [ "$_orc" != "0" ]; then
      echo "[orchestrator] WARN open failed for $id (rc=$_orc; warn-only, ceremony continues)" >>"$logf"
      break
    fi
  done
  return 0
}
