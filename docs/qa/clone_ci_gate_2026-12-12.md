# Clone-CI Gate — First Run Report (TASK-C7-24)

- **Date:** 2026-12-12
- **Task:** TASK-C7-24 (issue #86) — Clone-CI standing gate: fresh-clone full-suite run + report (sprint-review carryover; enabler TASK-C7-06 made the sync + mission suites fixture-portable)
- **Gate script:** `scripts/clone-ci-gate.sh` (this PR; not present in the base clone below — see Re-run)
- **Ref gated:** `origin/main`
- **Base SHA:** `736a6e19280039a6518a08c952ece0936e5892c4` (short `736a6e1`)
- **Environment:** Moto G84 / Termux (Android), node v26.14.0, bash 5.3.15, GNU timeout
- **Invocation (exact):**

  ```bash
  bash scripts/clone-ci-gate.sh --ref origin/main --keep \
    --log-dir /data/data/com.termux/files/usr/tmp/clone-ci-logs-final-20261212
  ```

  (`--keep`/`--log-dir` were used only to retain per-suite logs for this report; the standing-gate form is plain `bash scripts/clone-ci-gate.sh --ref origin/main`.)

## Overall verdict: PASS

**23 / 23 suites passed, 0 failures, 0 runtime-state violations, total gate duration 222 s** (depth-1 clone + all suites; per-suite timeout 180 s). The gate script exited 0.

Base-SHA note: work on this task started at `b251539` (main at spawn). During the task `origin/main` advanced by four merged PRs (#128, #129, #132, #134) to `736a6e1`. The numbers below are from the run against `736a6e1` — current main at run time, per the task's `@b251539+` instruction — not from the earlier base. (An earlier development run against `b251539` is described under Findings F1; it is not the source of the table below.)

## What the gate proves

1. **Fresh clone, depth 1, at the resolved SHA** (`git rev-parse HEAD` verified == resolved SHA; `.git/shallow` present).
2. **Runtime-state absence:** `.agile_system/board.json`, `telemetry.json`, `okrs.json`, `prs-merged.json`, `ceremony_state.json`, `ceremony_run_marker.json`, `estimation_calibration.json`, `schedule.json`, `workflows.json` — all absent in the clone, as expected (`.agile_system/*` is gitignored runtime state). The sole tracked exception, `.agile_system/github-project.json` (instance SSOT config), is present. Clone working tree clean at start.
3. **Every suite in `scripts/test/` ran in the clone** (`*.js` via `node`, `*.sh` via `bash`), each under a 180 s timeout, with no credentials in the suite environment (credential-shaped vars unset; suites stub `gh` themselves per TASK-C7-06). The two board-dependent suites (`github-project-sync-test.js`, `generate-mission-page-test.js`) printed `mode=fixture` — in a clone with no board they took their fixture path, which is exactly the C7-06 behaviour this gate exists to stand guard over.

## Per-suite results (this run, base `736a6e1`)

Mode is the suite's own `[mode]` banner where printed; `fixture-implicit` = hermetic-by-construction suite (temp-dir fixtures / stubs) with no banner. Checks = suite-reported count (`DONE pass=` / `RESULT: PASS=`) where printed, else the gate's marker count (`✓` lines); `n/a` = suite prints only `VERIFIED_PASS` (exit code remains authoritative).

| Suite | Mode | Checks | Duration (s) | Result |
|---|---|---|---|---|
| agent-env-test.sh | fixture-implicit | 51 | 11 | PASS |
| ast-pruner-test.js | fixture-implicit | 13 | 1 | PASS |
| atomic-io-test.js | fixture-implicit | n/a (VERIFIED_PASS) | 1 | PASS |
| ceremony-launch-test.sh | fixture-implicit | 253 | 113 | PASS |
| check-updates-pr-test.sh | fixture-implicit | 72 | 11 | PASS |
| control-tower-atomic-test.js | fixture-implicit | n/a (VERIFIED_PASS) | 1 | PASS |
| dag-validator-test.js | fixture-implicit | 4 | 0 | PASS |
| escalation-router-test.js | fixture-implicit | 7 | 1 | PASS |
| estimation-calibration-test.js | fixture-implicit | 33 | 4 | PASS |
| event-store-test.js | fixture-implicit | 8 | 1 | PASS |
| feedback-ingest-test.sh | fixture-implicit | 75 | 16 | PASS |
| gauntlet-log-test.js | fixture-implicit | 15 | 0 | PASS |
| generate-mission-page-test.js | fixture | 46 | 2 | PASS |
| git-snapshot-test.js | fixture-implicit | 36 | 2 | PASS |
| github-app-token-test.js | fixture-implicit | 37 | 1 | PASS |
| github-apps-create-test.js | fixture-implicit | 16 | 1 | PASS |
| github-apps-status-test.js | fixture-implicit | 17 | 0 | PASS |
| github-project-sync-test.js | fixture | 79 | 1 | PASS |
| install-formats-test.sh | fixture-implicit | 67 | 16 | PASS |
| merge-orchestrator-test.js | fixture-implicit | 25 | 26 | PASS |
| sandbox-exec-test.sh | fixture-implicit | 62 | 7 | PASS |
| telemetry-derive-test.js | fixture-implicit | 40 | 1 | PASS |
| workload-continuity-test.js | fixture-implicit | 14 | 2 | PASS |

Total: **23 passed / 23 total**, summed checks = 970 (where counted), gate wall-clock 222 s.

## Failures

None in the gated run. The gate exited 0 (`verdict=PASS`).

## Findings and gaps (QA debt candidates — not fixed in this task)

- **F1 (gate-design finding, resolved in this PR; no suite changed):** the first development version of the gate ran suites under a strict `env -i` allowlist. That variant failed `ceremony-launch-test.sh` by TIMEOUT (180 s, stuck after §16 with 121 checks passed). Root cause, proven by isolation: §16 invokes `ceremony.sh project end` with no timeout, and `ceremony.sh` calls the real `termux-notification`; under `env -i` the `termux-api` broadcast handshake never returns (live env: ~1 s; scrubbed env: >20 s and indefinitely orphaned). The same suite under the live env passes in 112 s. Fix adopted in the shipped gate: suites inherit the caller env **minus credential-shaped variables**, plus a gate stubbin (first in PATH) with a no-op `termux-notification` stub — device notification is not under test, and suites that stub it themselves still win. Repro of the underlying hazard: `timeout 20s env -i PATH="$PATH" HOME="$HOME" PREFIX="$PREFIX" termux-notification --title x --content y` → timeout; without `env -i` → exit 0 in ~1 s. Residual suite-level observation for the CEO (not this task): `ceremony-launch-test.sh` §16's unwrapped `ceremony.sh end` call depends on a device binary returning promptly.
- **F2 (watch item):** `ceremony-launch-test.sh` is by far the longest suite — 113 s here, ~63% of the 180 s per-suite budget (next longest: merge-orchestrator 26 s). The gate is green today, but device load variance could push this one suite over budget and fail the gate spuriously. Candidate future task (CEO-owned): split the ceremony suite, or rule on a per-suite budget exception — do not silently raise the gate timeout.
- **F3 (minor):** `atomic-io-test.js` and `control-tower-atomic-test.js` print only `VERIFIED_PASS` with no numeric check count, so the gate reports `checks=n/a` for them. Exit-code gating is unaffected; adding `RESULT: PASS=n` lines to those suites is optional polish.
- **F4 (minor):** only the two C7-06 board suites print an explicit `[mode]` banner. All other suites are hermetic by construction (headers document temp fixtures/stubs), reported here as `fixture-implicit`. No suite attempted live/network access in this run; token-shaped env vars were absent from every suite process.

## Repro

```bash
# Standing gate (default ref = origin/main):
bash scripts/clone-ci-gate.sh

# Pin the exact base gated for this report:
bash scripts/clone-ci-gate.sh --ref 736a6e19280039a6518a08c952ece0936e5892c4

# PR-head form (what tech-lead re-runs to approve this PR):
bash scripts/clone-ci-gate.sh --ref origin/agent/dev-agent/TASK-C7-24

# Inspect a single suite in a fresh clone:
bash scripts/clone-ci-gate.sh --ref origin/main --keep
# → prints clone=… path; then, e.g.:
#   (cd <clone> && node scripts/test/github-project-sync-test.js)
```

Exit codes: `0` all suites pass; `1` any suite FAIL/TIMEOUT or runtime-state violation; `2` usage/clone/preflight error.

## Standing-gate wiring (this PR)

- **QA duty** documented in `templates/skills/testing_skills.md` (§ Clone-CI Standing Gate): QA runs `clone-ci-gate.sh` before approving framework PRs and at least weekly; a non-zero exit blocks sign-off and is filed as QA debt with repro, never silently waived.
- **Sync whitelist:** `scripts/check-updates.sh` `known_script()` enumerates script basenames, so `clone-ci-gate.sh` was added there (verified: `grep -n clone-ci-gate scripts/check-updates.sh`). Spot check: `check-updates-pr-test.sh` passes in the dev worktree with the new whitelist entry (65 checks at worktree base `b251539`).

## Files changed by this task

- `scripts/clone-ci-gate.sh` — the gate (new).
- `docs/qa/clone_ci_gate_2026-12-12.md` — this report (new).
- `templates/skills/testing_skills.md` — QA standing-gate duty bullet.
- `scripts/check-updates.sh` — `clone-ci-gate.sh` added to `known_script()` whitelist.

No board edits (CEO closes TASK-C7-24 after merge). No unrelated suites were modified; F1–F4 are reported above for CEO task creation, per the task's STOP rule.
