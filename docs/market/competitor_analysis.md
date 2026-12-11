# Competitor Analysis

> Owned by: CMO — draft v1, pending market validation (O3-KR3)

## Market Landscape

| Category | Examples (category-level, not vendor metrics) | What they do | Where they fall short vs AutoAiStartup |
|----------|------|--------------|-----------------------------------------|
| **Manual multi-agent setups** | Prompts + memory files assembled by hand; agent marketplaces | User orchestrates several agents manually | No corporate structure, no deterministic state machine, no QA/legal/growth roles, drift and inconsistency |
| **Multi-agent frameworks** | CrewAI, AutoGen (founder-assembled) | Libraries to *compose* agents with code | You still design the org, write the flow, handle memory/ceremonies yourself — a framework, not a company |
| **Workflow automation** | n8n, Zapier | Rule-based/LLM-node automation of tasks | No strategic loop: no roadmap, OKRs, research spikes, or autonomous product decisions |
| **No-code SaaS agents** | Vertical AI SaaS, AI "CEO" toys | Point-solution agents or demos | Closed, not installable in your repo/CLI; no 15-role org; no source-of-truth file set |
| **AutoAiStartup (us)** | This framework | Turnkey 15-agent enterprise, installable into any CLI agent, Android-first dashboard, 4 human gates | — (differentiation, see below) |

## Feature Matrix vs Competitors

| Capability | Manual setup | CrewAI/AutoGen | n8n/Zapier | AutoAiStartup |
|------------|:---:|:---:|:---:|:---:|
| Corporate role structure (exec/R&D/product/delivery) | partial | no | no | ✅ 15 roles |
| Deterministic state machine (Scrum Master + board) | no | no | partial | ✅ |
| Immutable Source of Truth + 5-file context rule | no | no | no | ✅ |
| R&D spike pipeline with Go/No-Go ruling | no | yes (DIY) | no | ✅ |
| 24/7 unattended ceremonies (1h/8h/24h) | no | no | yes (schedules) | ✅ |
| Zero-click resume after interruption | no | no | partial | ✅ |
| Feedback intake → closed loop | no | no | partial | ✅ |
| Android/mobile-first dashboard | no | no | partial | ✅ |
| Installable into existing CLI agents (opencode/Claude Code/Codex/Aider/Copilot) | n/a | no | no | ✅ |
| 4 Human Decision Gates | no | no | no | ✅ |

## Positioning Statement
> AutoAiStartup is the **turnkey AI startup company** — not a library to assemble agents,
> but a 15-role enterprise that installs into the CLI agent you already use, runs strategy,
> R&D, product, engineering, QA, release, growth, and customer success on a deterministic
> state machine 24/7, and asks humans to decide only at 4 gates — validated first on Android.

## Notes
- Competitor metrics intentionally omitted (pre-launch, no primary data). Revisit after
  external launch and real user feedback.
