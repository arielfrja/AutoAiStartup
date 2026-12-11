# Delivery Orchestration / Ceremony-State Skill — structured dispatch notes (legacy standup blackboard)

Applies to EVERY ceremony: micro_sync, sprint_cycle, exec_review, research_spike_review.
Model: Asynchronous Shared Blackboard driven by **scripts** (ceremony.sh/ceremony-run.sh) with the
Delivery Orchestrator (sm-agent) owning dispatch **state**. The SM does **not** facilitate standups
and does not open with greetings/social chat: ceremonies are structured state checks (board, blockers,
quota), and an agent is invoked only on a blocker/exception/gate. (Legacy `facilitator` JSON key below
kept for board-file compatibility; its value is the ceremony leader — sm-agent for micro/sprint,
ceo-agent for exec_review.)

## Board file
`.agile_system/meetings/<ceremony>_<ts>.json` (path also mirrored in ceremony_state.json `log`).

## JSON Schema (DAILY_MEETING.json equivalent)
```json
{
  "meeting": "micro_sync",
  "meeting_state": "OPEN",
  "facilitator": "sm-agent",
  "participants": ["dev-agent","qa-agent","tech-lead-agent","devops-agent","sm-agent"],
  "opened_at": "2026-08-04_0100",
  "closed_at": null,
"agenda": "Orchestrator's structured state summary (goal, board state, blockers, quota) — no greeting",
  "entries": [
    {"agent":"dev-agent","ts":"...","type":"status|interject|question","body":"Done: X. Doing: Y. Blocked: Z.","tags":["@qa-agent"]}
  ],
  "actions": [{"owner":"qa-agent","action":"verify schema change","source":"entry#3"}],
  "summary": "Facilitator's final synthesis"
}
```

## 4-Phase Event Loop
1. TRIGGER: ceremony.sh start -> create board, meeting_state=OPEN, orchestrator/leader writes the structured agenda (goal + state + blockers).
2. BROADCAST: each participant reads board, posts 3-point status (Done/Doing/Blocked).
3. ORGANIC CROSS-TALK: participant scans peer entries; IF a peer update impacts their domain -> post @Agent interjection (technical, concise). NO fluff.
4. CLOSURE: orchestrator/leader synthesizes summary + actions, sets meeting_state=CLOSED.

## Participant Prompt Protocol
- Read latest board entries.
- Post 3-point update (done/doing/blocked + cross-team deps).
- DYNAMIC INTERACTION: IF another agent's update impacts your domain -> "@Agent: <technical note/question>". IF NOT -> DO NOT post pleasantries.
- Concise + technical. No "sounds good".

## Orchestrator Dispatch Protocol (sm-agent Delivery Orchestrator; ceo-agent for exec_review)
- Initialize ceremony state + request structured updates (Done/Doing/Blocked) — no standup facilitation, no greeting round.
- Invoke an agent only on blocker/exception/gate; otherwise record state and move on.
- Prevent chatter: if 2 agents exchange >2 messages on one issue, intervene -> resolve offline post-meeting.
- When all reported + deps addressed -> synthesize summary + actions, set meeting_state=CLOSED.

## Guardrails
- Strict no-fluff (noise filter).
- Turn limit max depth = 2 (orchestrator/leader caps nested debate).
- Context-switch isolation: standup handled in a temp buffer; main execution context not diluted.
