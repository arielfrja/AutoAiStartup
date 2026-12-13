# Council of Wise Agents — Meeting Strategy Synthesis (2026-12-13)

**Convened by:** CEO (founder-ordered, battery complaint: Termux:Float top of battery since
AutoAiStartup ceremonies re-armed Dec 11).
**Members heard:** SM/Delivery Orchestrator, Chief Scientist/Tech Lead, PO, SRE, AgentOps, Data.
**Question:** keep hourly micro_sync + 8h sprint + 24h exec, or migrate to another meeting
strategy (A status quo · B event-driven · C 6h micro · D pull-only · E cheap guard + ceremony-on-findings)?

## Evidence all members relied on (measured, not opinion)

- Dec 11–13: **51 micro_syncs, 0 filled Approved Decisions sections, 5/106 substantive turns
  (92% `(no reply)`)**, ≥14 consecutive ceremonies reporting an *identical* board; real board
  activity concentrated in ~4 distinct hours/day (Data census).
- Per healthy micro_sync: **≥12–13 cold `opencode run` invokes** (leader + mention loop +
  closure + 5 RAM dispatches; design ceiling 37), each reloading the full MCP stack
  (7 servers, 2 network). Logical load at hourly cadence: **192–888 invokes/day** potential.
- The deterministic close hooks are the working value: DAG preflight, estimation record-close
  (sprint run took samples n=2 → 44), telemetry derive, workload-continuity, orchestrator
  list/open, audit events. Ceremony conversation currently adds ~zero decisions.
- Battery attribution: Firefox ≈695 CPU-min (dominant, ~10× ceremony cost), opencode ≈88,
  X11 ≈59. Cadence change alone predicts **<10% device improvement** (SRE) — Firefox A/B is a
  parallel lever, not a substitute for the migration.
- No event push channel exists (webhooks inactive; `workflows.json on_enter` has no consumer).
  The scheduler tick is currently the only poller.

## Per-member verdicts

| Member | Pick | Decisive reason |
|---|---|---|
| SM | **E (amended)** | Hooks are the value; conversation is dead weight hourly. Guard criteria must be finding-based (bare READY backlog excluded) — C7-45 as first specced would almost never skip |
| Chief/Tech | **E → B evolution** | Load-bearing = tick + DAG + hooks + Gate-4 + RAM digest; mention loop duplicates GitHub/ledger state. Guard must sync-pull first (stale mirror is a real gap) |
| PO | **E with B triggers** | Acceptance/planning/roadmap needs are event-shaped. Redefine OKR success from cadence to latencies |
| SRE | **E + 6h floor**, de-aligned jobs | Instrument first; guaranteed `:26` collisions today; Firefox A/B in parallel |
| AgentOps | **E (guard v2)** | Predicate must be actionable-and-due (blocked/gated/future tasks excluded); decouple hooks from LLM; invoke ledger is precondition; sprint hook loops orchestrator `list` 69× — fix regardless |
| Data | **B** (event + 6h heartbeat) | Measured yield of hourly = 0 decisions; E-empty saves ~0, E-unchanged ≈ B minus heartbeat. B if a watcher existed — members agree none does, so guard-poll is B's detector |

## CEO Decision: E (guard-first), evolving toward B

1. **Hourly guard-check replaces hourly full ceremony as the default tick** (job 3001 stays
   hourly, becomes guard-first): deterministic only — sync `--pull` first (fail-open to full
   ceremony on pull failure), DAG check, quota probe, telemetry derive, workload-continuity,
   ledger-tail/hash diffs (board, PR list, feedback inbox, retry counts), acceptance-ready
   queue, starved-role changes. Any finding → full ceremony same tick. No findings → SKIP log
   line + heartbeat append, hooks still run, state IDLE, **zero agent invocations**.
2. **6h max-gap floor:** if no full micro has run in ≥6h and ACTIVE work exists, fire full
   ceremony regardless of hashes (Data/SRE heartbeat; bounds telemetry staleness).
3. **Sprint (8h) and exec (24h) floors retained** as guaranteed LLM ceremonies (PO acceptance,
   estimation recompute/report, workload fill live there). Update_check (3004) unchanged.
4. **De-align job offsets** (guard :07, sprint :37, exec/update distinct hours) + flock-skip
   becomes a logged counter, never silent. (SRE)
5. **Invoke ledger first:** per-invoke JSONL (ceremony, phase, agent, attempt, wall_s, cpu_s,
   tokens if available, result) in `.agile_system/events/` — migration is verified against it
   (spawns/day, reply rate, wall/day), replacing proxy estimates. (AgentOps/SRE/Data converge)
6. **Hook decoupling fixes** regardless of cadence: orchestrator hook lists once per ceremony
   (not per closed task); estimation/telemetry/workload hooks run in guard ticks too.
7. **Success metrics redefine OKR O2.KR2** from "ceremonies firing on cadence" to latencies:
   acceptance-ready→sign-off ≤2h, retry-5→Gate-4 entry ≤1 guard cycle, zero full invocations
   on empty queue, guard-fire completion <60s. (PO)
8. **Invariants unchanged:** quota-breaker semantics (80/95, AgentOps monitors / SM executes —
   guard adds hourly enforcement points, no new thresholds), resume reconstruction §6.3,
   Gate-4 subsystem halt, DAG advisory-never-hard-fail, 5-file delta, §1.2 convergence,
   ledger UUID8 format, GitHub SOT + board mirror.

**Rejected:** A (measured zero yield at full price), C alone (dilutes A, keeps empty fires +
8h blocker latency vs 2h stall rule), D (deletes tick/hooks/merge-trigger with no watcher —
silent-death failure mode), pure B now (no push channel; becomes reachable *through* E's
findings queue — guard findings are B's triggers polled hourly instead of pushed).

## Migration sequence (tasks created via PM board run, 2026-12-13)

1. **Invoke ledger instrumentation** (precondition; metrics JSONL in invoke path).
2. **Guard v2 completion** on top of C7-45: sync-pull-first, quota probe, hash findings incl.
   acceptance-ready + starved-change, hooks-in-guard-ticks, 6h floor.
3. **Job de-alignment** + flock-skip counter (schedule-ceremonies offsets).
4. **Orchestrator hook loop fix** (list once per ceremony).
5. **Firefox A/B battery experiment** (founder-present, device ops; separate from cadence —
   predicted larger win than the whole migration).

C7-45 (in flight) ships the first guard slice with SM-amended finding criteria; items 1–4
above are its completion scope, sequenced as tasks above rather than expanding C7-45.
