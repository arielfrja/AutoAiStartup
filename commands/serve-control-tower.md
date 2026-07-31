---
description: Start the Control Tower dashboard (serves ./dashboard/ from the current project on localhost:8080) and open it in the browser.
agent: sm-agent
---

# Serve Control Tower

Launch the zero-backend Control Tower dashboard for the current project.

1. Verify `dashboard/index.html` exists in the current project root (created by `startup-init`).
2. Locate the canonical serve script in the plugin install root. Try, in order:
   - `${PLUGIN_ROOT:-$HOME/.auto-ai-startup}/scripts/serve-dashboard.sh`
   - `$HOME/.config/opencode/scripts/serve-dashboard.sh`  (opencode install)
   - `$PWD/.claude/scripts/serve-dashboard.sh`            (claude-code install)
   - `$HOME/.codex/scripts/serve-dashboard.sh`, `$HOME/.aider/scripts/serve-dashboard.sh`, `$HOME/.copilot/scripts/serve-dashboard.sh`, `$HOME/.antigravity/scripts/serve-dashboard.sh`
   Use the first one that exists.
3. Run `bash <found-script> [PORT]` (default port 8080; pass a different port as the first argument if 8080 is busy).
4. Confirm the browser opens at `http://localhost:PORT/dashboard` and report the URL.

The server is a zero-dependency Node static file server (`control-tower-server.js` shipped next to `serve-dashboard.sh`) that serves the project root, so the browser's File System Access API can connect to the folder and read/write `.agile_system/` and `docs/` directly. To stop it, kill the `control-tower-server.js` process.
