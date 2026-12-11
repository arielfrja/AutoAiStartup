# Control Tower Retirement Assessment — Migration to GitHub Project #1

**Cycle:** CEO Cycle 1/2, 2026-12-11 · **PO question:** "what about migration from
control tower to github project?" · **Type:** ASSESSMENT only (this run edits no
code, board, specs, servers, or GitHub state — roster-migration and pilot-proof
tracks own `dashboard/` arrays, board/sync in parallel. Sole write: this doc.)
**Spec anchors:** `specs.md` §12.3 (mirror), §12.5 (dashboard row), §12.2/§12.4/§12.6;
revival plan `docs/strategy/revival_modernization_plan.md` Phase 3 (lines 334–339).

**Live Project (read-only verified this run):**
`https://github.com/users/arielfrja/projects/1` ("AutoAiStartup — Autonomous
Enterprise Board", private, owner `arielfrja`) — 18 fields, incl. Status
(19 options), Priority (4), Agent (15), Estimate, Retry, Iteration; views
`View 1` (TABLE), `Sprint Board` (BOARD), `Roadmap` (ROADMAP) via GraphQL.
Token scopes today include `project` (`gh auth status`).

> **Counts note:** brief said "25-item parity verified". At assessment time both
> sides are **26** (one task added since, on both sides together).
> Id+Status parity re-checked this run (`gh project item-list` vs
> `.agile_system/board.json`, `autoai_id:` marker): **26/26 ids, 0 status
> mismatches** — CLOSED 19, SPRINT_BACKLOG_REFINEMENT 5, ROADMAP_BUILDING 2.
>
> **Provenance note:** `AGENTS.md` changed mid-run (parallel roster track,
> 15→14 agents). Inventory below reflects at-read state (15-option Agent field,
> hardcoded dashboard arrays); §3b's generator derives the roster from
> mapping/filesystem, so the plan is roster-proof — the roster track owns
> updating the live Agent field/dashboard arrays.

---

## 1. Feature inventory — dashboard tabs, UI mechanisms, and every API

**Action taxonomy:** `REPLACE-by-GitHub` = human workflow moves to Project #1 /
Issues · `KEEP-THIN-LOCAL` = minimal local form retained (specified per row) ·
`DELETE` = removed with no replacement (dead, never consumed, or moved to
Termux files/agents — flagged in §4 where anything real is lost).

**Headline evidence finding (changes the risk picture):** the Vue UI
(`dashboard/index.html`, 609 lines) **never calls `/api/*` and never opens
EventSource.** Its only HTTP reads are static aliases — `fetch('/board.json')`
(3 s polling), `fetch('/telemetry.json')`, `fetch('/meetings.json')`, and
`fetch('/.agile_system/agent_workspaces/<id>/context.md')` for RAM — plus the
desktop-only File System Access path (`showDirectoryPicker`, unsupported on
Android). `grep` across `scripts/ commands/ agents/ templates/ src/` finds
**zero consumers** of `/api/events`, `/api/mutate/*`, `/api/ceremony-state`,
`/api/board`, `/api/telemetry` outside the hardened server itself (and a
comment in `serve-dashboard.sh`). Ceremonies (`scripts/ceremony.sh`,
`ceremony-run.sh`) read/write files directly (`ceremony_state.json`,
`board.json`, `telemetry.json`, `agent_workspaces/*/context.md`,
`docs/meetings/*_session.md`) over the filesystem — they never HTTP-call the
Control Tower. SSE and mutate are therefore **server features in search of a
client**, not load-bearing integrations.

| # | Feature / tab / API | Data source today | GitHub Project equivalent? Parity | Action |
|---|---|---|---|---|
| F01 | **Agile Task Board view** — kanban columns from `board.columns` (17 live), cards (id/assignee/title/desc/priority/type), mobile 1-column switcher, desktop grid | `.agile_system/board.json` via `/board.json` alias, 3 s poll; or FS-API (desktop) | Sprint Board + Table views exist; Status 19 options ≈ 17 cols + BACKLOG/BLOCKED. **Partial** — 19-wide board on phone-width screen unverified (sign-off §2) | **REPLACE-by-GitHub** |
| F02 | **Task create/edit in UI** — "Inject User Story" button + card click → `openTaskModal(...)` | **Broken:** `openTaskModal` is referenced twice, defined nowhere in the returned Vue scope (click throws / no-ops). No task modal exists in the file | Issue create + field edit in GitHub UI/`gh` is **Full** (better than today) | **REPLACE-by-GitHub** (delete dead button/handler; creation = GitHub UI, adapter `--apply`, or `feedback-ingest --github` §3c) |
| F03 | **Meetings & Ceremonies tab** — list of `docs/meetings/*.md` (193 `*_session.md` at assessment) with links; hash route `#/meetings` | `GET /meetings.json` (server `readdir`, excl. `_`-prefixed, newest first) → static `/docs/meetings/<file>` links | Repo file browser online = **Partial** (no chronological ceremony list, no offline) | **KEEP-THIN-LOCAL** — generated static index baked into mission snapshot (§3b); online repo links secondary |
| F04 | **Agent Workspaces roster** — 4 tiers × 15 agents, hardcoded JS arrays (`agentsExecutive/RnD/Product/Delivery` with name/role/desc) | Hardcoded in `dashboard/index.html` (parallel roster track is editing these arrays now) | Agent field (15 options) carries identity only — no tiers/descriptions. **Partial** | **KEEP-THIN-LOCAL** — roster section generated into mission snapshot from `templates/github-project-mapping.json` agents list + `agents/*.md` (never hardcoded arrays) |
| F05 | **RAM read** — "Inspect/Edit RAM" modal (textarea view) | HTTP: `fetch('/.agile_system/agent_workspaces/<id>/context.md')` (15 files, ~74 KB total); FS-API on desktop | Repo blob view online = **Full online / None offline** | **KEEP-THIN-LOCAL** — mission snapshot lists/links each `context.md` (read-only); online deep-link to blob |
| F06 | **RAM edit/save in browser** — "Save RAM to Disk" | FS-API `writeTextFile` only; HTTP mode refuses ("Read-only in HTTP server mode"). **Never available on Android** | **None** | **DELETE** (browser editor; files remain editable in Termux/coreutils by agents+PO — loss flagged §4.1) |
| F07 | **Connect Folder (FS-API) workspace mode** — read/write picker, `dataSource='local'` | `showDirectoryPicker({mode:'readwrite'})` — desktop Chrome only; Android auto-falls back to HTTP (FB-1785745869 fix) | N/A. **None** (GitHub+adapter is the write path) | **DELETE** (already dead on the Android-first device class) |
| F08 | **Header quota meter + sidebar "Pipeline State / Active" + sprint label** | Quota: `telemetry.json` `quota_utilization`/`current.quota_utilization` — **absent** in live and template telemetry ⇒ meter honestly renders `N/A`, always. `currentStage` defaults hardcoded `DEV_EXECUTION`, updated only from empty `board.sprint` (id 0, goal `''`); `activeAgentId` hardcoded `dev_agent` | GitHub: **None** (no OKR/quota/pipeline field; specs §12.5 keeps `okrs.json`) | **KEEP-THIN-LOCAL** — mission snapshot shows file-derived truth only: `ceremony_state.json` status/name/log, OKR summary from `docs/strategy/okrs.md`/`okrs.json` if present, quota `N/A` unless `system_snapshot.json` genuinely provides it (never fabricate) |
| F09 | **App shell** — hash router (`#/kanban|meetings|agents`), mobile drawer/nav, Vue+Tailwind+FontAwesome CDN page | `dashboard/index.html` only | GitHub views replace nav shell. **Full** for navigation | **DELETE** (Vue shell retired at §3d; thin page has its own trivial nav — and **no CDN**, see F19) |
| F10 | `GET /api/board` (hardened) | `readJsonSafe(.agile_system/board.json)` | `gh project item-list` / GraphQL = **Full**, but **zero consumers** (UI uses `/board.json` alias) | **DELETE** (endpoint; mirror file + `gh` are the reads) |
| F11 | `GET /api/telemetry` (hardened) | telemetry.json | Derived from GitHub in Phase 2 (roadmap §Phase 2) = **Partial**, zero consumers today | **DELETE** (endpoint; thin snapshot embeds file values at generation time) |
| F12 | `GET /api/ceremony-state` (hardened) | `ceremony_state.json` | **None**, zero consumers (ceremonies `cat` the file) | **DELETE** (endpoint; file remains SOT, snapshot displays it) |
| F13 | `GET /api/events` SSE + 15 s heartbeat (hardened) | Broadcasts telemetry frames to `sseClients` | **None**, zero consumers (no `EventSource` anywhere in repo UI/scripts) | **DELETE** |
| F14 | `POST /api/mutate/task-status` (+ `/api/mutate/*` Bearer 401 / Origin 403 / sanitize / atomic write / `TASK_STATUS_UPDATED` event-store append) (hardened) | Writes `board.json` | Status field via `gh`/GraphQL adapter = **Full**, zero consumers today (tests probe it manually only, revival §7) | **DELETE** (endpoint + its auth/CORS/sanitize machinery; if audit events are wanted, adapter appends them — see §4.2) |
| F15 | Static aliases `GET /board.json`, `/telemetry.json`, `/ceremony_state.json` (both servers; hardened via atomic-io) | The `.agile_system/*.json` files | **None** offline; online `gh` replaces board read | **KEEP-THIN-LOCAL** during transition (stripped read-only static server, §3b); final form: snapshot embeds values, mirror file read directly in Termux |
| F16 | `GET /meetings.json` (dynamic `readdir` → JSON) (both servers) | `docs/meetings/` listing | **Partial** online (repo tree), None offline | **KEEP-THIN-LOCAL** — replaced by generated static index (§3b); dynamic endpoint deleted with server |
| F17 | Static file serving `/` → `index.html`, MIME, traversal guard (both servers) | Project root | N/A | **KEEP-THIN-LOCAL** — stripped static-only serving of the mission snapshot during transition; generic `python3 -m http.server --bind 127.0.0.1` (or `file://`) can replace the custom server at §3d |
| F18 | Legacy `scripts/control-tower-server.js` (60 lines, static+aliases+`/meetings.json`, no auth — binds `127.0.0.1` like hardened) | Same files | Superseded by hardened (Phase 0 dedupe, `serve-dashboard.sh` prefers hardened, falls back legacy) | **DELETE** (first deletion at §3d; fallback-only today) |
| F19 | **Offline / same-device phone access** (`localhost:8080/dashboard` from Termux-launched browser) | Localhost server on-device. **But** page loads Tailwind CDN + FontAwesome CDN + Vue unpkg — cold-offline first load = broken/unrendered (`v-cloak`); warm cache = works fully offline thereafter for reads | GitHub UI: **None offline** — Project page, field edits, issue open all require internet; no offline board cache. `gh` sync also needs net (mirror file reads work offline in Termux) | **KEEP-THIN-LOCAL** — the one capability GitHub cannot replace: **inline-CSS generated snapshot, zero CDN, zero network**, readable cold-offline via localhost/`file://`. Quantified: GitHub board ops offline = **0%**; thin snapshot read-glance offline = **100%** (board *mutations* offline remain adapter/Termux-file work until next sync, per §12.3 mirror) |
| F20 | `scripts/serve-dashboard.sh` launcher (+ `commands/startup-dashboard.md`, `startup-init.md` refs, `termux-open-url`) | Prefers hardened → legacy → install roots; opens `http://localhost:$PORT/dashboard` | Deep-link to Project #1 replaces board-opening purpose | **KEEP-THIN-LOCAL** — repurposed launcher (§3a/§3b): generate mission snapshot, serve thin page, and open Project URL; renamed purpose, kept path for compat (§3d) |

**Tally (20 rows): REPLACE-by-GitHub = 2 (F01–F02, the two live human board workflows) ·
KEEP-THIN-LOCAL = 9 (F03–F05, F08, F15–F17, F19–F20) · DELETE = 9 (F06–F07, F09–F14, F18).**
DELETE is dominated by endpoints/code with verified zero consumers or
device-dead paths — retirement risk concentrates in F01 phone ergonomics, not
in the API surface.

**LAN note (correcting a common assumption):** *both* servers bind
`127.0.0.1` only (hardened `server.listen(PORT,'127.0.0.1')`; legacy likewise).
There is **no current LAN/other-device access to lose** — "phone access" today
means the same Moto G84's browser → Termux localhost. A deliberate LAN bind
for the thin server is a possible later security decision, not a parity item.

---

## 2. Android parity sign-off checklist (founder) — Phase 3 gate

**Gate rule (per revival Phase 3): retire the Vue board only after parity is
confirmed on Android Chrome.** Sign-off happens on the Moto G84 (or founder's
Android Chrome), project URL `https://github.com/users/arielfrja/projects/1`,
before any §3d deletion. Work top-to-bottom; record **Pass / Fail / Waive-with-note**
per step. Create the TEST item in step 0 — never move a real task for testing.

**0 · Setup (2 taps)**
- [ ] 0.1 Charge ≥30%, Android Chrome signed into GitHub as `arielfrja`, open Project #1 link above; page loads private board (not a 404/login wall).
- [ ] 0.2 Create/choose a throwaway item: in Table view `+` new item titled `[TEST-SIGNOFF] move-me`, Status `SPRINT_BACKLOG_REFINEMENT`, Priority `MEDIUM`, Agent `dev-agent`. (If create-in-Table is awkward, use `gh issue create` from Termux and confirm it appears — note which path you used.)

**1 · Views (the core parity question)**
- [ ] 1.1 **Table view** (`View 1`): scrolls vertically, all 26 items reachable, fields readable at phone width without pinch-zoom fights.
- [ ] 1.2 **Sprint Board**: 19 Status columns — can you horizontally reach `DEV_EXECUTION`/`CLOSED`, or are far columns effectively lost? One-column-at-a-time (today's dashboard mobile pattern) vs GitHub behaviour: note it.
- [ ] 1.3 **Roadmap view**: opens; record whether items appear (depends on Iteration/dates being populated — expected sparse/empty today; Roadmap is **not** a sign-off blocker if Table+Board pass, but record it).

**2 · Find & filter**
- [ ] 2.1 Filter/group by **Agent** = `dev-agent` → only dev tasks show.
- [ ] 2.2 Filter by **Priority** = `HIGH`; clear filter.
- [ ] 2.3 Search `[FEAT-1785781496044]` → item found; open it.
- [ ] 2.4 Item detail: title, `autoai_id` + body, labels (`agent:`/`priority:`/`type:`/`autoai`), Priority/Agent fields all present and correct.

**3 · Mutation round-trip (on the TEST item only)**
- [ ] 3.1 In Table view set TEST item Status `SPRINT_BACKLOG_REFINEMENT → IN_PROGRESS`; reload page; value persisted.
- [ ] 3.2 Switch to Sprint Board; TEST item visible under In Progress.
- [ ] 3.3 Set it **back** to `SPRINT_BACKLOG_REFINEMENT`; reload; persisted. (Termux cross-check by CEO agent: `gh project item-list 1` matches.)
- [ ] 3.4 (Optional but preferred) Close the TEST issue / remove from project; confirm board count returns to baseline.

**4 · Ergonomics verdict (subjective, decisive)**
- [ ] 4.1 Tap targets, text legibility, single-hand reach acceptable for daily glance? Compare honestly vs today's dashboard mobile column-switcher.
- [ ] 4.2 Any view you refuse to use on phone = list it as a **parity exception** (exceptions can be waived only if thin-local snapshot covers that glance, §3b).

**5 · Offline truth check (expected GitHub fail — records the thin-local justification)**
- [ ] 5.1 Airplane mode ON → open Project #1: record failure/staleness. (Expected: unusable.)
- [ ] 5.2 Airplane OFF → reload: board recovers, TEST status (3.3) intact, no duplicate item.

**6 · Dashboard-only features — confirm nothing must-keep is lost**
- [ ] 6.1 Meetings tab: list (incl. latest `micro_sync` log) browsable — is repo/snapshot replacement acceptable (§3b)?
- [ ] 6.2 Agents tab: sample one RAM per tier (CEO, dev, QA) — read-only snapshot acceptable? **Browser RAM *edit* is desktop-only today and never worked on Android — confirm you accept losing it (move to Termux/agent edits).**
- [ ] 6.3 Header quota meter shows `N/A`; sidebar pipeline shows stale/hardcoded values — confirm neither is relied upon (nothing real to lose, §4).
- [ ] 6.4 "Inject User Story" button / card click — confirm you never successfully used it (it is undefined code today, F02).

**Sign-off block** — ☐ PASS (exceptions listed: ______) · ☐ FAIL (blocking items: ______) —
Founder signature/date: __________ · Result filed to `docs/strategy/` ·
**No §3d deletion before this block is PASS/Waived.**

### 2.x 3c live TEST-bug proof (2026-12-11, CEO Cycle 4)

- **Run:** `feedback-ingest.sh . bug "TEST-SIGNOFF …" --github` → FB-1796990613,
  inbox `GITHUB_ISSUE` line stamped by the sync adapter's per-task `issue:` line
  (Cycle-4 task-1 enhancement). **Parser bug found+fixed live:** ingest grabbed the
  first URL in full-sync output (#1, an old FB issue) — fixed to match the FB id's
  own `issue:` line (feedback suite 55/55 after).
- **Verified live:** real issue **#31** OPEN→(cleanup) CLOSED, labels
  `autoai/type:bug/agent:dev-agent/priority:high`, body `autoai_id:` marker,
  Project #1 Status=DEV_EXECUTION, board task matched.
- **Cleanup (fallback):** GitHub issue DELETE via REST refused **404 Not Found**
  (issues are not REST-deletable) — per CEO fallback the issue was closed and the
  board task closed-out as TEST instead of deleted; local shim artifacts reverted
  (inbox file deleted, insights line removed, telemetry 3→2).
- **Parity:** before 27/27/27 (21C/2R/4S) → after **28/28/28 (22C/2R/4S)**
  board=Project=issues exact (TEST task retained CLOSED — intentional, labeled).

---

## 3. Phased execution checklist (later cycle — after roster migration lands)

*Ordering constraint:* 3a touches `dashboard/index.html` (roster track owns its
arrays now) → start only after that lands. Files stay in-repo until §2 sign-off
(revival Phase 3 rollback) — every step below is additive-first, deletion last.

### 3a · Board-tab deep-link + deprecation banner — Effort S (2–4 h) · Risk L

**Do:** Kanban tab gains a prominent banner/button: "Board moved → Open
GitHub Project #1" (URL resolved from `.agile_system/github-project.json`
`project.number`/`owner`, not hardcoded `1` in template instances), plus one
line under the board path label. `startup-dashboard` opens Project + dashboard.

| Files | Change |
|---|---|
| `dashboard/index.html` | Banner div in kanban tab only (link + text); no logic changes |
| `commands/startup-dashboard.md` | Report both URLs (Project + localhost dashboard) |
| `scripts/serve-dashboard.sh` | Also `termux-open-url` the Project URL (keep dashboard URL) |

**Tests:** `bash -n scripts/serve-dashboard.sh` · load
`http://localhost:8080/dashboard#/kanban` (Chromium/Android) banner visible,
link lands on Project #1 · `node scripts/test/github-project-sync-test.js`
still PASS (60) · board counts unchanged.
**Rollback:** revert banner commit; servers/UI untouched functionally.

### 3b · Meetings/workspaces/ceremony/telemetry → generated thin mission page — Effort M (1–2 d) · Risk M

**Choice: generated static snapshot, not repo-links-only.** Rationale: (i) F19 —
GitHub/repo browsing is online-only, snapshot is cold-offline; (ii) ceremonies
already only read files (`ceremony.sh`/`ceremony-run.sh` verified — no HTTP),
so a generator reading the *same files* at ceremony/serve time adds no new
coupling; (iii) 193 meeting logs + 15 RAM files as raw repo-tree spelunking
fails the Android glance test that F03–F05 must pass. Repo blob links remain
inside the snapshot as the online deep-dive path.

**Minimal form:** one generated `mission.html` — inline CSS, **zero CDN/zero
external requests**, sections: ceremony state (`ceremony_state.json`), board
snapshot counts (mirror, read-only, labelled "mirror — GitHub is SOT"),
telemetry summary + quota (`N/A` unless sourced, F08), meetings index
(newest 50 + link to full `docs/meetings/` listing), agent roster (from
mapping+`agents/`, F04) with RAM links, Project deep-link header.

| Files | Change |
|---|---|
| `scripts/generate-mission-page.js` (new, zero-dep Node) | Reads `.agile_system/{ceremony_state,telemetry,board}.json`, `docs/meetings/*.md` listing, `agent_workspaces/*/context.md` listing, `.agile_system/github-project.json`; emits `dashboard/mission.html` (generated, regenerated on serve/ceremony — do not hand-edit) |
| `scripts/serve-dashboard.sh` | Run generator first, then serve (hardened server still, transition mode); open `/dashboard/mission.html` + Project |
| `scripts/control-tower-server-hardened.js` | Transition only: keep static + aliases (F15) read-only; `/api/*` untouched until 3d |
| `scripts/ceremony-run.sh` | (Optional hook) regenerate snapshot at ceremony close — proves F04/F08 derivation needs no server |
| `dashboard/index.html` | Meetings/Agents tabs gain "Open mission page" links (tabs themselves untouched until 3d) |

**Tests:** run generator twice → byte-identical output (deterministic) ·
`grep -c 'https://\|cdn\.' dashboard/mission.html` = 0 external refs (Project
link excepted) · counts in page = `ls docs/meetings/*session*.md | wc -l` and
workspace count = `ls .agile_system/agent_workspaces/` (derived, not
hardcoded — roster-proof) · headless load (Chromium `--dump-dom`, network
blocked) renders ceremony `IN_SESSION` + counts · serve smoke:
`bash scripts/serve-dashboard.sh 8099 & curl -s localhost:8099/dashboard/mission.html` 200.
**Rollback:** generator/serve-hook are additive; delete generator + hook,
dashboard tabs revert to sole path. No data files altered.

### 3c · `feedback-ingest.sh --github` (bug → Issue) — Effort M (1–2 d) · Risk M

**Design sketch (reuses sync-adapter patterns, `scripts/github-project-sync.js`):**
- Order preserved: local shim first, always — inbox file
  (`docs/feedback/inbox/`, open-write), `insights.md` append, telemetry
  `feedback_received++`, and (today's behaviour) `board.json` DEV_EXECUTION
  task. `--github` adds a best-effort second step; failure/offline never
  blocks or rolls back the shim (offline-first §12.3).
- Issue creation mirrors adapter conventions: title `[FB-<ts>] <title>`,
  body `autoai_id: FB-<ts>` + signature footer, labels `autoai`, `type:bug`,
  `priority:high`, `agent:dev-agent`; add to Project from instance config
  (`.agile_system/github-project.json` resolved per §12.2 — placeholders
  refuse, exactly like sync `--apply`); set Status=`DEV_EXECUTION`,
  Priority=`HIGH`, Agent=`dev-agent` via GraphQL field values. **Idempotent:**
  search `autoai_id: FB-<ts>` before create (sync adapter's marker search);
  re-runs/retry never duplicate.
- **Offline queue:** inbox file gains `github: PENDING|CREATED #<n>|SKIPPED`
  line; a later ingest/ceremony reconcile retries PENDING by marker search.
- **Scope:** bugs only in v1 (features → CPO roadmap per §10, unchanged).
  Default **OFF** per instance (explicit `--github` or instance-config flag);
  dry-run flag prints resolved instance + planned ops, executes nothing.
- **CS-only-read preserved:** read restriction stays a runner/CS-agent
  convention over `docs/feedback/inbox/` (§10.5, §12.4) — the GitHub step
  widens nothing; note in the record that issue body is repo-visible, so
  details must carry no secrets/PII beyond a user id (exception-logging rule).

| Files | Change |
|---|---|
| `scripts/feedback-ingest.sh` | Parse `--github`, write status line, delegate creation step |
| `scripts/github-project-sync.js` | Extract/reuse shared create+add-to-project helper (single marker-search implementation; sync test must stay green) |
| `.agile_system/github-project.json` / `templates/github-project-mapping.json` | Instance resolution + feedback defaults (Status/Priority/Agent for bugs) |
| `scripts/test/feedback-ingest-test.sh` (new) or extend sync test | Dry-run/no-config refusal/idempotency fixtures |

**Tests:** `node scripts/test/github-project-sync-test.js` PASS ·
ingest without `--github` = today's behaviour byte-for-byte (board task) ·
`--github` with unresolved instance refuses `gh` execution · TEST bug with
`--github` creates exactly one issue, second run creates none (marker) ·
`gh project item-list 1` vs `board.json` counts converge after `--pull`/sync.
**Rollback:** flag off = shim-only; created issues bulk-findable by label
`autoai` + marker, closable in one `gh` sweep; `board.json` task remains mirror.

### 3d · Server + Vue retirement — Effort S–M (½–1 d) · Risk M (habit change, gated)

**Removal criteria — ALL required:**
1. §2 Android sign-off PASS (or waived exceptions covered by 3b snapshot).
2. 3a banner live ≥7 days / ≥1 sprint cycle with Project as daily board.
3. 3b snapshot proven cold-offline (`file://` or localhost, network blocked)
   and lean enough that F03–F05/F08 glances pass §2.6.
4. 3c proven once end-to-end on a TEST bug (one issue, no duplicate on retry).
5. Mirror parity proven: `gh` item counts/statuses = `board.json` mirror
   (the 26/26 check in this doc's header, rerun).
6. Zero-consumer grep clean: no `/api/events|/api/mutate|EventSource|/api/board`
   references in `scripts/ commands/ agents/ templates/ src/ dashboard/`
   (generator excluded) — expected already true today for scripts/commands.

| Files | Change |
|---|---|
| `scripts/control-tower-server.js` | **Delete first** (fallback-only since Phase 0; `serve-dashboard.sh` fallback chain updated) |
| `scripts/control-tower-server-hardened.js` | **Delete** after criteria 1–6; interim stripped static-only form is acceptable stop-point if criteria slip |
| `dashboard/index.html` | **Delete Vue board** (609 lines incl. dead `openTaskModal`, FS-API paths F06/F07, CDN deps) — `mission.html` generation output remains the local page |
| `scripts/serve-dashboard.sh` | Rewrite: generate snapshot → serve via generic static (`python3 -m http.server --bind 127.0.0.1`) or open `file://` + Project URL; keep filename as compat shim one cycle, then rename `serve-mission.sh` |
| `commands/startup-dashboard.md`, `commands/startup-init.md`, `README.md`, `install.sh` (echo line), `scripts/check-updates.sh` (whitelist: drop both servers, add generator) | Update references/whitelist (specs §12.5 row updated by spec owner in same later cycle — not this run) |

**Tests (exact):**
```
for t in scripts/test/*-test.js; do node "$t" || exit 1; done   # incl. github-project-sync-test.js (60 PASS baseline)
bash -n scripts/*.sh scripts/lib/*.sh install.sh
node --check scripts/*.js src/*/*.js
bash scripts/generate-mission-page.js && curl -s localhost:<port>/mission.html   # serve smoke
node scripts/github-project-sync.js                                              # dry-run counts
gh project item-list 1 --owner arielfrja --format json --limit 100             # parity vs board.json (header check)
grep -rn "control-tower-server\|/api/mutate\|/api/events" scripts/ commands/ agents/ src/ dashboard/  # expect: generator/docs only
```
**Rollback:** single revertible deletion commit (files stay in repo until
sign-off per revival Phase 3); pre-deletion tag/release restores Control
Tower wholesale; mirror + snapshot + Project unaffected by the revert.

---

## 4. Recommendation (CEO-ready)

**Approve GitHub Project #1 as the primary human board UI now, retain only a
thin generated local mission page (inline, offline, file-derived) for
ceremony/telemetry/meeting/RAM glanceability, and retire the Vue board plus
both Control Tower servers — hardened `/api/*`, SSE, and mutate included —
in the gated §3 sequence, with deletion only after the §2 Android sign-off.**
The evidence supports moving fast on everything except deletion: board parity
is verified 26/26 id+Status today, the UI never actually used SSE/mutate
(zero consumers repo-wide), its task-edit button is undefined dead code, its
RAM editor never worked on Android, and its quota/pipeline header renders
`N/A`/hardcoded values — so the real retirement risk is narrow and testable:
19-column Sprint Board ergonomics on a phone (F01/§2.1–2.2) and cold-offline
board access (F19, mitigated for *reading* by the snapshot, never for GitHub
mutations). Execute 3a→3b→3c in the next cycle (post-roster-migration), hold
3d behind the signed §2 checklist, and let the §12.3 mirror keep ceremonies
and Termux agents running unchanged offline throughout.

### 4.1 Everything with NO GitHub replacement — loss register (accept or mitigate explicitly)

1. **Browser RAM editing** (F06) — desktop FS-API only today, never on Android.
   Mitigation: Termux/agent file edits (the path agents already use).
2. **Live push updates** — SSE never had a client (F13); UI 3 s polling becomes
   GitHub reload (online) / snapshot regeneration (offline). Accept: glance
   freshness, not correctness, is lost.
3. **Cold-offline board *operations*** (F19) — GitHub UI/gh sync = 0% offline.
   Mitigation: mirror file stays the offline working copy (§12.3); mutations
   queue to next sync/adapter run. Board *reading* offline survives via snapshot.
4. **Quota/pipeline header** (F08) — nothing real today (`N/A` + hardcoded);
   quota breaker itself is kept per spec (`system_snapshot.json`, §6.1) — only
   the decoration dies.
5. **Direct browser folder write** (F07) — replaced by adapter/`gh` write path;
   desktop-Chrome-only convenience, gone by design.
6. **Markdown rendering of RAM/meetings** — *not a loss vs today* (raw
   textarea + plain links now; `FEAT-1785781496044` formatter is still backlog).
   GitHub blob view renders md online; snapshot stays plain — wishlist gap, not parity gap.

### 4.2 Non-obvious deletion side-effect to preserve

`POST /api/mutate/task-status` is today the only writer that appends a
`TASK_STATUS_UPDATED` audit event via `src/engine/event-store.js` (best-effort,
never blocks board writes). Deleting the endpoint (F14) is safe — nothing
consumes it — but if the PO values that audit trail, the *adapter/ceremony*
Status-transition path should append the same event in 3c/3d rather than
losing it silently. Ceremony-driven `board.json` writes today do not emit it.

---

*Evidence appendix (this run, read-only): `dashboard/index.html` (609 ln,
hash-router + 3 tabs + `openTaskModal` undefined), `scripts/control-tower-server-hardened.js`
(402 ln; `/api/board|telemetry|ceremony-state|events|mutate/task-status`,
aliases, `/meetings.json`, `127.0.0.1`), `scripts/control-tower-server.js`
(60 ln, legacy delta = hardened-minus-auth/SSE/mutate/atomic-io),
`scripts/serve-dashboard.sh` (hardened-preferred fallback chain),
`commands/startup-dashboard.md`, `templates/skills/standup_skills.md` +
`scripts/ceremony*.sh` (file-direct ceremony reads), `scripts/feedback-ingest.sh`
(board.json bug path, no GitHub yet), `templates/github-project-mapping.json`,
`specs.md` §12.3/§12.5, revival Phase 3. GitHub: `gh project list/view/field-list/
item-list 1` + GraphQL views (TABLE/BOARD/ROADMAP) + 26/26 id+Status parity
script. Greps for SSE/mutate/dashboard-API consumers across
`scripts/ commands/ agents/ templates/ src/` returned no consumers outside the
hardened server. No files or GitHub state were modified by this assessment.*
