# Context Delta Injection — The 5-File Rule

Subagents do NOT receive full chat histories. Before any invocation, the system runner loads strictly five targeted files based on the target subagent's operational domain. Never load full workspace history; never summarize the SOT.

## Deliverable: files injected in order

### Delivery Domain Payload (Dev, QA, DevOps, PO, UX, Tech Lead)
1. Immutable User Intent: `docs/strategy/user_intent_raw.md`
2. Current Task Specification: `docs/product/specs/task_<id>.md`
3. Latest Architecture Contract: `docs/architecture/api_contracts/latest.md`
4. Last Session Decision Log: `docs/meetings/latest_session.md`
5. Personal Agent Working RAM: `.agile_system/agent_workspaces/<agent_id>/context.md`

### Research Domain Payload (VP R&D, Research Scientist)
1. Immutable User Intent: `docs/strategy/user_intent_raw.md`
2. Current Research Spike: `docs/research/spikes/spike_<id>.md`
3. Latest Benchmark Metrics: `docs/research/benchmarks/latest.md`
4. Target Dataset / Spec: `experiments/datasets/sample_spec.json`
5. Research Personal RAM: `.agile_system/agent_workspaces/<agent_id>/context.md`

### Executive Domain Payload (CEO, CMO, CS)
1. Immutable User Intent: `docs/strategy/user_intent_raw.md`
2. Current Corporate OKRs: `.agile_system/okrs.json`
3. Latest Telemetry Analytics: `.agile_system/telemetry.json`
4. Latest User Churn Report: `docs/feedback/churn_analysis.md`
5. Executive Personal RAM: `.agile_system/agent_workspaces/<agent_id>/context.md`

### Fleet Domain Payload (Security, AgentOps)
1. Immutable User Intent: `docs/strategy/user_intent_raw.md`
2. GitHub SSOT + Status: `.agile_system/github-project.json` + `node scripts/github-apps-status.js` output (non-secret inventory only — never key material or token values)
3. Latest Telemetry Analytics: `.agile_system/telemetry.json`
4. Latest Security/Eval Report: latest audit under `docs/security/` (Security) or latest eval under `docs/agentops/` (AgentOps)
5. Fleet Personal RAM: `.agile_system/agent_workspaces/<agent_id>/context.md`

## Hard Rules
- `docs/strategy/user_intent_raw.md` is the immutable Source of Truth — read-only for ALL agents, including you. Reference it directly; never summarize, compress, or rewrite it.
- Personal RAM (`context.md`) is the agent's L1 checkpoint: before yielding execution, the agent writes its exact line-level progress, mocked variables, and immediate next steps there.
- Never load more than the five files for a domain. Never load peer scratchpads.

## Skeleton Budget Control (TASK-P2-01)
When a payload file (large source file, agent RAM `context.md`, or a big api
contract with long code blocks) would exceed the token budget, load its
**structural skeleton** instead — signatures kept, implementation bodies stripped
(>30% savings verified on code-heavy files).

- CLI driver: `scripts/context-skeleton.sh <file>` — skeleton to stdout,
  savings line to stderr. Exit 2 = missing file, 3 = node/engine unavailable.
- Engine: `src/utils/ast-pruner.js` (`generateCodeSkeleton`,
  `estimateTokenSavings`).
- Rule: a skeleton may substitute for ANY payload file EXCEPT the immutable
  Source of Truth (`docs/strategy/user_intent_raw.md` — never summarized).
