# Estimation activation simulation (TASK-C7-04)

Synthetic CLOSED-task histories fed through the **real** calibration engine
(`src/engine/estimation-calibration.js`, PR #34 — `computeCalibration`,
`factorFor`, `factorForRecord`, `adjustedEstimate`; no reimplementation)
to measure, from an empty store (spec Q2: no backfill):

- how many measured closes until factors activate per fallback level
  (exact `type|agent` → `by_type` → `by_agent` → global → 1.0, spec Q3)
  at the engine's `min_samples = 3` gate;
- median factor error vs ground-truth population targets per level under
  lognormal estimation noise σ ∈ {0.3, 0.6};
- % of adjusted estimates within ±25% of actual (vs raw estimates).

Full report: `docs/research/feasibility_reports/estimation-simulation-2026-12-12.md`.

## Run

Canonical (TASK-C7-12): run through the experiments runner
(`scripts/experiments-run.sh` → `scripts/lib/sandbox_exec.sh`, P0-03) —
timeout-bounded, scrubbed env, confined work dir; see
`experiments/README.md` for the fallback/container caveats:

```bash
bash scripts/experiments-run.sh --timeout 120 experiments/prototypes/estimation-simulation/simulate.js
bash scripts/experiments-run.sh --timeout 120 experiments/prototypes/estimation-simulation/simulate.js -- --self-test
bash scripts/experiments-run.sh --timeout 120 experiments/prototypes/estimation-simulation/simulate.js -- --board .agile_system/board.json
```

Direct invocation (unconfined, unsupported — kept for reference):

```bash
node experiments/prototypes/estimation-simulation/simulate.js
node experiments/prototypes/estimation-simulation/simulate.js --self-test
node experiments/prototypes/estimation-simulation/simulate.js --board .agile_system/board.json
```

Zero dependencies (Node ≥ 18). Deterministic: seeded RNG (mulberry32 +
Box-Muller), no timestamps in `results.json`; identical inputs reproduce
byte-identical cells (distribution provenance label may differ by mode:
auto-discovered board / `--board` / embedded defaults — cells are identical
whenever the derived counts are).

Defaults without a board file (fresh clone): embedded counts derived
2026-12-12 from the framework-tree live board (50 tasks). Precedence:
`--board <path>` > `<repo>/.agile_system/board.json` (auto, framework tree
only) > embedded defaults.

## Model

Per sample (RNG draw order fixed: type, agent, actual, normal):

```
type       ~ board type marginal        agent ~ board assignee marginal (independent)
actual_h   ~ board estimate_h values    f_true = TYPE_FACTOR[type] * AGENT_FACTOR[agent]
noise      = exp(N(-σ²/2, σ))           estimate_h = actual_h / f_true * noise
```

Scenario table (`TYPE_FACTOR` / `AGENT_FACTOR` in `simulate.js`):
types task 1.30, feature 1.80, bug 0.70, epic 2.20, documentation 0.90,
devops 1.20; agents dev 1.10, tech-lead 0.90, devops 1.00, sm 0.80, po 0.85,
agentops 1.00, security 1.20, qa 0.75, ceo 0.70, ux 1.25, cso 1.15,
chief-scientist 1.40, research-scientist 1.35. Exact products span
0.49–3.08, inside the engine clamp [0.25, 4.0].

Population targets (large-N limit of the engine's ratio-of-sums):
`F_exact = f_t·f_a`, `F_type = f_t·H_agent`, `F_agent = f_a·H_type`,
`F_global = H_type·H_agent`, where `H_type = 1/E[1/f_t]`, `H_agent = 1/E[1/f_a]`
under the board marginals (currently H_type ≈ 1.270, H_agent ≈ 0.965,
F_global ≈ 1.224). Derivation in the `simulate.js` header.

Sweep: N ∈ {0, 3, 6, 12, 24, 48, 96, 192} measured closes (nested stream
prefixes) × 20 seeds × σ ∈ {0.3, 0.6}. Exact-key universe = all
6 types × 13 agents = 78 marginal combinations; sample-weighted coverage
(fraction of tasks whose exact key is active) is reported next to the
unweighted key fraction.

## Self-test

`--self-test` asserts (exit ≠ 0 on failure, prints `VERIFIED_PASS`):

1. seeded sweep run twice → byte-identical JSON;
2. σ = 0 noiseless: every exact key with n ≥ 3 recovers its true factor
   to < 1% (max observed ≈ 0.51%);
3. σ = 0 fallback levels match their realised-composition targets < 1%.

## Outputs

- `results.json` (≈24 KB, aggregated cells only — no per-sample dump):
  activation/coverage/source-share per level, median+mean factor error
  per level (incl. an `exact_n_ge_12` mature-key subset), adjusted/raw
  within-±25%, and first-N burn-in thresholds.
- Printed summary table on stdout.

No production code or live store is touched: the engine is required
read-only and all samples are in-memory fixtures.
