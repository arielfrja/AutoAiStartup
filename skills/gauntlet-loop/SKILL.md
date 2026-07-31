---
name: gauntlet-loop
description: Multi-agent iterative improvement cycle. Give a goal + quality bar. Decompose into work items. Each item gets a builder and a separate read-only critic with fresh context. Loop until the bar wins or user stops.
license: MIT
compatibility: opencode
metadata:
  source: https://somethingbig.ai/gauntlet-loop
  version: "1.0"
---

# Gauntlet Loop Methodology

## Core Principle
A Gauntlet Loop turns a single agentic session into a **self-improving development team**. The key insight: **never let the builder grade its own work**. A builder will always rationalize its decisions. A separate critic with fresh context will give you an honest evaluation.

## When to Use This Skill
Any task where quality can be inspected and compared against a concrete reference:
- Building games or visual artifacts (compare vs reference screenshots/video)
- Backend engineering (compare vs latency targets, test suites, reference implementations)
- UI/UX work (compare vs Figma mockups, design systems)
- Writing (compare vs reference paragraphs)
- Any iterative improvement where you can define "better"

## The Workflow

### Phase 1: Setup
1. You receive a **goal** from the user
2. Identify or ask for a **quality bar** — a concrete reference the output will be compared against
   - Good bars: screenshots, videos, test suites, reference implementations, latency targets, benchmark scores
   - Bad bars: "make it good", "make it production-ready", "keep improving"
3. If no bar is supplied, you may propose one: "Find a concrete comparison or measurement that plays the same role for this task that real Call of Duty screenshots played for Matt Shumer's Claude of Duty project."

### Phase 2: Decomposition
4. Break the goal into the **smallest pieces that can be improved and judged independently**
   - Each piece should be small enough that a single builder pass can make measurable progress
   - Each piece should be independently evaluable against the bar
   - Do NOT pre-specify architecture — let the implementation emerge

### Phase 3: The Gauntlet Cycle (per item)
For each work item, run this loop:

```
Item → BUILDER (implements) → CRITIC (fresh context, read-only)
                                    │
                          ┌─────────┴─────────┐
                          │                   │
                    OUR OUTPUT           BAR WINS
                    BEATS BAR            → Critic names the
                    → Item DONE            single biggest gap
                                           → Builder fixes that gap
                                           → LOOP back to Critic
```

**Builder rules:**
- Receives: the work item spec + the goal + any relevant context
- Implement the item. You have full tool access (edit, bash, write)
- Do NOT try to pre-empt what the critic will say. Just build.

**Critic rules:**
- Receives: the goal, the quality bar, the actual artifact (code, screenshot, running app)
- Does NOT receive: the builder's history, reasoning, or explanation
- Does blind A/B comparison: look at our output → look at the bar → which is better?
- If bar wins: name the **single biggest meaningful gap** (not a list of everything wrong)
- If our output wins: return PASS
- Critic is **read-only** — no edit, no write, no bash

### Phase 4: Smoothing
5. After all items in a wave pass, inspect the **complete artifact**
6. Fix any inconsistencies between independently-built pieces
7. Do NOT redesign — just make the pieces work together as one coherent whole

### Phase 5: Progress & Repeat
8. Maintain a **live progress page** (simple HTML) that shows:
   - Current wave and items
   - Each item's status (in progress / passing / looping)
   - Side-by-side comparisons if visual
   - The artifact evolving over time
9. After smoothing, identify the next wave of items (deeper improvements that depend on earlier pieces)
10. **No fixed round limit** — continue until the bar is consistently beaten, improvements become marginal, or the user stops the run

## Example Prompt Style

The orchestrator prompt should be short and let the agent choose specifics:

> "I want to [goal]. The quality bar is [concrete reference]. Break the work into small improvable pieces. For each piece, fan out a builder and a separate critic with fresh context. The critic must inspect the real output, compare it directly with the bar using blind A/B, identify the single biggest gap, and send it back for another round. Keep looping until our output wins. Maintain a live progress page. Use subagents for builders and critics."

## Critical Rules (Do Not Violate)

1. **SEPARATE** builder and critic — always fresh context for the critic
2. **NO SELF-GRADING** — the builder never evaluates its own work
3. **CONCRETE BAR** — if the bar is vague, the loop produces vague results
4. **ONE GAP PER ROUND** — the critic identifies the single biggest gap, not a laundry list
5. **NO FIXED ROUNDS** — keep going until the bar is met
6. **INSPECT THE REAL OUTPUT** — the critic judges the actual artifact, not a summary
7. **LIVE PROGRESS** — show the user what's happening without them having to ask
