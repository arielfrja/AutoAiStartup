# Gauntlet Invocation Log

Seeded by TASK-C7-19 (issue #69, 2026-12-12) from AgentOps Weekly Eval #1
recommendation R5 (`docs/agentops/weekly_eval_2026-12-12.md` §8.2/R5).

- **Owner:** `agentops-agent` (Gauntlet function). **Invoked by:** `sm-agent`
  only — there is no critic seat/agent, and builders never invoke one directly
  (see `agents/agentops-agent.md`, `agents/sm-agent.md`, and
  `templates/skills/quality_bars.md`).
- **Baseline (pre-seed, 2026-12-12):** 0 invocations, 0 PASS, 0 GAP — the
  Weekly Eval §8.2 count. No `*_CRITIC_LOOP` states existed in
  `workflows.json` and no PASS/GAP records existed anywhere. TASK-C7-19
  seeds this log; the first data row below is also the first live invocation
  (a bounded paper review, see "First invocation detail").

## Rules

- **Append-only:** rows are never edited, deleted, or reordered once written.
  A correction is a new appended row whose Trigger references the original
  Loop ID.
- **One row per invocation:** an invocation is one SM → Gauntlet call. The
  `Rounds` column is the cumulative round number for that task's loop at that
  invocation (first invocation of a loop = 1). A GAP that loops back to the
  builder produces a further row when the Gauntlet function is next invoked.
- **Loop ID:** `GAUNTLET-YYYYMMDD-NN`, where `NN` is a per-day sequence
  starting at `01`, zero-padded to two digits.
- **Date:** `YYYY-MM-DD`.
- **Critic agent-role:** the function owner, `agentops-agent`. Never a critic
  seat name.
- **Verdict vocabulary (exactly one of):** `PASS` — the artifact meets the
  task quality bar; `GAP` — the artifact does not meet the bar and the single
  biggest gap is returned to the builder (one gap per round, per
  `quality_bars.md`). No other verdict values are permitted.
- **Findings:** integer count of gaps returned by that invocation. Under the
  one-gap rule this is `0` for PASS and `1` for GAP.
- **Artifacts:** comma-separated repo paths judged. Cells must not contain
  the `|` character (it would break the table).
- **Duty:** AgentOps appends the row on every invocation return; SM does not
  transition a task past a `*_CRITIC_LOOP` state until the row exists.
  Weekly evals count PASS/GAP totals from this table.

## Invocation log

| Date | Loop ID | Trigger (task/PR) | Critic agent-role | Rounds | Verdict | Findings | Artifacts |
|---|---|---|---|---|---|---|---|
| 2026-12-12 | GAUNTLET-20261212-01 | TASK-C7-19 (#69, seeding; artifact from TASK-C7-18) | agentops-agent | 1 | PASS | 0 | scripts/telemetry-derive.js, scripts/lib/telemetry-hook.sh, scripts/quota-source.js, scripts/test/telemetry-derive-test.js |

## First invocation detail — GAUNTLET-20261212-01

Paper review (not a ceremony firing) of the TASK-C7-18 telemetry derivation
code on main, judged against its documented bar: the derivation contract in
the `scripts/telemetry-derive.js` header (derive from authoritative sources,
never hand-invent a metric, honest nulls) plus the bar types in
`templates/skills/quality_bars.md`. Rounds = 1 (blind self-critique pass).

Checks performed:

1. **Correctness** — board stats derive in one pass (closed/bugs/spikes;
   FB-* board tasks are a cross-check only, never summed with the inbox
   count) in `computeBoardStats`/`deriveTelemetry`; `cycle_time` is the
   median over complete first-IN_PROGRESS-family → first-CLOSED ledger
   pairs and `null` (unknown, not 0) when no pair exists; OKR progress
   counts only `COMPLETE` key results; a missing/invalid `board.json` is a
   refusal (exit 2, no write); unknown CLI args exit 2.
2. **Idempotency** — derived collections are built in sorted/fixed order
   (`by_state`/`by_assignee` sorted, plan keys sorted); the same inputs
   with the same `--now` produce identical output, asserted in
   `scripts/test/telemetry-derive-test.js` section [2]; writes go through
   atomic-io with a tmp+rename fallback.
3. **Warn-only** — contract lives at the hook layer:
   `scripts/lib/telemetry-hook.sh` returns 0 on every path (missing script
   or node = silent 0; derivation failure = WARN line appended to the
   ceremony log, return 0), so a ceremony never fails because of telemetry;
   asserted in `telemetry-derive-test.js` section [6]. The derive CLI's own
   exit 2 on board refusal is the signal the hook consumes.
4. **Privacy** — no secret or token is printed or persisted: `gh` output is
   reduced to counts (merged-PR list length only), the quota sibling probe
   reduces GitHub rate-limit output to numeric limit/used/remaining fields
   and never reads auth files, the feedback inbox contributes a file count
   only (file names are not enumerated), and error strings folded into
   notes are length-sliced.
5. **No fabricated metrics** — fields with no live source keep their
   previous values and are meta-noted as such; `sprints[]` is preserved
   verbatim (no sprint ledger exists — inventing entries would be
   fabrication); `velocity` is documented in-header and in
   `derivation_meta` as the all-time CLOSED count because the schema has no
   time window; quota utilization stays `null` with an explicit source
   label when no live source answers (stale snapshot never presented as
   current).

Verdict rationale: every check above passes against the artifact's stated
bar. **Findings (gaps) = 0.** Two non-blocking observations, explicitly not
gaps against this bar: (a) `deployments` counts a `gh pr list --limit 500`
result, so the counter would saturate at 500 merged PRs — the source is
labelled in `derivation_meta`, and a `totalCount` query is the fix if the
fleet ever approaches that; (b) the `velocity` all-time-closed semantics
above, already meta-noted at derivation time.

Method caveat: this seat's bash is fenced (see
`docs/agentops/task-c7-19/README.md`), so the suite was verified by reading
`scripts/test/telemetry-derive-test.js` assertions against the code, not by
re-executing it here. The dev seat applying TASK-C7-19 re-runs that suite
alongside the new Gauntlet tests, which closes this caveat.
