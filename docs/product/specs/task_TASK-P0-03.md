# TASK-P0-03 — Containerized Prototype Execution Sandbox

- **Spec source:** `docs/strategy/board_restructure_spec.md` → TASK-P0-03
- **Priority:** HIGH (P0 — Immediate Stabilization)
- **Status:** OPEN (READY 2026-08-09)
- **Assignee:** devops-agent (owner) / chief-scientist-agent (consumer)
- **Domain:** delivery payload (DevOps)

## Objective
Give the R&D domains a way to run prototype scripts safely: inside an isolated
container when available, otherwise in a timeout-bounded subprocess.

## Design Pattern (intent — adapt to what exists on the host)
Runtime Detection → Isolated Sandbox Execution → Timeout Fallback. A shell entry
point (`scripts/lib/sandbox_exec.sh`) that other scripts call with a script path
and optional timeout.

## Behavioral Rules
1. Detect the available container runtime by probing, in order: `docker`,
   `podman`, `nerdctl`. Use the first found.
2. If a runtime is found: execute the given script inside a lightweight container
   with the equivalent of `--network none`, `--memory 512m`, `--cpus 1.0`,
   `--read-only` root, tmpfs, running as non-root. Mount the repo `experiments/`
   dir read-only and `experiments/evaluations/` read-write (adjust paths only if
   the repo layout differs).
3. If no runtime: fall back to `timeout <sec> python3 <script>` for `.py` scripts
   (adjust interpreter by file extension if needed).
4. Use a default timeout (e.g. 30s) unless caller passes one. Timeout must exit
   with code 124 (POSIX `timeout` convention).
5. If the script attempts network access inside the sandbox, it must be blocked or
   fail gracefully (no silent escape).

## Deliverable
Executable `scripts/lib/sandbox_exec.sh` (shebang, `chmod +x`). If the repo
already has a sandbox helper in `scripts/lib/`, extend it rather than duplicating.

## Acceptance Criteria (must pass)
- `scripts/lib/sandbox_exec.sh` exists and is executable.
- A test script that tries to reach the network fails gracefully or is blocked.
- A script that exceeds the timeout exits with code `124`.