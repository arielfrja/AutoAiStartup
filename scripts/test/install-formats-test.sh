#!/data/data/com.termux/files/usr/bin/bash
# install-formats-test.sh — TASK-C7-13 (TASK-P0-04 remaining): target-native
# format generation in install.sh for claude-code + aider.
#
# Sandbox-installs into temp dirs (CLAUDE_PROJECT_DIR / AIDER_CONFIG_DIR /
# HOME overrides; nothing outside TESTROOT is touched) and asserts:
#   claude-code: 14 flat agents/<id>.md with YAML front-matter (name ==
#     filename stem, description present, no opencode permission/mode keys),
#     5 flat commands with description-only front-matter, generated managed
#     CLAUDE.md listing all 14 agent ids + 5 commands with literal
#     $PLUGIN_ROOT references and no sandbox/home absolute paths, no merged
#     ids (cpo/cso/ml-agent), no legacy agents/agents nested copies.
#   aider:     14 agents/<id>.yaml (name/description/mode/conventions/
#     permission parse as YAML), 14 conventions/<id>.md prompt bodies with
#     front-matter stripped, managed .aider.conf.yml whose read: list is
#     exactly the 14 conventions paths (relative, no absolute leaks).
#   both:      dry-run writes nothing; uninstall removes the shipped set
#     (incl. generated CLAUDE.md / .aider.conf.yml + conventions) and leaves
#     planted user files untouched; an unmanaged CLAUDE.md is never clobbered.
#   opencode:  path unchanged (raw files keep mode:/permission: front-matter).
#   unknown --target fails exit 2 listing supported values; --target claude
#     is accepted as an alias for claude-code.
# Run: bash scripts/test/install-formats-test.sh ; exits 0 iff all checks pass.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
INSTALL="$REPO_ROOT/install.sh"
[ -f "$INSTALL" ] || { echo "FATAL: install.sh not found: $INSTALL" >&2; exit 1; }

TESTROOT="$(mktemp -d "${TMPDIR:-${PREFIX:-/data/data/com.termux/files/usr}/tmp}/install-formats-test.XXXXXX")"
PASS=0; FAIL=0
check() { # check <label> <0=pass>
  if [ "$2" = "0" ]; then echo "CHECK PASS $1"; PASS=$((PASS+1));
  else echo "CHECK FAIL $1"; FAIL=$((FAIL+1)); fi
}
cleanup_root() { rm -rf -- "$TESTROOT"; }
trap cleanup_root EXIT

EXPECTED="agentops-agent,ceo-agent,chief-scientist-agent,cmo-agent,cs-agent,dev-agent,devops-agent,po-agent,qa-agent,research-scientist-agent,security-agent,sm-agent,tech-lead-agent,ux-agent"
EXPECTED_COUNT=14

echo "=== install-formats-test (TASK-C7-13) ==="
echo "repo=$REPO_ROOT testroot=$TESTROOT"

# ------------------------------------------------------------- py checker --
cat > "$TESTROOT/check_formats.py" <<'PY'
import sys, os, yaml

mode, base, expected_csv = sys.argv[1], sys.argv[2], sys.argv[3]
expected = [s for s in expected_csv.split(",") if s]

def frontmatter(path):
    text = open(path, encoding="utf-8").read()
    parts = text.split("---\n", 2)
    assert len(parts) == 3 and parts[0].strip() == "", f"{path}: no front-matter delimiters"
    return yaml.safe_load(parts[1]) or {}

if mode == "claude-agents":
    for stem in expected:
        p = os.path.join(base, "agents", stem + ".md")
        assert os.path.isfile(p), f"missing {p}"
        d = frontmatter(p)
        assert d.get("name") == stem, f"{p}: name={d.get('name')!r} != {stem!r}"
        assert isinstance(d.get("description"), str) and d["description"].strip(), f"{p}: empty description"
        assert "permission" not in d and "mode" not in d, f"{p}: opencode keys leaked: {sorted(d)}"
elif mode == "claude-commands":
    # the 5 generated commands (a planted user command may also be present)
    files = ["startup-dashboard", "startup-feedback", "startup-init", "startup-resume", "startup-update"]
    for stem in files:
        d = frontmatter(os.path.join(base, "commands", stem + ".md"))
        assert isinstance(d.get("description"), str) and d["description"].strip(), f"{stem}: empty description"
        assert "agent" not in d, f"{stem}: opencode agent: key leaked"
elif mode == "aider":
    for stem in expected:
        yp = os.path.join(base, "agents", stem + ".yaml")
        assert os.path.isfile(yp), f"missing {yp}"
        d = yaml.safe_load(open(yp, encoding="utf-8"))
        assert d.get("name") == stem, f"{yp}: name={d.get('name')!r}"
        assert isinstance(d.get("description"), str) and d["description"].strip(), f"{yp}: empty description"
        assert d.get("mode") == "primary", f"{yp}: mode={d.get('mode')!r}"
        assert d.get("conventions") == f"conventions/{stem}.md", f"{yp}: conventions={d.get('conventions')!r}"
        assert isinstance(d.get("permission"), dict) and d["permission"], f"{yp}: permission block missing"
        cp = os.path.join(base, "conventions", stem + ".md")
        assert os.path.isfile(cp), f"missing {cp}"
        text = open(cp, encoding="utf-8").read()
        assert not text.lstrip().startswith("---"), f"{cp}: opencode front-matter not stripped"
        assert "# " in text[:3000], f"{cp}: prompt body heading missing"
    conf = yaml.safe_load(open(os.path.join(base, ".aider.conf.yml"), encoding="utf-8"))
    want = sorted(f"conventions/{s}.md" for s in expected)
    got = sorted(conf.get("read") or [])
    assert got == want, f".aider.conf.yml read: mismatch\ngot={got}\nwant={want}"
else:
    raise SystemExit(f"unknown mode {mode}")
print(f"OK {mode}: {len(expected) if mode != 'claude-commands' else 5} checked")
PY

# ------------------------------------------------------------------- prep --
bash -n "$INSTALL"; check "bash -n install.sh" $?
[ "$(grep -c 'ln -s' "$INSTALL" || true)" = "0" ]; check "no ln -s in install.sh" $?
python3 -c 'import yaml' 2>/dev/null; check "python3 yaml available (test dependency)" $?
SRC_COUNT="$(ls "$REPO_ROOT"/agents/*.md 2>/dev/null | wc -l | tr -d ' ')"
[ "$SRC_COUNT" = "$EXPECTED_COUNT" ]; check "source agents/ has $EXPECTED_COUNT files (got $SRC_COUNT)" $?

# --------------------------------------------------------------- claude ----
CB="$TESTROOT/claude-base"
mkdir -p "$CB/agents" "$CB/commands"
printf 'MY OWN AGENT -- do not delete\n' > "$CB/agents/my-own-agent.md"
printf 'MY OWN COMMAND -- do not delete\n' > "$CB/commands/my-cmd.md"
printf 'USER NOTES -- planted at base root\n' > "$CB/USER_NOTES.md"

CLAUDE_PROJECT_DIR="$CB" bash "$INSTALL" --target claude-code --copy >"$TESTROOT/claude-install.log" 2>&1
check "claude-code install exit 0" $?

N_CLAUDE_AGENTS="$(ls "$CB"/agents/*.md 2>/dev/null | wc -l | tr -d ' ')"
[ "$N_CLAUDE_AGENTS" = "15" ]; check "claude agents count 14 generated + 1 planted (got $N_CLAUDE_AGENTS)" $?
python3 "$TESTROOT/check_formats.py" claude-agents "$CB" "$EXPECTED" >/dev/null 2>&1
check "claude agent front-matter parses (name/description, no opencode keys)" $?
python3 "$TESTROOT/check_formats.py" claude-commands "$CB" "$EXPECTED" >/dev/null 2>&1
check "claude command front-matter parses (description only)" $?
[ -f "$CB/scripts/serve-dashboard.sh" ]; check "claude scripts copied flat" $?
[ ! -e "$CB/agents/agents" ] && [ ! -e "$CB/commands/commands" ]
check "claude legacy nested agents/agents + commands/commands absent" $?
[ -f "$CB/agents/my-own-agent.md" ] && grep -q 'MY OWN AGENT' "$CB/agents/my-own-agent.md"
check "claude planted user agent survived install" $?
[ -f "$CB/commands/my-cmd.md" ]; check "claude planted user command survived install" $?

[ -f "$CB/CLAUDE.md" ]; check "claude CLAUDE.md generated" $?
grep -q 'autoai:managed' "$CB/CLAUDE.md" 2>/dev/null; check "CLAUDE.md carries managed marker" $?
CLAUDE_ROSTER_OK=0
for stem in $(printf '%s' "$EXPECTED" | tr ',' ' '); do
  grep -qF -- "- $stem" "$CB/CLAUDE.md" 2>/dev/null || CLAUDE_ROSTER_OK=1
done
check "CLAUDE.md lists all 14 agent ids" $CLAUDE_ROSTER_OK
grep -qF -- '- /startup-init' "$CB/CLAUDE.md" 2>/dev/null && grep -qF -- '- /startup-update' "$CB/CLAUDE.md" 2>/dev/null
check "CLAUDE.md lists slash commands" $?
grep -qF '$PLUGIN_ROOT/AGENTS.md' "$CB/CLAUDE.md" 2>/dev/null; check "CLAUDE.md uses literal \$PLUGIN_ROOT (no hardcoded home)" $?
! grep -qF -- '- ceo,' "$CB/CLAUDE.md" 2>/dev/null
check "CLAUDE.md has no truncated short-name roster" $?
! grep -qF "$TESTROOT" "$CB/CLAUDE.md" 2>/dev/null
check "CLAUDE.md contains no sandbox absolute path" $?
! grep -RqF "$TESTROOT" "$CB"/agents/*-agent.md 2>/dev/null
check "claude generated agents contain no sandbox absolute path" $?
! grep -qE '\b(cpo|cso|ml)-agent\b' "$CB/CLAUDE.md" 2>/dev/null && [ ! -e "$CB/agents/cpo-agent.md" ] && [ ! -e "$CB/agents/cso-agent.md" ] && [ ! -e "$CB/agents/ml-agent.md" ]
check "no merged ids (cpo/cso/ml-agent) in claude output" $?

# claude dry-run: nothing written
DRYCB="$TESTROOT/claude-dry-base"
CLAUDE_PROJECT_DIR="$DRYCB" bash "$INSTALL" --target claude-code --dry-run >"$TESTROOT/claude-dry.log" 2>&1
check "claude dry-run exit 0" $?
[ ! -e "$DRYCB" ]; check "claude dry-run created nothing" $?
grep -q '\[dry-run\] generate claude agent' "$TESTROOT/claude-dry.log"
check "claude dry-run output announces generation plan" $?

# claude unmanaged CLAUDE.md never clobbered (install + uninstall)
UB="$TESTROOT/claude-unmanaged-base"
mkdir -p "$UB"
printf '# MY OWN CLAUDE\n\nuser-owned content, no marker\n' > "$UB/CLAUDE.md"
CLAUDE_PROJECT_DIR="$UB" bash "$INSTALL" --target claude-code >"$TESTROOT/claude-unmanaged.log" 2>&1
check "claude install with unmanaged CLAUDE.md exit 0" $?
grep -q 'MY OWN CLAUDE' "$UB/CLAUDE.md" && ! grep -q 'autoai:managed' "$UB/CLAUDE.md"
check "unmanaged CLAUDE.md preserved on install" $?
[ -f "$UB/agents/ceo-agent.md" ]; check "agents still generated when CLAUDE.md skipped" $?
CLAUDE_PROJECT_DIR="$UB" bash "$INSTALL" --target claude-code --uninstall >"$TESTROOT/claude-unmanaged-un.log" 2>&1
grep -q 'MY OWN CLAUDE' "$UB/CLAUDE.md"
check "unmanaged CLAUDE.md preserved on uninstall" $?

# claude uninstall: shipped set gone, planted files remain
CLAUDE_PROJECT_DIR="$CB" bash "$INSTALL" --target claude-code --uninstall >"$TESTROOT/claude-uninstall.log" 2>&1
check "claude uninstall exit 0" $?
[ ! -e "$CB/agents/ceo-agent.md" ] && [ ! -e "$CB/agents/dev-agent.md" ]
check "claude uninstall removed generated agents" $?
[ ! -e "$CB/commands/startup-init.md" ] && [ ! -e "$CB/scripts/serve-dashboard.sh" ]
check "claude uninstall removed generated commands + scripts" $?
[ ! -e "$CB/CLAUDE.md" ]; check "claude uninstall removed managed CLAUDE.md" $?
grep -q 'MY OWN AGENT' "$CB/agents/my-own-agent.md" 2>/dev/null
check "claude uninstall left planted user agent untouched" $?
grep -q 'MY OWN COMMAND' "$CB/commands/my-cmd.md" 2>/dev/null
check "claude uninstall left planted user command untouched" $?
grep -q 'USER NOTES' "$CB/USER_NOTES.md" 2>/dev/null
check "claude uninstall left planted USER_NOTES.md untouched" $?

# ---------------------------------------------------------------- aider ----
AB="$TESTROOT/aider-base"
mkdir -p "$AB/agents" "$AB/conventions"
printf 'MY OWN AIDER AGENT\n' > "$AB/agents/my-own.yaml"
printf 'MY OWN CONVENTIONS\n' > "$AB/conventions/my-own.md"
printf 'AIDER USER NOTES\n' > "$AB/USER_NOTES.md"

AIDER_CONFIG_DIR="$AB" bash "$INSTALL" --target aider --copy >"$TESTROOT/aider-install.log" 2>&1
check "aider install exit 0" $?

N_AIDER_YAML="$(ls "$AB"/agents/*.yaml 2>/dev/null | wc -l | tr -d ' ')"
[ "$N_AIDER_YAML" = "15" ]; check "aider yaml count 14 generated + 1 planted (got $N_AIDER_YAML)" $?
python3 "$TESTROOT/check_formats.py" aider "$AB" "$EXPECTED" >/dev/null 2>&1
check "aider YAML definitions + conventions + .aider.conf.yml read: parse and match roster" $?
[ -f "$AB/.aider.conf.yml" ] && grep -q 'autoai:managed' "$AB/.aider.conf.yml"
check "aider .aider.conf.yml generated with managed marker" $?
[ ! -e "$AB/agents/agents" ] && [ ! -e "$AB/agents/ceo-agent.md" ]
check "aider: no legacy nested copy, no raw opencode agent .md shipped" $?
[ -f "$AB/commands/startup-init.md" ]; check "aider commands shipped flat as reference copies" $?
[ -f "$AB/scripts/serve-dashboard.sh" ]; check "aider scripts copied flat" $?
! grep -RqF "$TESTROOT" "$AB"/agents/*-agent.yaml "$AB"/conventions/*-agent.md "$AB/.aider.conf.yml" 2>/dev/null
check "aider generated files contain no sandbox absolute path" $?
! grep -qE '\b(cpo|cso|ml)-agent\b' "$AB/.aider.conf.yml" 2>/dev/null && [ ! -e "$AB/agents/cpo-agent.yaml" ] && [ ! -e "$AB/agents/cso-agent.yaml" ] && [ ! -e "$AB/agents/ml-agent.yaml" ]
check "no merged ids (cpo/cso/ml-agent) in aider output" $?
grep -q 'MY OWN AIDER AGENT' "$AB/agents/my-own.yaml" 2>/dev/null
check "aider planted user agent survived install" $?

# aider dry-run: nothing written
DRYAB="$TESTROOT/aider-dry-base"
AIDER_CONFIG_DIR="$DRYAB" bash "$INSTALL" --target aider --dry-run >"$TESTROOT/aider-dry.log" 2>&1
check "aider dry-run exit 0" $?
[ ! -e "$DRYAB" ]; check "aider dry-run created nothing" $?
grep -q '\[dry-run\] generate aider agent' "$TESTROOT/aider-dry.log"
check "aider dry-run output announces generation plan" $?

# aider unmanaged .aider.conf.yml never clobbered
UAB="$TESTROOT/aider-unmanaged-base"
mkdir -p "$UAB"
printf '# MY OWN AIDER CONF\nmodel: mine\n' > "$UAB/.aider.conf.yml"
AIDER_CONFIG_DIR="$UAB" bash "$INSTALL" --target aider >"$TESTROOT/aider-unmanaged.log" 2>&1
check "aider install with unmanaged .aider.conf.yml exit 0" $?
grep -q 'MY OWN AIDER CONF' "$UAB/.aider.conf.yml" && ! grep -q 'autoai:managed' "$UAB/.aider.conf.yml"
check "unmanaged .aider.conf.yml preserved on install" $?
[ -f "$UAB/agents/ceo-agent.yaml" ]; check "aider agents still generated when config skipped" $?
AIDER_CONFIG_DIR="$UAB" bash "$INSTALL" --target aider --uninstall >"$TESTROOT/aider-unmanaged-un.log" 2>&1
grep -q 'MY OWN AIDER CONF' "$UAB/.aider.conf.yml"
check "unmanaged .aider.conf.yml preserved on uninstall" $?

# aider uninstall: shipped set gone, planted files remain
AIDER_CONFIG_DIR="$AB" bash "$INSTALL" --target aider --uninstall >"$TESTROOT/aider-uninstall.log" 2>&1
check "aider uninstall exit 0" $?
[ ! -e "$AB/agents/ceo-agent.yaml" ] && [ ! -e "$AB/conventions/ceo-agent.md" ]
check "aider uninstall removed generated yaml + conventions" $?
[ ! -e "$AB/.aider.conf.yml" ]; check "aider uninstall removed managed .aider.conf.yml" $?
[ ! -e "$AB/commands/startup-init.md" ] && [ ! -e "$AB/scripts/serve-dashboard.sh" ]
check "aider uninstall removed commands + scripts" $?
grep -q 'MY OWN AIDER AGENT' "$AB/agents/my-own.yaml" 2>/dev/null
check "aider uninstall left planted user agent untouched" $?
grep -q 'MY OWN CONVENTIONS' "$AB/conventions/my-own.md" 2>/dev/null
check "aider uninstall left planted conventions untouched" $?
grep -q 'AIDER USER NOTES' "$AB/USER_NOTES.md" 2>/dev/null
check "aider uninstall left planted USER_NOTES.md untouched" $?

# ------------------------------------------------------------- opencode ----
HOME_TEST="$TESTROOT/opencode-home"; mkdir -p "$HOME_TEST"
HOME="$HOME_TEST" bash "$INSTALL" --target opencode --copy >"$TESTROOT/opencode-install.log" 2>&1
check "opencode install (scratch HOME) exit 0" $?
OC="$HOME_TEST/.config/opencode"
[ -f "$OC/agents/ceo-agent.md" ] && grep -q '^mode: primary' "$OC/agents/ceo-agent.md" && grep -q '^permission:' "$OC/agents/ceo-agent.md"
check "opencode agents unchanged (raw mode:/permission: front-matter)" $?
N_OC="$(ls "$OC"/agents/*.md 2>/dev/null | wc -l | tr -d ' ')"
[ "$N_OC" = "$EXPECTED_COUNT" ]; check "opencode agent count $EXPECTED_COUNT (got $N_OC)" $?

# ---------------------------------------------------- target validation ----
bash "$INSTALL" --target bogus-xyz >"$TESTROOT/bogus.log" 2>&1; BOGUS_RC=$?
[ "$BOGUS_RC" = "2" ]; check "unknown --target exit 2 (got $BOGUS_RC)" $?
grep -q 'supported targets: opencode|claude-code' "$TESTROOT/bogus.log"
check "unknown --target lists supported values" $?
CLAUDE_PROJECT_DIR="$TESTROOT/alias-base" bash "$INSTALL" --target claude --dry-run >"$TESTROOT/alias.log" 2>&1
check "--target claude alias accepted (dry-run exit 0)" $?
grep -q 'Installing AutoAiStartup -> claude-code' "$TESTROOT/alias.log"
check "--target claude alias resolves to claude-code" $?
[ ! -e "$TESTROOT/alias-base" ]; check "alias dry-run created nothing" $?

# ---------------------------------------------------------------- summary --
echo
echo "RESULT PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = "0" ]
