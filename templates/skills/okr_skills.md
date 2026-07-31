# OKR Skills

## Structure (.agile_system/okrs.json)
- quarter, year
- objectives[]: { id, objective, key_results[] }
- key_result: { id, description, target (number), current (number), status }

## Key Result Status
- NOT_STARTED
- ON_TRACK  (current >= target * 0.5)
- AT_RISK   (current < target * 0.5 with < 40% time remaining)
- MET       (current >= target)

## Writing Good KRs
- Objective: qualitative, inspirational, time-bound (one quarter)
- Key Result: quantitative, measurable, owner-agnostic (company-level)
- 3-5 KRs per objective
- Target must be a number (not "increase X" — use "X = 42")
- Current is updated by the CEO at each RETROSPECTIVE_AND_OKR_REVIEW from telemetry

## R&D OKRs (examples)
- Spike throughput: research_spikes_run = 6 per quarter
- Spike hit rate: feasibility_go_rate = 0.5 (50% of spikes ship to production)
