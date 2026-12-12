# Cadence participants vs `active_agents` subset — R4 reconciliation (TASK-C7-28)

- **Task:** `TASK-C7-28` (sm-agent, DEV_EXECUTION) · **Issue:** #90 · **Date:** 2026-12-12
- **Source finding:** AgentOps weekly eval #1 (TASK-C7-10), §1 + R4 —
  `docs/agentops/weekly_eval_2026-12-12.md`: "`schedule.json` `active_agents` (11)
  excludes `cmo-agent`, `cs-agent`, `ux-agent`, yet cadences still name them as
  participants (`sprint_cycle` includes ux-agent; `executive_board_review`
  includes cmo/cs). Either the subset or the cadence lists are stale."
- **Related history:** C7-08 live continuity run
  (`docs/meetings/2026-12-11_1401_sprint_continuity_session.md`) — workload
  continuity measured over the active subset (11); ceremony cadence declared
  stale then, re-armed later (jobs 3001–3004). This task reconciles *who is
  invited*, not the firing schedule (no scheduler/job changes).

## Decision implemented (CEO Cycle-10 approved default)

> **Cadence participants = (cadence-type roster ∩ `active_agents`) ∪
> (roster roles outside `active_agents` that hold a READY/ACTIVE board task)**
> — on-demand roles join dynamically, only while they hold such a task;
> they are not static members and not permanently excluded.

- `READY` / `ACTIVE` mirror `scripts/workload-continuity.js` state groups:
  READY = `SPRINT_BACKLOG_REFINEMENT`; ACTIVE = `IN_PROGRESS`, `DEV_EXECUTION`.
  `ROADMAP_BUILDING` (upstream) and `CLOSED` do **not** qualify a role.
- Board fields mirror workload-continuity: `assignee || assigned_agent`,
  `state || status`.
- `active_agents` empty/absent/unparseable ⇒ full cadence roster
  (`templates/schedule.json` semantics: empty = full 14-agent catalog).
- Empty intersection ⇒ **no participants (`[]`)** — the full roster is never
  resurrected (see "before" column: the old inline filter fell back to the
  full static list exactly when the intersection was empty).

## Evidence gathered (before)

| Source | What it said |
|---|---|
| `templates/schedule.json` | `active_agents: []` (full catalog); cadence rosters: micro 5, sprint 6 (incl. `ux-agent`), `executive_board_review` 5 (incl. `cmo-agent`, `cs-agent`), research 2, update_check 1 (`sm-agent`). |
| `.agile_system/schedule.json` (runtime, gitignored) | `active_agents` = core-11 (the 14 minus cmo/cs/ux); cadence rosters identical to template. |
| `scripts/ceremony.sh` (before) | Static `PARTICIPANTS_MICRO/SPRINT/EXEC` lists (same rosters as schedule.json, exec named `exec_review`), then an inline python filter: non-empty `active_agents` ⇒ intersection — **but** empty intersection fell back to the full static list, and on-demand roles could never join even with ready work. No roster at all for `research_spike_review` / `update_check` / `executive_board_review` names. |
| `scripts/ceremony-run.sh` | Leader map only: micro/sprint → `sm-agent`, exec_review → `ceo-agent`. Participants are read from `ceremony_state.json` (written by `ceremony.sh start`); the runner does not re-derive them. **Untouched by this task** (leaders are roles, not participant lists). |
| `templates/workflows.json` | No cadences. `on_enter` pipeline states name single owners (incl. dormant cmo/cs for GTM/market/feedback-collection). Dormancy ≠ removal: a workflow state fires when a task enters it, independent of cadence membership. **No change needed.** |
| `scripts/workload-continuity.js` | Already subset-aware: default evaluated scope = `active_agents` when non-empty (else full catalog); `--all-catalog` overrides. State groups above are the source of the READY/ACTIVE definition reused here. **No change needed** (see consistency note below). |
| Live board at reconcile time | cmo/cs/ux hold **no** READY/ACTIVE tasks (ux's only task is CLOSED) — so under the new rule they are excluded from ceremonies *today*, and join automatically the moment SM/PO assigns them ready work. |

Net diagnosis: the R4 gap was real but narrower than "static lists vs subset".
The runtime filter in `ceremony.sh` already intersected with `active_agents`
for the three fired ceremonies; what disagreed were (1) the **declared**
lists (schedule.json/template/static constants still naming on-demand roles
unconditionally, which resume-reconstruction and workload scope do not see),
(2) the **empty-intersection fallback** resurrecting the full roster, and
(3) the **absence of the dynamic on-demand join**. The fix removes the
duplicated static derivation and makes the declared rule the enforced rule.

## Reconciliation table (per ceremony)

Rosters are the unchanged type rosters. "Before (effective, core-11 runtime)"
is what the old `ceremony.sh` filter actually produced; "After" is the new
rule under the same core-11 subset. The on-demand join condition is per-role
and independent (each listed role joins iff it holds a READY/ACTIVE task).

| Ceremony (`schedule.json` name → runner name) | Type roster (unchanged) | Before: declared list | Before: effective under core-11 | After: rule applied | On-demand join condition |
|---|---|---|---|---|---|
| `micro_sync` → `micro_sync` (1 h, job 3001) | dev, qa, tech-lead, devops, sm | same 5 | same 5 (all active) | **5** (unchanged membership; now derived) | none — no on-demand member in roster |
| `sprint_cycle` → `sprint_cycle` (8 h, job 3002) | po, **ux**, tech-lead, dev, qa, sm | 6 incl. ux unconditionally | 5 (ux filtered out by runtime gate; declared list disagreed) | **5 + ux iff ux holds READY/ACTIVE work** | ux-agent: ≥1 task in `SPRINT_BACKLOG_REFINEMENT`/`IN_PROGRESS`/`DEV_EXECUTION` |
| `executive_board_review` → `exec_review` (24 h, job 3003) | ceo, **cmo**, **cs**, security, agentops | 5 incl. cmo/cs unconditionally | 3 (ceo, security, agentops) | **3 + cmo iff ready/active + cs iff ready/active** (independent) | cmo-agent / cs-agent: same READY/ACTIVE test, each evaluated separately |
| `research_spike_review` → (optional, in-band) | chief-scientist, research-scientist | 2 | n/a — `ceremony.sh` had no roster for this name | **2** (both active; lib now resolves the name) | none — no on-demand member |
| `update_check` → job 3004 wrapper (not `ceremony.sh`) | sm | 1 | n/a — separate wrapper | **1** (lib resolves same rule if invoked by name) | none |

Leader mapping (ceremony-run.sh) is **not** a participant list and is
unchanged: micro/sprint led by `sm-agent`, exec by `ceo-agent`. A leader
invokes the ceremony open/close regardless of participant derivation; if a
future subset excluded a leader from participants, the leader would still
lead (role ≠ membership) — and the subset owner (CEO/SM) should treat a
leader-less roster as a subset misconfiguration, now visible as `[]` instead
of being papered over by roster resurrection.

## Mechanism (smallest)

- **New `scripts/lib/ceremony-participants.sh`** — sourceable
  `ceremony_participants <project_root> <ceremony_name>` (hooks pattern,
  cf. `lib/estimation-hook.sh`), printing the derived JSON participant list.
  Single home for the type rosters + the rule; accepts both runner names
  (`exec_review`) and schedule names (`executive_board_review`,
  `research_spike_review`, `update_check`).
- **`scripts/ceremony.sh`** — static lists + inline filter replaced by a
  call to the lib (sibling copy first, else project copy — ceremony-run.sh
  hook-sourcing precedent). Missing lib ⇒ `[]` + stderr WARN (never a
  stale roster). `start`/`end`/`status`, watchdog, and logging untouched.
- **`templates/schedule.json`** — new `cadence_participants_rule` field
  documenting the rule next to `active_agents` (JSON has no comments).
- **`specs.md` §9.4** — one-line item 6 recording the rule + pointers.
- **Runtime mirror (local only, gitignored, not in PR):**
  `.agile_system/schedule.json` gains the same `cadence_participants_rule`
  field post-merge; `active_agents` (core-11) is unchanged.

No scheduler changes (jobs 3001–3004 untouched), no live ceremony fired,
no board/OKR/sync writes (CEO closes #90 after merge).

## Workload-script consistency note

`workload-continuity.js` is already subset-aware and is **unchanged**:
its default evaluated scope is exactly `active_agents` (core-11), so the
starvation table and resume-reconstruction hydration agree with each other.
One deliberate asymmetry remains, now documented rather than accidental:
when an on-demand role (cmo/cs/ux) gains ready work it **joins the ceremony**
(new rule) but does **not** enter the workload script's default scope — SM
sees it via `--all-catalog`. Widening the default workload scope to
"active ∪ on-demand-with-ready" would change the script's evaluated-scope
contract (and its tests) and is left as a CEO/SM follow-up decision, not
smuggled into this reconciliation.

## Tests

`scripts/test/ceremony-launch-test.sh` case 20 (TASK-C7-28):

- lib sourced directly: core-11 filtering (ux/cmo/cs out; micro unchanged),
  on-demand join with ACTIVE (ux/DEV_EXECUTION) and READY
  (cs/SPRINT_BACKLOG_REFINEMENT) work, exclusion for upstream-only
  (cmo/ROADMAP_BUILDING) and CLOSED-only work, empty-`active_agents` =
  full roster, `executive_board_review` alias, research/update rosters,
  unknown name = `[]`, empty intersection = `[]` (no resurrection),
  missing board = intersection only.
- integration: `ceremony.sh start exec_review` on a fixture writes the
  derived participants (cs in, cmo out) into `ceremony_state.json`;
  `end` returns IDLE.
- `scripts/test/workload-continuity-test.js` re-run unchanged (subset
  semantics untouched).

Honest scope note: the derivation is unit-tested via the extracted
sourceable lib function (not by firing a live ceremony); the only
ceremony-level assertion is the fixture `start`/`end` integration above.
