# Git Skills

## Branch Naming
- `feature/<short-scope>` — new features
- `fix/<short-scope>` — bug fixes
- `research/<spike-id>` — R&D spike work in `experiments/` (never merged to main; tag with spike id)
- `chore/<scope>` — tooling, deps, refactors

## Commit Format
Conventional Commits:
`<type>(<scope>): <subject>`
Types: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`, `research`, `ops`

## PR Workflow
1. Branch off `main`
2. Push branch, open PR
3. `@tech-lead-agent` reviews architecture; gate on `CODE_REVIEW` state
4. Squash-and-merge on approval; delete branch
5. Tag releases `vX.Y.Z` after `PRODUCTION_RELEASE`

## Sandbox Discipline (R&D)
- PoC work in `experiments/prototypes/` lives on `research/*` branches
- Promoting PoC to `src/` requires VP R&D Go ruling and a clean refactor commit (no `experiments/` imports in `src/`)
