# TASK-P0-04 — CLI Install Format Transformer (install.sh)

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P0-04
- **Priority:** HIGH (P0 — Immediate Stabilization)
- **Status:** OPEN (READY 2026-08-09)
- **Assignee:** devops-agent (owner)
- **Domain:** delivery payload (DevOps)

## Objective
Make the installer robust across the currently supported CLI agents (opencode,
Claude Code, Aider, generic/custom) and across filesystems that do not support
symlinks (container volumes, non-POSIX mounts).

## Design Pattern (intent — adapt to environment)
Target CLI Detection → Native Format Generation → Direct File Copy (replace
fragile `ln -s` with `cp`).

## Behavioral Rules
1. Detect the target CLI environment from the invocation args (e.g. `--target
   opencode`, `--target claude`, `--target aider`) or from the presence of the
   target's config directory in the home dir. Unknown targets must fail with a
   helpful message listing supported values.
2. Generate agent definitions in the target's **native format**:
   - opencode → AGENTS.md-style sections
   - Claude Code → Markdown with YAML front-matter
   - Aider → YAML definitions
   The existing `agents/` tree is the source of content; the emitter must
   transform it, not hardcode a single format.
3. Replace every `ln -s` installation step with `cp` so files survive mounted
   container volumes and non-POSIX filesystems. Broken symlinks left over from
   earlier installs must be replaced, not retained.
4. Preserve the existing flags: `--target <cli>`, `--copy`, `--dry-run` if
   present. `--copy` must force the cp path explicitly.

## Deliverable
Updated `install.sh` (single file) preserving all current behaviors except the
symlink-vs-copy change. Update `README.md` install section if it documents the
old behavior.

## Acceptance Criteria (must pass)
- `./install.sh --target opencode --copy` exits 0 when run against a scratch
  target dir (no repo mutations required to test — use a temp dir).
- Installed agent definition files in the target dir are valid for that format
  (parse AGENTS.md / front-matter).
- No `ln -s` calls remain in `install.sh`.