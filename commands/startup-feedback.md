---
description: Ingest customer feedback (bug, review, feature, support, praise) into the Startup Enterprise. Writes docs/feedback/inbox + insights.md, creates a board task for bugs, updates telemetry.
agent: cs-agent
---

# Startup Feedback Intake

Record customer feedback so the company can act on it (bugs enter the delivery pipeline,
requests enter the roadmap, insights feed churn analysis).

> **Permissions:** the tickets folder `docs/feedback/inbox/` is **open-write for ALL agents**
> (any agent may submit feedback) but **read-restricted to the CS agent** — other roles can write
> a ticket but cannot read raw tickets. Aggregates (`insights.md`, `churn_analysis.md`) are
> readable by executives. See `specs.md` §5/§10.

## Usage

```bash
bash ${PLUGIN_ROOT}/scripts/feedback-ingest.sh "$(pwd)" <type> "<title>" "<details...>"
```

- `type`: `bug` | `review` | `feature` | `support` | `praise`
- `title`: short human-readable summary (required)
- `details`: optional free-form context

### Examples

```bash
bash scripts/feedback-ingest.sh "$(pwd)" bug "Dashboard fails to load on Android 14" "File System Access API rejects the repo picker"
bash scripts/feedback-ingest.sh "$(pwd)" feature "Export OKR progress to CSV"
bash scripts/feedback-ingest.sh "$(pwd)" review "Love the 5-File Context Delta Inspector — saves so much context" "5 stars"
bash scripts/feedback-ingest.sh "$(pwd)" praise "Pipeline recovered cleanly after a device restart"
```

## What it does

1. `docs/feedback/inbox/<ts>_<type>_<slug>.md` — structured entry (ID, type, title, source, received, status OPEN)
2. `docs/feedback/insights.md` — aggregated line appended
3. `.agile_system/board.json` — bug tasks are created in `DEV_EXECUTION`, assigned to `dev-agent`
4. `.agile_system/telemetry.json` — `feedback_received` incremented
5. termux-notification for visibility

## CS follow-up (after ingestion)

Triage OPEN items (dedupe, classify, update status), fold themes into
`docs/feedback/insights.md` / `churn_analysis.md`. Then **report to the relevant agents**:
bug tickets -> `dev-agent` (board task in `DEV_EXECUTION`), feature requests -> CPO roadmap,
support -> direct answer/route, churn risk -> `ceo-agent` / `cmo-agent`. 
See `.agile_system/skills/feedback_skills.md` for the full protocol.
