# TASK-P0-02 — Hardened Control Tower Server & Auth Gatekeeper

> **Status refresh 2026-12-12 (TASK-C7-41, audit R-8): DONE**
> Implemented in base PR #32 and hardened by C7-11 (#78). Audit §8: Bearer 401 / Origin 403 / SSE / sanitize / session-token in `scripts/control-tower-server-hardened.js`; legacy server fallback-only, marked for deletion at retirement. `control-tower-atomic-test.js` (401/403/SSE) re-run PASS. Part of O4 KR1, ruled COMPLETE 2026-12-12. Note (forward-deprecated, not broken): mutate/SSE surface is retirement-bound (control-tower-retirement-assessment F10-F14) and remains canonical until Phase 3 per specs.md §12.5.
> Source: `docs/strategy/p1-p2-completeness-audit-2026-12-12.md` (TASK-C7-26 audit; verdicts per rule there). O4 KR ruling 2026-12-12: KR1 COMPLETE, KR2/KR3 PENDING (CEO closes after residual tasks land).


- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P0-02
- **Priority:** HIGH (P0 — Immediate Stabilization)
- **Status:** DONE (refreshed 2026-12-12, TASK-C7-41)
- **Assignees:** cso-agent (owner) / dev-agent (implementer)
- **Domain payload:** user_intent_raw.md + this file + api_contracts/latest.md + last_session.md + RAM

## Objective
Harden the Control Tower HTTP server so anonymous clients can no longer mutate board
state, cross-origin requests are rejected, and telemetry streams in real time.

## Design Pattern (implement intent, adapt to environment)
Bearer Token Gatekeeper + CORS Domain Matching + Input Sanitization, layered on the
already-verified `src/utils/atomic-io.js` persistence helpers.

## Behavioral Requirements
1. Read `STARTUP_API_KEY` from the environment. If unset, fall back to a local dev
   token and emit a visible security warning on startup.
2. Protect every mutation endpoint (`/api/mutate/*`) with HTTP Bearer token
   verification. Unauthenticated requests return `401 Unauthorized`.
3. Match request `Origin` against `ALLOWED_ORIGIN` (`http://localhost:8080` default).
   Untrusted origins receive `403 Forbidden`.
4. Expose a Server-Sent Events (SSE) endpoint at `/api/events` that streams
   telemetry updates to connected clients.
5. Read `.agile_system/board.json` and `.agile_system/telemetry.json` exclusively
   through `src/utils/atomic-io.js` (readJsonSafe).
6. Sanitize all user-submitted strings before persisting (strip HTML tags / escape
   XSS payloads; reuse any existing sanitizer in the repo before writing new code).

## Deliverable
A single self-contained server module, e.g. `scripts/control-tower-server-hardened.js`,
plain Node.js (no external npm deps unless already vendored), runnable like the
existing control-tower-server.js.

## Acceptance Criteria (must all pass)
- Module exists and starts; startup prints the dev-token warning when `STARTUP_API_KEY` is absent.
- Unauthenticated request to `/api/mutate/task-status` returns `401`.
- Request with `Authorization: Bearer <key>` succeeds with `200`.
- `GET /api/board` returns valid board JSON.
- `GET /api/events` opens an SSE stream.
- Cross-origin mutation (Origin not in allowlist) returns `403`.

## Self-Check Before Reporting Done
Run the server, then curl:
1. `curl -i <url>/api/board` → 200 + JSON
2. `curl -i -X POST <url>/api/mutate/task-status` (no token) → 401
3. `curl -i -X POST <url>/api/mutate/task-status -H "Authorization: Bearer $STARTUP_API_KEY"` → 200
4. `curl -i -X POST -H "Origin: http://evil.example" -H "Authorization: Bearer $STARTUP_API_KEY" <url>/api/mutate/task-status` → 403
Report the four HTTP codes as evidence.