# UX Assessment — Control Tower on Android (O1.KR2)

> Owned by: UX — EPIC-1785749775-01. Status: **ASSESSMENT COMPLETE** (2026-08-03) — board task QA-1785763485-01 (qa-agent) tracks the desktop FS-API regression.

## 1. Scope
Verify the Android-first dashboard experience after the HTTP-first fix (FB-1785745869, CLOSED): board must load on Android Chrome/Moto G84 at `localhost:8080/dashboard#/overview` with **zero** interaction (no Connect Folder click).

## 2. Verified: HTTP-first loading path (release 2026-08-03)
- `dashboard/index.html` now ships `fsSupported()` guard: when the File System Access API is unsupported (all mobile browsers), it falls back to HTTP loading of `/board.json` + `/telemetry.json`.
- `onMounted` auto-fetch: board renders without any user gesture; 3s polling keeps it live.
- `scripts/control-tower-server.js` serves ALIASES (`/board.json`, `/telemetry.json`) under the ROOT traversal guard — smoke-verified 200s; traversal 403/404.
- Evidence: 8/8 headless-chromium DOM assertions passed at release; devops smoke verified `/dashboard`, `/board.json`, `/telemetry.json` all 200.

## 3. Findings this pass

### F1 — NEW BUG IN PIPELINE: dashboard#/meetings white page (FB-1785754877)
- Reported: `dashboard#/meetings` renders a white blank page — the meetings view appears to lack a hash-router entry or fails to mount its content.
- Status: **DEV_EXECUTION** assigned dev-agent (delivery pipeline owns it; do not double-assign).
- UX impact: meetings log view (ceremony history) is unreachable — users see a blank route.
- Recommended acceptance: route renders the meetings log; no blank page; navigation between `#/overview`, `#/meetings`, `#/feedback` (and any other routes) is seamless.

### F2 — Telemetry quota meter shows fallback value
- `.agile_system/telemetry.json` top-level keys: `sprints`, `current`. `current` exposes velocity/cycle_time/bugs/deployments/active_users/retention_rate/mrr/okr_progress/research_spikes_run/feasibility_go_rate/feedback_received — **no `quota_utilization` field**.
- Dashboard quota gauge therefore renders the fallback (45% default) — misleading if the founder sees it.
- Recommendation: either emit `quota_utilization` from the ceremony/telemetry writer or remove/hide the gauge until the metric exists. Low severity, cosmetic — tracked for a backlog pass.

### F3 — Mobile layout (1080x2400, P-OLED, 405 ppi)
- Board loads via HTTP with no gesture (core KR satisfied).
- Remaining polish (non-blocking): task-card density and filter/search on mobile were previously noted in the roadmap backlog; auto-refresh cadence indicator not yet shown. These do not block O1.KR2 = 1.0.

## 4. Founder confirmation (required to close O1.KR2 → 1.0)
1. Open Chrome on the Moto G84 → `http://localhost:8080/dashboard#/overview`
2. Confirm the board renders without any Connect Folder interaction (HTTP path).
3. Confirm the 16-column board matches the desktop view.
4. Report pass/fail to CS (feedback loop) — QA-1785763485-01 tracks the desktop FS-API regression counterpart.

## 5. Status
- O1.KR2 progress: 0.5 → **0.8** (HTTP-first verified; awaiting founder device confirmation + desktop FS-API regression pass).
