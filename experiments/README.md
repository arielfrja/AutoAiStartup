# experiments/ — R&D prototypes, datasets, evaluations

Prototypes live in `experiments/prototypes/<name>/`, datasets in
`experiments/datasets/`, metrics in `experiments/evaluations/`. No PoC code
pollutes production (`src/` never imports from here).

## Canonical runner (TASK-C7-12, P0-03)

Run prototypes through the canonical experiments runner, **not** by invoking
`node`/`python3`/`bash` on the prototype directly:

```bash
bash scripts/experiments-run.sh [--timeout SEC] [--workdir DIR] [--pass-env NAME ...] <prototype-script> [-- <args...>]
```

Examples:

```bash
# estimation simulation (committed prototype)
bash scripts/experiments-run.sh --timeout 120 experiments/prototypes/estimation-simulation/simulate.js
bash scripts/experiments-run.sh --timeout 120 experiments/prototypes/estimation-simulation/simulate.js -- --self-test

# any .py / .sh / .js / executable prototype, with argv after --
bash scripts/experiments-run.sh --timeout 60 experiments/prototypes/<name>/run_<id>.py -- --flag value
```

`scripts/experiments-run.sh` is a thin adapter over
`scripts/lib/sandbox_exec.sh` (P0-03, unchanged) and adds what that API lacks
(argv forwarding, env scrubbing, work-dir confinement):

| Property | Behaviour |
|---|---|
| Timeout | `--timeout SEC` (default 30, or `$EXPERIMENTS_RUN_TIMEOUT`) is handed to `sandbox_exec.sh`; expiry exits **124** (POSIX `timeout` convention), propagated verbatim. |
| Env scrub | The prototype runs under `env -i` with an allowlist only: `PATH`, `HOME=<workdir>/home`, `TMPDIR=<workdir>/tmp`, plus `PREFIX`/`LANG`/`LC_ALL`/`TZ`/`TERM` when set, plus any explicitly named `--pass-env NAME`. Parent `AUTOAI_APP_KEY_*`, `GH_TOKEN`/`GITHUB_TOKEN`, `*_TOKEN` and other secrets are absent by construction. |
| Work dir / cwd | The prototype's cwd is the work dir (default: a fresh `mktemp` dir under `${TMPDIR:-$PREFIX/tmp}`, kept after the run and printed on stderr; or `--workdir DIR`). Relative-path writes land there. |
| Exit codes | The prototype's exit code is propagated verbatim (including 124 on timeout). Runner usage errors exit 2. |
| Output | Prototype stdout/stderr pass through untouched (sandbox + runner notices go to stderr only), so result capture for reports is unchanged. |
| Missing sandbox | If `scripts/lib/sandbox_exec.sh` is missing, the runner **refuses** (exit 2) rather than running the prototype unconfined. |

Tests: `bash scripts/test/sandbox-exec-test.sh` (timeout→124, env scrub,
cwd confinement, exit-7 propagation, happy path, refusals, network probe).

### Fallback honesty (read before trusting the sandbox)

`sandbox_exec.sh` prefers a container runtime (`docker` → `podman` →
`nerdctl`, `--network none`, memory/CPU limits, read-only rootfs) and falls
back to a **timeout-bounded subprocess** when no daemon is reachable (the
normal case on Termux/Android, where the docker *client* exists but no daemon
can run). In fallback mode:

- network is **not blocked** (impossible without root) — `sandbox_exec.sh`
  warns on stderr, and the timeout still bounds any network attempt;
- cwd/`HOME`/`TMPDIR` confinement is **cooperative only** (same UID): a
  prototype writing to an absolute path outside the work dir can still do
  so. Treat fallback confinement as accident-prevention, not a security
  boundary (same Tier-0 honesty as `scripts/agent-env.sh`).

Known pre-existing P0-03 container-path limitation (not introduced here):
`sandbox_exec.sh` passes the host-absolute script path into the container
while mounting the repo at `/repo`, so container mode only works when host
and container paths coincide. Fixing that path translation is a follow-up.

## Entry-point inventory

| Entry point | Status |
|---|---|
| `scripts/experiments-run.sh` | **Canonical runner** (this document). |
| `experiments/prototypes/estimation-simulation/simulate.js` (committed) | Run via the canonical runner (see its README). Default `results.json` is written beside the script — works in fallback mode; in container mode the repo is read-only except `experiments/evaluations/`, so pass `--out` under the work dir / evaluations there. |
| `experiments/prototypes/run_<id>.py` convention (templates/specs) | Run via the canonical runner. (`specs.md` §9.2's earlier `run_experiment.py` placeholder pointed at a file that never existed; it now names the runner.) |
| `experiments/prototypes/agent-env-spike/run-all.sh` → `tier0/1/2-*.sh` → `mock-workload.sh` | **Follow-up (not in this change):** this spike directory is gitignored/local-only (not present in a fresh clone), so it cannot be wired by PR. When running it locally, route each tier through the runner, e.g. `bash scripts/experiments-run.sh --timeout 600 experiments/prototypes/agent-env-spike/tier0-prototype.sh` (tiers write `results-*.txt` beside themselves via `$HERE`, which assumes fallback mode). `mock-workload.sh` is invoked by tier0 internally and inherits tier0's scrubbed env transitively; per-call sandboxing of it is part of the same follow-up. |
| Direct `node`/`python3`/`bash <prototype>` | Still possible, but **unsupported/unconfined** — migrate callers to the runner. |

## Layout

- `prototypes/` — PoC scripts (one directory per spike; self-contained;
  never imported by `src/`).
- `datasets/` — evaluation datasets / sample specs.
- `evaluations/` — evaluation outputs (the one `experiments/` path mounted
  read-write in sandbox container mode).
