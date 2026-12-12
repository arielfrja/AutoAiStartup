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
cwd confinement, exit-7 propagation, happy path, refusals, network probe,
and §J stub-docker container-path translation / outside-mount refusal).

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

Container-mode path translation (TASK-C7-27): `sandbox_exec.sh` maps a host
script path under the mounted repo root to `/repo/<relative>` in the
container argv (the `-v` mount-source arg legitimately stays the host
path). A script outside the mounted repo root has no container path and is
**refused (exit 2)** instead of being passed host-absolute into the
container (the pre-C7-27 behaviour). Caveat: the runner's generated wrapper
lives in the work dir, so with the default mktemp work dir (outside the
repo) container mode refuses at the wrapper — pass `--workdir` under the
repo root for container mode, or rely on fallback. Proof without a daemon:
§J of `scripts/test/sandbox-exec-test.sh` uses a stub `docker` recording
`run` argv and asserts the translated `/repo/...` token (never the
host-absolute script path), the outside-mount refusal with `docker run`
never invoked, and unchanged fallback when the daemon is unreachable. No
container execution is claimed or faked by these tests.

### agent-env-spike local wiring (TASK-C7-27)

`experiments/prototypes/agent-env-spike/` is **local-only**: `experiments/`
is gitignored and the spike files were never force-added, so the directory
is absent in a fresh clone (there the runner correctly refuses with exit 2,
"script not found"). It therefore cannot be wired by PR and is **not**
force-added by TASK-C7-27 (CEO decision on tracking it is pending — see the
recommendation below). Where the spike exists locally, the canonical
runner invocations are:

| Invocation | Timeout |
|---|---|
| `bash scripts/experiments-run.sh --timeout 600 experiments/prototypes/agent-env-spike/tier0-prototype.sh` | 600s |
| `bash scripts/experiments-run.sh --timeout 600 experiments/prototypes/agent-env-spike/tier1-proot-probe.sh` | 600s |
| `bash scripts/experiments-run.sh --timeout 600 experiments/prototypes/agent-env-spike/tier2-containers-probe.sh` | 600s |
| `bash scripts/experiments-run.sh --timeout 1800 experiments/prototypes/agent-env-spike/run-all.sh` | 1800s (sequential sum of the three 600s tiers) |

Caveats, unchanged from the spike design:

- The tiers write `results-*.txt` beside themselves via `$HERE` (host
  paths), which assumes **fallback mode**. In true container mode the repo
  is read-only except `experiments/evaluations/` (and the runner wrapper
  caveat above), so the canonical local wiring is the fallback path
  operative on hosts without a daemon (e.g. this Termux device).
- `mock-workload.sh` is invoked *internally* by tier0 (sequential +
  parallel phases) and inherits tier0's per-agent scrubbed env
  transitively; it is not separately runner-wrapped per call (that would
  discard the env tier0 constructs per agent). Per-call sandboxing of it
  remains a possible follow-up, not part of this wiring.
- Local verification for this wiring (2026-12-12, runtime only — nothing
  under the spike was committed): `experiments-run.sh --help` exit 0;
  `bash -n` clean on the runner, sandbox, and every spike script;
  `mock-workload.sh` executed once via the runner against a throwaway
  per-agent env + local clone in temp dirs (60s timeout, exit 0); a copy of
  `tier2-containers-probe.sh` in temp dirs via the runner (60s timeout,
  exit 0, original spike artifacts untouched). The heavy tier0/tier1/tier2
  runs themselves were **not** executed for this docs change — use the
  600s invocations above locally when a real re-run is wanted.
- **Recommendation to the CEO (not enacted here):** keep the spike
  local-only unless fresh-clone reproducibility is wanted; if tracking is
  chosen, force-add only the scripts (`run-all.sh`, `tier*.sh`,
  `mock-workload.sh`, `sampler.py`, spike `README.md`) and keep
  `results*.txt` / `env-print-*.txt` / `workload-output-*.txt` / `logs/`
  untracked, with a narrow `.gitignore` exception replacing the blanket
  `experiments/` ignore for this directory.

## Entry-point inventory

| Entry point | Status |
|---|---|
| `scripts/experiments-run.sh` | **Canonical runner** (this document). |
| `experiments/prototypes/estimation-simulation/simulate.js` (committed) | Run via the canonical runner (see its README). Default `results.json` is written beside the script — works in fallback mode; in container mode the repo is read-only except `experiments/evaluations/`, so pass `--out` under the work dir / evaluations there. |
| `experiments/prototypes/run_<id>.py` convention (templates/specs) | Run via the canonical runner. (`specs.md` §9.2's earlier `run_experiment.py` placeholder pointed at a file that never existed; it now names the runner.) |
| `experiments/prototypes/agent-env-spike/run-all.sh` → `tier0/1/2-*.sh` → `mock-workload.sh` | **Local-only wiring (TASK-C7-27):** gitignored spike, absent in fresh clones (runner refuses exit 2 there); canonical per-tier runner invocations with 600s timeouts are documented in "agent-env-spike local wiring" above. Not force-added — CEO tracking decision pending (recommendation recorded there). |
| Direct `node`/`python3`/`bash <prototype>` | Still possible, but **unsupported/unconfined** — migrate callers to the runner. |

## Layout

- `prototypes/` — PoC scripts (one directory per spike; self-contained;
  never imported by `src/`).
- `datasets/` — evaluation datasets / sample specs.
- `evaluations/` — evaluation outputs (the one `experiments/` path mounted
  read-write in sandbox container mode).
