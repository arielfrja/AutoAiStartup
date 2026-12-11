# QA Pass — Desktop FS-API Regression (QA-1785763485-01)

> Owned by: qa-agent — part of EPIC-1785749775-01 (O1.KR2). Status: **PASS with findings** (2026-08-03).
> Scope: verify the desktop File System Access (Connect Folder / `showDirectoryPicker`) path still
> works after the HTTP-first fallback shipped (FB-1785745869, CLOSED), and that the HTTP path
> remains the zero-interaction Android path.

## 1. Method

- **Static code analysis** — `dashboard/index.html` (FS-API branch, HTTP fallback, polling, RAM save)
  and `scripts/control-tower-server.js` (aliases + traversal guard).
- **Headless E2E (real browser)** — Chromium 148 via global puppeteer 25.3.0, Control Tower server on
  :8099. Desktop viewport (1440×900) + Android-emulated viewport (412×915, Android 14 UA).
- **HTTP smoke** — `GET /board.json`, `GET /dashboard`, traversal probe `..%2F..%2Fetc%2Fpasswd`.

## 2. FS-API path — CONFIRMED INTACT (static)

- `fsSupported()` (index.html:306) gates on `'showDirectoryPicker' in window`.
- `connectWorkspace()` (:413): non-FS browsers early-return with a clear status message; FS browsers
  call `window.showDirectoryPicker({ mode: 'readwrite' })` (:419) → `dataSource='local'` →
  `stopPolling()` → `loadBoardData()` + `loadTelemetryLocal()` → `startPolling()` (:424-426).
- `getFileHandle()` (:434) walks `getDirectoryHandle`/`getFileHandle` by path segments; `readTextFile`
  (:443) and `writeTextFile` (:451) use standard File System Access read/createWritable.
- `loadBoardData()` (:458) / `loadTelemetryLocal()` (:468) read `.agile_system/board.json` /
  `telemetry.json` from the connected folder.
- `startPolling()` (:480) is mode-aware: local → `loadBoardData()`; else HTTP → `loadBoardFromHTTP()`.
- **RAM write path intact**: `saveAgentRAM` (:518) → `writeTextFile('.agile_system/agent_workspaces/<id>/context.md')` — persists on disk in local mode.
- `sourceLabel()` (:499) distinguishes "Local Folder (File System API)" vs "HTTP Server (.agile_system/)".
- Server: ALIASES map (`/board.json`, `/telemetry.json`) resolved under the ROOT `startsWith` guard (403).

## 3. Headless E2E — 7/7 core checks PASSED

| # | Check | Result |
|---|-------|:------:|
| A1 | Desktop Chromium: `showDirectoryPicker` present → FS-API branch live | ✅ PASS |
| A2 | Desktop: Connect Folder CTA rendered | ✅ PASS |
| A3 | Board columns render via HTTP with zero interaction (desktop) | ✅ PASS |
| A6 | Source pill = "HTTP Server" before any folder connect | ✅ PASS |
| A7 | Picker-less Connect Folder keeps HTTP mode (graceful, no crash) | ✅ PASS |
| B2 | Android-emulated viewport: board renders via HTTP, zero gesture | ✅ PASS |
| B3 | Android: source pill = HTTP Server | ✅ PASS |

HTTP smoke: `/board.json` 200, `/dashboard` 200, `..%2F..%2Fetc%2Fpasswd` → **403** (guard holds).

### E2E caveats (methodology, not product bugs)
- **B1/B4** — UA spoofing cannot remove `showDirectoryPicker` from real Chromium 148, so the
  "Android: API absent" branch cannot be exercised headlessly. It is capability-gated in code
  (`fsSupported()` → banner text "This browser has no Folder Access API…") and was verified
  statically; the genuine absence on Android Chrome was the reason for the HTTP-first fix.
- **A4/A5** — see Finding F1 below (board-visibility defect, NOT a test artifact).

## 4. Findings

### F1 (P1) — Tasks in state `IN_PROGRESS` are INVISIBLE on the board
- `EPIC-1785749775-01`, `EPIC-1785749775-02`, `QA-1785763485-01` were moved to state `IN_PROGRESS`
  during EPIC execution, but the 16 canonical board columns (`.agile_system/board.json` `columns`)
  contain **no `IN_PROGRESS` state** (STRATEGY_DEFINITION … QA_AUTOMATION … CLOSED).
- The dashboard renders tasks per column via `getTasksByStatus(col.id)` (`t.state === col.id`), so
  tasks whose state is not a column **never render** — confirmed in headless DOM: the 3 `IN_PROGRESS`
  tasks' id badges are absent while `FB-1785745869` (CLOSED), `FB-1785754877` (DEV_EXECUTION),
  `DOC-1785763442-01` and `PKG-1785763442-01` (SPRINT_BACKLOG_REFINEMENT) all render.
- Impact: EPIC execution progress is hidden from the founder on the Control Tower; same symptom
  family as FB-1785754877 (unreachable dashboard views).
- Recommended fix (pick one, tracked for dev-agent/tech-lead):
  1. Add `IN_PROGRESS` to the board `columns` (dashboard FALLBACK_COLUMNS already includes it), or
  2. Enforce canonical states for in-flight work (DEV_EXECUTION for delivery, QA_AUTOMATION for QA).
- **This pass already moved QA-1785763485-01 → `QA_AUTOMATION`** (canonical) so it is visible again.

### F2 (Low) — True FS-API click-through is a manual desktop step
- Headless automation cannot drive the real OS folder picker (user gesture + picker UI). The
  automated checks prove the branch is live, the CTA renders, and failure degrades gracefully;
  the actual Connect Folder → pick folder → board renders from folder → RAM Save persists is the
  **founder's manual desktop verification** (see Section 5).

## 5. Pending manual verification (founder, desktop Chromium)

1. `bash scripts/serve-dashboard.sh` → open `http://localhost:8080/dashboard#/overview`.
2. Click **Connect Folder**, select the AutoAiStartup repo root.
3. Expect: source pill flips to "Local Folder (File System API)"; the 16-column board renders from
   the folder; polling switches to local reads (3s).
4. Open any agent RAM → edit → **Save RAM to Disk** → confirm
   `.agile_system/agent_workspaces/<id>/context.md` updated on disk.
5. Reload with HTTP-only (no folder): board still auto-loads (Android parity).

## 6. Verdict

**PASS** — the desktop FS-API path is intact and the HTTP-first path renders with zero interaction
on desktop and Android emulation. Traversal guard holds (403). One P1 visibility defect found
(F1) with a canonical-state fix applied to this task; one manual click-through remains (F2).

Hand-off: report F1 to dev-agent/tech-lead for the board-columns fix; EPIC-1785749775-01 closes on
founder confirmation of Section 5 + F1 resolution.
