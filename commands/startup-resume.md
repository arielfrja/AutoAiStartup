---
description: Resume an interrupted Startup Enterprise run. CEO evaluates the snapshot, decides recovery strategy, and orchestrates the wake-up of all agents.
agent: ceo-agent
---

# Resume Enterprise Pipeline

Recover a previously initialized Startup Enterprise workspace that was paused or interrupted.

## Prerequisites

- Run this in a project root that was previously scaffolded with `/startup-init`
- The `.agile_system/` directory must exist with:
  - `system_snapshot.json` (saved state from quota pause or manual interruption)
  - `agent_workspaces/<agent_id>/context.md` files (each agent's saved progress)

## Execution Protocol

1. **Verify snapshot exists:** Read `.agile_system/system_snapshot.json`. If `board_locked` is true and `saved_at` is recent, this is a recoverable pause.

2. **Load agent states:** For each agent directory in `.agile_system/agent_workspaces/` (14-agent catalog; if `schedule.json` sets a non-empty `active_agents` subset, hydrate only that subset and leave on-demand agents dormant), read the `context.md` file. Build a map of `agent_id -> { task_id, status, progress, working_variables, next_action }`.

3. **Unlock the board:** If `system_snapshot.json` has `board_locked: true`, set it to `false` and clear any `sprint_status: "QUOTA_PAUSED"` in `board.json`.

4. **Restore ceremony state:** Set `.agile_system/ceremony_state.json` to `{"status": "IDLE", "name": "", "started_at": "", "participants": [], "log": ""}`.

5. **Wake each agent:** For each agent that had an `active_task_id` in the snapshot:
   - Invoke the agent with its saved `context.md` as the resume delta
   - The agent reads its `context.md` (Immediate Next Action) and continues from there
   - Agent updates its `context.md` as it progresses

6. **Resume the pipeline:** The CEO delegates to the Delivery Orchestrator (sm-agent) to read the restored `board.json` and `workflows.json`, identifies which state each active task is in, and dispatches the appropriate `on_enter` agent for each.

7. **Re-schedule ceremonies:** Run `bash ${PLUGIN_ROOT}/scripts/schedule-ceremonies.sh "$(pwd)"` to re-register the 1h/8h/24h cadence.

## Usage

```
/resume-enterprise
```

Or from the dashboard: click "Resume from Snapshot" in the Command Center module.

## Fallback

If no `system_snapshot.json` exists or it's stale, the CEO falls back to:
1. Reading `board.json` for tasks with `status: IN_PROGRESS`
2. Reading each `agent_workspaces/<id>/context.md` for their last checkpoint
3. Delegating to the SM agent to resume from the last known task states without a full snapshot restore