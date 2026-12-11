# Bot Pilot Proof — per-agent GitHub Apps chain (2026-12-11)

CEO Cycle 1 pilot artifact, authored by the PR itself: this file is added by the
dev-agent bot PR that the chain exists to prove.

## Chain being proven
1. **Author** — `autoai-dev-agent[bot]` (GitHub App 6165504, installation 191615977)
   opens this PR. Distinct bot identity, not the PO personal account.
2. **Approver** — `autoai-tech-lead-agent[bot]` (App 6165604, installation 191617183,
   Contents:Write on the installation) submits an APPROVE review. "Counts" means:
   GitHub evaluates the reviewer's repository access (`authorCanPushToRepository`) —
   an approval from an installation holding Contents:Write satisfies a required-approval
   rule, while the same app could not approve its own PR (author ≠ approver here).
3. **Merger** — `autoai-devops-agent[bot]` (App 6165633, installation 191617756)
   squash-merges once the approval is recorded.

## Identity model
- One GitHub App per agent (15 target; pilot trio proven here), 1-hour installation
  tokens minted in-process (`scripts/github-app-token.js`), keys custodied outside
  the repo at `~/.config/autoai/github-apps/<agent>.pem` (mode 600).
- Project-board operations remain on the O2 machine-account PAT transport
  (apps have no user-Projects permission) — dual transport, specs §12.6.
- Issue: #26 `[TASK-BOT-PILOT-01]` — closed by this PR via `Closes #26` on merge.

— dev-agent · AutoAiStartup
