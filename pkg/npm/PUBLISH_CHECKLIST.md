# NPM Publish Checklist — `auto-ai-startup`

> Owner: devops-agent · Task PKG-1785763442-01 (EPIC-1785749775-02, O3.KR1)
> Status: **PREP COMPLETE (2026-08-03)** — actual publish is a ⛔ FOUNDER GATE, never automated.

## ⛔ Gate: Real publish requires founder approval
Publishing to the public npm registry is an **external financial/legal action**
(Human Intervention Gate #2 per `specs.md`). Do **NOT** run `npm login`, `npm publish`,
or bump the public version without the founder. This checklist is the pre-flight —
everything here can and should be done locally, today.

---

## Pre-flight (local, no registry — all done, verified 2026-08-03)

- [x] **Metadata staged** — `pkg/npm/package.json.prep` adds what root `package.json` lacks:
      `engines` (`node >= 18`), `main` (`install.sh`), `sideEffects: false`, plus `VERSION` and
      `LICENSE` in the `files` whitelist. Apply by copying `.prep` over the root `package.json`
      **when the founder approves the publish window** (see Step 3).
- [x] **`.npmignore` drafted** — `pkg/npm/.npmignore` excludes `.git/`, `.opencode/`, `tests/`,
      `node_modules/`, workspace state (`.agile_system/`, `agent_workspaces/`, `experiments/`,
      `docs/`, `infra/`, `pkg/`). Copy to repo root before packing.
- [x] **Whitelist verified** — all 10 `files` entries exist on disk; `install.sh` is executable
      (`-rwx------`, npm preserves the executable bit for `bin`).
- [x] **`npm pack --dry-run`** — tarball contents inspected; `.git`/`.opencode`/`tests` absent,
      runtime dirs (`agents/commands/scripts/dashboard/skills/templates`) present, `install.sh`
      + `specs.md` + `AGENTS.md` + `README.md` + `VERSION` + `LICENSE` present.

## Publish steps (FOUNDER-APPROVED window only)

1. **Login** — `npm login` (founder account; OTP required).
2. **Apply staged metadata** — copy `pkg/npm/package.json.prep` → `package.json`;
   copy `pkg/npm/.npmignore` → `.npmignore`.
3. **Version bump** — `npm version <minor|patch>` (keep in sync with `VERSION` file —
   `check-updates.sh` treats the `VERSION` marker as release metadata, `specs.md` §11).
4. **Hygiene re-check** — `npm pack --dry-run`; confirm: no `.git/`, no `.opencode/`, no
   `tests/`, no `node_modules/`, no `*.log`; `install.sh` executable bit intact; tarball
   size sane (< 1 MB expected; dashboard + skills are small).
5. **Publish** — `npm publish --access public` (package is MIT/OSS).
6. **GitHub release tag** — create tag `v<version>` on `main` + a release (this is what
   `check-updates.sh` polls to auto-update installed projects, `specs.md` §11).
7. **Post-publish smoke** — in a clean dir: `npm install -g auto-ai-startup` then
   `auto-ai-startup --target opencode --copy` (or `--dry-run`) — must behave like a repo
   install; then `npm uninstall -g auto-ai-startup`.
8. **Record** — update `README.md` (Install → npm path from "future" to "available"),
   close EPIC-1785749775-02 sub-tasks, set O3.KR1 → 100 in `.agile_system/okrs.json`
   (founder/QA sign-off on the adoption walkthrough acceptance test).

## Rollback (if something goes wrong after publish)
- `npm unpublish auto-ai-startup@<version> --force` within 72h (or `npm deprecate` after),
  then fix + republish as the next version. Never edit a published tarball.

## Verification evidence (this prep)
- `package.json` read (root) — name/bin/files present; engines/main/sideEffects absent → staged in `.prep`.
- `install.sh` executable + copies agents/commands/scripts/dashboard/skills (flat for opencode).
- `scripts/check-updates.sh` syncs `$ROOT/VERSION` → project → VERSION added to whitelist.
- `skills/` empty at repo root (npm skips empty dirs — no action; revisit before publish if skills are added).
- `npm pack --dry-run` executed locally (no registry contact).
