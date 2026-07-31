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
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER="$SCRIPT_DIR/control-tower-server.js"
if [ ! -f "$SERVER" ]; then
  for cand in "$HOME/.config/opencode/scripts/control-tower-server.js" "$HOME/.auto-ai-startup/scripts/control-tower-server.js" "$PWD/.claude/scripts/control-tower-server.js"; do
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
