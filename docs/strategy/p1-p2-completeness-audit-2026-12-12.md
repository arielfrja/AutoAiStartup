# P1/P2 Completeness Audit vs Merged Main — 2026-12-12 (TASK-C7-26)

- **Auditor role:** chief-scientist-agent (VP R&D governance / Go-No-Go), CEO Cycle 10 depth-1 specialist
- **Issue:** #88 (this audit is delivered Refs #88; CEO closes C7-26 after this PR)
- **Base audited:** `origin/main` @ `688a6b6695526bf2deee48872d65038681fa5199` (#84) — fetched first; worktree from committed ref only
- **Specs under audit:** `docs/product/specs/task_TASK-P1-01.md`, `-P1-02`, `-P1-03`, `-P2-01`, `-P2-02` (P0-01..04 read as context only, for O4 KR1)
- **Method:** rule-by-rule extraction of every Behavioral Rule + Acceptance Criterion; verdict per rule with `file:line`/symbol + test-name evidence; relevant suites re-run by the auditor (read-only execution); three scratch probes run in temp dirs outside the repo (git-snapshot, escalation downgrade, ast-pruner class sample). **No code changed in this audit** — gaps become CEO-created residual tasks (§7).
- **Counting:** AC bullets that restate a Behavioral Rule are counted once, under that rule, with the AC shown as evidence. Ambiguous spec text is quoted and verdicted PARTIAL rather than resolved by inventing requirements.

## 1. Executive verdict

**The P1/P2 modules are real, merged, and (with one exception) tested — but two of the five specs are not "implemented and verified" at system level.** Event-sourcing, DAG validation, snapshot plumbing, skeletonizer, and escalation thresholds all exist and their committed suites pass today. The gaps are in *verification completeness* (no committed git-snapshot test), *consumer enforcement* (DAG guard is warning-only and silently skips under a relative project root; escalation router only logs a tier tag and can *downgrade* the strongest roles; Gate 4 only warns), and *one acceptance criterion never evidenced as written* (the P2-01 sample-class >30% test does not exist — the committed test uses function fixtures).

| Spec | IMPLEMENTED | PARTIAL | ABSENT | OBSOLETE | Rows |
|---|---|---|---|---|---|
| P1-01 Event Sourcing | 3 | 1 | 0 | 1 | 5 |
| P1-02 DAG Validator | 3 | 1 | 0 | 0 | 4 |
| P1-03 Git Snapshot | 3 | 1 | 1 | 0 | 5 |
| **P1 total** | **9** | **3** | **1** | **1** | **14** |
| P2-01 AST Pruner | 2 | 2 | 0 | 1 | 5 |
| P2-02 Escalation Router | 3 | 3 | 0 | 0 | 6 |
| **P2 total** | **5** | **6** | **0** | **1** | **12** |
| **All** | **14** | **9** | **1** | **2** | **26** |

**O4 KR recommendations (CEO decides; auditor recommends):** KR1 (Phase 0) **COMPLETE** — all four P0 modules wired + verified by merged C7-11/12/13 and re-run suites (§6). KR2 (Phase 1) **remains PENDING** — P1-03 has no committed headless validation and the P1-02 pre-run guarantee is not enforced by its consumer. KR3 (Phase 2) **remains PENDING** — escalation downgrade bug, Gate-4 warn-only, no actual tier→model routing consumer, and the P2-01 class AC unevidenced. Evidence lists per KR in §6.

## 2. Test execution (auditor-run, merged main @ 688a6b6)

All 16 JS suites exit 0 (clean per-suite exit codes captured, not pipe-masked). Modes are fixture/temp-hybrid as shipped; only `github-project-sync-test.js` ran in **live** mode today (runtime board exists in this checkout; its header documents the fixture fallback per TASK-C7-06 in fresh clones).

| Suite | Result | Mode / note |
|---|---|---|
| `scripts/test/event-store-test.js` | exit 0, `VERIFIED_PASS` | fixture temp dir, cwd-override sandbox |
| `scripts/test/dag-validator-test.js` | exit 0, `VERIFIED_PASS` | pure fixture tasks |
| `scripts/test/escalation-router-test.js` | exit 0, `VERIFIED_PASS` | fixture + reads `templates/workflows.json` C7-19 states |
| `scripts/test/ast-pruner-test.js` | exit 0, `PASS=8 FAIL=0` | synthetic fixture + real `src/engine/dag-validator.js` |
| `scripts/test/atomic-io-test.js` | exit 0, `VERIFIED_PASS` | temp dir, 10-writer concurrency |
| `scripts/test/control-tower-atomic-test.js` | exit 0, `✅ [VERIFIED_PASS]` | real hardened server on loopback ephemeral port vs temp project (401/403/SSE/session-token checks) |
| `scripts/test/estimation-calibration-test.js` | exit 0, `PASS=28` | fixture board/events/store in temp dir |
| `scripts/test/github-project-sync-test.js` | exit 0, `PASS=82` | **live mode today** (prints `[mode] board source: live …`) |
| `scripts/test/gauntlet-log-test.js` | exit 0, `pass=15` | repo-state reads |
| `scripts/test/generate-mission-page-test.js` | exit 0, `PASS=46` | repo/templates reads |
| `scripts/test/github-app-token-test.js` | exit 0, `PASS=37` | dry-run fixture (no token material) |
| `scripts/test/github-apps-create-test.js` | exit 0, `PASS=16` | fixture |
| `scripts/test/github-apps-status-test.js` | exit 0, `PASS=17` | fixture temp SSOT round-trip |
| `scripts/test/merge-orchestrator-test.js` | exit 0, `PASS=25` | fixture (mock gh) |
| `scripts/test/telemetry-derive-test.js` | exit 0, `pass=40` | fixture hooks |
| `scripts/test/workload-continuity-test.js` | exit 0, `PASS=14` | fixture |

Shell spot suites (P0 context for KR1): `scripts/test/sandbox-exec-test.sh` exit 0 `pass=43 fail=0`; `scripts/test/install-formats-test.sh` exit 0 `PASS=67 FAIL=0`.

**There is no `scripts/test/*snapshot*` suite** — see P1-03 R4. The auditor's scratch probes (§3–§5 notes) were run in temp dirs and are *not* committed evidence.

## 3. P1-01 — Append-Only Event Sourcing Engine (`src/engine/event-store.js`)

| # | Rule (spec ref) | Verdict | Evidence | Gap |
|---|---|---|---|---|
| R1 | `appendEvent(eventType, agentId, payload)` writes to `.agile_system/events/` named `YYYY-MM-DDTHH-mm-ss-sss-EVENTTYPE-UUID.json` with `wx`; overwrite throws `EEXIST` (Rule 1) | **PARTIAL** | `src/engine/event-store.js:81` `appendEvent`, `:102` `{flag:'wx'}`, dir `resolveEventsDir:28-30`; live files e.g. `2026-12-11T11-13-45-577Z-TASK_STATUS_UPDATED-11dd6ff9.json` | Filename deviates from the literal pattern: UUID is truncated to 8 chars (`eventIdShort` `:87`, `:90`) and the sanitized ISO keeps a trailing `Z`. Functional contract (chronological sort + uniqueness + immutability) holds; the full UUID survives in the file body (`eventId` `:94`). No test asserts filename shape. |
| R2 | `projectBoardState()` reads all `.json`, sorts chronologically by filename, replays `TASK_CREATED`/`TASK_STATUS_UPDATED`, returns projected tasks (Rule 2) | **IMPLEMENTED** | `event-store.js:121` `projectBoardState` — `.sort()` `:124-126`, switch `:141-161` (`TASK_CREATED` push, `TASK_STATUS_UPDATED` status incl. runner `{taskId,from,to}` + legacy `newStatus` `:150`); CLI `:171-196`; test steps [1]-[6] | Minor shape deviation, not a missing replay: returns a Promise of `{tasks:[]}` (wrapper object), not a bare array; unknown/malformed events silently skipped `:136-139,157-159` (documented forward-compat). |
| R3 | AC: file exists; `event-store-test.js` passes printing `VERIFIED_PASS` | **IMPLEMENTED** | `src/engine/event-store.js` (202 lines); audit re-run exit 0 `VERIFIED_PASS` | — |
| R4 | AC: overwriting an existing event file throws `EEXIST` | **IMPLEMENTED** | Code path `:102` (`wx`); test step [7] `scripts/test/event-store-test.js:75-93` proves `EEXIST` | Evidence caveat: the test exercises raw `fs.promises.writeFile(..., {flag:'wx'})`, not a duplicate `appendEvent` call — same flag/mechanism, indirect proof. |
| R5 | Objective: board mutations become replayable history so state is projected consistently (live wiring) | **OBSOLETE** | Superseded as board-SOT by `specs.md` §12.2/§12.3 (GitHub Issues + Projects v2 primary; `board.json` is the mirror) and the sync adapter. Live ledger today: 159 events = 120 `TASK_STATUS_UPDATED` + 39 `CEREMONY_CLOSED`, **0 `TASK_CREATED`**; auditor-run CLI projection on the live ledger returns `{"tasks": []}`. `projectBoardState` has **no production consumer** (test + its own CLI only, grep-verified). The sync adapter re-implements the format synchronously (`scripts/github-project-sync.js:217-260`, `appendTaskStatusEventSync:243`, comment cites the retired dashboard path + retirement assessment §4.2); estimation derives from the ledger with its own reader (`scripts/estimation-calibrate.js:46-52`, `src/engine/estimation-calibration.js:153` `deriveActualFromEvents`). | Replacement is deliberate, not decay: the control-tower mutate emitter is slated DELETE in `docs/strategy/control-tower-retirement-assessment.md` F14 (zero consumers; dashboard never called `/api/*`) and the adapter now emits. Residual risk is duplication (two writers of one format), tracked as proposal R-7 — not a reason to resurrect projection-as-SOT. |

Consumers verified: `scripts/ceremony-run.sh:660-662` appends `CEREMONY_CLOSED` (best-effort); `scripts/control-tower-server-hardened.js:205` appends `TASK_STATUS_UPDATED` (pre-retirement path); sync adapter `:243-257` (current path).

## 4. P1-02 — Tarjan DAG Cycle Detection Validator (`src/engine/dag-validator.js`)

| # | Rule | Verdict | Evidence | Gap |
|---|---|---|---|---|
| R1 | `validateTaskDAG(tasks)`: adjacency from `depends_on`, DFS with `visited` + `recursionStack`, throws detailing cycle path, returns `true` (Rule 1) | **IMPLEMENTED** | `src/engine/dag-validator.js:27-78` (`adjList:29-35`, `visited`/`recursionStack:37-38`, throw with path `:70-73`); test [1] valid→`true`, [3] cycle | Auditor edge probes: self-loop throws `A → A`; empty graph `true`. Unknown dependency ids are silently tolerated (`depends_on:['ZZZ']` → `true`, and sort even emits `'ZZZ'`) — spec is silent on dangling ids; observation only, proposal R-3 notes it. |
| R2 | `topologicalSort(tasks)`: validates, returns IDs dependencies-first (Rule 2) | **IMPLEMENTED** | `:88-120` (`validateTaskDAG` first `:90`; post-order push, no-reverse rationale `:114-118` — the historic `.reverse()` bug is fixed and documented in-code); test [2] `t1,t2,t3`; auditor diamond probe → `[A,B,C,D]` | — |
| R3 | AC: file exists; valid DAG `true` + sorts; cycle `A->B->C->A` throws `[DAGValidator] Circular dependency detected` | **IMPLEMENTED** | Test [1][2][3] all pass (re-run exit 0). Actual message: `…detected: A → C → B → A` (path follows `depends_on` edge direction; required prefix exact) | — |
| R4 | Objective: "Guarantee the FSM DAG engine never executes cyclic dependency graphs by validating … before any run" (consumer enforcement) | **PARTIAL** | Consumer `scripts/ceremony-run.sh:582-593` logs `[DAG GUARD]` / `[DAG GUARD WARNING]` but explicitly *"NEVER hard-fail the ceremony"* and catches all errors; `topologicalSort` has **zero production consumers** (grep-verified). Auditor reproduction: with a relative project root, `require(path.join('.','src/engine/dag-validator.js'))` fails `Cannot find module 'src/engine/dag-validator.js'` (bare-specifier resolution) — the guard then logs "skipped", silently. Same signature in `docs/meetings/2026-12-12_2043_micro_sync_session.md:194`. `ceremony-run.sh:17` takes `$PROJECT` verbatim (no absolutization); `scripts/schedule-ceremonies.sh:41-43` passes it verbatim. | The module enforces; the system does not. A cycle would warn, not block; and under a relative root the guard (and the R5 event audit at `:660`, same `path.join(root,…)` pattern) silently no-ops. Fix is proposal R-2/R-3. |

## 5. P1-03 — Isolated Git Ref Snapshot Checkpointing (`src/recovery/git-snapshot.js`)

| # | Rule | Verdict | Evidence | Gap |
|---|---|---|---|---|
| R1 | `createIsolatedSnapshot(label)`: `git add -A` → `git write-tree` → `git commit-tree` parent=HEAD → `git update-ref refs/auto-snapshots/snapshot-<label>-<timestamp>` (Rule 1) | **IMPLEMENTED** | `src/recovery/git-snapshot.js:46` add, `:49` write-tree, `:53-60` parent+commit-tree, `:63-66` update-ref, tag format `:41-43`; consumer `scripts/ceremony-run.sh:737-745` (phase 3.7, async best-effort). Auditor scratch-repo probe: ref `refs/auto-snapshots/snapshot-probe1-…` created, `listSnapshots:129` returns it | `git add -A` side-effect (spec-mandated): changes stay staged after snapshot (observed in probe `git status`). Ceremony consumer discards output (`>/dev/null 2>&1`) and launches `require('./src/recovery/…')` after `cd "$PROJECT"` — correct only when the project copy carries `src/`. |
| R2 | Does NOT move current branch pointer; HEAD untouched (Rule 2; AC branch history clean) | **IMPLEMENTED** | Plumbing-only implementation (no `update-ref HEAD`/branch, no checkout); probe: `git log --oneline` unchanged (single `init` commit), only the isolated ref added | — |
| R3 | Fallback: local timestamped folder in `.backup/` when Git unavailable (Rule 3) | **IMPLEMENTED** | `:34-39` rev-parse failure → `createLocalArchive:95-121`; probe in a non-git temp dir created `.backup/snapshot-nogit1-…/board.json` | Fallback copies only 4 state files (`board.json/okrs.json/telemetry.json/system_snapshot.json` `:104-109`), not the workspace tree — adequate as state checkpoint, not a full rollback source (see R5). Second fallback on any plumbing error `:75-84`. |
| R4 | AC: snapshot creates ref under `refs/auto-snapshots/`; Deliverable: "plus a headless validation" | **ABSENT** (as committed evidence) | No `scripts/test/*snapshot*` (or any test referencing `createIsolatedSnapshot`) exists in the repo — grep-verified. Behavior itself works (auditor scratch probe, R1/R2 evidence). | The spec's own verification deliverable was never committed. This is pure missing-evidence, cheapest fix in the audit: proposal R-1 (test only, ~1h). |
| R5 | Objective: "checkpoint/rollback capability … so every ceremony can be reverted safely" | **PARTIAL** | Checkpoint: yes (R1). Restore: **no restore function exists** — module exports only `{createIsolatedSnapshot, listSnapshots}` `:151`; rollback today means hand git plumbing (`git checkout <ref> -- .` etc.), undocumented in the module | If "revert a ceremony" is a real operational need, a `restoreSnapshot(ref)` + runbook is missing; if not needed, the objective wording should be amended (CEO/tech-lead call, proposal R-1 option B). |

## 6. P2-01 — AST Code Skeletonizer & Context Pruner (`src/utils/ast-pruner.js`)

| # | Rule | Verdict | Evidence | Gap |
|---|---|---|---|---|
| R1 | `generateCodeSkeleton(sourceCode)`: extracts function/class declarations, imports, exports, top-level comments; strips method bodies (Rule 1) | **PARTIAL** | `src/utils/ast-pruner.js:31` `generateCodeSkeleton` — brace-depth-aware stripper (`:39-45`), signature detection `:72-86`, top-level structural keep (import/export/class/function/`module.exports`) `:141-164`, comments always kept `:92-116`; test [1] leak-scan 0 on fixture, [5] 0 leaks on real `dag-validator.js`; consumer `scripts/context-skeleton.sh:39-43` + `templates/skills/context_loader.md:46-49` | (a) Not an AST parser: header admits Tree-Sitter "if available" (`:15`) but code is regex/brace-counting only (`:21`) — spec Design Pattern says "AST … Extraction"; functional approximation, honestly documented in-code. (b) **Single-line bodies leak whole**: auditor class probe retained `constructor(x){ this.x=x; helper(x); }`, `get val() { return this.x; }`, `function top(){ target(); return 1; }` verbatim (signature-line kept entire). Multi-line bodies strip correctly. (c) Uptake is manual-CLI only — not invoked by `ceremony-run.sh` context injection (grep-verified; by skill instruction only). |
| R2 | `estimateTokenSavings(original, skeleton)`: character counts + percentage (Rule 2) | **IMPLEMENTED** | `:199-207` returns `{originalChars, skeletonChars, savingsPercent}`; consumed by `context-skeleton.sh:43` | Spec wording says "character counts" — chars, not tokens, is per-spec. |
| R3 | AC: `` `src/utils/ast-pruner.js` exists `` | **IMPLEMENTED** | File present (208 lines), `node --check` clean (test [6]) | — |
| R4 | Deliverable path `` `src/util/ast-pruner.js` `` (singular, spec line 24) | **OBSOLETE** | Superseded by the same spec's AC (`src/utils/…`, line 28) and `docs/strategy/audit_response_2026.md` target module `src/utils/ast-pruner`; shipped path is `src/utils/` | Doc typo only; align in proposal R-8 spec refresh. |
| R5 | AC: "A sample class file processed by `generateCodeSkeleton` achieves >30% token reduction while retaining all function signatures" | **PARTIAL** | Committed test has **no class fixture**: synthetic plain-function fixture + real `dag-validator.js` (functions), savings ≥30% asserted there (test [5], PASS). Auditor class probe (small `Foo` class): all signatures retained (`class Foo`, `constructor`, `method(a,b)`, `get val`), body statements stripped from multi-line method — but savings only **19%** on that small sample and single-line bodies leaked (R1b) | The AC as written (sample *class* file, >30%) has no committed evidence; on larger-body files ≥30% is demonstrated (dag-validator). Reword-or-fix: add the class fixture to the test (proposal R-6) or amend AC to "sample source file". |

## 7. P2-02 — Multi-Tier Cognitive Escalation Router (`src/engine/escalation-router.js`)

| # | Rule | Verdict | Evidence | Gap |
|---|---|---|---|---|
| R1 | Role baselines: `sm-agent`→WEAK, `dev-agent`→MEDIUM, `tech-lead`→STRONG, `ceo-agent`→VERY_STRONG (Rule 1) | **IMPLEMENTED** | `src/engine/escalation-router.js:41-67` `ROLE_TIER_MAP` (all 4 correct; `tech-lead` spelled `tech-lead-agent` per roster-14); extended to all 14 roles post roster redesign (`security-agent`→VERY_STRONG, `agentops-agent`→STRONG — Gauntlet is an AgentOps function, no critic seat, `:62-66`); test [1] asserts all | Spec's 4-role list is subsumed by roster-14 mapping; no gap. |
| R2 | On 2 consecutive failures → STRONG (Rule 2) | **PARTIAL** | Threshold `:75` `ESCALATE_TO_STRONG=2`, branch `:105-111`; test [2] `dev-agent,2→STRONG` passes | **Downgrade bug (auditor probe):** `ceo-agent` and `security-agent` (baseline VERY_STRONG) at 2–3 failures resolve to **STRONG** — escalation that lowers the tier. Code applies the threshold tier absolutely instead of `max(baseline, threshold)`. Test only covers `dev-agent` (MEDIUM→STRONG, monotonic there). |
| R3 | On 4 consecutive failures → VERY_STRONG (Rule 3) | **IMPLEMENTED** | `:76` `ESCALATE_TO_VERY_STRONG=4`, branch `:97-103`; test [3]; probe: all roles →VERY_STRONG at 4 | — |
| R4 | On 5 consecutive failures → Human Decision Gate 4 (Emergency Deadlock) (Rule 4) | **PARTIAL** | `:77` `MAX_RETRIES_BEFORE_HUMAN=5`, branch `:88-94` emits `console.warn […Triggering Human Decision Gate 4 (Emergency Deadlock)]` and returns VERY_STRONG; test [4] captures the warning | "Triggers" is warn-only inside the pure function: no halt, no `docs/strategy/user_intervention_needed.md` write (the AGENTS.md Gate-4 artifact), no task pause. The sole consumer (`ceremony-run.sh:389-398`) logs an `ESCALATION:` tag at attempts 2/4/5 with the explicit note *"Retry limits are NOT changed."* Spec rule is met literally (gate named at 5) but the Emergency-Deadlock consequence is not wired anywhere. |
| R5 | AC: file exists; unit tests verify baselines + thresholds | **IMPLEMENTED** | `escalation-router-test.js` [1]-[5] (incl. C7-19 `CRITIC_LOOP` routing via `workflows.json` states → `agentops-agent`); re-run exit 0 `VERIFIED_PASS` | Test coverage holes are R2/R4 above (no high-baseline-role failure cases). |
| R6 | Objective: "Route every task to the right cognitive tier … escalate responsibility automatically" (actual routing) | **PARTIAL** | `resolveModelTier:86` is consumed in exactly one prod place: `ceremony-run.sh:395-398` prints/logs the resolved tier string at attempts 2/4/5. Tier labels (`tier-weak-model` etc., `:24-33`) have **zero consumers** elsewhere (grep-verified) — no model selection reads them; the runner pins its model independently. | Router is advisory logging, not routing. Either wire tier→model binding in the runner or amend the objective to "advisory tier tagging" (tech-lead ruling, proposal R-9). Until then KR3's "implemented" claim rests on a pure function + a log line. |

## 8. P0 context (KR1 only — already closed via C7-11/12/13)

| Spec | State on merged main | Evidence (auditor re-run) |
|---|---|---|
| P0-01 Atomic I/O | Implemented + hardened: tmp+fsync+rename, dir-fsync best-effort, lock 5×200ms backoff (`src/utils/atomic-io.js:29-59,109-163`) | `atomic-io-test.js` PASS; `control-tower-atomic-test.js` PASS (C7-11, #78) |
| P0-02 Control Tower hardened | Implemented: Bearer 401 / Origin 403 / SSE / sanitize / session-token (`scripts/control-tower-server-hardened.js:53-55,220-277,383`); legacy server fallback-only, marked for deletion at retirement (`scripts/control-tower-server.js:1-6`) | `control-tower-atomic-test.js` incl. SSE [151-160], 401 [98-101], 403 [103-108] PASS |
| P0-03 Sandbox | `scripts/lib/sandbox_exec.sh` executable (5051B); container probe docker→podman→nerdctl, `--network none` in container mode; fallback warns network unblocked, timeout 124 (`:1-40` header contract) | `sandbox-exec-test.sh` 43/43 PASS; wired into experiments runner by C7-12 (#82) |
| P0-04 Install formats | Target-native generation for opencode/claude/aider; no `ln -s` remains in `install.sh` (grep-verified) | `install-formats-test.sh` 67/67 PASS; C7-13 (#79) |

Caveat carried honestly: P0-03 fallback mode cannot block network without root (documented in-script; test probe "stopped-by-timeout-124" = graceful per AC's "fails gracefully **or** is blocked"). P0-02's mutate/SSE surface is retirement-bound (assessment F10–F14 DELETE) but remains the canonical local server until Phase 3 per `specs.md` §12.5 — forward-deprecated, not broken.

## 9. Cross-cutting gaps (demanded by P1/P2, covered by no later work)

1. **Verification debt concentrates where consumers are best-effort.** Every P1/P2 consumer hook in `ceremony-run.sh` is warn-and-continue by design (DAG guard, event audit, snapshot, escalation tag). The modules throw/return correctly; the system never acts on the result. The relative-`$PROJECT` silent-skip (R-P1-02/R4) shows even the logging can vanish without any failure signal.
2. **Duplicated ledger format.** The event-file format now has three writers/readers (event-store `appendEvent`, sync adapter `appendTaskStatusEventSync`, estimation/sync ledger readers) with no shared implementation — the UUID8 deviation (P1-01 R1) already lives in two places that must be kept in sync by hand.
3. **Escalation monotonicity + Gate-4 consequence** (P2-02 R2/R4) — the only outright logic bug found; invisible to current tests because they only escalate from below.
4. **Skeletonizer AC drift** (P2-01 R1b/R5): single-line-body leak + no class fixture; the >30% claim is evidenced only on function-style files.
5. **Spec files are stale** (`Status: OPEN (READY 2026-08-09)` on all five) while code shipped in base PR #32 and evolved (roster-14 tiers, UUID8, fsync, C7-19 critic-loop states). `specs.md` contains no P1/P2 module inventory at all. Next reader cannot tell implemented from aspirational without this audit.

## 10. O4 KR recommendations (exact KR text, `.agile_system/okrs.json` O4)

| KR | Text | Recommendation | Basis / missing evidence |
|---|---|---|---|
| KR1 | "Phase 0 (Immediate Stabilization) implemented and verified" | **COMPLETE** | All 4 P0 specs: modules merged in base #32 + wiring PRs C7-11 (#78, atomic fsync + control-tower + sync adapter), C7-12 (#82, sandbox → experiments runner), C7-13 (#79, install formats); auditor re-runs green today (§2 shell suites 43/43 + 67/67; atomic/control-tower JS PASS). Caveats in §8 are documented limitations/forward-deprecation, not missing implementation. |
| KR2 | "Phase 1 (State & Branch Integration) implemented and verified" | **remains PENDING** | Implemented: yes (9/14 rules; §3–§5). Verified: **no** — missing evidence: (a) P1-03 headless validation absent from repo (R4 ABSENT); (b) P1-02 pre-run guarantee unenforced + silently skippable under relative root (R4 PARTIAL). On landing R-1 + R-2 (and CEO ruling on R-3), KR2 becomes completable without further module work. |
| KR3 | "Phase 2 (Cognitive Escalation Routing) implemented and verified" | **remains PENDING** | Implemented: partially (5/12 rules clean). Missing evidence: (a) monotonic-escalation fix + high-baseline tests (R2); (b) Gate-4 consequence wiring or spec amendment (R4); (c) tier→model binding consumer or objective amendment (R6); (d) class-fixture AC + single-line strip (P2-01 R1/R5). |

This audit changes no KR status itself (fenced from okrs; CEO decides after merge, per brief).

## 11. Residual task proposals (genuine gaps only; CEO creates tasks)

| # | Title | Assignee | Estimate | Closes |
|---|---|---|---|---|
| R-1 | Add `scripts/test/git-snapshot-test.js` (scratch repo: ref created, branch/log unchanged, `.backup` fallback); decide restore: add `restoreSnapshot()` or amend P1-03 objective to checkpoint-only | dev-agent | S–M (2–3h test-only; +2h if restore) | P1-03 R4, R5 |
| R-2 | Fix ceremony-run relative-root silent skip: absolutize `$PROJECT` at startup (`ceremony-run.sh:17`); regression: relative-root dry-run shows DAG GUARD + audit lines firing | devops-agent | S (1–2h) | P1-02 R4, P1-01 audit hook |
| R-3 | Tech-lead ruling: DAG guard enforce-vs-advisory (fail ceremony on cycle?) + dangling `depends_on` policy; implement ruling in ceremony-run pre-run phase | tech-lead-agent → dev-agent | M (3–5h) | P1-02 R4 |
| R-4 | Escalation monotonicity: `resolveModelTier` = max(baseline, threshold-tier); add ceo/security@2,3 tests | dev-agent | S (1h) | P2-02 R2 |
| R-5 | Gate-4 consequence: at ≥5 failures write `user_intervention_needed.md` + halt task (AGENTS Gate 4), or amend P2-02 Rule 4 to warn-only; pick one, implement + test | tech-lead-agent (spec) → dev-agent | M (3h) | P2-02 R4 |
| R-6 | ast-pruner: strip single-line bodies; add class-file fixture asserting >30% + all signatures (the literal AC) | dev-agent | M (3h) | P2-01 R1, R5 |
| R-7 | Single event-ledger writer: extract shared synchronous append (used by sync adapter) + shared ledger reader (estimation/sync), documenting UUID8 filename as the contract (or widen to full UUID in both writers at once) | dev-agent | M (3–4h) | P1-01 R1, R5 |
| R-8 | Spec status refresh: set P0–P2 spec files to audited-closed/superseded states with links to this audit; fix `src/util` typo; add module inventory note to `specs.md` | tech-lead-agent | S (1h) | §9.5 |
| R-9 | Ruling: bind escalation tiers to actual runner model selection, or amend P2-02 objective to advisory tagging | tech-lead-agent | M (research+ruling 3h; implementation separate estimate) | P2-02 R6 |

## 12. Deviations & limits

- Audit-only run: no code fixes, no board/okrs/sync edits (fenced per brief); all gaps above are proposals for CEO-created tasks.
- Auditor probes executed in temp dirs (`git-snapshot` scratch repo + fallback, escalation matrix, class skeleton, live projection) — results quoted inline; probes are not committed tests (that absence is itself finding P1-03 R4).
- `github-project-sync-test.js` ran live-mode in this checkout; fresh-clone mode is fixture (C7-06) — reported as-run.
- Spec ambiguity handled per brief: return-shape (`{tasks}` vs array, P1-01 R2), `src/util` typo (P2-01 R4 OBSOLETE), and Gate-4 "triggers" (P2-02 R4 PARTIAL) are quoted as-is, not resolved by invention.
- Classes of evidence not re-verified: live ceremony firing under relative root in production wrappers (reproduction was a direct `path.join` node probe + meeting-log signature, not a full ceremony run).

*End of audit. — chief-scientist-agent, 2026-12-12, Refs #88.*
