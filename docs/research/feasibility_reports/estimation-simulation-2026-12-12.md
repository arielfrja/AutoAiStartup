# Estimation activation simulation — feasibility report (TASK-C7-04)

- **Task:** `TASK-C7-04` — "Estimation activation simulation: synthetic samples through calibration engine" (research-scientist seat; state `DEV_EXECUTION`)
- **Date:** 2026-12-12 · **Cycle:** CEO Cycle 9
- **Spec:** `docs/product/specs/task_EPIC-1785776802709-02-T1-plan.md` §2 (activation/fallback design) + CEO decisions 2026-12-11 (Q2 no backfill, Q3 fallback exact → type → agent → global → 1.0, Q4 clamp [0.25, 4.0] 2dp)
- **Engine under test (unmodified):** `src/engine/estimation-calibration.js` (PR #34) — used via its exported `computeCalibration` / `factorFor` / `factorForRecord` / `adjustedEstimate`; no reimplementation, no production store mutation
- **Deliverables:** `experiments/prototypes/estimation-simulation/{simulate.js, README.md, results.json}` (≈24 KB aggregated results — included in the PR; size is modest so no summary-only fallback was needed)

## Verdict (one paragraph)

Starting from an empty store, **some factor bites after just 3 measured closes**
(global activates deterministically; 100% of tasks then receive a factor
through fallback). Type fallback covers a typical task within ~6 closes and
exact `type|agent` factors cover ~58% of tasks by 48 measured closes
(~84% by 192), but the long tail of rare exact keys never activates inside
the swept horizon (only 23% of all 78 marginal type×agent keys are active at
192). Early factors (n = 3) are noisy — median global-factor error 21% at
σ = 0.3, 38% at σ = 0.6 — yet still far better than no calibration
(within-±25% hit rate 57% vs 30% raw at σ = 0.3, N = 3), so **keep
`min_samples = 3`** (see Recommendation). No engine defects were found;
four design/data findings are listed below.

## 1. Question and method

With an honest zero-sample store (Q2: no backfill), how many *real* closed-task
samples until calibration factors activate per key (type, agent, type|agent
exact) at `min_samples = 3`, and how accurate are the factors vs ground truth
under realistic estimation noise?

Generator (`simulate.js`, zero-dep Node, mulberry32 + Box-Muller, fully seeded;
base seed 20261212): each synthetic CLOSED task draws

```
type       ~ board type marginal
agent      ~ board assignee marginal (independent of type)
actual_h   ~ empirical board estimate_h values (true-size scale)
f_true     = TYPE_FACTOR[type] × AGENT_FACTOR[agent]        (scenario table §2)
noise      = exp(N(−σ²/2, σ))                               (lognormal, mean 1)
estimate_h = actual_h / f_true × noise
```

and is fed through the real engine as `{type, assignee, state:'CLOSED',
estimate_h, actual_h}`. Sweep: N ∈ {0, 3, 6, 12, 24, 48, 96, 192} measured
closes (nested prefixes of one stream per seed) × 20 seeds × σ ∈ {0.3, 0.6}
(same seed streams across σ, so activation — which depends only on the
type/agent draws — is identical across σ; only errors differ).

Recorded per cell: activation fractions per level (global / 6 types / 13
agents / 78 exact keys), sample-weighted coverage (fraction of tasks whose
exact / type / agent / any key is active), operative fallback-source shares,
median factor error vs population targets, and % of adjusted estimates within
±25% of actual (in-sample, vs raw baseline). `results.json` holds all cells.

**Population targets.** For ratio-of-sums factors with actual independent of
(type, agent, noise) and E[noise] = 1, the large-N limit is
E[actual]/E[estimate] per level, giving F_exact(t,a) = f_t·f_a,
F_type(t) = f_t·H_agent, F_agent(a) = f_a·H_type, F_global = H_type·H_agent
with H_type = 1/E[1/f_t] ≈ 1.270 and H_agent = 1/E[1/f_a] ≈ 0.965 under the
board marginals (F_global ≈ 1.224). Factor error = |engine − target|/target
over active keys, pooled over seeds/keys (median primary).

## 2. Scenario grounding

Distribution derived at runtime from the framework-tree live board
(`.agile_system/board.json`, 50 tasks; embedded as defaults for fresh clones,
`--board` overrides — verified byte-identical cells in all three modes):

| type | n | share | | agent | n | | estimate_h scale |
|---|---|---|---|---|---|---|---|
| task | 35 | 70% | | dev-agent | 11 | | 0.5 ×4, 1 ×2, 2 ×6, 3 ×11 |
| feature | 7 | 14% | | tech-lead-agent | 9 | | 4 ×6, 5 ×1, 6 ×1 |
| bug | 4 | 8% | | devops-agent | 7 | | (31 estimated of 50) |
| epic | 2 | 4% | | sm / po / agentops | 4 ea | | |
| documentation | 1 | 2% | | security 3; qa / ceo 2 ea; ux / cso / chief-scientist / research-scientist 1 ea | | | |

True-factor scenario table (fixed, documented in `simulate.js`):
types — task 1.30, feature 1.80, bug 0.70, epic 2.20, documentation 0.90,
devops 1.20; agents — dev 1.10, tech-lead 0.90, devops 1.00, sm 0.80, po 0.85,
agentops 1.00, security 1.20, qa 0.75, ceo 0.70, ux 1.25, cso 1.15,
chief-scientist 1.40, research-scientist 1.35. Exact products span
0.49–3.08 (inside clamp, so σ = 0 recovery exercises no clamp distortion):
features/epics are underestimated, bugs overestimated — a realistic spread,
not a fit to real data (none exists yet).

Independence caveat: types and agents are sampled from their marginals, so
the exact-key universe is all 78 combinations (incl. pairings that real
routing may never produce, e.g. epic|qa-agent). The unweighted "fraction of
78 keys active" therefore understates real-world exact activation; the
sample-weighted coverage is the decision-relevant number and both are
reported.

## 3. Results

### 3.1 Activation and coverage (identical for σ = 0.3 / 0.6)

| N (measured closes) | global active | types active (of 6) | agents active (of 13) | exact keys active (of 78) | exact coverage | any-factor coverage |
|---|---|---|---|---|---|---|
| 0 | 0.00 | 0.00 | 0.00 | 0.00 | — | — |
| 3 | 1.00 | 0.07 | 0.00 | 0.00 | 0.00 | 1.00 |
| 6 | 1.00 | 0.17 | 0.02 | 0.00 | 0.00 | 1.00 |
| 12 | 1.00 | 0.24 | 0.10 | 0.01 | 0.21 | 1.00 |
| 24 | 1.00 | 0.35 | 0.26 | 0.03 | 0.44 | 1.00 |
| 48 | 1.00 | 0.48 | 0.52 | 0.07 | 0.58 | 1.00 |
| 96 | 1.00 | 0.68 | 0.73 | 0.14 | 0.74 | 1.00 |
| 192 | 1.00 | 0.93 | 0.92 | 0.23 | 0.84 | 1.00 |

Operative fallback source (share of tasks): at N = 3, type 40% / global 60%;
at N = 12, exact 21% / type 61% / agent 6% / global 12%; at N = 48, exact 58%
/ type 35% / agent 6% / global 0.4%; at N = 192, exact 84% / type 16% /
agent 0.3% / global 0%. The agent fallback is almost entirely shadowed by
the type fallback (Q3 order): because `task` is 70% of closes, `by_type[task]`
activates within a few closes and outranks `by_agent` for most tasks.

### 3.2 Factor accuracy (median |error| % vs population target, active keys)

| σ | N | exact | type | agent | global |
|---|---|---|---|---|---|
| 0.3 | 3 | — (no key active in 20 seeds) | 18.4 | — | 21.3 |
| 0.3 | 12 | 7.7 | 10.1 | 21.2 | 11.0 |
| 0.3 | 48 | 9.4 | 6.7 | 15.7 | 4.9 |
| 0.3 | 192 | 8.6 | 6.0 | 10.4 | 2.0 |
| 0.6 | 3 | — | 29.7 | — | 38.4 |
| 0.6 | 12 | 21.8 | 21.3 | 32.9 | 13.0 |
| 0.6 | 48 | 20.8 | 14.1 | 26.1 | 10.2 |
| 0.6 | 192 | 18.4 | 10.3 | 17.4 | 3.7 |

(Dashes = no active key at that level in any seed; e.g. at N = 3 no exact or
agent key reaches n ≥ 3 in 20 seeds, pooled count 0 in `results.json`.)

Pooled exact medians plateau (~9% at σ = 0.3, ~18–21% at σ = 0.6) because
rare keys keep entering the active pool at n ≈ 3. Restricting to mature exact
keys (n ≥ 12) at N = 192 shows true convergence: median error **4.8% (σ = 0.3)**
and **11.7% (σ = 0.6)**, vs pooled 8.6% / 18.4%. Global factors converge
fastest (one key, all samples): 2.0% / 3.7% median at N = 192.

### 3.3 Adjusted-estimate hit rate (±25% of actual, in-sample)

| σ | N = 3 | N = 12 | N = 48 | N = 192 | perfect-factor ceiling |
|---|---|---|---|---|---|
| 0.3 adjusted | 56.7% | 57.9% | 60.0% | 62.0% | 60.5% |
| 0.3 raw (factor 1.0) | 30.0% | 40.0% | 38.0% | 36.6% | — |
| 0.6 adjusted | 45.0% | 36.7% | 35.0% | 33.9% | 32.0% |
| 0.6 raw | 15.0% | 24.2% | 25.3% | 24.7% | — |

With a perfect factor, adjusted/actual = noise, so P(within ±25%) is capped
at 60.5% (σ = 0.3) / 32.0% (σ = 0.6) by irreducible per-task noise —
observed large-N rates (62.0% / 33.9%, within seed noise of the cap)
confirm the engine extracts essentially all available signal by N ≈ 48.
Values *above* the ceiling at N = 3 (σ = 0.6: 45%) are in-sample overfit:
a factor fit to the same 3 samples spuriously pulls them toward their
actuals. Treat early-N hit rates as optimistic; the large-N adjusted-vs-raw
gain (+25 pp at σ = 0.3, +9 pp at σ = 0.6) is the honest effect size.

### 3.4 Burn-in answer: how many real closes until factors bite?

Measured closes (tasks with both `estimate_h` and `actual_h` recorded — the
only closes the engine counts):

| level | first bite | swept-N milestones |
|---|---|---|
| global (any factor) | **3** (deterministic: every seed) | coverage 100% from N = 3 via fallback |
| by_type | `task` type expected at ≈5 closes (70% share); type-fallback-or-exact covers 73% of tasks by N = 6 | ≥50% of all 6 types active at N = 96 (rare types: documentation/devops at 2% need ≈150 expected closes for n = 3) |
| by_agent | dev-agent expected at ≈14 closes (22% share) | ≥50% of 13 agents active at N = 48 |
| exact `type\|agent` | common pairs bite early (task\|dev-agent expected n = 3 at ≈20 closes); exact coverage ≥50% first swept at **N = 48**, 84% at 192 | ≥50% of all 78 keys **never** within 192 (23% active); 90% coverage not reached (>192) |

Real-close conversion: only closes with an estimate count. At the board's
current estimate coverage (31/50 = 62%), real closes ≈ measured / 0.62 if
that rate persists — global bites after ≈5 real closes, exact-majority
coverage after ≈77 real closes. Enforcing `estimate_h` on new tasks (the
adjustment consumers) shortens this directly.

*From-zero premise:* the simulation starts from an empty store per spec Q2.
The framework-tree live store observed at derivation time already held
2 samples (global n = 2, `task|security-agent` + `task|agentops-agent`),
so live burn-in of the global level is 1 measured close sooner there;
a fresh clone has no store. This changes no conclusion (≤2 closes).

## 4. Risks and limitations

1. **Sparse exact keys never activate — fallback is the steady state for the
   tail.** At N = 192, documentation|ux-agent has expected n = 0.08
   (0.02 × 0.02 × 192). Roughly 1 in 6 tasks still runs on by_type fallback
   at N = 192, and exact coverage needs >192 measured closes to reach 90%.
   Any consumer assuming exact factors for rare combos will silently get
   type-level factors — acceptable under Q3, but exec_review reporting
   should surface source shares (as this simulation does), not just factors.
2. **Agent fallback is structurally shadowed** (type outranks agent, and the
   dominant type activates first). If agent effects are the larger systematic
   in reality, Q3's order costs accuracy that this scenario (type effects
   wider than agent effects) understates. Revisit only with real data.
3. **First real factors may be clamp/data artifacts.** The 2 live samples
   carry actual/estimate = 0.09 (bulk-ceremony wall-clock) — a third similar
   sample would activate a global factor clamped at 0.25 regardless of true
   workload ratios. Wall-clock `actual_h` (Q1) measures dispatch-to-close
   latency including idle time; early factors should be read as scheduling
   signals, not effort truth (spec risk R3).
4. **Scenario dependence.** Activation timing depends only on the board
   distribution and n (noise-independent); factor errors scale ~σ/√n and
   targets shift with the invented factor table. If real σ ≈ 0.6, expect
   exact-key medians ~18% even at N = 192 pooled (≈12% for mature keys);
   if real type/agent biases are absent (all f = 1), errors would read
   lower and the global target would be 1.0. Re-run this script with the
   accrued real distribution (`--board`) after ~50 measured closes to
   replace scenario assumptions with estimates.
5. **In-sample adjusted metric** (§3.3) is optimistic at small N; a
   hold-out evaluation would be needed to certify early-N hit rates.
6. **Marginal independence** (§2): real type↔agent correlation (e.g.
   dev-agent rarely takes epics) makes realized exact coverage somewhat
   faster than the 78-key universe suggests, and some sampled pairs may
   never occur. Coverage (weighted) is the robust headline.

## 5. Recommendation: keep `min_samples = 3`

Yes. (a) The first factor arrives at 3 measured closes instead of being
withheld for weeks; even at n = 3 the noisy global/type factors improve
within-±25% hit rate substantially over raw (σ = 0.3: 57% vs 30% at N = 3,
with the in-sample caveat). (b) Accuracy is governed by per-key n, which
grows automatically; mature-key medians reach 5–12% — raising the threshold
would mostly delay availability, not create accuracy. (c) The gate is
hard-coded in the engine (`MIN_SAMPLES`, §6 F1), so raising it is a code
change with its own test cost. Optional future refinement, only if real
residuals show σ ≈ 0.6: a higher threshold for *exact* keys (e.g. n ≥ 6)
while keeping 3 for fallback levels — flagged for PO/CEO, not recommended
now on synthetic evidence alone.

## 6. Engine findings (no fixes made — simulation only)

- **F0 (pass):** No defects in the compute/factor path under test. Self-test:
  σ = 0 exact recovery max error 0.51% over active keys and fallback levels
  vs realised-composition targets max 0.68% (both < 1%, residual = engine
  2dp sum/factor rounding); determinism byte-identical; existing suite
  `scripts/test/estimation-calibration-test.js` PASS = 28 VERIFIED_PASS.
- **F1 (design constraint):** `min_samples` is hard-coded (`MIN_SAMPLES = 3`;
  `computeCalibration` rebuilds via `emptyStore()` and `finalizeEntry` gates
  on the constant). A stored `min_samples` is honoured by the read path
  (`eligibleFactor`) but never by recompute — threshold tuning requires a
  code change, so §5's recommendation should be read with that cost.
- **F2 (fragility, no failure observed):** `factorForRecord`'s exact branch
  dereferences `s.keys[key].sample_count` after the eligibility check —
  safe today (non-null factor implies presence) but brittle under refactors.
- **F3 (data, not engine):** the 2 live-store samples (§3.4) would clamp the
  first global factor to 0.25 if a third similar close lands — worth a
  ceremony-data quality look independent of this task.

## 7. Reproduction

```bash
node experiments/prototypes/estimation-simulation/simulate.js            # sweep -> results.json + summary
node experiments/prototypes/estimation-simulation/simulate.js --self-test # determinism + sigma=0 recovery
node experiments/prototypes/estimation-simulation/simulate.js --board .agile_system/board.json
node scripts/test/estimation-calibration-test.js                          # engine suite spot-check
```

Fresh clone (no `.agile_system/board.json`): the first two commands use the
embedded 2026-12-12 distribution and reproduce identical cells
(verified: framework auto-board, `--board`, and fresh-clone embedded runs
produce identical `cells`; only the provenance label differs).
