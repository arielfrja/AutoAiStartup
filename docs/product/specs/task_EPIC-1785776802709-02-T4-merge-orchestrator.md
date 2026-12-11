# EPIC-1785776802709-02-T4 — Merge Orchestrator (branch fetch + shared-RAM context merge on task close)

- **Board task:** `EPIC-1785776802709-02-T4` · **Assignee:** tech-lead-agent (dev-agent implements) · **Estimate:** 4h
- **Split from:** T2 close (CEO Q6, 2026-12-11) — carries T2 AC(3)/(4) merge-on-close scope verbatim.
- **Interface source:** `experiments/prototypes/agent-env-spike/LAUNCHER-DESIGN.md` §"Merge orchestrator hook" +
  `scripts/agent-env.sh` branch-retention semantics (cleanup retains `agent/<agent>/<task>` in the source repo).

## Problem

The launcher retains per-task branches after env cleanup, by design, for a merge
orchestrator to consume. Nothing consumed them: branches orphan and worktree commits
reach `main` only via hand-made PRs. T4 is that consumer — run by SM at task/ceremony
close (ceremony invocation is a follow-up; this PR ships the CLI SM will call).

## Interface (v1)

```
node scripts/merge-orchestrator.js [--project-root <path>] [--task <id>] [--base main]
                                   [--repo <owner/name>] [--gh-bin <path>]
                                   [--token-file <path>]
  list                    (default, dry-run) retained branches × classification table
  open [--task <id>]      push ready branches + open PRs (NO merge)
  merge [--task <id>]     squash-merge APPROVED PRs only
  --apply                 required for any mutation (open/merge), plus env AUTOAI_ORCH_APPLY=1
```

Resolution: project root = `--project-root` or cwd; board = `<root>/.agile_system/board.json`;
SSOT repo = `<root>/.agile_system/github-project.json` `repo` (override `--repo`).
Base branch default `main`.

## Flow

1. **Discover** local branches `agent/<agent>/<task-id>` (shared `.git` refs).
2. **Classify** each (sequential order = branch name):
   - `merged` — PR state MERGED, or 0 commits ahead of base.
   - `stale` — no PR, 0 ahead, or board task missing.
   - `blocked` — board task exists but not CLOSED (and no `--task` override), content
     conflict vs base (`git merge-tree`), or shared-RAM conflict (below).
   - `no-pr` — ahead > 0, board CLOSED (or `--task` forced), no PR yet → ready for `open`.
   - `ready` — PR OPEN (mergeable pending approval check in `merge` mode).
3. **`open`** (apply only): for each `no-pr` branch in order — push with the **devops bot
   token** (minted in-process via `scripts/github-app-token.js`, SSOT key default),
   `gh pr create` titled `[<task-id>] <agent> work`, body referencing the task issue
   (exact `autoai_id:` marker lookup) and signed `— devops-agent (merge orchestrator)`.
   **STOP at the first conflict/blocked branch** — remaining branches untouched.
   Idempotent: existing PR for the head branch → skipped/reported.
4. **`merge`** (apply only): for each OPEN PR in order — require
   `reviewDecision=APPROVED` (tech-lead bot per ruleset); squash-merge with the devops
   token (`--delete-branch`), verify state MERGED. Non-approved PR = blocked → STOP.
   No approval ⇒ no merge, ever (ruleset backstop + orchestrator check).

## Identity model (deviation from LAUNCHER-DESIGN, justified)

The spike design assumed local merges into an integration branch. Production reality:
`main` is ruleset-gated (`main-bot-gated`, 1 approval). Therefore:

- **PR author/pusher/merger = `autoai-devops-agent[bot]`** (App 6165633, Contents:Write
  installation). Distinct from the work author agent (`dev-agent`, `qa-agent`, …) whose
  commits ride the branch — commit authorship stays the original agent's; the
  orchestrator is the *integrator*, which is devops' role in the §5 matrix.
- **Approver ≠ author holds:** tech-lead bot approves devops-authored PRs; devops may
  then merge its own PR after approval (GitHub allows: only *self-approval* is barred,
  and the approver is a different app identity). Verified live in Pilot 2 (PR #29:
  dev-authored → tech-lead APPROVED → devops merged) — same shape, author swapped to devops.
- Alternative (work-agent token authors the PR) rejected for v1: the orchestrator would
  need every agent's token at close time (15 credentials in one loop) vs one devops
  credential with the *least* surprising blast radius; authorship of commits still
  attributes the work agent.

## Shared-RAM context merge (v1: compute + classify; apply deferred)

Per-agent RAM lives at `.agile_system/agent_workspaces/<agent>/context.md` (shared file,
many task instances append). Board title scope ("shared-RAM context merge") is implemented
in v1 as a **pure append-only union computation** (`mergeRamSections(base, main, branch)`):

- Split markdown by `## ` headings; a section present in branch but not main (by heading
  *and* content vs base) is appended to main's version — clean union, classified
  `ram: union-available`.
- Same heading changed differently on both sides vs base → `ram: conflict` → branch is
  **blocked** (reported, never auto-resolved).
- **Deferred (v1.1, documented stub):** actually committing the union back onto the
  branch (checkout + devops-bot commit + push). V1 opens the PR as-is and reports
  `ram: union-available|conflict|none` per branch; SM/dev applies the union via the
  exported pure function result before requesting review when needed. Reason: rewriting
  task branches from the orchestrator before the PR/approval machinery is proven live
  would mix two failure modes; classification-first is the safe order.

## Conflict & safety policy

- Sequential processing, **stop-on-first-blocked** (content conflict, RAM conflict,
  non-approved in merge mode, any push/PR/merge refusal): report branch + verbatim
  reason, remaining branches untouched. Never force-push. Never auto-resolve content.
  Never merge without tech-lead approval present. Dry-run is the default for every mode;
  mutations need `--apply` **and** `AUTOAI_ORCH_APPLY=1`.
- Tokens: minted in-process per run (devops only), captured via env/credential-helper,
  never printed/stored/committed. Test seam: `--token-file` (fake token in tests) with
  `--gh-bin` stub — production path always mints via `github-app-token.js` + SSOT.

## Limits (v1)

- Local retained branches only (discovery scans local refs; fetch of unpushed remote
  branches is a SM/pre-step, documented not implemented).
- One PR per branch (`agent/<agent>/<task>`); multiple tasks on one branch unsupported.
- RAM union-commit deferred (above). Ceremony-run invocation deferred (follow-up after
  live proof — SM runs the CLI at close manually this cycle).
- Base branch is a single ref (`main` default); no integration-branch stacking.

## Acceptance evidence (fixture tests)

Temp fixture git repo (`agent/dev-agent/TASK-A` clean + RAM append, `agent/qa-agent/TASK-B`
content+RAM conflict, `agent/dev-agent/TASK-C` merged) + stub `gh` recording calls:
list classification; open dry-run pushes nothing; open apply pushes+creates once and
re-run is idempotent (existing PR seen); merge dry-run no-op; merge without approval
refused; merge with APPROVED succeeds; conflict branch blocked and later branches
untouched; RAM union/conflict pure-function cases.
