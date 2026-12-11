# External Adoption Packaging — Gap Analysis

> Owned by: PO — EPIC-1785749775-02 (O3.KR1: README + specs.md complete for a new founder to install)
> Status: **ANALYSIS COMPLETE** (2026-08-03) — gaps moved to board tasks DOC-1785763442-01 (dev-agent) and PKG-1785763442-01 (devops-agent)

## 1. O3.KR1 Requirement (target = 100, current = 70)

> "README + specs.md complete for a new founder to install."

Acceptance bar: a brand-new founder can **clone → install → /startup-init → see their first pipeline run in <1 day, unassisted**.

## 2. README Coverage vs Requirement

| Requirement (what a new founder needs) | Current state | Verdict |
|----------------------------------------|---------------|:-------:|
| (a) **What the framework is** — 15-agent enterprise, one-liner install, 4 human gates, zero-loss memory | `README.md` L1–25: "What it gives you" + operational features | ✅ covered |
| (b) **Prerequisites** — Termux/Android vs desktop option, git, Node 18+ (dashboard), one supported CLI agent | No explicit section. Node 18+ only implied in "Unsupported CLI agents" L114; CLI agent auto-detect only shown in Install | ❌ **missing** |
| (c) **Install** — `./install.sh --target <cli> [--copy]`, auto-detect, dry-run/uninstall | `README.md` L27–52, incl. all 7 targets + npm future path | ✅ covered |
| (d) **First run** — what `/startup-init` does, seed-vision Gate 1, what to expect, first pipeline run | `README.md` L61–84 "Usage" lists the 4 slash commands + agent mentions + ceremony scheduling, but no step-by-step first-run walkthrough or expected state files | ⚠️ partial |
| (e) **Commands reference** — behavior + expected outputs of `/startup-init`, `/startup-dashboard`, `/startup-feedback`, `/startup-update` | Listed with one-line descriptions only; no behavior/state-file details | ⚠️ partial |
| (f) **Troubleshooting** — install.sh failures, unsupported CLI, port 8080 conflict, Node version, empty board | No section at all | ❌ **missing** |

### Consistency defect (also to fix)
- `README.md` L66 says `/startup-init # scaffold the 16-agent company` but L7 says **15** specialized AI subagents (and AGENTS.md/specs.md define a 15-agent enterprise). Wording must be unified (15 agents + critic quality gate = 16 files; pick one framing and apply everywhere).

## 3. NPM Publish Path Status (pre-publish prep)

| Item | State | Verdict |
|------|-------|:-------:|
| `package.json` exists with `name: auto-ai-startup`, `bin: {auto-ai-startup: ./install.sh}`, `files` list, repository metadata | Present (L54–59 of README already documents `npm install -g auto-ai-startup`) | ✅ baseline |
| `engines` (node >= 18), `main`, tarball hygiene (`npm pack --dry-run`, executable bit on `install.sh`, no `.git`/`.opencode`/`tests/` in tarball) | Not verified | ⚠️ to do (PKG-1785763442-01) |
| Publish checklist (login → version bump → publish → GitHub release tag for `check-updates.sh` → post-publish smoke) | Absent | ❌ to do (PKG-1785763442-01) |
| Actual publish | — | ⛔ **FINANCIAL/EXTERNAL GATE — founder approval required, never automated** |

## 4. specs.md Alignment Note

- `specs.md` (52 KB, canonical master spec) is substantial and already authoritative for: 15-agent org, 5-File Context Delta Rule, security/access matrix (§5), feedback pipeline (§10), update-check & sync cycle (§11).
- Recommended (tracked under EPIC scope): one alignment pass confirming `AGENTS.md` / `commands/` / `scripts/` still follow the spec after any README changes — no drift expected, verify only.

## 5. Board Tasks Created (this analysis → execution)

| Task | Owner | State | Closes |
|------|-------|-------|--------|
| DOC-1785763442-01 — README new-founder walkthrough + prerequisites + troubleshooting | dev-agent | SPRINT_BACKLOG_REFINEMENT | README gaps (b), (d), (e), (f) + 16-vs-15 wording |
| PKG-1785763442-01 — npm publish path prep (package.json metadata + publish checklist) | devops-agent | SPRINT_BACKLOG_REFINEMENT | npm path readiness (publish itself stays a gate) |

## 6. Acceptance Test Definition (for DOC-1785763442-01 completion)

Timed, fresh-environment walkthrough (recorded to `docs/product/adoption_walkthrough.md`):

1. **Clone** — `git clone https://github.com/arielfrja/AutoAiStartup.git && cd AutoAiStartup` (0:00–0:02)
2. **Prereqs met** — git + Node 18+ + one CLI agent present; Android/Termux or desktop documented path chosen (0:02–0:05)
3. **Install** — `./install.sh --target opencode --copy` completes with zero errors (0:05–0:07)
4. **Init** — run `/startup-init` in a fresh project dir; founder fills seed vision (Gate 1); scaffolding writes `.agile_system/`, `docs/`, `templates/` state files (0:07–0:12)
5. **Dashboard** — `serve-dashboard.sh` → board renders at :8080/dashboard#/overview over HTTP with no Connect Folder click (Android path) (0:12–0:15)
6. **First pipeline run** — a task flows through the board state machine (e.g., a seeded P0 epic moves past SPRINT_BACKLOG_REFINEMENT) without agent hand-holding (0:15–<1:00)

**PASS = steps 1–6 complete unassisted in under 1 hour** (target <10 min for steps 1–5; first full pipeline run within the day per O3.KR1).

## 7. Remaining EPIC Work After DOC/PKG

- Re-run audit against this gap doc once DOC-1785763442-01 lands (README should have zero ❌ rows).
- When ready, update `.agile_system/okrs.json` O3.KR1 → 100 (requires founder/QA sign-off on the acceptance test).
