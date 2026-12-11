# Customer Insights

> Owned by: CS — aggregated user feedback, feature requests, pain points

## Feedback Log
- [2026-08-03 11:31] **bug:** Control Tower board empty on Android - showDirectoryPicker unsupported
  — REPORTED_BY: StatVision enterprise (arielfrja founder). SEVERITY: High. ROOT_CAUSE: dashboard
  used File System Access API (showDirectoryPicker) with no HTTP fallback; unsupported on Android.
  STATUS: **RESOLVED 2026-08-03** — HTTP-first loading shipped (FB-1785745869, CLOSED on board).
  VERIFICATION: /dashboard, /board.json, /telemetry.json all HTTP 200; 8/8 headless-chromium DOM
  assertions passed. (inbox: docs/feedback/inbox/2026-08-03_1131_bug_control-tower-board-empty-on-android---s.md)

## Feature Requests
- Desktop FS-API regression verification pass (ensure Connect Folder still works on desktop) — EPIC added to board
- External adoption packaging (npm publish, new-founder walkthrough) — EPIC added to board

## Pain Points
- **Mobile UX gaps** (resolved): dashboard depended on browser File System API — invisible on
  Android; now HTTP-first. Secondary: dashboard is single-user/local-first (see churn analysis).
- **Feedback friction**: intake only via scripts/feedback-ingest.sh — webhook/Tasker/WhatsApp
  integration proposed (roadmap backlog).
- [2026-08-03 14:01] **bug:** dashboard#/meetings renders white blank page (no hash router) — REPORTED_BY: StatVision enterprise (founder arielfrja). SEVERITY: Medium-High - dashboard works at default view but #/meetings is a white blank page. TESTED (StatVision cs-agent, 2026-08-03 12:45): dashboard/index.html (565 lines) has NO hash routing (rg hash|hashchange|route|#/ = 0 matches); navItems (line 325) has only 2 views: kanban + agents; template renders only v-if blocks for activeTab==='kanban' (line 126) and 'agents' (line 187). Unknown hash like #/meetings matches no activeTab -> Vue renders nothing -> white page. RELATED: FB-1785745869 fixed HTTP-first loading; this is the next template gap - the resume protocol references a Command Center + Meetings module that was never implemented. PROPOSED_FIX: (1) lightweight hash routing (hashchange listener) mapping #/overview->kanban, #/agents->agents, #/meetings->meetings; (2) Meetings panel listing docs/meetings/*_session.md + ceremony state via control-tower-server; (3) or minimal: redirect unknown hashes to #/overview. FIX_SCOPE: dashboard/index.html + control-tower-server.js route. TEST: open localhost:8080/dashboard#/meetings must show meetings list not blank; unknown hashes must not white-screen. NOTE: StatVision will pick up fix on next /startup-update sync. (inbox: /data/data/com.termux/files/home/data/development/AutoAiStartup/docs/feedback/inbox/2026-08-03_1401_bug_dashboardmeetings-renders-white-blank-pa.md)
