---
description: Report the GitHub Project (primary board, URL from instance SSOT) and start the local transition dashboard/mission snapshot on localhost:8080.
agent: ceo-agent
---

# Startup Dashboard

Launch the local transition dashboard for the current project and report the primary board URL.

**Board of record:** the GitHub Project is the source of truth. Resolve its URL from the
instance SSOT `.agile_system/github-project.json` (`project{owner,owner_type,number}` →
`https://github.com/<users|orgs>/<owner>/projects/<number>`, using `orgs` when
`owner_type` indicates an org, else `users`). Never hardcode an owner or project number
in commands, templates, or dashboard code. If the SSOT is missing/invalid, report the
Project URL as unavailable — do not guess one.

**Local dashboard = transition/mirror + mission snapshot, not the board of record.**
`http://localhost:PORT/dashboard` still serves the existing board tab (with the
"Board migrated" deprecation banner linking to the Project and to the mission page)
until founder sign-off retires it; `http://localhost:PORT/dashboard/mission.html` is the
generated offline snapshot. Board mutations happen in GitHub (adapter/`gh` sync keeps
`.agile_system/board.json` as the local mirror).

1. Verify `dashboard/index.html` exists in the current project root (created by `startup-init`).
2. Resolve and report the GitHub Project URL from `.agile_system/github-project.json` as above.
3. Locate the canonical serve script in the plugin install root. Try, in order:
   - `${PLUGIN_ROOT:-$HOME/.auto-ai-startup}/scripts/serve-dashboard.sh`
   - `$HOME/.config/opencode/scripts/serve-dashboard.sh`  (opencode install)
   - `$PWD/.claude/scripts/serve-dashboard.sh`            (claude-code install)
   - `$HOME/.codex/scripts/serve-dashboard.sh`, `$HOME/.aider/scripts/serve-dashboard.sh`, `$HOME/.copilot/scripts/serve-dashboard.sh`, `$HOME/.antigravity/scripts/serve-dashboard.sh`
   Use the first one that exists.
4. Run `bash <found-script> [PORT]` (default port 8080; pass a different port as the first argument if 8080 is busy). The script regenerates `dashboard/mission.html` first, then echoes the GitHub Project URL and the mission URL alongside the dashboard URL.
5. Confirm the browser opens at `http://localhost:PORT/dashboard` and report all three URLs: GitHub Project (primary board), local dashboard (transition), and mission snapshot (offline).

The server is a zero-dependency Node static file server (`control-tower-server-hardened.js` preferred, `control-tower-server.js` legacy fallback, both shipped next to `serve-dashboard.sh`) that serves the project root, so the browser's File System Access API can connect to the folder and read/write `.agile_system/` and `docs/` directly. To stop it, kill the server process started by `serve-dashboard.sh`.
