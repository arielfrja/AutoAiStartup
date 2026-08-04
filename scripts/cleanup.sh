#!/data/data/com.termux/files/usr/bin/bash
# cleanup.sh — safe recurring cleanup of unused/stale content in the AutoAiStartup workspace.
# Usage: cleanup.sh <project_root> [--apply] [--dry-run]
#   --apply    actually delete; default is dry-run (report only)
#   --dry-run  (default) report what WOULD be removed
#
# Safety model:
#   - NEVER touches tracked source (git ls-files), docs/strategy/user_intent_raw.md (immutable),
#     live state (board.json, okrs.json, telemetry.json, ceremony_state.json, workflows.json,
#     system_snapshot.json), agent_workspaces/**/context.md (RAM), ceremonies/ wrappers.
#   - Only removes: temp/scratch artifacts, stale logs (older than 7d), empty scaffold dirs,
#     orphaned dispatch outputs, pre-install leftovers (.opencode/archive, .opencode/plugins).
#   - Every action logged to .agile_system/cleanup.log (append, timestamped).
set -u

PROJECT="${1:?usage: cleanup.sh <project_root> [--apply] [--dry-run]}"
MODE="${2:---dry-run}"
LOG="$PROJECT/.agile_system/cleanup.log"
mkdir -p "$PROJECT/.agile_system"

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$LOG"; }

# Protected: tracked files + immutable source + live state + RAM + ceremony wrappers.
cd "$PROJECT" || exit 1
PROTECTED=""
while IFS= read -r f; do PROTECTED="$PROTECTED
$f"; done < <(git ls-files 2>/dev/null)
PROTECTED="$PROTECTED
docs/strategy/user_intent_raw.md
.agile_system/board.json
.agile_system/okrs.json
.agile_system/telemetry.json
.agile_system/ceremony_state.json
.agile_system/workflows.json
.agile_system/system_snapshot.json
.agile_system/schedule.json"

is_protected() {
  local target="$1" rel="${1#$PROJECT/}"
  [ "$target" = "$PROJECT" ] && return 0
  if [[ "$rel" == .agile_system/agent_workspaces/*/context.md ]]; then return 0; fi
  if [[ "$rel" == .agile_system/ceremonies/* ]]; then return 0; fi
  if [[ "$rel" == .git/* ]]; then return 0; fi
  if [[ "$rel" == .opencode/context.md || "$rel" == .opencode/todo.md || "$rel" == .opencode/status.md ]]; then return 0; fi
  while IFS= read -r p; do
    [ -z "$p" ] && continue
    if [ "$rel" = "$p" ] || [[ "$rel" == "$p/"* ]]; then return 0; fi
  done <<< "$PROTECTED"
  return 1
}

remove_safely() {
  local path="$1" reason="$2"
  if is_protected "$path"; then
    log "SKIP (protected): $path"
    return
  fi
  if [ -e "$path" ]; then
    log "REMOVE: $path ($reason)"
    if [ "$MODE" = "--apply" ]; then rm -rf "$path"; fi
  fi
}

log "=== cleanup.sh $MODE ($(date '+%Y-%m-%d %H:%M:%S')) ==="

# 1) Temp/scratch files anywhere (project-local), except .git
find "$PROJECT" -path "$PROJECT/.git" -prune -o -type f \( -name "*.tmp" -o -name "*.bak" -o -name "*.old" -o -name "*.orig" -o -name "*.swp" -o -name "*.~" -o -name "*_out.json" -o -name "*_prompt.txt" -o -name "*.out" \) -print 2>/dev/null | while read -r f; do
  remove_safely "$f" "temp/scratch file"
done

# 2) Stale logs older than 7 days (keep ct.log fresh, rotate not delete if <7d)
find "$PROJECT" -path "$PROJECT/.git" -prune -o -type f -name "*.log" -mtime +7 -print 2>/dev/null | while read -r f; do
  if [ "$f" != "$LOG" ]; then remove_safely "$f" "stale log (>7d)"; fi
done

# 3) Empty scaffold dirs are DOCUMENTED structure (specs.md §4 agent I/O paths + templates/manifest.md):
#    docs/, src/, tests/, infra/, skills/, experiments/, .github/ — created by startup-init, agents
#    write there. NEVER removed. Only .opencode/ pre-install leftovers (empty, from other projects) go.
[ -d "$PROJECT/.opencode/archive" ] && [ -z "$(ls -A "$PROJECT/.opencode/archive" 2>/dev/null)" ] && rmdir "$PROJECT/.opencode/archive" 2>/dev/null && log "REMOVE: .opencode/archive (pre-install leftover)"
[ -d "$PROJECT/.opencode/plugins" ] && [ -z "$(ls -A "$PROJECT/.opencode/plugins" 2>/dev/null)" ] && rmdir "$PROJECT/.opencode/plugins" 2>/dev/null && log "REMOVE: .opencode/plugins (pre-install leftover)"
[ -d "$PROJECT/.opencode/archive" ] && [ -z "$(ls -A "$PROJECT/.opencode/archive" 2>/dev/null)" ] && rmdir "$PROJECT/.opencode/archive" 2>/dev/null && log "REMOVE: .opencode/archive (pre-install leftover)"
[ -d "$PROJECT/.opencode/plugins" ] && [ -z "$(ls -A "$PROJECT/.opencode/plugins" 2>/dev/null)" ] && rmdir "$PROJECT/.opencode/plugins" 2>/dev/null && log "REMOVE: .opencode/plugins (pre-install leftover)"

# 4) Orphaned dispatch outputs in .agile_system (dotfiles like .sm_*, .dispatch_*) older than 1 day
find "$PROJECT/.agile_system" -maxdepth 1 -type f \( -name ".sm_*" -o -name ".dispatch_*" -o -name ".agent_*" \) -mtime +1 -print 2>/dev/null | while read -r f; do
  remove_safely "$f" "orphaned dispatch artifact (>1d)"
done

log "cleanup.sh $MODE complete."
if [ "$MODE" = "--apply" ]; then
  echo "APPLY complete. See $LOG"
else
  echo "DRY-RUN complete (nothing deleted). Re-run with --apply to remove."
fi
