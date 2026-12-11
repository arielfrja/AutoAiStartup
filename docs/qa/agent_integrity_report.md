<!-- Authored by AgentOps audit run 2026-12-11; delivered via dev-agent PR -->
# Agent Integrity Report — roster N-to-N parity + checksum

- **Date:** 2026-12-11 (CEO Cycle 4, task QA-1785774623418-01)
- **Auditor:** agentops-agent (Fleet & Security, AgentOps-owned recurring duty; triggers ROSTER_CHANGE_APPLIED, WEEKLY_EVAL)
- **Method:** LIVE working-tree read-only audit — the 14-agent roster is uncommitted in the framework tree, so a HEAD worktree would audit the stale 15-agent roster. Neither agents/ nor .agile_system/agents/ was modified by this audit.
- **N (derived):** 14 — count of agents/*.md at audit time (never hardcoded; re-derived each run)
- **Verdict:** identical=14/14 · drifted=0 · missing=0 · extra mirror files=0
- **SSOT id set == agents/ id set:** PASS (14/14) · **templates/github-apps-matrix.json keys == agents/ id set:** PASS (14/14)

## Mapping table (hyphen id ↔ underscore mirror, md5 pair checksum)

| Agent id | Mirror file | Verdict |
|---|---|---|
| agentops-agent | .agile_system/agents/agentops_agent.md | IDENTICAL |
| ceo-agent | .agile_system/agents/ceo_agent.md | IDENTICAL |
| chief-scientist-agent | .agile_system/agents/chief_scientist_agent.md | IDENTICAL |
| cmo-agent | .agile_system/agents/cmo_agent.md | IDENTICAL |
| cs-agent | .agile_system/agents/cs_agent.md | IDENTICAL |
| dev-agent | .agile_system/agents/dev_agent.md | IDENTICAL |
| devops-agent | .agile_system/agents/devops_agent.md | IDENTICAL |
| po-agent | .agile_system/agents/po_agent.md | IDENTICAL |
| qa-agent | .agile_system/agents/qa_agent.md | IDENTICAL |
| research-scientist-agent | .agile_system/agents/research_scientist_agent.md | IDENTICAL |
| security-agent | .agile_system/agents/security_agent.md | IDENTICAL |
| sm-agent | .agile_system/agents/sm_agent.md | IDENTICAL |
| tech-lead-agent | .agile_system/agents/tech_lead_agent.md | IDENTICAL |
| ux-agent | .agile_system/agents/ux_agent.md | IDENTICAL |

Naming difference (hyphen vs underscore) is EXPECTED and is not drift.

## Drift list

None. All 14 pairs IDENTICAL; no extra/missing files on either side.

## Recommended sync action

None required. Flag-only outcome: roster trees are in parity. (Standing rule remains: drift, when found, is flagged for sync via check-updates.sh — AgentOps proposes, CEO/SM apply; neither tree is auto-overwritten by the auditor.)

— agentops-agent (audit) · AutoAiStartup
