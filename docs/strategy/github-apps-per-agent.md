# PER-AGENT GITHUB APPS — identity design (PO decision 2026-12-11)

> PO: *"why not one identity per agent?"* — **one GitHub App per agent (14 apps, roster of 2026-12-11)** is the
> target identity architecture. Phased: pilot trio first (`dev-agent`, `tech-lead-agent`,
> `devops-agent`) — DONE+verified 2026-12-11 — then the remaining 11. Normative: `specs.md` §12.6 addendum.
> **GUIDE, not inventory:** the only inventory SSOT is `.agile_system/github-project.json`
> in the target repo (specs §12.6 "Instance SSOT"); this doc explains why/how and the pilot.
> Framework defaults live in `templates/github-apps-matrix.json`. Check state anytime with
> `node scripts/github-apps-status.js` (one pane, all 14 agents).
> **Status: design built + tested (dry-run/fixture only). No app registered, no real key
> handled, no live token minted yet** — registration is PO-only (browser), below.

## Research findings (verified 2026-12-11, sources inline)

1. **Approvals count — Contents:Write on the *installation* is the rule.** GitHub checks
   the reviewer's repository access (`authorCanPushToRepository`), not the submitting
   token's scopes: an app token minted with only `pull_requests:write` submits a review,
   but it **counts** toward required approvals only if the app installation holds
   **Contents: Read & write** (experiment table: app without Contents → `REVIEW_REQUIRED`;
   same review after Contents grant → `APPROVED/CLEAN`; MystenLabs auto-approve doc states
   the same requirement). An app still cannot approve **its own** PR — which is precisely
   why per-agent apps solve CODE_REVIEW: `dev-agent[bot]` authors, `tech-lead-agent[bot]`
   (Contents:Write) approves, and it counts. *Sources: GitHub Docs "Approving a PR with
   required reviews"; issue #460 experiment matrix (NCodeGroup/project-template, 2026-11-21);
   MystenLabs deepbookv3 AUTO_APPROVE.md.*
2. **Apps cannot manage USER-owned Projects v2.** The official Apps permissions table
   ("Permissions required for GitHub Apps") lists Projects **only** as the organization
   permission `organization_projects` (org-project endpoints `/orgs/{org}/projectsV2/…`).
   There is no user-projects App permission (fine-grained PATs have the same gap —
   official limitations list). GraphQL `addProjectV2ItemById` etc. for a *user* project
   with an installation token is therefore **not a supported path** (to be re-confirmed
   empirically at pilot step 2 with a read-only probe; design assumes refusal).
   ⇒ **Dual transport (explicit, no hand-waving):**
   - **Per-agent Apps** = code/issue/PR/review identity (authors, comments w/ signature
     footer still applied, branches, approvals, merges).
   - **O2 machine-account classic PAT** = Project-board transport only
     (`github-project-sync.js` item/field operations), per `gate2_o2_runbook.md` ONCE steps.
   - O1 trial (instance #0 today) remains the interim single transport until pilot lands.
3. **Registration flows.** (a) *Manifest flow* (official): POST a form with the manifest
   JSON to `https://github.com/settings/apps/new`; GitHub redirects back with a one-time
   `code`; within **1 hour** exchange it at `POST /app-manifests/{code}/conversions` to
   retrieve `id` + `pem` + `webhook_secret` — needs a tiny local receiver or manual curl
   within the hour. (b) *URL-parameters prefill* (official): a GET link with query params
   pre-fills the registration form; PO confirms the (globally unique) name, clicks Create,
   then **Generate a private key** on the app page (one-time download). **Recommendation:
   (b) for PO-alone registration** — fewer moving parts, key download is a visible button;
   generator script emits both the prefill URL and the manifest JSON.
   Limit: personal account may register up to **100 GitHub Apps** (official docs) — 14 fits.
4. **Tokens:** installation tokens expire in **1 hour**, scoped to installation repos +
   app permissions, optionally narrowed per-mint (`repository_ids`/`permissions` body —
   our minter supports both). JWT: RS256, `iss` = client_id or app_id, ≤10 min lifetime,
   `iat` skewed −60 s (official guidance). Webhooks: **none needed in v1** — apps register
   with `hook_attributes.active=false`; agents mint on demand and poll. Say so plainly:
   no webhook URL, no secret, no receiver to keep alive.

## Permission matrix (least privilege, from specs §5) — `templates/github-apps-matrix.json`

> Roster note (2026-12-11): former `cpo-agent`/`cso-agent`/`ml-engineer-agent` rows are **merged away** (their duties folded into po/cmo/chief-scientist/research per the 14-agent roster) — no apps are registered for merged-away ids; matrix template carries the current 14.

| Agent | Permissions | Why |
|---|---|---|
| ceo/cmo/cs-agent | contents:read, issues:write, pull_requests:read | executives + CS triage: comment/task yes, code no |
| chief-scientist / research-scientist | + actions:read | follow CI on spikes; read-mostly |
| security-agent / agentops-agent | contents:read, issues:write, pull_requests:read, actions:read, checks:read | Fleet layer (specs §12 Fleet payload): key-blind audit/eval read-mostly + issue comments; matches matrix template |
| po-agent | contents:write, issues:write, pull_requests:read | specs live in-repo as files |
| ux-agent | contents:write, issues:write, pull_requests:read | wireframes/design docs in-repo |
| **tech-lead-agent** | **contents:write**, issues:write, pull_requests:write, workflows:none | contents:write makes approvals *count* |
| **dev-agent** | **contents:write**, issues:write, pull_requests:write, workflows:none | authors PRs; workflows write deliberately withheld (devops gate) |
| qa-agent | contents:read, issues:write, pull_requests:read, actions:read, checks:read | tests + bug tickets, no merge |
| **devops-agent** | contents:write, issues:write, pull_requests:write, **workflows:write, actions:write** | CI/CD + merges |
| sm-agent | contents:read, issues:write, pull_requests:read | orchestration/comments |

Naming: app name `AutoAi <agent>`, slug `autoai-<agent>` (bot login `autoai-<agent>[bot]`) —
globally unique, **availability discovered by PO at registration** (not asserted here).

## Tooling (built this session, dry-run tested)
- `scripts/github-apps-manifest.js` — reads the matrix; default = pilot trio, `--all` = 14,
  `--agent <id>`; emits prefill URL + manifest JSON. Generation only, no network.
- `scripts/github-app-token.js` — mints RS256 JWT with node:crypto, exchanges for a 1-h
  installation token, prints token to **stdout only**. `--dry-run` default (fixture-key
  self-check in tests; never a real key). Key resolution: `--key` > instance-config
  `key_env` > `AUTOAI_APP_KEY_<AGENT>` env (path). Fail-safe refusals; key/token never logged.
- **Key custody (PO-placed, one-time per app):** download `.pem` from the app settings page →
  `~/.config/autoai/github-apps/<agent>.pem`, `chmod 600`, **never inside any repo**
  (`.gitignore` can't protect what git doesn't know — keep keys outside `$HOME/data` repos).
  `app_id`/`client_id`/`installation_id` are non-secret inventory (instance config).

## Instance config extension (`.agile_system/github-project.json`)
```json
"identity": {
  "transport": "O2 machine PAT (project transport) + per-agent Apps (code transport)",
  "production_target": "O2 + per-agent Apps (pilot trio)",
  "agent_apps": {
    "dev-agent": { "app_slug": "autoai-dev-agent", "app_id": null, "client_id": null,
                   "key_env": "AUTOAI_APP_KEY_DEV_AGENT",
                   "installations": { "arielfrja/AutoAiStartup": null },
                   "permissions": ["contents:write","issues:write","pull_requests:write"] }
  }
}
```
Template default in `templates/github-project-mapping.json → identity.agent_apps` ({});
`/startup-init` copies entries from the matrix as apps land. Operation routing:
issues/PRs/reviews/branches → acting agent's app token; Project items/fields/views →
O2 machine PAT (sync adapter unchanged).

## Pilot plan (trio, instance #0) — PO steps ≈ 5–10 min per app
1. PO: open each generated registration URL (dev → tech-lead → devops), confirm name
   (`autoai-dev-agent` …), **Create GitHub App**, then on its page **Generate a private
   key** → save `.pem` to `~/.config/autoai/github-apps/<agent>.pem` (chmod 600).
2. PO: install each app on `arielfrja/AutoAiStartup` only (app page → Install → Only
   select repositories → AutoAiStartup). Then edit **only the SSOT**
   (`.agile_system/github-project.json` → `identity.agent_apps.<agent>`: paste
   app_id/client_id/installation_id, flip `status`) — or hand the IDs to an agent to
   fill. Verify with `node scripts/github-apps-status.js` (one pane).
3. Agents verify (read-only first): `github-app-token.js` live-mint per pilot agent;
   probe `addProjectV2ItemById` on the user Project with an app token — expect refusal
   (confirms dual-transport); report verbatim either way.
4. Agents: throwaway branch `autoai/pilot/hello` via dev-app token push → PR opened by
   `autoai-dev-agent[bot]` → tech-lead-app token submits **APPROVE** → check review
   counts on a ruleset requiring 1 approval (PO enables on a test branch or reports
   `authorCanPushToRepository`) → devops-app token merges iff green.
5. Rollout: generate remaining 11 (`--all`), PO registers/installs in batches; agents
   fill inventory; O1 personal token retired from agent use (PO keeps it for human work).
**Rollback:** uninstall an app (repo Settings → GitHub Apps → uninstall), delete its
`.pem`; identities revert to O2/O1 transport with zero data loss (issues/PRs persist,
attributed to the now-deleted bot).

## Records
specs §12.6 addendum (above) · plan §4.1/§9 updated · runbook pointer: O2 machine-account
ONCE steps remain valid *for board transport*; this doc is canonical for app registration.
