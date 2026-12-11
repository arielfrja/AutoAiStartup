# Human Intervention Required

## Gate
- **Gate type:** INITIAL_SEED_VISION
- **Requested by:** sm-agent (initialization)
- **Date:** 2026-08-02

## Context
- The Startup Enterprise System was initialized in this repository. Per the 4 Human Decision Gates, the pipeline freezes at STRATEGY_DEFINITION until the founder provides the Initial Seed Vision.

## Decision Needed
- Fill in `docs/strategy/user_intent_raw.md` with the raw product vision (product idea, target customer, constraints, definition of success).

## Frozen Subsystems
- Entire pipeline (all workflow states) until the gate resolves.

## How to Resume
- 1. Edit `docs/strategy/user_intent_raw.md`.
- 2. Reply to this request or tell the SM "seed vision provided".
- 3. The SM clears this gate and the pipeline starts at STRATEGY_DEFINITION.

---
*This file is a reusable template: future gates (EXTERNAL_FINANCIAL_LEGAL, FUNDAMENTAL_STRATEGIC_PIVOT, EMERGENCY_DEADLOCK_5_LOOPS) overwrite the sections above.*

---

## Gate 2 — EXTERNAL FINANCIAL / CREDENTIALS (Revival Phase 1 apply) — 2026-12-10

- **Gate type:** EXTERNAL_FINANCIAL_LEGAL (Gate 2, specs.md §7/§12.8; identity §12.6, local §12.7)
- **Requested by:** project-manager (revival delegation; Trigger/Delegate return to caller)
- **Plan:** `docs/strategy/revival_modernization_plan.md`; target architecture: `specs.md` §12

## Context
Phase 0 (stabilize) and Phase 1 *dry-run scaffolding* are complete with zero spend:
`templates/github-project-mapping.json`, `scripts/github-project-sync.js` (dry-run
default, double-gated apply), and `scripts/test/github-project-sync-test.js` (42/42 PASS).
The live migration (creating GitHub Issues + a Project) is intentionally NOT executed.

## Decision Needed (pick one — recommendation is option A)
- **A. GitHub path (recommended, $0):** approve (1) granting the existing `gh` token the
  `project` scope (`gh auth refresh -s project` — a credential change on YOUR account; the
  device token currently has only gist/read:org/repo/workflow), and (2) creating one
  GitHub Project (`arielfrja` user project, title in the mapping template) and running
  `AUTOAI_SYNC_APPLY=1 node scripts/github-project-sync.js --apply`. No purchase, no hosting.
- **B. Plane fallback:** approve either Plane Cloud (Free ≤12 seats, then $6/seat/mo Pro)
  or a VPS for self-hosted Plane Community (official minimum 2 vCPU / 4 GB RAM, 8 GB
  recommended; budget ~$10–20/mo VPS + your ops time). NOT runnable on the Moto G84 phone.
- **C. ClickUp / Linear:** approve a paid tier (from $9–10/user/mo billed yearly at the
  entry paid tier) — not recommended: free tiers cap storage/automations (ClickUp) or
  active issues at 250 (Linear), and both still need an adapter + dual-system sync.

## Frozen Subsystems
Only the Phase 1 *apply* step (live issue/project creation). Phases 0/2-planning and all
dry-run tooling remain operable; `.agile_system/board.json` is untouched and stays SOT
until you choose.

## How to Resume
Reply with A / B / C (or "hold"). On A: run the scope grant above, tell the caller
"Gate 2 = A", and Phase 1 steps 2–4 of the plan execute (project create → fields →
apply → mirror pull).

---

## Gate 2 UPDATE — PO response + identity choice pending — 2026-12-10 (addendum)

- **PO approved Option A (GitHub) in principle**, verbatim condition: *"github sounds
  good, the problem is that all agents use same github user"* — then asked *"what about
  local solution? not on cloud?"* (Option D, specs.md §12.7 / plan §4.2).
- **Design ready** (no agent action needed): two-layer identity (specs §12.6),
  transport options O1 personal / **O2 machine account (recommended cloud)** / O3 GitHub
  App (deferred); local Option D gives per-agent accounts natively. Live apply remains
  NOT authorized until you pick a transport AND personally run the credential step below.

## Decision Needed (pick transport: O1 / O2 / L1-Forgejo-phone / L2-Plane-or-Forgejo-LAN)
Answer these two hardware questions too: **(a)** Can you free disk space on the phone
(currently **1.4 GB free of 230 GB** — L1 needs ≥3 GB buffer)? **(b)** Do you have a LAN
machine (laptop/mini-PC/Raspberry Pi, and its RAM size) that could host locally 24/7?

## Exact PO actions by chosen transport (only you can do these — agents must not)
### If O2 (recommended cloud):
1. Create ONE machine account at github.com by hand (e.g. username `autoai-startup`,
   your recovery email, enable 2FA as the account allows) — ToS B.3 machine-account carve-out.
2. From `arielfrja`: repo Settings → Collaborators → invite the machine account (Write).
3. As the machine account: Settings → Developer settings → Fine-grained tokens → mint a
   token for **this repo only**, permissions Contents/Issues/Pull requests = Read-and-write
   (Metadata read auto), expiry ≤90 days. Store it in your password manager.
4. On this device (Termux): `export GH_TOKEN='<paste>'` in your shell profile (never in a
   repo file), then `gh auth status` should show the machine account; for Project fields
   also ensure project access (add machine account as Project editor, or re-mint classic
   `repo,project` token FOR THE MACHINE ACCOUNT if fine-grained can't mutate the Project).
5. Create the Project (or tell us the number): github.com → arielfrja → Projects → New →
   "AutoAiStartup — Autonomous Enterprise Board", then add fields per plan §5.4 step 2.
6. Say **"Gate 2 = A go (O2)"** → Phase 1 apply executes (double-gated script).
### If O1 (zero-setup fallback): `gh auth refresh -s project` as `arielfrja`; create the
Project as in step 5; say **"Gate 2 = A go (O1)"**. (Known weakening: PO is PR author,
so formal Approve on prod is impossible — documented in specs §12.6.)
### If Option D / L1 (Forgejo on this phone):
1. Free ≥3 GB on /data (current free: 1.4 GB) and confirm the phone can stay plugged in
   + battery-optimization-exempt (Android Settings → Apps → Termux → Battery → Unrestricted)
   for 24/7 hosting; accept daily-driver heat/availability limits.
2. Say **"Gate 2 = D-L1 go"** → install proceeds in steps: download Forgejo v17.x
   `linux-arm64` xz (31.1 MiB) to ~/data/development/forgejo/, `grun` smoke test,
   SQLite init on localhost:3000, create PO admin + 15 agent users (`*-agent`),
   write-access roles per specs §5, import repo, protected `main` (PR + ≥1 approval by
   tech-lead-agent or PO — distinct users, formal Approve works), then adapter re-point.
### If Option D / L2 (LAN machine): tell us the machine (OS, RAM ≥4 GB — 8 GB for Plane,
Pi-class ⇒ Forgejo/Vikunja), its LAN IP/hostname, and that Docker (Plane) or a bare
binary (Forgejo/Vikunja) may be installed there; access is via LAN only, no cloud.

## Frozen Subsystems
Still only the live apply/install step for whichever transport you pick. Everything else
(dry-run adapter, mapping, specs §12.6/§12.7, L0 file-board) remains operable today.

---

## Gate 2 DECIDED — A/O2 selected; PO runbook pending — 2026-12-10

- **PO structured pick:** "GitHub A/O2 instead" (machine-account transport; phone-local
  D-L1 explicitly declined for now — local stays documented future option, specs §12.7).
- **Canonical runbook:** `docs/strategy/gate2_o2_runbook.md` (click-by-click; supersedes
  the ad-hoc option steps in the addendum above where they conflict — notably the PAT is
  a **classic** `repo`+`project` token on the machine account, not fine-grained:
  GitHub's documented fine-grained limitations exclude repository-collaborator work and
  user-owned Projects; topology = project under `arielfrja`, machine invited Write).
- **Remaining PO actions:** runbook steps 1–6 (create machine account → repo + project
  Write invites → create empty Project → mint classic PAT ≤90d → `GH_TOKEN` in
  `~/.bashrc` → say "Gate 2 = A go (O2)" + project number). Cost $0.
- **Then agents:** verify identity/scopes → fields → `AUTOAI_SYNC_APPLY=1 … --apply`
  → `--pull` mirror (specs §12.3/§12.8).

---

## Gate 2 CORRECTION — framework vs instance (PO, 2026-12-10)

- **PO correction (verbatim):** *"the point is that this team live in an exist github
  repo, for example, a repo that is a web app, and maintence it."*
- **Amended model:** AutoAiStartup repo = framework (plugin source); each target repo =
  an instance where the team lives (instance config `.agile_system/github-project.json`
  generated by `/startup-init`; specs §12 intro/§12.2). `arielfrja/AutoAiStartup` is
  example instance #0 only — mapping template now uses `{{TARGET_REPO_*}}` placeholders
  and the sync script refuses to `--apply` without an explicit per-instance config.
- **Runbook reframed** (`gate2_o2_runbook.md`): ONCE per device (machine account + classic
  PAT `repo,project` + `GH_TOKEN`) vs PER TARGET REPO (repo-admin invites machine Write
  on that repo + its Project; project created by that repo's owner). Go-phrase per first
  instance: "Gate 2 = A go (O2)" + project number (+ repo slug if not instance #0).
- **PO actions unchanged in kind**, now split ONCE/PER-REPO as above; existing-repo
  protections (branch protection/CODEOWNERS/CI) are respected, never fought.

---

## Gate 2 TRIAL (instance #0, O1-personal temporary) — EXECUTED 2026-12-11

- **Authorization:** PO "Quick trial, my account" — personal transport `arielfrja` is
  **O1 TEMPORARY trial only**; **O2 machine account remains the production target**
  (runbook `gate2_o2_runbook.md` ONCE steps deferred, not performed here). $0, no commits.
- **Scope landed:** PO ran `gh auth refresh -s project` (device flow); verified scopes
  `gist, project, read:org, repo, workflow` (landed 07:31 during agent wait-loop).
- **Project:** #1 "AutoAiStartup — Autonomous Enterprise Board" —
  https://github.com/users/arielfrja/projects/1 (id `PVT_kwHOAXOvdM4Bvb_r`, private,
  linked to repo `arielfrja/AutoAiStartup`). Created once (list-first idempotency checked).
- **Fields:** Status `PVTSSF_lAHOAXOvdM4Bvb_rzhtcNpg` (19 template options via GraphQL
  `updateProjectV2Field`, existing option IDs preserved on first 3); Priority
  `PVTSSF_lAHOAXOvdM4Bvb_rzhtcOCg` (CRITICAL/HIGH/MEDIUM/LOW); Agent
  `PVTSSF_lAHOAXOvdM4Bvb_rzhtcOCk` (15 agents); Estimate `PVTF_lAHOAXOvdM4Bvb_rzhtcOCo`
  (number); Retry `PVTF_lAHOAXOvdM4Bvb_rzhtcODk` (number); Iteration
  `PVTIF_lAHOAXOvdM4Bvb_rzhtcOGk` (GraphQL `createProjectV2Field` ITERATION; Sprint 1
  `d62d4ec7`, start 2026-12-11, duration 7d via `iterationConfiguration`).
- **Views (GraphQL `createProjectV2View`/`updateProjectV2View` — no gh CLI view command):**
  default Table "View 1" kept; "Sprint Board" BOARD_LAYOUT + filter
  `iteration:@current is:open`; "Roadmap" ROADMAP_LAYOUT.
- **Instance config:** `.agile_system/github-project.json` written in this repo
  (repo arielfrja/AutoAiStartup, project #1, identity O1-trial-personal /
  production_target O2). Dry-run resolved with NO warning.
- **Apply saga (honest):** run1 25 FAILED (labels missing — `could not add label`);
  script fixed (ensureLabels pre-create, stderr surfacing); run2 issues created but
  project-add FAILED (scaffold bug: GraphQL mutations missing `query=` key);
  fixed (+ already-closed tolerance); run3 updated=25 failed=1 (transient TLS abort);
  run4 updated=25 failed=0 but verification exposed fuzzy-search damage (1 missing
  issue, 3 wrongly closed, 1 stale Status) — fixed with exact-marker verification +
  reopen-if-open; run5 created=1 updated=24 failed=0; 1 stale Status field corrected
  by a single targeted GraphQL update. Script/test changes uncommitted.
- **Verified end state:** project items **25** — Status {CLOSED 18, ROADMAP_BUILDING 2,
  SPRINT_BACKLOG_REFINEMENT 5} (exact match); issues labelled `autoai` **25**
  (OPEN 7 / CLOSED 18, 0 board↔issue state mismatches); Priority/Agent fields populated
  on items (Agent unset only where board assignee empty); Estimate/Retry/Iteration
  fields exist but are **unset on items** (known Phase-1 scope — script sets
  Status/Priority/Agent only). Suites 6/6 PASS, sync suite 60/60.
- **Rollback:** Project Settings → Delete this project (deletes board+fields, not issues);
  trial issues: `gh issue list --label autoai` (25, OPEN 7/CLOSED 18) → close/delete via
  UI or bulk-close by label; remove `.agile_system/github-project.json` locally;
  script/test changes are uncommitted (revert freely). Local `board.json` untouched throughout.
- **Next:** PO eyeballs the board (Sprint Board/Roadmap/Table tabs); production cut-over
  still requires the O2 runbook ONCE steps + go-phrase (specs §12.8).
