#!/data/data/com.termux/files/usr/bin/bash
# feedback-ingest.sh — intake customer feedback (bugs, reviews, feature requests, support, praise)
# into the Startup Enterprise. Part of the Customer Feedback feature.
# Usage: feedback-ingest.sh <project_root> <type> <title> [details...]
#   type: bug | review | feature | support | praise
# Actions:
#   1. Write a structured inbox file:  docs/feedback/inbox/<ts>_<type>_<slug>.md
#   2. Append an aggregated line to    docs/feedback/insights.md
#   3. If type=bug: create a task on   .agile_system/board.json (DEV_EXECUTION, dev-agent)
#   4. Increment feedback_received in  .agile_system/telemetry.json
#   5. Send a termux-notification
set -u

PROJECT="${1:?usage: feedback-ingest.sh <project_root> <type> <title> [details...]}"
TYPE="${2:-}"
TITLE="${3:-}"
shift 3 2>/dev/null || true
DETAILS="$*"

[ -n "$TYPE" ] && [ -n "$TITLE" ] || { echo "usage: feedback-ingest.sh <project_root> <type> <title> [details...]" >&2; exit 2; }
case "$TYPE" in
  bug|review|feature|support|praise) ;;
  *) echo "unknown type: $TYPE (expected bug|review|feature|support|praise)" >&2; exit 2 ;;
esac

TS="$(date +%Y-%m-%d_%H%M)"
NOW="$(date '+%Y-%m-%d %H:%M')"
SLUG="$(printf '%s' "$TITLE" | tr '[:upper:] ' '[:lower:]-' | tr -cd 'a-z0-9-' | cut -c1-40)"
[ -n "$SLUG" ] || SLUG="feedback"
ID="FB-$(date +%s)"

INBOX="$PROJECT/docs/feedback/inbox"
mkdir -p "$INBOX"
FILE="$INBOX/${TS}_${TYPE}_${SLUG}.md"

# 1. Structured inbox entry
cat > "$FILE" <<EOF
# Feedback — $TYPE: $TITLE

- **ID:** $ID
- **Type:** $TYPE
- **Title:** $TITLE
- **Source:** customer
- **Received:** $NOW
- **Status:** OPEN
- **Priority:** $( [ "$TYPE" = bug ] && echo high || echo normal )
- **Details:** $DETAILS
EOF

# 2. Aggregate into insights.md
{
  echo "- [$NOW] **${TYPE}:** ${TITLE}$([ -n "$DETAILS" ] && echo " — ${DETAILS}") (inbox: ${FILE})"
} >> "$PROJECT/docs/feedback/insights.md"

# 3. Bug -> board task (DEV_EXECUTION, dev-agent)
if [ "$TYPE" = bug ]; then
  node -e '
    const fs = require("fs");
    const p = process.argv[1], id = process.argv[2], title = process.argv[3], details = process.argv[4];
    const b = JSON.parse(fs.readFileSync(p, "utf8"));
    b.tasks = b.tasks || [];
    b.tasks.push({ id, title, type: "bug", state: "DEV_EXECUTION", assignee: "dev-agent", priority: "high", created: new Date().toISOString(), description: details || "" });
    fs.writeFileSync(p, JSON.stringify(b));
  ' "$PROJECT/.agile_system/board.json" "$ID" "$TITLE" "$DETAILS" \
    || echo "WARN: board update failed — is .agile_system/board.json valid?" >&2
fi

# 4. Telemetry counter
node -e '
  const fs = require("fs");
  const p = process.argv[1];
  const t = JSON.parse(fs.readFileSync(p, "utf8"));
  t.current = t.current || {};
  t.current.feedback_received = (t.current.feedback_received || 0) + 1;
  fs.writeFileSync(p, JSON.stringify(t, null, 2) + "\n");
' "$PROJECT/.agile_system/telemetry.json" 2>/dev/null \
  || echo "WARN: telemetry update failed" >&2

# 5. Notify
if command -v termux-notification >/dev/null 2>&1; then
  termux-notification --title "Customer feedback: $TYPE" --content "$TITLE" 2>/dev/null || true
fi

echo "feedback [$TYPE] recorded -> $FILE"
