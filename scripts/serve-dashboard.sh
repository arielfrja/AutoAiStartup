#!/data/data/com.termux/files/usr/bin/bash
# serve-dashboard.sh — serve the Control Tower dashboard for the project at $PWD.
# Resolves its own directory, so it works for any installed CLI agent (not just opencode).
PORT="${1:-8080}"
DASH_DIR="$PWD/dashboard"
if [ ! -f "$DASH_DIR/index.html" ]; then
  echo "Control Tower not found: $DASH_DIR/index.html"
  echo "Run /startup-init first to scaffold the dashboard."
  exit 1
fi
# Resolve the bundled server relative to this script, with fallbacks for legacy installs.
# Phase 0 dedupe (revival plan): the hardened server is the canonical superset of the
# original static server (same static serving + authenticated /api/mutate/* + SSE).
# Prefer it when present; fall back to the legacy server for old installs.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# 3b mission snapshot: regenerate dashboard/mission.html before serving (additive;
# a generation failure warns but never blocks serving the existing dashboard).
if [ -f "$SCRIPT_DIR/generate-mission-page.js" ]; then
  if ! node "$SCRIPT_DIR/generate-mission-page.js" --project-root "$PWD" 2>/dev/null; then
    echo "Warning: mission page generation failed; serving without regenerated snapshot." >&2
  fi
fi
# 3a: resolve GitHub Project URL from instance SSOT at serve time (never hardcoded;
# same users/orgs rule as generate-mission-page.js). Failure just echoes "unavailable".
PROJECT_URL="$(SSOT_FILE="$PWD/.agile_system/github-project.json" node -e 'try{const fs=require("fs");const s=JSON.parse(fs.readFileSync(process.env.SSOT_FILE,"utf8"));const p=s.project||{};const owner=String(p.owner||"").trim();const n=Number(p.number);if(!owner||!Number.isInteger(n)||n<=0)process.exit(0);const kind=/org/i.test(String(p.owner_type||""))?"orgs":"users";console.log("https://github.com/"+kind+"/"+encodeURIComponent(owner)+"/projects/"+n);}catch(e){process.exit(0);}' 2>/dev/null || true)"
SERVER="$SCRIPT_DIR/control-tower-server-hardened.js"
[ -f "$SERVER" ] || SERVER="$SCRIPT_DIR/control-tower-server.js"
if [ ! -f "$SERVER" ]; then
  for cand in "$HOME/.config/opencode/scripts/control-tower-server-hardened.js" "$HOME/.config/opencode/scripts/control-tower-server.js" "$HOME/.auto-ai-startup/scripts/control-tower-server-hardened.js" "$HOME/.auto-ai-startup/scripts/control-tower-server.js" "$PWD/.claude/scripts/control-tower-server-hardened.js" "$PWD/.claude/scripts/control-tower-server.js"; do
    if [ -f "$cand" ]; then SERVER="$cand"; break; fi
  done
fi
if [ ! -f "$SERVER" ]; then
  echo "control-tower-server.js not found next to $0 or in known install roots."
  exit 1
fi
node "$SERVER" "$PWD" "$PORT" &
sleep 1
if command -v termux-notification >/dev/null 2>&1; then
  termux-notification --id control-tower --title "Control Tower Server" \
    --content "http://localhost:$PORT/dashboard" \
    --action "termux-open-url http://localhost:$PORT/dashboard" 2>/dev/null || true
fi
if command -v termux-open-url >/dev/null 2>&1; then
  termux-open-url "http://localhost:$PORT/dashboard" 2>/dev/null || true
fi
echo "Control Tower running at http://localhost:$PORT/dashboard"
if [ -n "$PROJECT_URL" ]; then
  echo "GitHub Project (source of truth): $PROJECT_URL"
else
  echo "GitHub Project (source of truth): unavailable (no valid .agile_system/github-project.json)"
fi
echo "Mission page (offline snapshot): http://localhost:$PORT/dashboard/mission.html"
