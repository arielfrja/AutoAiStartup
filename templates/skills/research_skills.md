# R&D / Research Spike Skills

## Research Spike Document (docs/research/spikes/spike_<id>.md)
Required sections:
- Hypothesis: what we believe will work
- Success criteria: numeric thresholds (latency, accuracy, cost)
- Compute / token budget
- Time-box (deadline)
- Owner: @research-scientist-agent
- Dataset: reference to `experiments/datasets/<name>/`

## PoC Prototype (experiments/prototypes/run_<id>.py|ts)
- Isolated — no `src/` imports; no `infra/` deps
- Self-contained: pin dependencies in a local `experiments/prototypes/requirements.txt` (py) or `package.json` (ts)
- Reproducible: seed all RNG; log each run as `experiments/evaluations/<spike_id>_run_<n>.json`

## Feasibility Report (docs/research/feasibility_reports/report_<id>.md)
Required sections:
- Verdict: GO | NO-GO | GO-WITH-CAVEATS
- Metrics table: latency p50/p95, accuracy, RAM, $ per 1k calls, edge-case failure rate
- Caveats: assumptions, dataset limitations
- Production refactor notes: what must change to ship `experiments/` -> `src/`

## Ruling Protocol (VP R&D)
- Read feasibility report + benchmarks/latest.md
- GO: instruct @dev-agent to refactor PoC into `src/`; attach the spike's API contract as a spec
- NO-GO: halt spike; archive `experiments/prototypes/run_<id>.*`; notify @po-agent with findings so roadmap can adjust
- GO-WITH-CAVEATS: as GO but list constraints to enforce in `src/`

## Compute Discipline
- @research-scientist-agent tracks token + compute spend against the spike budget (datasets/benchmarks are self-served in-role)
- 80% of spike budget: alert @chief-scientist-agent
- 100% of spike budget: stop the spike; force feasibility report on what exists
