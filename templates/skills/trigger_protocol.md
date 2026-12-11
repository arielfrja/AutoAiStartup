# Trigger/Delegate Protocol Skill — ALL agents, ALL pipelines

Rule: **Trigger = Delegate. Return to Caller. Converge on CEO/PO/SM.**

An agent is "triggered" ONLY by receiving a delegated task with context. A trigger is never a bare mention. Every delegated task MUST return to its original caller, and every pipeline MUST terminate at the triumvirate: **SM → PO → CEO**.

## 1. When you trigger an agent (you are the caller)

Triggering X means delegating to X a task with this structured payload:

```json
{
  "trigger": "delegate_task to X",
  "task_id": "T-<id> from .agile_system/board.json",
  "context": "the 5-file context delta relevant to X's domain",
  "deliverable": "exact expected output + acceptance criteria",
  "return_to": "<your agent id>",
  "deadline": "ceremony/timestamp when result is due"
}
```

No context, no deliverable, no `return_to` → invalid trigger. Re-read specs.md §1.2.

## 2. When you receive a delegated task (you are the target)

1. Read the payload: task_id → context delta → deliverable → `return_to`.
2. Execute within your permission scope (specs.md §5). Never bypass write scopes.
3. On completion, update the task state on `.agile_system/board.json`.

## 3. MANDATORY: Delegate the result BACK to the original caller

Do NOT end with "done" to nobody. The caller reads the return bus, not chat history.

```json
{
  "return": "delegate_task back to return_to (your original caller)",
  "task_id": "<same task_id>",
  "state": "done | blocked | failed",
  "artifacts": ["relative/paths of deliverables"],
  "evidence": "tool output: build/test/lsp/HTTP status",
  "next_actions": ["what the caller should do next"]
}
```

## 4. Convergence — where every pipeline ends

| Pipeline | Chain | Terminal |
|----------|-------|----------|
| Delivery | Dev / QA / DevOps / UX / Tech Lead → SM → PO → CEO | CEO |
| Research | Research Scientist → Chief Scientist → CEO | CEO |
| Executive | PO / CMO / CS → CEO | CEO |
| Fleet | Security → CEO (direct); AgentOps → CEO + SM (dual-return) | CEO |

- SM collects delivery returns; PO gives acceptance sign-off; CEO reviews OKRs/strategy.
- **Exception:** if your original caller IS the terminal (SM/PO/CEO), your return is the final report — no further delegation needed.

## 5. Anti-patterns (never)

- Empty "done" with no artifacts/evidence.
- Delegating without context or `return_to`.
- Terminating a chain that should continue to SM/PO/CEO.
- Direct @mentions outside ceremonies instead of delegation.

Authoritative source: `specs.md` §1.2. This skill is mirrored in `.agile_system/skills/` for the running system.
