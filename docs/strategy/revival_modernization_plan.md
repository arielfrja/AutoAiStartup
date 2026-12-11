# REVIVAL / MODERNIZATION PLAN — AutoAiStartup

**Author:** project-manager (delegated revival; Trigger/Delegate return to caller, specs §1.2)
**Date:** 2026-12-10 · **Branch:** `develop` @ `afc7f45` (Trigger/Delegate protocol)
**PO directive:** "raise up this old project… integrate modern tools instead of things we
custom made, like Jira or one of its alternatives (ClickUp, Plane…). We created a lot of
self-created things here that can be changed with existing tools."
**Status:** `awaiting-PO-decision` for the Phase 1 *apply* step only (Gate 2,
`docs/strategy/user_intervention_needed.md`). Everything $0/no-credentials is done.
**Nothing in the dirty working tree was committed** (global rule) — §6.1 lists the disposition.

---

## 0. Executive decision summary

| Question | Answer |
|---|---|
| Primary task tool | **GitHub Issues + Projects v2**, driven by `gh`/GraphQL from the 15 agents (no browser) |
| Fallback | **Plane** — Cloud Free (≤12 seats) now, or self-hosted Community later **on a VPS** (never on the phone) |
| Rejected as primary | ClickUp (free-tier caps + paid entry), Linear (250-issue free cap + paid entry) |
| Cost of primary | **$0** — GitHub Free includes Issues & Projects, unlimited public/private repos |
| Blocker to apply | `gh` token lacks the `project` scope → PO runs `gh auth refresh -s project` (Gate 2, option A) |
| Core kept intact | 15 agents, 5-File Delta (§4.2), Trigger/Delegate (§1.2), FSM semantics, agent RAM, quota breaker, R&D sandbox, immutable intent, `install.sh` |
| SOT after Phase 1 | GitHub Issue + Project Status field; `board.json` → generated read-only mirror |

---

## 1. Audit method (verified, not assumed)

Read in full: `AGENTS.md`, `specs.md` (860 lines + §12 added by this revival), the staged
`board_restructure_spec.md` + `audit_response_2026.md` + all 9 `task_TASK-*.md` specs,
`templates/{board,workflows,okrs,telemetry,schedule}.json`, live `.agile_system/*.json`,
every script in `scripts/`, `dashboard/index.html`, `src/{engine,utils,recovery}/*.js`.
Live board measured: **17 columns, 25 tasks** (18 CLOSED, 5 SPRINT_BACKLOG_REFINEMENT,
2 ROADMAP_BUILDING), types task/feature/bug/epic/docs/devops. `gh` 2.92.0 logged in as
arielfrja, scopes `gist, read:org, repo, workflow` (**no `project`** — verified via
`gh auth status`). Tool facts checked by web search/fetch 2026-12-10 (§8 sources).

> Naming reconciliation: the delegation brief said "11 columns" (that's specs §3.1's
> older list). The *live* board/template have 17. The mapping (§5.2) covers **both**:
> all 17 live columns + aliases for the 5 spec-only names (`IN_DEVELOPMENT→DEV_EXECUTION`,
> `QA_TESTING→QA_AUTOMATION`, `READY_FOR_ACCEPTANCE→PRODUCT_ACCEPTANCE`,
> `RESEARCH_SPIKE→RESEARCH_FEASIBILITY_SPIKE`, `SPEC_REFINEMENT→SPRINT_BACKLOG_REFINEMENT`).

---

## 2. Inventory: custom component → verdict

Effort/risk key: **S** ≤½ day · **M** 1–3 days · **L** >3 days. "Risk" = migration risk if replaced.

| # | Component (evidence) | Purpose today | Verdict | Candidate / mechanism | Effort | Risk |
|---|---|---|---|---|---|---|
| 1 | `.agile_system/board.json` + `templates/board.json` (17 cols, 25 tasks) | Task store + return bus (§1.2) | **REPLACE** | GitHub Issues + Projects v2 Status field (§12.2) | M | M — ID remap mitigated by `autoai_id:` marker + `[TASK-…]` title prefix |
| 2 | `templates/workflows.json` custom FSM (17 states, `on_enter`, quality bars) | Transition rules + agent triggering | **KEEP (thin config)** | GitHub Status permits any→any jumps; FSM stays as the validator the SM/adapter checks | S | L |
| 3 | `templates/okrs.json` + live (4 objectives, 12 KRs) | Executive 5-file payload (§4.2) | **KEEP** | No evaluated tool has native OKR/KR *values*; file is tiny and load-bearing | — | L |
| 4 | `templates/telemetry.json` (velocity/DORA/financial, currently mostly 0) | CEO metrics input | **HYBRID** | Same schema; Phase 2 derives it from GitHub (closed issues, cycle time, PR lead time) via `gh` | M | L |
| 5 | `dashboard/index.html` (609 lines, Vue3+Tailwind CDN) + `serve-dashboard.sh` | Human board UI | **REPLACE (Phase 3)** | GitHub Project board UI is the board; keep hardened server only as local mirror/ceremony API while needed | M | M — parity check on Android Chrome first |
| 6 | `scripts/control-tower-server.js` (60 lines, zero auth) **and** staged `control-tower-server-hardened.js` (401 lines, Bearer+CORS+SSE) | Dashboard back-end | **DEDUPE NOW: hardened = canonical** (Phase 0 done, §6.2); legacy kept as fallback only | — | S | L |
| 7 | `scripts/ceremony.sh` + `ceremony-run.sh` (524 lines, mention-driven loop) + `schedule-ceremonies.sh` (Termux jobs 3001–3004) + `templates/schedule.json` | 1h/8h/24h agent ceremonies | **KEEP** | No off-the-shelf tool runs *agent conversations*; agents execute on-device, so Termux jobs stay. GitHub Actions can *remind*, not run local agents | — | L |
| 8 | `system_snapshot.json` + quota breaker (§6.1, 80%/95%) | LLM-quota pause/resume | **KEEP** | Differentiator; no PM tool knows LLM quotas | — | L |
| 9 | `scripts/feedback-ingest.sh` + `docs/feedback/inbox|insights|churn_analysis` (§10) | Customer intake; bug→board task | **HYBRID** (Phase 3) | Thin shim kept (open-write/CS-only-read §10.5 is runner-enforced anyway); bugs also create GitHub Issues | S | L |
| 10 | `scripts/check-updates.sh` (§11) | Propagate agents/scripts; GitHub-release sync | **KEEP** (already GitHub-based) | Whitelist extended this revival (hardened server, sync adapter, mapping) | S | L |
| 11 | `scripts/cleanup.sh` | Safe stale-file hygiene | **KEEP** | Local concern; no tool replaces it | — | L |
| 12 | `.agile_system/agent_workspaces/<id>/context.md` ×15 | Agent RAM (L1 memory) | **KEEP** | Core differentiator; 5-file rule depends on it | — | L |
| 13 | `docs/meetings/*_session.md` (300+ files) + `.agile_system/meetings/` | Ceremony logs / audit trail | **KEEP** | Git-versioned markdown beats any SaaS wiki for auditability here | — | L |
| 14 | `install.sh` (8 CLI targets) | Multi-target installer | **KEEP** | Differentiator; staged copy-not-symlink change verified by dry-run | — | L |
| 15 | Staged P0–P2 engine: `src/utils/atomic-io.js`, `src/engine/{event-store,dag-validator,escalation-router}.js`, `src/recovery/git-snapshot.js`, `src/utils/ast-pruner.js`, `scripts/context-skeleton.sh`, `scripts/lib/sandbox_exec.sh` | Corruption-proof state, event audit, DAG guard, model escalation, token pruning, sandbox | **KEEP** (all 5 test suites PASS, §7) | — | — | L |
| 16 | `agents/*.md` (15) + `commands/*.md` (5) | The product itself | **KEEP** core; Phase 4 updates board references to §12 | — | M | L |
| 17 | `.agile_system/estimation_calibration.json` | estimate-vs-actual learning | **HYBRID** | Keep store; Phase 2 reads estimate/actual from GitHub fields | S | L |
| 18 | Untracked `opencode.json` (per-agent edit/bash/task permissions) | OpenCode-layer §5 enforcement | **KEEP — commit candidate** (§6.1) | Already a modern-tool integration (native permissions); note it references a non-existent `critic-agent` | S | L |

**Net:** exactly **one** component is fully replaced in Phase 1 (the board). The dashboard
UI follows in Phase 3. Everything else is keep/thin-adapter — because the audit shows the
custom systems that remain are either the differentiator (ceremonies, RAM, FSM, quota,
installer) or already tool-based (`check-updates.sh`, `opencode.json`).

---

## 3. Tool comparison (facts checked 2026-12-10, §8)

| Criterion | **GitHub Projects v2 + Issues** | **Plane** | **ClickUp** | **Linear** |
|---|---|---|---|---|
| Agent/API programmability (no browser) | `gh` CLI + GraphQL: create/move/close issues & items, set Status/Priority/Iteration fields [S1]. Proven on this device (`gh` 2.92.0) | REST API + webhooks documented [S4]; needs a hosted instance + API token | REST API v2 (`pk_` token); create/move tasks programmatically | GraphQL API + official MCP server; excellent agent ergonomics |
| Rate limits | GraphQL 5,000 pts/hr authenticated (REST 5,000/hr) [S2] | No per-minute limit found in checked sources — verify before committing | **100 req/min per token** on Free/Unlimited/Business [S5] | 2,500 req/hr per API-key user (5,000 OAuth) + 3M complexity pts/hr, max 10k/query [S6] |
| PR ↔ task | **Native**: `Closes #n` auto-closes; branches/PRs/issues in one graph; board can show PRs | Via GitHub sync/integration (second system to keep in step) | GitHub integration exists; PR-close mapping is an integration, not native identity | Strong GitHub integration (branch/PR linking) |
| Cycles / sprints | **Iteration** custom field (start+duration, auto-rolls) [S1] | Cycles ✓ | Sprints ✓ (points/reporting on paid tiers) | Cycles ✓ |
| OKR support | **None native** (labels/milestones/project README workaround) | None native (Modules ≈ epics) | Goals exist (paid tiers) | Initiatives/Projects/Targets (partial, higher tiers) |
| Docs / wiki | Repo markdown (already our habit; versioned) + Project README | Pages ✓ built-in | Docs ✓ built-in | Documents ✓ |
| Permissions vs §5 matrix | Repo roles for humans only; **agents share PO token → §5 stays runner-enforced** (§12.4) | Workspace Admin/Member/Guest — coarse, no per-directory roles | Guest restrictions are paid-tier; still coarser than §5 | Teams/private teams on paid tiers; still not §5 |
| Free tier & cost | **$0**: Free plan includes Issues & Projects + unlimited public/private repos [S3] | Cloud Free ≤12 users; Pro $6, Business $13 /seat/mo (annual) [S4] | Free Forever: unlimited tasks/members but **60 MB storage, 100 automation actions/mo**; entry paid Core $9 (annual), Business $17 [S5] | Free: **250 active issues, 2 teams**; Basic $10, Business $16 /seat/mo (annual) [S6] |
| Self-host feasibility | N/A (SaaS, $0 tier) | Community AGPL free, Docker Compose/K8s; **official min 2 vCPU + 4 GB RAM (8 GB rec.)** [S7] → VPS ~$10–20/mo + ops. **Not the Moto G84** (no Docker stack for Postgres+Redis+broker+MinIO alongside Termux agent runtime) | No self-host | No self-host |
| Export / lock-in | `gh issue list --json`, GraphQL export; code+docs stay in git | Postgres-backed self-host = full control; CSV/API export; importers for Jira/Linear/ClickUp [S4] | Export exists; attachments/fields friction; workspace export is tier-sensitive | API/CSV export; GraphQL lock-in is mild |
| Termux / offline | **`gh` works on Termux today** (verified); offline = local `board.json` mirror (§12.3) | Cloud: API from Termux OK, offline poor; self-host: unreachable from phone LAN fantasies aside, needs VPS | Cloud-only; heavy web UI on mobile; offline poor | Cloud-only; API from Termux OK, offline poor |

[S1] GitHub Docs, *Using the API to manage Projects* (fetched this session): field/option/
iteration IDs via GraphQL, `addProjectV2ItemById`, `updateProjectV2ItemFieldValue`
(single-select & iteration), `gh auth login --scopes "project"`.
[S2] GitHub GraphQL limits via secondary compilation of official limits (5,000 pts/hr).
[S3] GitHub pricing compilations read 2026-10/11: Free = $0, unlimited public/private
repos, Issues & Projects included; Team $4/user/mo adds repo controls, not Projects.
[S4] Plane pricing/review compilations 2026: Community self-host free/unlimited seats;
Cloud Free 12 users; Pro $6 / Business $13 per seat/mo annual; REST API + webhooks.
[S5] ClickUp pricing compilations 2026: Free Forever 60 MB storage, 100 API calls/min,
100 automation actions/mo; Core $9, Business $17 annual (some trackers list legacy
Unlimited $7 / Business $12 names — tiers were renamed; either way entry paid ≥$7–9).
[S6] Linear: Free 250 issues/2 teams; 2,500 req/hr API key, 3M complexity pts/hr
(verified 2026-07-13 compilation); Basic $10, Business $16 annual. MCP-on-Business
claim is from one secondary tracker — treated as *unverified*, not load-bearing.
[S7] Plane official self-hosting docs: Docker Compose, ≥2 vCPU, 4 GB RAM (8 GB prod).

---

## 4. Recommendation

**Primary: GitHub Issues + Projects v2.** Reasoning tied to *this* project's constraints:

1. **Zero cost, zero new accounts, zero hosting** — Gate 2 becomes a scope grant, not a
   purchase. Every alternative either caps the free tier below our needs (Linear 250
   issues; ClickUp 60 MB/100 automations) or introduces a second system + VPS (Plane).
2. **Agents can drive it headlessly today**: `gh` is installed and authenticated on the
   Termux device; the adapter (§5) needs no browser and no new credential *type*.
3. **PR-native**: the delivery pipeline already ends in a PR (§9.2); `Closes #n` makes
   Dev→TechLead→QA→PO convergence (§1.2) visible on the board for free.
4. **File-state heritage preserved**: spec files stay in `docs/product/specs/` (git),
   issue bodies carry the machine marker, and `board.json` survives as a mirror — the
   5-file payload and ceremonies keep working offline on the phone.
5. **No data-hostage risk**: issues export via `gh`/GraphQL; if GitHub ever disappoints,
   the same mapping drives a Plane import (Plane has a GitHub importer [S4]).

**Fallback: Plane** (Cloud Free first; self-host Community on a VPS only if the PO wants
data control). Plane is the right *open-source* answer and the brief's first intuition —
it loses today only on ops burden (VPS, updates, backups) for a one-human operation run
from a phone. **Rejected as primary:** Linear (cap hits within this repo's lifetime:
25 tasks now, every target project adds its own board; $10/seat for a token that 15
agents share is defensible money-wise but buys nothing GitHub lacks for our flow) and
ClickUp (heaviest UI, tightest free/API limits, most lock-in surface).

**Honest weaknesses of the primary** (accepted, mitigated in §12): no native OKRs
(kept in `okrs.json`), no per-agent GitHub identities (§5 stays runner-enforced),
Status transitions are unguarded by GitHub itself (adapter/SM validate against
`workflows.json`), and project *creation* of custom fields/iterations is UI-first
(GraphQL can set values; field creation support varies) — Phase 1 step 2 is manual.

### 4.1 Identity decision (PO Gate-2 condition, 2026-12-10)

PO approved the GitHub path **in principle** conditioned on: *"all agents use same
github user"*. Normative design: **specs.md §12.6** (two-layer model). Summary:

- **Rejected:** 15 GitHub accounts — ToS B.3 allows one free personal account + one
  machine account per person; agents can't hold 2FA anyway (docs checked 2026-12-10).
- **O1 personal `arielfrja`:** zero setup, worst blame mixing, and PO-as-author can
  never formally Approve own PRs (GitHub Docs hard rule) ⇒ prod gate degrades to
  admin-bypass. Zero-setup fallback only.
- **O2 machine account — DECIDED (PO Gate-2 pick 2026-12-10):** one PO-created machine
  account (username TBD by PO at signup), repo collaborator (Write), PO stays
  owner/approver. **Project topology (verified vs GitHub Docs):** project owned by
  `arielfrja` (PO click-creates it empty), machine invited as project collaborator
  **Write** (user-level projects support Read/Write/Admin invites) — machine-token
  creates issues/PRs *and* updates Status/Priority/Agent fields in one identity.
  Token = **classic PAT on the machine account, scopes `repo`+`project`, ≤90 d,
  `GH_TOKEN`-injected, never committed**. ⚠️ Correction to the earlier draft:
  fine-grained PATs are *impossible* here — GitHub's documented limitations exclude
  contributing as a repository collaborator and accessing user-owned Projects (no
  user-Projects fine-grained permission exists). Classic scope breadth is harmless
  on a machine account (a token never exceeds its owner's reach = this one repo).
  ToS expressly permits a machine account "only used for running a machine".
  Human/machine blame separates at account level; PO-token blast radius shrinks to
  the machine account's. **Challenge to the prior draft:**
  O2 does *not* give the Tech Lead a formal Approve — same transport as the PR author
  still can't approve own PR — so agent review = signed COMMENT review + Status
  transition (§12.6 rule), formal Approve reserved to PO on prod (`main`: ≥1 human
  approval; `develop`: PR required, 0 approvals, keeping 24/7 autonomy).
- **O3 GitHub App:** best token hygiene (`<app>[bot]`, 1-h installation tokens) but
  highest PO setup + App-private-key custody + a token-minter helper to build/maintain
  on the phone. Deferred; revisit if worker count grows.
- **Attribution layer (all options, §12.6):** Agent field + `agent:` labels (existing),
  `[id]` prefix + `autoai_id:` marker (existing), signature footer
  `— <agent> · AutoAiStartup`, commit author `"<agent> (AutoAi)"` + trailers
  `Agent:`/`AutoAi-Task:`, branches `autoai/<task-id>/<slug>`; assignees/@mentions
  never for agents; agent RAM + meeting logs remain the detailed audit trail.

### 4.2 Option D — Local self-hosted (L-tier), PO addendum 2026-12-10

PO asked: *"what about local solution? not on cloud?"* — first-class option. Device
facts **re-probed by me 2026-12-10** (not taken on trust): Moto G84/Android 15/aarch64,
Termux unrooted; **/data 229G/230G used — 1.4 GB free (100%)**; RAM 11 GiB total,
~4.0 GiB available, swap 7.3 GiB (3.4 used); 8 cores; `docker` **client** 24.0.6 present,
**no daemon** (`docker info` returns client-only); podman/go/forgejo/vikunja/php/
kanboard **none installed**; Termux `php` pkg = 8.5.13, 12.0 MB download / 84.3 MB
installed; `grun` (glibc) + `proot` available. Nothing was installed this session.

| Candidate (tier) | Footprint vs 1.4 GB free | RAM idle | ARM64/Termux | Agent API (no browser) | Real per-agent users? | Board fit (columns/sprints/OKR) | Offline / backup | License |
|---|---|---|---|---|---|---|---|---|
| **Forgejo (L1 phone / L2 LAN)** | Binary **31.1 MiB xz / 109.1 MiB** uncompressed (Codeberg API probed, v17.0.3 `linux-arm64`) + SQLite data/repos — the *only* L1 candidate fitting after freeing a few GB | ~100–300 MB class (Go+SQLite; "SQLite good for ≥10 users" per docs) | arm64 binary exists; glibc-linked ⇒ run via `grun`/proot on bionic Termux (device has `grun`; Android-tablet Forgejo reports exist). **Unproven on this device — smoke test required before commitment** | REST API ✓; git push/PR via CLI ✓ | ✓ **Yes** — real user accounts, orgs/teams/roles ⇒ 15 agent users + PO admin | Boards/columns ✓, milestones ≈ sprints (no native cycles), OKR ✗; **PRs native** | LAN/localhost only possible ✓; backup = git repos + `app.ini` + SQLite file copy ✓ | GPL-3.0 |
| **Vikunja (L1/L2)** | Single Go binary + embedded frontend (arm64 officially listed); Docker image ~80 MB class per vendor listings — binary size not probed (upstream HEAD probe 404'd on my guessed URL; treat as "small tens of MB", verify at install) | <256 MB claimed (vendor listings) | arm64 binary ✓ (glibc caveat as Forgejo ⇒ `grun`) | REST API + per-user API tokens ✓ | ✓ Yes — user accounts, shared projects | Kanban buckets ✓ customizable, Gantt ✓, labels/priorities ✓; cycles ✗, OKR ✗; **no git/PRs** (pair with Forgejo or GitHub/bare git) | ✓ SQLite file backup + API export | AGPL-3.0 |
| **Kanboard (L1/L2)** | App = PHP zip (small); runtime `php` pkg 12 MB dl / 84 MB installed — fits L1 tightest | Tens of MB (PHP built-in server) | Termux `php` 8.5.13 ≥ required 8.1 ✓ native bionic pkg, no glibc fight | JSON-RPC API ✓ (app + user tokens) | ✓ Yes — app admins + per-project roles (manager/member/viewer) | **17 columns map natively** (custom columns/swimlanes) ✓✓; sprints/cycles ✗, OKR ✗; **no PRs/git** — CODE_REVIEW = column move + reviewer (git elsewhere) | ✓ SQLite backup = file copy | MIT |
| **Plane-on-phone (L1)** | ✗✗ Images for Postgres+Redis+broker+MinIO+app = multiple GB ≫ 1.4 GB free | Official min **2 vCPU/4 GB RAM (8 GB rec.)** [S7] vs ~4 GB available *total* | ✗ No Docker daemon on unrooted Android (probed); rootless/proot-Docker gymnastics + glibc — **not realistic** | REST ✓ (if it ran) | ✓ (if it ran) | Cycles/modules/pages ✓✓ (best fit) | LAN possible in theory | AGPL-3.0 |
| **Plane-local (L2 only)** | Docker Compose on LAN machine; phone disk irrelevant | ≥4 GB machine, 8 GB comfortable [S7]; Pi 4/5-8GB = marginal/slow (multi-service stack saturates), mini-PC/laptop = comfortable | x64/ARM64 Linux + Docker ✓ on LAN hardware | REST ✓ from phone/agents over LAN | ✓ Workspace users/roles | Full §12.2 parity ✓✓ | LAN-only ✓ (no internet needed); backup = Postgres dump + volumes — heaviest ops of the set | AGPL-3.0 |
| **Focalboard / Leantime (brief)** | — | — | — | — | — | Focalboard: upstream maintenance folded into Mattermost Boards ⇒ standalone stagnant. Leantime: PHP+MySQL-class stack, goals canvas but heavier than everything above ⇒ both rejected without deep dive | — | MIT / AGPL |
| **L0 — modernized file-board (baseline)** | ~0 (already running: `board.json` + hardened dashboard) | ~0 (on-demand) | ✓ Proven on-device | Files + local HTTP API (hardened server) | ✗ Single-user file model (gate = runner) | Exact current FSM ✓✓, cycles = `sprint` field, OKR ✓ (kept file) | ✓✓ Offline-first by construction; git *is* the backup | MIT (ours) |

**L3 discipline (apply under any L1/L2 pick):** git files stay ultimate SOT (specs,
mirror, RAM, logs); the tool is a view/cache; its SQLite/DB is backed up by file copy +
API export on a cadence — server/phone death ⇒ restore from git + last DB copy (§12.7).

**Identity under Option D:** same-user problem **disappears natively** — transport =
one local service account per agent (own API token each; PO = instance admin).
Attribution layer retained as defense-in-depth. Forgejo keeps an
author-cannot-approve-own-PR rule (approve-own PR refused 422 in the Gitea/Forgejo
lineage — search-checked 2026-12-10), but with `dev-agent` and `tech-lead-agent` as
*distinct users* the CODE_REVIEW formal Approve works as designed — the one place
local beats every cloud option. Kanboard: no PRs ⇒ review = column transition.

**Conditional recommendation (supersedes §4 rim for the transport choice):**

| PO hardware reality | Recommended transport |
|---|---|
| LAN machine exists, ≥8 GB RAM (mini-PC/laptop) | **Plane-local (L2)** — full PM parity, per-agent users, no cloud; Forgejo-local if code-hosting consolidation preferred |
| LAN machine is Pi-class (≤8 GB, ARM SBC) | **Forgejo-local** (or Vikunja if no git hosting wanted locally) |
| Phone only | **L1 Forgejo on Termux** *after* PO frees ≥3 GB, accepts plugged-in/Doze-exempt hosting + a `grun` smoke test; interim/fallback **L0** file-board (works today, zero risk) — **PO declined for now (2026-12-10), deferred-future** |
| PO wants zero-ops | **GitHub-A/O2** (§4.1) — cloud remains a legitimate pick, now informed |

Until the PO answers the two hardware questions (disk freeing, LAN machine?) this stays
a conditional — the GitHub mapping scaffold remains valid default; no local install is
authorized or needed to proceed with Gate-2 paperwork.

---

## 5. Phase 1 design (task tracking) — scaffolding built, apply gated

### 5.1 Artifacts delivered now (no credentials, no cost)
- `templates/github-project-mapping.json` — the mapping contract (repo, project title,
  19 Status options incl. `BACKLOG`+`BLOCKED`, spec aliases, priorities, 15 agents,
  label scheme, iteration note).
- `scripts/github-project-sync.js` — zero-dep Node adapter. **Dry-run default** (never
  execs `gh`); `--apply` double-gated (`AUTOAI_SYNC_APPLY=1` + project number +
  `project` scope) and idempotent (`autoai_id:` search before create).
- `scripts/test/github-project-sync-test.js` — 42 assertions PASS (§7).

### 5.2 Column → GitHub mapping (all 17 live + 5 spec-only aliases + BLOCKED)

| board.json column (live) | GitHub Project **Status** option | Iteration/label notes |
|---|---|---|
| STRATEGY_DEFINITION | `STRATEGY_DEFINITION` | — |
| MARKET_DISCOVERY | `MARKET_DISCOVERY` | — |
| RESEARCH_FEASIBILITY_SPIKE | `RESEARCH_FEASIBILITY_SPIKE` | `type:task` (+ spike spec link in body) |
| ROADMAP_BUILDING | `ROADMAP_BUILDING` | epics land here |
| SPRINT_BACKLOG_REFINEMENT | `SPRINT_BACKLOG_REFINEMENT` | = sprint-ready backlog |
| IN_PROGRESS | `IN_PROGRESS` | locked agent ⇒ `agent:<id>` label |
| ARCHITECTURE_DESIGN | `ARCHITECTURE_DESIGN` | — |
| DEV_EXECUTION | `DEV_EXECUTION` | `Closes #n` PR originates here |
| CODE_REVIEW | `CODE_REVIEW` | — |
| STAGING_DEPLOYMENT | `STAGING_DEPLOYMENT` | — |
| QA_AUTOMATION | `QA_AUTOMATION` | — |
| PRODUCT_ACCEPTANCE | `PRODUCT_ACCEPTANCE` | PO sign-off gate |
| PRODUCTION_RELEASE | `PRODUCTION_RELEASE` | — |
| GTM_LAUNCH | `GTM_LAUNCH` | — |
| CUSTOMER_FEEDBACK_COLLECTION | `CUSTOMER_FEEDBACK_COLLECTION` | Phase 3: fed by feedback shim |
| RETROSPECTIVE_AND_OKR_REVIEW | `RETROSPECTIVE_AND_OKR_REVIEW` | reads `okrs.json` (kept) |
| CLOSED | `CLOSED` (issue closed) | 18 tasks at audit |
| *(spec §3.1 only)* BACKLOG / RESEARCH_SPIKE / SPEC_REFINEMENT / IN_DEVELOPMENT / QA_TESTING / READY_FOR_ACCEPTANCE | aliases → `BACKLOG`, `RESEARCH_FEASIBILITY_SPIKE`, `SPRINT_BACKLOG_REFINEMENT`, `DEV_EXECUTION`, `QA_AUTOMATION`, `PRODUCT_ACCEPTANCE` | `BLOCKED` (workflows.json state) is also a Status option |

Sprint/cycle: `board.sprint.id` → **Iteration** field value (existing iteration option
only; the script never invents IDs). Task schema: `TASK-xxxx`/any `id` → Issue titled
`[<id>] <title>` with `autoai_id: <id>` in body; `priority`→Priority field +
`priority:` label; `assignee`→Agent field + `agent:` label (agents are not GitHub
users); `type`→`type:` label; `epic_id`→`epic:` label (+ sub-issue when Phase 1.5
lands); `estimate_h|story_points`→Estimate (number); `retry_count`→Retry (number);
`lock_marker`→**dropped** (transient adapter lock + agent label replace it);
`spec_file`→body link (spec stays in git under `docs/product/specs/`).

### 5.3 SOT & sync direction
**GitHub → mirror, one-way automatic; GitHub ← adapter, one-way explicit.**
After apply: SM/ceremonies *read* the generated `board.json` mirror
(`github-project-sync.js --pull`, Phase 1 step 4 — not yet built, listed in §6);
agents *write* task state only through the adapter/`gh` (Status field). Local edits to
the mirror are overwritten on next pull — by design (§12.3). Pre-apply (today):
`board.json` remains SOT and the adapter only *plans*.

### 5.4 Phase 1 remaining steps (post-Gate-2)
1. PO runbook ONCE steps (machine account + classic PAT `repo,project` + `GH_TOKEN` —
   `gate2_o2_runbook.md`), then PER TARGET REPO: invite machine Write on that repo +
   its Project (created by that repo's owner — instance #0 `arielfrja/AutoAiStartup`
   is only the dogfood example); `/startup-init` has generated
   `.agile_system/github-project.json` in the target repo (template placeholders filled).
2. Create/verify fields: Status (19 options above), Priority (4), Agent (15), Estimate
   (number), Retry (number), Iteration — agents via GraphQL as Write collaborator,
   PO UI fallback per runbook P-2.3. At init on a non-empty repo: inventory existing
   open issues and optionally import them as board tasks (`autoai_id` marker,
   idempotent, no duplicates on re-run); never overwrite existing code/layout.
3. `AUTOAI_SYNC_APPLY=1 AUTOAI_GH_PROJECT_NUMBER=<N> node scripts/github-project-sync.js --project-root <target> --apply`
   → expect created=<tasks> updated=0 failed=0 (apply requires the explicit instance config).
4. Build `--pull` mirror mode; regenerate `board.json`; verify ceremony dry-run.
5. Declare cut-over in specs §12.3 (one-line status flip) → rollback window closes.

---

## 6. Phased roadmap

### Phase 0 — Stabilize (DONE except PO commit review)
**6.1 Dirty-tree disposition (32 files vs HEAD, verified `git diff --stat HEAD`):**

| Group | Files | Recommendation |
|---|---|---|
| A. P0–P2 engine (staged) | `src/{engine,utils,recovery}/*.js`, `scripts/{context-skeleton.sh,lib/sandbox_exec.sh}`, `scripts/test/*-test.js` (5 suites) | **COMMIT** as `feat(engine): P0-P2 stabilization…` — all suites PASS (§7). Review `ceremony-run.sh` diff (+117 lines: event/DAG/snapshot/escalation hooks) on its own before including |
| B. Specs (staged) | `docs/product/specs/task_TASK-*.md` ×9, `docs/strategy/{audit_response_2026,board_restructure_spec}.md`, `extras/gemini_report_20260807.md` | **COMMIT** with A (they are A's specs; `extras/` is evidence, keep) |
| C. Modifications | `install.sh` (copy-not-symlink), `README.md` (flag docs), `agents/dev-agent.md` (pre-QA self-check), `templates/skills/context_loader.md` (skeleton budget), `.gitignore` (`node_modules/`, `.extras/`) | **COMMIT** individually reviewed — diffs are small and coherent; note `extras/` files are tracked despite `.extras/` ignore (different name, harmless) |
| D. Untracked | `opencode.json` | **COMMIT candidate** — real per-agent permission config (§2 #18); remove/rename the `critic-agent` references or accept the dangling grant consciously |
| E. Revival (this session, unstaged) | `docs/strategy/revival_modernization_plan.md`, `specs.md` §12+pointers, `templates/github-project-mapping.json`, `scripts/github-project-sync.js`, `scripts/test/github-project-sync-test.js`, `scripts/{serve-dashboard,check-updates}.sh` edits, `docs/strategy/user_intervention_needed.md` Gate-2 append | **COMMIT** as `feat(revival): modern tooling target architecture + Phase 1 adapter scaffolding` after PO review |

Known Phase 0 defect found (not fixed — would churn a cross-platform file):
`./install.sh` direct-exec fails on Termux (`#!/usr/bin/env bash` → `/usr/bin/env:
bad interpreter`); `bash install.sh` works (dry-run PASS). Fix options for a later
commit: Termux-path shebang like sibling scripts (breaks desktop) — recommend instead a
one-line README note "on Termux run `bash install.sh`". **Rollback:** none needed (no changes).
**Duplicate-server question — resolved:** hardened server is canonical
(`serve-dashboard.sh` now prefers it; §6.2 probe: GET /api/board 200, unauthenticated
mutate 401, evil-Origin 403, token+good-Origin reaches handler). Legacy server stays as
fallback until Phase 3 retires the dashboard. Effort S · risk L.

### Phase 1 — Task tracking (scaffolding DONE; apply gated on Gate 2-A)
§5.4 steps 1–5. Effort M (mostly manual project/field setup + verification) · Risks:
field-creation via API gaps (mitigated: UI step), duplicate issues (mitigated:
`autoai_id` search), scope creep of Status options (19 is a lot — accepted to preserve
FSM fidelity; board view can group). **Rollback:** delete the Project, ignore created
issues (label `autoai` makes them bulk-findable), `board.json` untouched pre-cut-over.

### Phase 2 — OKRs & telemetry (hybrid, no new tool)
`okrs.json` stays SOT (rendered view: Project README table regenerated by exec_review).
`telemetry.json` derivation: closed-issue count/cycle-time from `gh issue list --json`
(state-change timeline via GraphQL), deployment freq from merged PRs, feedback counter
from the shim. Effort M · risk L. **Rollback:** derivation script is additive; schema unchanged.

### Phase 3 — Dashboard / ceremonies / feedback (thin adapters)
Retire Vue dashboard once GitHub board parity confirmed on Android (keep hardened
server for local mirror API + SSE during transition, then remove). Ceremonies keep
Termux jobs; they read the mirror. `feedback-ingest.sh` gains `--github` bug→Issue
creation. Effort M · risk M (dashboard habit change). **Rollback:** dashboard files stay
in repo until parity sign-off; nothing is deleted in this phase.

### Phase 4 — Docs/templates/agents/commands alignment
Sweep `board.json` references in `agents/*.md`, `commands/startup-*.md`,
`templates/manifest.md`, skills (`trigger_protocol.md` return-bus wording →
"GitHub Status transition + completion payload"), `startup-init` scaffolding (instance
config generation + existing-repo inventory/import step: existing open issues →
optional board tasks with `autoai_id`, idempotent; `src/` placeholders only where
absent), PO/tech-lead `opencode.json` edit grants (`board.json` → mirror read-only).
Effort M · risk L. **Rollback:** docs-only commits.

---

## 7. Verification evidence (run 2026-12-10, this device)

```
scripts/test/ast-pruner-test.js        PASS=8  FAIL=0  VERIFIED_PASS (exit 0)
scripts/test/atomic-io-test.js         VERIFIED_PASS (exit 0) — 10 concurrent writers OK
scripts/test/dag-validator-test.js     VERIFIED_PASS (exit 0) — cycle A→C→B→A detected
scripts/test/escalation-router-test.js VERIFIED_PASS (exit 0) — WEAK→Gate4 thresholds OK
scripts/test/event-store-test.js       VERIFIED_PASS (exit 0) — EEXIST on overwrite OK
scripts/test/github-project-sync-test.js RESULT: PASS=42 FAIL=0 VERIFIED_PASS (NEW)
  covers: both boards validate · 17 live columns + 11 spec statuses map · aliases ·
  plan counts (25 tasks) · [id] titles · autoai_id markers · broken-mapping rejection
bash install.sh --target opencode --dry-run   exit 0 (copy-mode actions listed)
  (NOTE: ./install.sh direct exec FAILS on Termux — /usr/bin/env shebang; see §6 Phase 0)
bash -n scripts/*.sh scripts/lib/*.sh install.sh   OK ×10
node --check src/*/*.js scripts/*.js               OK ×8
github-project-sync.js (dry-run)         tasks=25 to_close=18 open=7, by_status
  {CLOSED:18, ROADMAP_BUILDING:2, SPRINT_BACKLOG_REFINEMENT:5}, exit 0, no gh exec
github-project-sync.js --apply           REFUSED exit 2 (no AUTOAI_SYNC_APPLY)
  with AUTOAI_SYNC_APPLY=1               REFUSED exit 2 (no project number configured)
control-tower-server-hardened probe      GET /api/board 200 · unauth mutate 401 ·
  evil Origin 403 · Bearer+good Origin → handler (400 on probe payload shape)
  board.json/telemetry.json untouched by probe (git-clean)
NOT run (by design): live --apply (needs Gate 2 + project scope); --pull mirror (Phase 1 step 4)
```

## 8. Sources checked (2026-12-10)

GitHub Docs *Using the API to manage Projects* (fetched full text); web searches for
Plane pricing/self-host docs (official: ≥2 vCPU/4 GB, Docker Compose), ClickUp and
Linear 2026 pricing/rate-limit compilations, GitHub Free-plan compilations — full
citations S1–S7 in §3. Secondary-compiler claims are flagged as such where used;
no load-bearing claim rests on a single unverified tracker.

## 9. Risks & open questions for the PO

1. **19 Status options** is unwieldy — alternative: collapse to 8 board groups and keep
   fine-grained FSM state in a `Phase` text field. Recommend keeping 1:1 for Phase 1;
   revisit after 2–3 sprints of real use.
2. **Single-token agency** — **DECIDED 2026-12-10: Gate 2 = A/O2** (§4.1, specs
   §12.6/§12.8), **amended 2026-12-11: per-agent GitHub Apps are the target identity
   layer** (pilot trio; approvals count with installation-level Contents:Write;
   user-Projects ops stay on the O2 PAT — dual transport). Local Option D (§4.2) is
   **deferred-future** (phone-only hardware, 1.4 GB free; revisit if a LAN machine is
   acquired). Remaining risk is execution-side: PO app registration + O2 runbook steps
   pending, app-token→user-Project refusal to be empirically confirmed at pilot,
   `GH_TOKEN` presence in stripped job-scheduler environments for scheduled ceremonies.
   15 private keys to custody (`~/.config/autoai/github-apps/`, chmod 600) — accepted,
   inventoried non-secret metadata in instance config.
3. **Iteration ownership**: cadence start date is a PO choice at field creation (§5.4.2).
4. Plane fallback trigger: if the PO wants a non-code-system board (e.g. marketing
   tasks with non-dev collaborators) — that's a Gate 2-B conversation, not an upgrade path.

---
*Phase 0 + Phase 1 scaffolding complete. Gate 2 DECIDED 2026-12-10 = GitHub A/O2
(machine account, project under arielfrja, classic PAT repo+project); local Option D
deferred-future. Live apply awaits only the PO runbook steps
(docs/strategy/gate2_o2_runbook.md) + go-phrase "Gate 2 = A go (O2)".
TRIAL 2026-12-11: instance #0 Project #1 live on O1-personal (temporary, 25 items
verified exact) — details + rollback in user_intervention_needed.md trial addendum.
PER-AGENT APPS 2026-12-11 (PO: "why not one identity per agent?"): target = one GitHub
App per agent (pilot trio dev/tech-lead/devops), dual transport — apps for code/PRs
(approvals count iff installation has Contents:Write), O2 PAT for Project-board ops
(apps have no user-Projects permission). Design/tooling: docs/strategy/github-apps-per-agent.md;
awaiting PO app registration.*
