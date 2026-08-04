# Product Roadmap

> Owned by: CPO — consumes docs/research/feasibility_reports/ (Go/No-Go rulings), strategy, and market insights.

## Upcoming Quarter (Q3 2026)
- **Control Tower Android UX Complete** (in_progress) — board loads on Android Chrome with no
  click (shipped); founder device confirmation + desktop FS-API regression pass remain. Maps O1.KR2.
- **External adoption packaging** (in_progress, 70%) — README + specs to 100%, new-founder install
  walkthrough, npm publish path (`npm install -g auto-ai-startup`). Maps O3.KR1.
- **Insights & churn analytics engine** (in_progress, 1/5) — ingest 5+ real feedback items,
  populate churn_analysis.md, auto-aggregate. Maps O3.KR2.
- **Business model + GTM draft** (done) — CSO monetization tiers + CMO GTM v1 drafted. Maps O3.KR3 (COMPLETE 2/2).
- **Multi-CLI installer verification** (proposed) — verify install.sh on claude-code/codex/aider/
  copilot-cli/antigravity/generic; document unsupported-agent fallback.
- **Desktop FS-API regression verification pass** (proposed) — one manual desktop pass on the
  File System API path (investor-report risk).

## Following Quarter (Q4 2026)
- Multi-user SaaS control tower (hosted dashboard, auth)
- Marketplace listing & distribution (npm publish GA, GitHub releases automation)
- Template library / vertical packs (industry-specific startup templates)
- R&D spike pipeline productionization / experiments dashboard

## Backlog
- Dashboard: task card density / filtering / search on mobile; board auto-refresh cadence indicator
- Feedback ingest: webhook/Tasker/WhatsApp (wa-cli) integration — pain point: feedback only via script
- Telemetry: MRR/velocity gauges in dashboard from telemetry.json
- Multi-agent RAM inspector UX improvements
- Seed vision gate UX: guide founder through filling user_intent_raw.md
- update_check release channel opt-in (beta/stable)
- Ceremony visualizer (calendar of 1h/8h/24h cadence in dashboard)
