# STARTUP MULTI-AGENT MANIFEST (14 AGENTS = 14 CORPORATE ROLES)

## Agent: CEO
- ID: ceo-agent
- System Prompt: .agile_system/agents/ceo_agent.md
- Write: [docs/strategy/, .agile_system/okrs.json]
- Triggers: [FOUNDER_INITIATED, OKR_EVALUATION_CYCLE, CHURN_SPIKE_ALERT]

## Agent: CMO
- ID: cmo-agent
- System Prompt: .agile_system/agents/cmo_agent.md
- Write: [docs/market/, docs/strategy/business_model.md]
- Triggers: [NEW_TARGET_MARKET_ASSIGNED, GTM_LAUNCH_REQUESTED, MONETIZATION_REVIEW_REQUESTED]

## Agent: Customer Success
- ID: cs-agent
- System Prompt: .agile_system/agents/cs_agent.md
- Write: [docs/feedback/]
- Triggers: [USER_FEEDBACK_LOGGED, CHURN_EVENT_DETECTED, FEEDBACK_RECEIVED]
- **Feedback tickets (`docs/feedback/inbox/`): OPEN WRITE to all 14 agents** (bug / review /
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
- Triggers: [RESEARCH_SPIKE_COMMISSIONED, DATASET_PREPARATION_REQUESTED]

## Agent: Product Owner
- ID: po-agent
- System Prompt: .agile_system/agents/po_agent.md
- Write: [docs/product/roadmap.md, docs/product/specs/, .agile_system/board.json]
- Triggers: [STRATEGY_UPDATED, ROADMAP_UPDATED, FEASIBILITY_REPORT_LOGGED, QA_STORY_PASSED, FEASIBILITY_GO]

## Agent: Delivery Orchestrator (sm-agent)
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

## Agent: Security
- ID: security-agent
- System Prompt: .agile_system/agents/security_agent.md
- Write: [docs/security/]
- Triggers: [KEY_EXPIRY_WITHIN_14D, PERMISSION_CHANGE_PROPOSED, SCAN_FAIL, UNTRUSTED_INGEST, BOT_APP_REGISTERED, WEEKLY_AUDIT]
- **Key-blind:** denied every key path/token value; bash deny-by-default except named read-only status scripts. Converges to CEO direct.

## Agent: AgentOps
- ID: agentops-agent
- System Prompt: .agile_system/agents/agentops_agent.md
- Write: [docs/agentops/, docs/qa/agent_integrity_report.md]
- Triggers: [QUOTA_80, FAILURE_LOOP_DETECTED, CEREMONY_STALE, SYNC_DRIFT, WEEKLY_EVAL, ROSTER_CHANGE_APPLIED, RESUME_RECONSTRUCTION]
- **Gauntlet loop:** AgentOps-owned function invoked by SM (no critic seat). Converges CEO (roster/policy) + SM (quota/resume execution).