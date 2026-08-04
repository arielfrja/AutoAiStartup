# Business Model

> Owned by: CSO — reviewed at Executive Board Review
> Status: **PROPOSAL** — pre-market-validation. Pricing ranges are directional inputs
> for the GTM strategy and investor conversations; nothing is committed until validated
> with real external users (see O3).

## Monetization Tiers (proposal)
- **Free — Open-Source Framework (PLG engine):** the entire 15-agent enterprise, commands,
  dashboard, and skills are MIT-licensed and installable via one-liner
  (`./install.sh --target <cli>`). Zero cost, zero lock-in. This is the funnel top:
  a founder installs, runs `/startup-init`, and sees their first pipeline run within a day.
- **Pro — Hosted Control Tower + Priority Support:** managed cloud control tower (multi-device
  sync of board/telemetry), hosted ceremony scheduling, priority queue for issues, and
  guaranteed turnaround on bug fixes. Targets solo founders who want zero-ops beyond the local CLI.
- **Enterprise — Private Agents + SSO:** dedicated/private agent model hosting, SSO/SAML,
  audit logs, compliance controls, and white-glove onboarding. Targets teams running multiple
  autonomous companies (agency model) or regulated orgs needing governance.

## Pricing Structure (directional, pre-validation)
- **Free:** $0 — always.
- **Pro:** ~$29/mo or ~$290/yr (annual ≈ 2 months free). Anchored to the cost of the
  API tokens a founder would otherwise self-manage plus the value of zero-ops hosting.
- **Enterprise:** custom — from ~$1k/mo annual contract; per-seat or per-company pricing
  negotiated on rollout scope (private model hosting, SSO, compliance).
- **Validation note:** these are starting anchors. Real pricing derives from GTM feedback
  (willingness-to-pay interviews), hosting cost data, and competitor anchoring once
  external users exist. Adjust at the next Executive Board Review.

## Revenue Streams
1. **Subscription/license** — Pro + Enterprise recurring revenue (primary stream).
2. **Hosted SaaS** — managed control tower, telemetry sync, hosted ceremonies (Pro+).
3. **Support & consulting** — enterprise rollout, custom agent/workflow engineering,
   and training for agencies/orgs running multiple autonomous companies (Enterprise).

## Cost Structure
- **Current (local-first dogfood):** ~zero infra. Only variable cost is the API tokens
  consumed by agent invocations. The Moto G84 reference deployment proves the local-first
  model runs on a mid-range Android phone with no cloud spend.
- **Future (hosted Pro/Enterprise):** cloud compute for control tower + telemetry storage +
  support staff — cost basis that will set the floor for Pro pricing.
