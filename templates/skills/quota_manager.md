# Quota Circuit Breaker Protocol

Monitor API token utilization against thresholds in `.agile_system/schedule.json` (reset at the account quota window).

## Warning State (Utilization >= 80%)
- Pause non-essential background tasks (long-term market research, minor refactoring, R&D spike prototyping beyond budget)
- Allocate quota exclusively to: DEV_EXECUTION, CODE_REVIEW, STAGING_DEPLOYMENT active tasks
- SM logs the pause in `docs/meetings/` with hard metrics

## Safe Snapshot State (Utilization >= 95%)
1. Freeze all active tool calls
2. Order active agents to flush local scratchpads to `.agile_system/agent_workspaces/<agent_id>/context.md`
3. Write system snapshot payload to `.agile_system/system_snapshot.json` (saved_at, quota_utilization, board_locked: true, active_states, paused_agents[], next_state)
4. Set `sprint_status` in `board.json` to "QUOTA_PAUSED"; lock board against new task starts
5. Write status summary to `.agile_system/quota_pause_report.md`
6. Suspend system runner loop until quota resets

## Auto-Recovery (quota reset)
1. SM reads `.agile_system/system_snapshot.json`
2. Unlocks `board.json` (board_locked: false; sprint_status: previous value)
3. Loads each agent's saved `context.md` as the resume delta
4. Resumes subagents from their exact saved local context — no history replay

## Owners
- Monitor: @agentops-agent (forecasts utilization; reports at 80%/95%)
- Trigger/execute: @sm-agent (Delivery Orchestrator — executes Safe Snapshot, board lock, and recovery; never measures quota itself)
