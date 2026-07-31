---
description: "Run a Gauntlet Loop: multi-agent iterative improvement against a quality bar. Provide a goal and optional reference."
agent: build
---

# Gauntlet Loop: Multi-Agent Iterative Improvement

I'm running a **Gauntlet Loop** — a multi-agent development methodology from https://somethingbig.ai/gauntlet-loop.

Load the `gauntlet-loop` skill to get the full methodology, then follow this workflow:

## Your Goal
$ARGUMENTS

## Workflow (follow strictly)

### 1. Quality Bar
If the user didn't specify a concrete bar, ask them:
- Do you have a reference screenshot, video, code, or test suite?
- A real example of what "great" looks like for this task?
- If not, propose one and explain why it's a useful bar.

### 2. Decomposition
Break the goal into the smallest pieces that can be improved and judged independently. Each piece should be independently evaluable against the bar.

### 3. The Gauntlet Cycle (per item)
For each work item:
1. **Spawn a builder** (call_agent with Worker) — implement the item
2. **Spawn a critic** (call_agent with the `gauntlet-critic` subagent) — FRESH CONTEXT, read-only
   - The critic gets: the goal, the bar, the actual artifact
   - The critic does NOT get: the builder's reasoning or history
3. If the critic says PASS → item is done
4. If the critic names a gap → send the gap back to the builder → loop to step 2

### 4. Smoothing Pass
After all items in the wave pass, inspect the full result. Fix inconsistencies between pieces. Do not redesign.

### 5. Progress Page
Create or update a live HTML progress page showing:
- Current wave
- Each item's status
- Side-by-side comparisons (if visual)
- Let the user open this page to watch progress

### 6. Verification
Run the project's build/typecheck/test commands after each wave. Report results.

### 7. Repeat
Identify deeper items for the next wave. No fixed round limit — keep going until the bar wins or the user stops.

## Critical Rules
- Builder and critic are ALWAYS separate agents
- Critic gets FRESH context — no builder history
- Critic identifies the SINGLE biggest gap, not a list
- LOOP until the bar wins — no arbitrary round limit
