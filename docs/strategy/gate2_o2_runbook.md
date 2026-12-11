# GATE 2 RUNBOOK — Option A/O2 (machine account), per-instance

**Decision (PO, 2026-12-10):** GitHub path, transport **O2** (one PO-wide machine account).
**Model:** the AutoAiStartup repo is the **framework** (plugin source); the team *lives* in
each **target repo** (any existing GitHub repo — e.g. a web app — where `/startup-init`
scaffolded the enterprise and the instance config `.agile_system/github-project.json`
lives). `arielfrja/AutoAiStartup` maintaining itself = **example instance #0**, not a hardcode.
**Topology per instance (verified vs GitHub Docs):** Project owned by that repo's owner
(PO, or org admin if org-owned); machine account invited Write on the repo *and* on its
Project; agents act via a **classic PAT (`repo`+`project`) minted once on the machine
account** — fine-grained PATs officially cannot contribute as repository collaborators
nor access user-owned Projects, so classic is required (blast radius = exactly the set
of invited repos; keep it minimal). Local Option D: deferred-future (specs §12.7).
**Cost: $0.** Canonical: `specs.md` §12.2/§12.6/§12.8; cross-link: `user_intervention_needed.md`.
**Agents must never perform ONCE or PER-REPO credential steps** (PO-only).

---

## ONCE per device (do these first, once ever)

### O-1. Create the machine account (browser, signed OUT of `arielfrja` or incognito)
1. **github.com/signup** — email you control (dedicated alias OK). Username patterns to
   try (*availability is yours to discover, none asserted free*): `autoai-startup`,
   `arielfrja-autoai`, `autoaistartup-bot`.
2. Verify email; set unique password (password manager); enable **2FA**; save recovery codes.
3. Profile: name `AutoAiStartup (machine account)`.
   > Agents never log in as this account in a browser — only the PAT (O-2) is used.

### O-2. Mint the classic PAT (as the machine account)
Settings → Developer settings → Personal access tokens → Tokens (classic) →
Generate new token (classic): Note `AutoAiStartup agents (Termux)`, Expiration custom
**90 days**, scopes **only** ☑ `repo` ☑ `project` → Generate → copy **once** to password manager.

### O-3. Inject on Termux (this device)
```bash
echo "export GH_TOKEN='<paste-once>'" >> ~/.bashrc
chmod 600 ~/.bashrc && source ~/.bashrc
gh auth status   # expect: MACHINE account login, scopes include 'project' and 'repo'
```
> `GH_TOKEN` env overrides the stored `arielfrja` OAuth for `gh` in shells that have it;
> your personal login is untouched. **Never commit the token or paste it into chat/repos/issues.**
> ⚠️ Termux job-scheduler runs stripped env — agents verify token presence there post-go;
> scheduled jobs keep using the local mirror until then (no failure mode).

## PER TARGET REPO (repeat for every repo the team maintains; example = instance #0)

### P-1. Invite machine to the repo (that repo's admin — PO, or org admin if org-owned)
Repo → Settings → Collaborators → Add people → machine username → **Write** → Add.
Machine accepts (its browser session/incognito). *Existing protections stay untouched:*
branch protection / CODEOWNERS / CI in that repo are extended by the team, never fought
(devops extends CI; tech-lead respects CODEOWNERS — specs §12.6).

### P-2. Create that repo's Project + invite machine (Write)
1. As repo owner: **Projects → New project** → blank/from scratch → title naming the
   product, e.g. `<Product> — Autonomous Enterprise Board` → Create.
   Note number **N** from `…/projects/<N>` in its URL.
2. Project **⋯ → Settings → Manage access → Invite collaborators** → machine → **Write**.
3. Fields: agents create/verify via GraphQL once token+invites are live. UI fallback
   (＋ add field): `Status` single-select with the 19 names in
   `templates/github-project-mapping.json → status_options`; `Priority` (CRITICAL/HIGH/
   MEDIUM/LOW); `Agent` (the 15 in mapping `agents`); `Estimate` (number); `Retry`
   (number); `Iteration` (start = today, 7 days).

### P-3. Instance config = THE SSOT (only file PO edits for inventory)
`.agile_system/github-project.json` in this repo is the single inventory (specs §12.6):
after registering/installing each app, PO edits **only this file** — paste
`app_id`/`client_id`/`installations["<owner>/<repo>"]` into that agent's
`identity.agent_apps` entry and flip `status` — or hand the IDs to an agent to fill.
No hunting through docs; keys/tokens never go in it (pointers/env-names only).
Verify anytime: `node ${PLUGIN_ROOT}/scripts/github-apps-status.js --project-root "$(pwd)"`.
Generated at /startup-init; verify by hand once:
In the target repo, `.agile_system/github-project.json` must resolve to *that* repo:
```bash
node ${PLUGIN_ROOT}/scripts/github-project-sync.js --project-root "$(pwd)"
# expect: [dry-run] RESOLVED instance: repo=<owner>/<target-repo> … source=instance-config:…
# (placeholder WARNING = not yet generated/filled — do not proceed to apply)
```

### P-4. Go-phrase (per first instance)
Reply: **"Gate 2 = A go (O2)"** + project number **N** (+ repo slug if the first instance
is not instance #0 / the framework repo itself).

## Agents execute after the go-phrase (no further PO clicks expected)
1. Verify transport: `gh api user` = machine login; scopes show `project`;
   `gh repo view <owner/target>` succeeds as collaborator (per instance).
2. Verify/create Project fields via GraphQL for that instance; on refusal, stop and
   report the P-2.3 UI checklist verbatim — never improvise around protections.
3. `AUTOAI_SYNC_APPLY=1 AUTOAI_GH_PROJECT_NUMBER=<N> node scripts/github-project-sync.js --project-root <target> --apply`
   (explicit instance config is mandatory — the script refuses template/example values).
4. Build/run `--pull` mirror for that instance (specs §12.3): `board.json` becomes the
   generated cache. Rollback pre-cut-over: ignore `autoai`-labelled issues; intact `board.json`.

## Rotation / revocation (PO-only, 60 s)
Rotate: machine account → Tokens (classic) → regenerate ≤90 d → update `~/.bashrc` line →
`gh auth status` re-verify. Emergency revoke: delete token there (agents lose access
instantly; PO personal login unaffected) → remove machine from repo/project invites.
