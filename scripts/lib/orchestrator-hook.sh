#!/data/data/com.termux/files/usr/bin/bash
# orchestrator-hook.sh — TASK-C7-25 ceremony close hook (sourceable, warn-only).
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
#   - Per closed task: `node scripts/merge-orchestrator.js list --task <id>`
#     (output always appended verbatim to the ceremony log). The retained
#     branch line for that task is then parsed:
#       status=no-pr                  -> ready to open (CLI reality: `no-pr`
#                                        is the classification for "ahead > 0,
#                                        board CLOSED, no PR yet")
#       status=ready with pr=(none)  -> ready to open (defensive mirror of
#                                        the task wording)
#       anything else (ready WITH a PR, blocked, merged, stale, no line)
#                                     -> NO open from this hook.
#     Opening runs in APPLY mode internally, unattended as the devops bot:
#       AUTOAI_ORCH_APPLY=1 node scripts/merge-orchestrator.js open --apply --task <id>
#     (this pushes + creates the PR; the orchestrator's own stop-on-first-
#     blocked semantics apply per invocation, and its verbatim outcome is
#     logged per task). Approval and merge stay OUTSIDE the ceremony —
#     tech-lead bot approves async, `merge` mode is invoked by SM at the
#     next ceremony close or manually. This hook NEVER merges.
#     `--project-root <proj>` is appended last so the loop is correct when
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

  # ---- no closed tasks: one global read-only list, never open ----
  if [ -z "${ids// }" ]; then
    local _out _rc=0
    _out="$(node "$orch" list --project-root "$proj" 2>&1)" || _rc=$?
    [ -n "$_out" ] && printf '%s\n' "$_out" >>"$logf"
    if [ "$_rc" != "0" ]; then
      echo "[orchestrator] WARN list failed (rc=$_rc; warn-only, ceremony continues)" >>"$logf"
    fi
    return 0
  fi

  # ---- per closed task: list -> parse -> maybe open (apply) ----
  local id
  for id in $ids; do
    local _list_out="" _lrc=0
    _list_out="$(node "$orch" list --task "$id" --project-root "$proj" 2>&1)" || _lrc=$?
    [ -n "$_list_out" ] && printf '%s\n' "$_list_out" >>"$logf"
    if [ "$_lrc" != "0" ]; then
      echo "[orchestrator] WARN list failed for $id (rc=$_lrc; warn-only, ceremony continues)" >>"$logf"
      continue
    fi

    # Retained-branch line for this task ("... task=<id> ... status=<...>").
    local _line="" _l
    while IFS= read -r _l; do
      case "$_l" in *"task=$id"*) _line="$_l"; break ;; esac
    done <<< "$_list_out"
    if [ -z "$_line" ]; then
      echo "[orchestrator] $id: no retained-branch line in list output — no open" >>"$logf"
      continue
    fi

    local _status="" _has_pr=1
    case "$_line" in
      *"status=no-pr"*) _status="no-pr" ;;
      *"status=ready"*) _status="ready" ;;
      *"status=blocked"*) _status="blocked" ;;
      *"status=merged"*) _status="merged" ;;
      *"status=stale"*) _status="stale" ;;
    esac
    case "$_line" in
      *"pr=(none)"*) _has_pr=0 ;;
      *"pr=#"*) _has_pr=1 ;;
    esac

    local _openable=0
    if [ "$_status" = "no-pr" ]; then _openable=1; fi
    if [ "$_status" = "ready" ] && [ "$_has_pr" = "0" ]; then _openable=1; fi
    if [ "$_openable" != "1" ]; then
      echo "[orchestrator] $id status=${_status:-<unparsed>} pr_present=$_has_pr — no open (open runs only for no-pr / ready-without-PR branches)" >>"$logf"
      continue
    fi
    if [ "$allow_open" != "1" ]; then
      echo "[orchestrator] $id ready to open but skipped: $guard_reason" >>"$logf"
      continue
    fi

    local _open_out="" _orc=0
    _open_out="$(AUTOAI_ORCH_APPLY=1 node "$orch" open --apply --task "$id" --project-root "$proj" 2>&1)" || _orc=$?
    [ -n "$_open_out" ] && printf '%s\n' "$_open_out" >>"$logf"
    if [ "$_orc" != "0" ]; then
      echo "[orchestrator] WARN open failed for $id (rc=$_orc; warn-only, ceremony continues)" >>"$logf"
    fi
  done
  return 0
}
