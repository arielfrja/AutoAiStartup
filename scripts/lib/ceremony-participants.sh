#!/data/data/com.termux/files/usr/bin/bash
# ceremony-participants.sh — cadence participant derivation (sourceable;
# TASK-C7-28, AgentOps weekly-eval R4 reconciliation, docs/qa/
# cadence_reconcile_2026-12-12.md).
#
# ceremony_participants <project_root> <ceremony_name>
#   Prints a JSON array of participant agent ids for the ceremony.
#
# Rule (CEO Cycle-10 approved default):
#   participants = (cadence roster ∩ active_agents)
#                ∪ (roster roles outside active_agents that hold a
#                   READY/ACTIVE board task)
#   - active_agents empty/absent/unparseable => full cadence roster
#     (templates/schedule.json semantics: empty = full 14-agent catalog).
#   - READY/ACTIVE mirror scripts/workload-continuity.js state groups:
#     READY  = SPRINT_BACKLOG_REFINEMENT
#     ACTIVE = IN_PROGRESS, DEV_EXECUTION
#     (ROADMAP_BUILDING is upstream-only and does NOT qualify a role.)
#   - Board fields mirror workload-continuity.js: assignee ||
#     assigned_agent, state || status. Missing/unparseable board =>
#     no on-demand joins (intersection still applies).
#   - Empty intersection => [] — never resurrect the full roster
#     (the pre-C7-28 ceremony.sh fallback did exactly that).
#   - Unknown ceremony name => [].
# Roster order is preserved in the result.
#
# Ceremony names: the runner names (micro_sync / sprint_cycle /
# exec_review) plus the schedule.json cadence names they alias to
# (executive_board_review -> exec roster, research_spike_review,
# update_check), so templates/schedule.json and ceremony.sh agree.

ceremony_participants() {
  local proj="$1" name="${2:-}"
  python3 - "$proj" "$name" <<'PYPART'
import json, os, sys

proj, name = sys.argv[1], sys.argv[2]

ROSTERS = {
    "micro_sync": ["dev-agent", "qa-agent", "tech-lead-agent",
                   "devops-agent", "sm-agent"],
    "sprint_cycle": ["po-agent", "ux-agent", "tech-lead-agent",
                     "dev-agent", "qa-agent", "sm-agent"],
    "exec_review": ["ceo-agent", "cmo-agent", "cs-agent",
                    "security-agent", "agentops-agent"],
    "executive_board_review": ["ceo-agent", "cmo-agent", "cs-agent",
                               "security-agent", "agentops-agent"],
    "research_spike_review": ["chief-scientist-agent",
                              "research-scientist-agent"],
    "update_check": ["sm-agent"],
}

READY_ACTIVE_STATES = {"SPRINT_BACKLOG_REFINEMENT", "IN_PROGRESS",
                       "DEV_EXECUTION"}

roster = ROSTERS.get(name)
if roster is None:
    print("[]")
    sys.exit(0)

active = []
try:
    with open(os.path.join(proj, ".agile_system", "schedule.json")) as fh:
        active = json.load(fh).get("active_agents") or []
except Exception:
    active = []

if not active:
    print(json.dumps(roster))
    sys.exit(0)

active_set = set(active)

on_demand_ready = set()
try:
    with open(os.path.join(proj, ".agile_system", "board.json")) as fh:
        board = json.load(fh)
    for t in board.get("tasks") or []:
        if not isinstance(t, dict):
            continue
        agent = t.get("assignee") or t.get("assigned_agent")
        state = t.get("state") or t.get("status")
        if agent and state in READY_ACTIVE_STATES:
            on_demand_ready.add(agent)
except Exception:
    on_demand_ready = set()

kept = [p for p in roster if p in active_set or p in on_demand_ready]
print(json.dumps(kept))
PYPART
}
