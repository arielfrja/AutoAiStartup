#!/data/data/com.termux/files/usr/bin/bash
# ceremony-run.sh — detached ceremony driver (v3, 2026-08-04).
# MENTION-DRIVEN conversation loop (founder architecture):
#   - context file = the shared session log md (agents append, may tag @peer)
#   - "@agentName" = pending reply token; "@agentName#" = consumed (already triggered)
#   - loop: scan context -> mark pending @agent as consumed -> trigger that agent
#           (full context file as input, append allowed) -> rescan -> until none
#   - then leader decides: ceremony plan complete? all talked? -> append more OR CLOSE
#   - after CLOSE: dispatch each participant -> pull ceremony info into own RAM
# Usage: ceremony-run.sh <project_root> <name>
# Env: OPENCODE_DRY_RUN=1 -> simulate sub-agent replies (no token spend).
set -u
PROJECT="${1:?usage: ceremony-run.sh <project_root> <name>}"
NAME="${2:?}"
STATE="$PROJECT/.agile_system/ceremony_state.json"
OPENCODE=/data/data/com.termux/files/home/.local/share/reflex/bun/bin/opencode
if [ "${OPENCODE_DRY_RUN:-0}" = "1" ]; then OPENCODE="echo [DRY]"; fi
MAX_TOTAL_TURNS="${CEREMONY_MAX_TURNS:-30}"
MAX_PER_AGENT="${CEREMONY_MAX_PER_AGENT:-3}"
MAX_LEADER_ROUNDS="${CEREMONY_MAX_LEADER_ROUNDS:-4}"
AGENT_TIMEOUT="${CEREMONY_AGENT_TIMEOUT:-420}"  # per-agent CLI timeout (s); model startup ~50s + real work 3-5min

# ---- leader mapping by ceremony (must match ceremony.sh) ---------
LEADER="sm-agent"
case "$NAME" in
  micro_sync) LEADER="sm-agent" ;;
  sprint_cycle) LEADER="sm-agent" ;;
  exec_review) LEADER="ceo-agent" ;;
esac

# ---- read ceremony_state (must be IN_SESSION) -------------------
TMPSTATE="$PROJECT/.agile_system/.cer_tmp_$$.json"
if [ ! -f "$STATE" ]; then echo "no ceremony_state — skip"; exit 0; fi
if ! python3 - "$STATE" "$TMPSTATE" <<'PYST'
import json,sys
s=json.load(open(sys.argv[1]))
if s.get("status")!="IN_SESSION":
    sys.exit(3)  # not in session -> exit quietly
json.dump(s,open(sys.argv[2],"w"))
PYST
then
  echo "ceremony_state not IN_SESSION — skip (already ended/idle)"
  rm -f "$TMPSTATE"
  exit 0
fi

INTERNAL="$(python3 - "$TMPSTATE" <<'PY'
import json,sys
s=json.load(open(sys.argv[1]))
print(s.get("name","unknown"))
print("|".join(s.get("participants",[])))
print(s.get("log",""))
PY
)"
CEREM="$(echo "$INTERNAL" | sed -n '1p')"
PARTICIPANTS="$(echo "$INTERNAL" | sed -n '2p')"
LOG="$(echo "$INTERNAL" | sed -n '3p')"
[ -n "$LOG" ] || LOG="docs/meetings/$(date +%Y-%m-%d_%H%M)_${CEREM}_session.md"
LOG="$PROJECT/$LOG"
mkdir -p "$(dirname "$LOG")" "$PROJECT/.agile_system/meetings"
rm -f "$TMPSTATE"

# ---- board file (machine record) ----------------------------------
TS="$(date +%Y-%m-%d_%H%M)"
BOARD="$PROJECT/.agile_system/meetings/${TS}_${CEREM}_board.json"
if [ ! -f "$BOARD" ]; then
python3 - "$BOARD" "$CEREM" "$LEADER" "$PARTICIPANTS" "$TS" "$LOG" <<'PY'
import json,sys
p=sys.argv[1]
board={"meeting":sys.argv[2],"meeting_state":"OPEN","facilitator":sys.argv[3],
       "participants":[x for x in sys.argv[4].split("|") if x],
       "opened_at":sys.argv[5],"closed_at":None,"agenda":"","entries":[],
       "actions":[],"summary":"","log":sys.argv[6]}
json.dump(board,open(p,"w"),indent=2)
PY
fi

# ---- helpers -----------------------------------------------------
append_entry() { # agent type body
  python3 - "$BOARD" "$1" "$2" "$3" "$(date +%Y-%m-%d_%H%M)" <<'PY'
import json,sys
p,a,t,b,ts=sys.argv[1:6]
try:
    board=json.load(open(p))
except Exception:
    board={"meeting":"","meeting_state":"OPEN","participants":[],"entries":[],"actions":[],"log":""}
board["entries"].append({"agent":a,"ts":ts,"type":t,"body":b,"tags":[]})
json.dump(board,open(p,"w"),indent=2)
print(len(board["entries"]))
PY
}

# append message text to the shared context (log) file
ctx_append() { # speaker body
  {
    echo ""
    echo "### $1 ($(date '+%H:%M'))"
    echo ""
    echo "$2"
  } >> "$LOG"
}

# invoke one agent via CLI, capture reply text
invoke_agent() { # agent prompt -> prints reply text
  local agent="$1" prompt="$2"
  if [ "${OPENCODE_DRY_RUN:-0}" = "1" ]; then
    echo "[dry-run:$agent] Acknowledged. Done: reviewed shared context. Doing: aligned with ceremony plan. Blocked: none."
    return 0
  fi
  local out
  out="$(timeout "$AGENT_TIMEOUT" $OPENCODE run --agent "$agent" --format json "$prompt" 2>/dev/null)"
  echo "$out" | python3 - <<'PY'
import sys,json
try:
    raw=sys.stdin.read()
    txt=""
    for ln in raw.splitlines():
        try:
            ev=json.loads(ln)
            if isinstance(ev,dict):
                v=ev.get("text") or ev.get("message") or ev.get("result")
                if not v and isinstance(ev.get("part"),dict):
                    v=ev["part"].get("text") or ev["part"].get("content")
                if v: txt=(v if isinstance(v,str) else json.dumps(v))
        except Exception:
            pass
    if txt: print(txt[:4000]); sys.exit()
    for ln in raw.splitlines():
        ln=ln.strip()
        if ln.startswith("{"):
            try:
                ev=json.loads(ln); pt=ev.get("part",{})
                if isinstance(pt,dict) and pt.get("text"):
                    print(pt["text"][:4000]); break
            except Exception:
                pass
    else:
        print("(no reply)")
except Exception as e:
    print("(reply parse failed: %s)" % e)
PY
}

# scan context file: print unconsumed mentions @agent (one per line)
scan_mentions() { # -> lines of agent ids
  python3 - "$LOG" <<'PY'
import sys,re
try:
    t=open(sys.argv[1]).read()
except Exception:
    sys.exit(0)
# unconsumed: @name where name is NOT followed by another name-char or '#'
# (prevents matching prefixes inside already-consumed @name# tokens)
m=re.findall(r'@([A-Za-z0-9_-]+)(?![A-Za-z0-9_#-])', t)
for a in dict.fromkeys(m):
    print(a)
PY
}

# mark ALL unconsumed mentions of a given agent as consumed (@agent -> @agent#)
mark_consumed() { # agent
  python3 - "$LOG" "$1" <<'PY'
import sys,re
f,a=sys.argv[1],sys.argv[2]
t=open(f).read()
n=re.sub(r'@'+re.escape(a)+r'(?![A-Za-z0-9_#-])', '@'+a+'#', t)
if n!=t:
    open(f,'w').write(n)
    print("marked %s#" % a)
else:
    print("no pending %s" % a)
PY
}

# ---- phase 1: TRIGGER — leader reads PLAN, opens with greeting + tag
echo "[ceremony-run] TRIGGER: $LEADER reads ceremony plan and opens"
PLAN_CTX=".agile_system/board.json (task board) and docs/strategy/okrs.md (OKRs) if present"
case "$CEREM" in
  exec_review) PLAN_CTX="docs/strategy/okrs.md, .agile_system/telemetry.json, docs/strategy/user_intent_raw.md" ;;
  sprint_cycle) PLAN_CTX=".agile_system/board.json (sprint tasks), docs/strategy/okrs.md" ;;
esac
OPEN="$(invoke_agent "$LEADER" "You are the $LEADER, facilitator of the $CEREM ceremony for the AutoAiStartup enterprise. FIRST read the ceremony plan: $PLAN_CTX. Then open the ceremony by writing a greeting in the shared context file at $LOG: state the session goal from the plan and TAG the next participant to speak with an @mention — e.g. '@tech-lead what do you think about that?'. Speak in your own words. Return ONLY your opening message (may contain @mentions).")"
if [ -n "$OPEN" ]; then
  ctx_append "$LEADER" "$OPEN"
  append_entry "$LEADER" "status" "$OPEN" >/dev/null
fi

# ---- phase 2: MENTION-DRIVEN LOOP --------------------------------
TURNS=0
declare -A AGENT_TURNS
LEADER_ROUNDS=0
while [ "$TURNS" -lt "$MAX_TOTAL_TURNS" ]; do
  TURNS=$((TURNS+1))
  PENDING="$(scan_mentions)"
  if [ -z "$PENDING" ]; then
    # no pending mentions -> leader decides next
    echo "[ceremony-run] no pending mentions (turn $TURNS) — leader decides"
    LEADER_ROUNDS=$((LEADER_ROUNDS+1))
    if [ "$LEADER_ROUNDS" -gt "$MAX_LEADER_ROUNDS" ]; then
      echo "[ceremony-run] leader round cap reached — forcing close"
      CLOSE_DECISION="CLOSED (forced after leader rounds cap)"
    else
      CLOSE_DECISION="$(invoke_agent "$LEADER" "You are the $LEADER, facilitator of $CEREM. Read the FULL shared context at $LOG and the board at $BOARD. Decide: (A) if the ceremony plan/goal is achieved AND all relevant participants have spoken -> reply exactly CLOSED, or (B) if more discussion is needed -> reply MORE followed by your next message (you may @tag a participant to continue). Return ONLY 'CLOSED' or 'MORE <message>'.")"
    fi
    case "$CLOSE_DECISION" in
      CLOSED*)
        echo "[ceremony-run] leader closed the ceremony"
        break
        ;;
      MORE*)
        MSG="${CLOSE_DECISION#MORE }"
        [ -z "$MSG" ] && MSG="(leader requested continuation)"
        ctx_append "$LEADER" "$MSG"
        append_entry "$LEADER" "interject" "$MSG" >/dev/null
        continue
        ;;
      *)
        echo "[ceremony-run] leader reply unparsed: $CLOSE_DECISION — treating as continue"
        ;;
    esac
  fi

  for AG in $PENDING; do
    # only participants may speak; external mention -> mark consumed, skip
    case "|$PARTICIPANTS|" in
      *"|$AG|"*) : ;;
      *) mark_consumed "$AG" >/dev/null; echo "[ceremony-run] skip non-participant @$AG"; continue ;;
    esac
    TURNS=$((TURNS+1))
    if [ "$TURNS" -gt "$MAX_TOTAL_TURNS" ]; then echo "[ceremony-run] total turn cap hit"; break 2; fi
    AC="${AGENT_TURNS[$AG]:-0}"
    if [ "$AC" -ge "$MAX_PER_AGENT" ]; then
      mark_consumed "$AG" >/dev/null
      echo "[ceremony-run] @$AG turn cap reached — marked consumed, skipped"
      continue
    fi
    AGENT_TURNS[$AG]=$((AC+1))
    echo "[ceremony-run] triggering @$AG (turn $TURNS, agent turn $((AC+1)))"
    mark_consumed "$AG"
    REPLY="$(invoke_agent "$AG" "You are the $AG agent in the $CEREM ceremony. Read the FULL shared context at $LOG (all previous messages + @mentions) and your domain files (board: .agile_system/board.json; your RAM: .agile_system/agent_workspaces/${AG//-/_}/context.md). Post your response: address what was asked of you, give your 3-point status (Done/Doing/Blocked) if relevant, and IF another participant should weigh in, tag them '@<peer> <question>' at the end. Concise, technical, no fluff. Return ONLY your message (may contain @mentions).")"
    ctx_append "$AG" "$REPLY"
    append_entry "$AG" "status" "$REPLY" >/dev/null
  done
done

# ---- phase 3: CLOSURE (always runs — idempotent: writes summary + closes board) ---
echo "[ceremony-run] CLOSURE: $LEADER synthesizes summary + actions"
CLOSE="$(invoke_agent "$LEADER" "You are the $NAME facilitator. Read the FULL shared context at $LOG. Produce a JSON object with exactly two keys: summary (concise synthesis of the ceremony) and actions (array of {owner, action, source}). Return ONLY the JSON.")"
python3 - "$BOARD" "$CLOSE" "$(date +%Y-%m-%d_%H%M)" <<'PY'
import json,re,sys
p,close,closed=sys.argv[1:4]
b=json.load(open(p))
m=re.search(r'\{.*\}',close,re.S)
s={}
if m:
    try: s=json.loads(m.group(0))
    except Exception: s={}
if s.get("summary"): b["summary"]=s["summary"]
if isinstance(s.get("actions"),list): b["actions"]=s["actions"]
b["meeting_state"]="CLOSED"; b["closed_at"]=closed
json.dump(b,open(p,"w"),indent=2)
PY
ctx_append "$LEADER" "**[ceremony closed]** Summary: ${CLOSE}"

# ---- phase 4: DISPATCH — each participant pulls info into own RAM --
echo "[ceremony-run] DISPATCH: participants extract ceremony info into RAM"
IFS='|' read -ra PARR <<< "$PARTICIPANTS"
for AG in "${PARR[@]}"; do
  [ -z "$AG" ] && continue
  # agent id 'tech-lead-agent' -> workspace dir 'tech_lead_agent'
  WD="${AG//-/_}"
  RAM="$PROJECT/.agile_system/agent_workspaces/${WD}/context.md"
  [ -f "$RAM" ] || { echo "[ceremony-run] no RAM for $AG ($RAM) — skip"; continue; }
  echo "[ceremony-run] dispatch to $AG"
  if [ "${OPENCODE_DRY_RUN:-0}" = "1" ]; then
    python3 - "$RAM" "$LOG" "$CEREM" <<'PY'
import sys,datetime
ram,log,cerem=sys.argv[1:4]
try:
    t=open(log).read()
except Exception:
    t=""
rel="\n\n## Ceremony Digest (%s %s)\n- (dry-run) reviewed ceremony context; relevant items noted for follow-up.\n" % (cerem, datetime.date.today())
open(ram,'a').write(rel)
print("  ram digest appended (dry-run)")
PY
    continue
  fi
  DIGEST="$(invoke_agent "$AG" "You are $AG. The $CEREM ceremony just closed. Read the full ceremony context at $LOG. Extract ONLY the information relevant to YOUR role (decisions, actions assigned to you, dependencies, insights) and append a '## Ceremony Digest ($CEREM)' section to your RAM file at $RAM, and update 'Immediate Next Action' if it changed. Return the digest text you appended.")"
  if [ -n "$DIGEST" ] && [ "$DIGEST" != "(no reply)" ]; then
    python3 - "$RAM" "$DIGEST" "$CEREM" <<'PY'
import sys,datetime
ram,dg,cerem=sys.argv[1:4]
open(ram,'a').write("\n\n## Ceremony Digest (%s %s)\n%s\n" % (cerem, datetime.date.today(), dg))
print("  ram digest appended")
PY
  else
    echo "  (no digest from $AG)"
  fi
done

# ---- render conversation into shared log (kept for dashboard) ----
{
  echo ""
  echo "## Sync Checkpoint ($(date '+%Y-%m-%d %H:%M'), auto)"
  python3 - "$PROJECT/.agile_system/board.json" <<'PY'
import json,collections,sys
try:
    b=json.load(open(sys.argv[1])); ts=b['tasks']
    open_n=sum(1 for t in ts if t.get('state')!='CLOSED'); closed_n=sum(1 for t in ts if t.get('state')=='CLOSED')
    print('- Board: %d tasks | open %d / closed %d' % (len(ts), open_n, closed_n))
    print('- States: %s' % dict(collections.Counter(t.get('state','?') for t in ts)))
except Exception as e:
    print('- board read failed: %s' % e)
PY
  echo "- ceremony_state: $(cat "$STATE" 2>/dev/null || echo n/a)"
  echo "- board: $BOARD"
} >> "$LOG" 2>&1

echo "conversation drove -> $LOG"
echo "board written -> $BOARD"
echo "turns used: $TURNS"
exit 0