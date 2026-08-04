# Feedback Intake & Customer Voice Protocol

Owned by: **cs-agent** (Customer Success). Triggered by: `FEEDBACK_RECEIVED`, `USER_FEEDBACK_LOGGED`, `CHURN_EVENT_DETECTED`.

## 0. Permission model (open-write tickets, read-restricted folder)

- **`docs/feedback/inbox/` (tickets): open WRITE for all 15 agents** — any agent may append a
  ticket via `feedback-ingest.sh`. Only the **CS agent** may READ the tickets folder; raw tickets
  are not readable by other roles (enforced by the runner per `specs.md` §5).
- **Aggregates** (`docs/feedback/insights.md`, `docs/feedback/churn_analysis.md`): readable by
  executives (CEO/CPO/CMO/CSO) + CS for decision support.

## 1. Intake (how feedback enters the enterprise)

Feedback arrives from any channel (in-app, support, app-store reviews, NPS, manual). Every item is
ingested with the CLI:

```bash
bash ${PLUGIN_ROOT}/scripts/feedback-ingest.sh "$(pwd)" <type> "<title>" "<details...>"
# type: bug | review | feature | support | praise
```

`feedback-ingest.sh` performs the write-side of the pipeline:
1. Writes a structured entry to `docs/feedback/inbox/<ts>_<type>_<slug>.md` (status OPEN, unique FB-ID).
2. Appends an aggregated line to `docs/feedback/insights.md`.
3. If `type=bug`, creates a board task (`DEV_EXECUTION`, assignee `dev-agent`, priority high) so the
   bug enters the normal delivery pipeline (self-critique → Tech Lead review → staging → QA → PO).
4. Increments `feedback_received` in `.agile_system/telemetry.json`.

## 2. CS triage (read-side — what cs-agent does)

After ingestion, cs-agent:
- Reads `docs/feedback/inbox/` for OPEN items and deduplicates against `docs/feedback/insights.md`.
- Classifies each item: `bug` → ensure board task exists; `feature` → log into
  `docs/product/roadmap.md` backlog; `review`/`praise` → marketing material for `docs/market/`;
  `support` → answer or route; `review` (negative) → candidate for `docs/feedback/churn_analysis.md`.
- Updates the inbox entry Status: `OPEN → TRIAGED → CLOSED` (append `- **Status:** CLOSED`).
- Aggregates recurring themes in `docs/feedback/insights.md` (pain points, feature requests).

## 3. Churn & insight loops

- Negative reviews / drop-off events append to `docs/feedback/churn_analysis.md` (root-cause analysis).
- Recurring pain points trigger `CHURN_SPIKE_ALERT` → CEO reviews OKRs (telemetry `feedback_received`,
  `retention_rate`).
- High-signal feature requests flow into the CPO roadmap (PHASE 3).

## 4. Quality bar

Every ingested item must have: unique ID, type, title, received timestamp, status. Every bug must
have a corresponding board task. No item is silently dropped — at minimum it lands in `insights.md`.
