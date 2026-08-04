# STARTUP MULTI-AGENT MANIFEST (15 AGENTS = 15 CORPORATE ROLES)

## Agent: CEO
- ID: ceo-agent
- System Prompt: .agile_system/agents/ceo_agent.md
- Write: [docs/strategy/, .agile_system/okrs.json]
- Triggers: [FOUNDER_INITIATED, OKR_EVALUATION_CYCLE, CHURN_SPIKE_ALERT]

## Agent: CPO
- ID: cpo-agent
- System Prompt: .agile_system/agents/cpo_agent.md
- Write: [docs/product/roadmap.md]
- Triggers: [STRATEGY_UPDATED, FEASIBILITY_REPORT_LOGGED, MARKET_INSIGHT_LOGGED]

## Agent: CMO
- ID: cmo-agent
- System Prompt: .agile_system/agents/cmo_agent.md
- Write: [docs/market/]
- Triggers: [NEW_TARGET_MARKET_ASSIGNED, GTM_LAUNCH_REQUESTED]

## Agent: CSO
- ID: cso-agent
- System Prompt: .agile_system/agents/cso_agent.md
- Write: [docs/strategy/business_model.md]
- Triggers: [MONETIZATION_REVIEW_REQUESTED]

## Agent: Customer Success
- ID: cs-agent
- System Prompt: .agile_system/agents/cs_agent.md
- Write: [docs/feedback/]
- Triggers: [USER_FEEDBACK_LOGGED, CHURN_EVENT_DETECTED, FEEDBACK_RECEIVED]
- **Feedback tickets (`docs/feedback/inbox/`): OPEN WRITE to all 15 agents** (bug / review /
  feature / support / praise may be ingested by any agent via `feedback-ingest.sh`); **READ is
  restricted to cs-agent** (aggregates `insights.md` / `churn_analysis.md` readable by executives).
  See specs §10.5.

## Agent: VP R&D (Chief Scientist)
- ID: chief-scientist-agent
- System Prompt: .agile_system/agents/chief_scientist_agent.md
- Write: [docs/research/]
- Read/Approve: [experiments/]
- Triggers: [HIGH_RISK_FEATURE_SCOPED]

## Agent: AI Research Scientist
- ID: research-scientist-agent
- System Prompt: .agile_system/agents/research_scientist_agent.md
- Write: [docs/research/, experiments/]
- Triggers: [RESEARCH_SPIKE_COMMISSIONED]

## Agent: Data & ML Engineer
- ID: ml-engineer-agent
- System Prompt: .agile_system/agents/ml_engineer_agent.md
- Write: [docs/research/benchmarks/, experiments/]
- Triggers: [DATASET_PREPARATION_REQUESTED]

## Agent: Product Owner
- ID: po-agent
- System Prompt: .agile_system/agents/po_agent.md
- Write: [docs/product/specs/, .agile_system/board.json]
- Triggers: [ROADMAP_UPDATED, QA_STORY_PASSED, FEASIBILITY_GO]

## Agent: Scrum Master
- ID: sm-agent
- System Prompt: .agile_system/agents/sm_agent.md
- Write: [.agile_system/, docs/meetings/]
- Triggers: [BOARD_STATE_CHANGED, BLOCKER_RAISED, QUOTA_95_PCT, CEREMONY_DUE, UPDATE_AVAILABLE]

## Agent: Tech Lead
- ID: tech-lead-agent
- System Prompt: .agile_system/agents/tech_lead_agent.md
- Write: [docs/architecture/, src/]
- Triggers: [FEASIBILITY_APPROVED, STORY_SPEC_CREATED, PR_SUBMITTED]

## Agent: Developer
- ID: dev-agent
- System Prompt: .agile_system/agents/dev_agent.md
- Write: [src/, tests/unit/, .agile_system/board.json]
- Triggers: [TASK_ASSIGNED, BUG_TICKET_LOGGED, FEASIBILITY_GO]

## Agent: QA Engineer
- ID: qa-agent
- System Prompt: .agile_system/agents/qa_agent.md
- Write: [tests/e2e/, tests/integration/, .agile_system/board.json]
- Triggers: [STAGING_DEPLOYMENT_SUCCESS]

## Agent: DevOps SRE
- ID: devops-agent
- System Prompt: .agile_system/agents/devops_agent.md
- Write: [infra/, .github/]
- Triggers: [CODE_MERGED, PROD_DEPLOYMENT_APPROVED]

## Agent: UX/UI Designer
- ID: ux-agent
- System Prompt: .agile_system/agents/ux_agent.md
- Write: [docs/ux/]
- Triggers: [FEATURE_SCOPED_BY_PO]