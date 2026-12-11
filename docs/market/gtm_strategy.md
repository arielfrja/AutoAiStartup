# Go-To-Market Strategy

> Owned by: CMO — draft v1, pending market validation (O3-KR3)

## Positioning
- **One-liner:** "A self-running 15-agent startup company that installs into your CLI agent —
  strategy to customer success, autonomously, with 4 human decision gates."
- **Category creation:** "AI startup company framework" (vs "agent library" or "workflow tool").
- **Hero proof points:** installs via one command (`./install.sh --target <agent>`);
  Android-first Control Tower dashboard; first bug fixed end-to-end by the pipeline itself
  (dogfood proof: FB-1785745869, closed 2026-08-03); 24/7 zero-click ceremonies.

## Campaigns (phased)

### Phase 1 — Dogfood proof (now)
- Public GitHub repo (`github.com/arielfrja/AutoAiStartup`), polished README with the
  install one-liner, specs.md for the technical buyer.
- Publish the dogfood story: the framework shipped its own bug fix — instant credibility
  for "autonomous company".
- Collect all external reactions via feedback-ingest (this repo is the first customer).

### Phase 2 — Developer launch (next 4–6 weeks)
- **Product Hunt** launch: positioned to solo founders + AI-agent users; demo video of
  the Android dashboard loading over HTTP with zero clicks.
- **dev.to / Hacker News** technical write-up: "I gave my CLI agent a 15-person company —
  here's what happened" (dogfood narrative).
- **CLI install one-liner** as the primary CTA: `./install.sh` (auto-detect target).

### Phase 3 — Ecosystem (following quarter)
- npm distribution (`npm install -g auto-ai-startup`) after publish.
- Community templates / success stories; enterprise pitch (private agents + SSO) via CSO.
- Multi-CLI installer coverage verification (opencode, claude-code, codex, aider,
  copilot-cli, antigravity) as launch-blocker checklist.

## Funnel
1. **Discover:** GitHub/README, PH, dev.to/HN, search.
2. **Install:** one-liner → `./install.sh --target opencode` → zero-config.
3. **Activate:** `/startup-init` scaffolds the company; founder types seed vision (Gate 1).
4. **First value:** first pipeline run (feedback → dev → review → deploy → close).
5. **Loop:** feedback-ingest → roadmap → next release; retention = the dashboard is
   always current, agents resume after interruptions, ceremonies run unattended.

## Launch Messaging
- **Headline:** "Run a real startup — powered by AI — from your phone."
- **Subhead:** "15 specialized agents, a Scrum Master, deterministic process, and a Control
  Tower that works in Android Chrome. Human input only at 4 decision gates."
- **Primary CTA:** "Install in one line: `./install.sh`"
- **Key messages:**
  - Turnkey, not assembly: you get the org, not the parts.
  - Zero-click operations: ceremonies and update checks run unattended 24/7.
  - Android-first: the dashboard works on the device founders actually carry.
  - You stay in control: 4 human gates, immutable Source of Truth.
  - It eats its own dogfood: the framework shipped its own first bug fix.

## Success Metrics (draft)
- Installations (install.sh invocations), /startup-init activations, first-pipeline-run rate,
  feedback tickets ingested, GitHub stars as proxy. Set baselines after launch.
