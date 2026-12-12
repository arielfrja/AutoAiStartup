#!/data/data/com.termux/files/usr/bin/bash
# check-updates-pr-test.sh — TASK-C7-31: --pr mode of scripts/check-updates.sh.
# Hermetic: fixture upstream dir + fixture instance git repo (bare origin) +
# stub gh (records calls, canned pr-list JSON) + stub curl (offline).
# No network, no real GitHub, no tokens.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$HERE/../.." && pwd)"
RUN_SRC="$REPO_ROOT/scripts/check-updates.sh"
BASH_BIN="$(command -v bash)"
PASS=0; FAIL=0
check() { if [ "$2" = "0" ]; then echo "CHECK PASS $1"; PASS=$((PASS+1)); else echo "CHECK FAIL $1"; FAIL=$((FAIL+1)); fi; }

TESTROOT="$(mktemp -d "${TMPDIR:-/data/data/com.termux/files/usr/tmp}/cu-pr-test.XXXXXX")"
echo "testroot=$TESTROOT"
trap 'rm -rf "$TESTROOT"' EXIT

# ------------------------------------------------------------------- stubs --
STUBBIN="$TESTROOT/stubbin"; mkdir -p "$STUBBIN"
GH_LOG="$TESTROOT/gh-calls.log"; : >"$GH_LOG"
cat > "$STUBBIN/gh" <<'STUB_EOF'
#!/bin/sh
printf 'gh %s\n' "$*" >> "@GH_LOG@"
case "$1" in
  api)
    case "$2" in
      repos/*/releases/latest)
        # TASK-C7-33: canned tag when the fixture file exists; absent => offline -> SKIPPED
        if [ -f "@RELEASE_TAG_FILE@" ]; then cat "@RELEASE_TAG_FILE@"; exit 0; fi
        exit 1 ;;
      *) exit 1 ;;
    esac ;;
  pr)
    case "$2" in
      list) cat "@PR_LIST_JSON@" 2>/dev/null || echo '[]'; exit 0 ;;
      create) echo "https://example.invalid/pull/999"; exit 0 ;;
    esac ;;
esac
exit 0
STUB_EOF
PR_LIST_JSON="$TESTROOT/pr-list.json"; printf '[]\n' >"$PR_LIST_JSON"
RELEASE_TAG_FILE="$TESTROOT/release-tag.txt"  # created only in section [f]
sed -i "s|@GH_LOG@|$GH_LOG|g; s|@PR_LIST_JSON@|$PR_LIST_JSON|g; s|@RELEASE_TAG_FILE@|$RELEASE_TAG_FILE|g" "$STUBBIN/gh"
cat > "$STUBBIN/curl" <<'STUB_EOF'
#!/bin/sh
exit 1
STUB_EOF
chmod +x "$STUBBIN/gh" "$STUBBIN/curl"

# ----------------------------------------------------------------- fixture --
make_instance() { # $1 = dir ; instance with whitelisted files at v1 + state board
  local d="$1"; mkdir -p "$d/scripts" "$d/.agile_system/agents" "$d/templates" "$d/docs"
  printf 'ceremony v1\n' > "$d/scripts/ceremony.sh"
  printf 'ceo agent v1\n' > "$d/.agile_system/agents/ceo_agent.md"
  printf 'template board v1\n' > "$d/templates/board.json"
  printf '0.1.0\n' > "$d/VERSION"
  printf '{"tasks":[{"id":"TASK-X"}]}\n' > "$d/.agile_system/board.json"
  printf 'doc v1\n' > "$d/docs/note.md"
  git -C "$d" init -q -b main 2>/dev/null || { git -C "$d" init -q; git -C "$d" symbolic-ref HEAD refs/heads/main; }
  git -C "$d" config user.email t@test; git -C "$d" config user.name t
  git -C "$d" add -A; git -C "$d" commit -qm init
  git init -q --bare "$d-origin.git"
  git -C "$d" remote add origin "$d-origin.git"
  git -C "$d" push -q -u origin main
}

make_upstream() { # $1 = dir, $2 = variant (same|diff)
  local d="$1"; mkdir -p "$d/scripts" "$d/agents" "$d/templates" "$d/docs"
  if [ "$2" = "same" ]; then
    printf 'ceremony v1\n' > "$d/scripts/ceremony.sh"
    printf 'ceo agent v1\n' > "$d/agents/ceo-agent.md"
    printf 'template board v1\n' > "$d/templates/board.json"
    printf '0.1.0\n' > "$d/VERSION"
  else
    printf 'ceremony v2\n' > "$d/scripts/ceremony.sh"
    printf 'ceo agent v2\n' > "$d/agents/ceo-agent.md"
    printf 'template board v2\n' > "$d/templates/board.json"
    printf '0.1.0\n' > "$d/VERSION"
    printf 'evil\n' > "$d/scripts/evil.sh"        # not whitelisted -> must be ignored
    printf 'doc v2\n' > "$d/docs/note.md"          # docs/ never synced
  fi
}

run_cu() { # $1 instance, $2.. args ; env controlled by caller vars
  local inst="$1"; shift
  timeout 60 env -u GH_TOKEN -u GITHUB_TOKEN -u AUTOAI_UPDATE_PR -u AUTOAI_REPO \
    PATH="$STUBBIN:/data/data/com.termux/files/usr/bin:/usr/bin:/bin" \
    HOME="$TESTROOT/fakehome" AUTOAI_ROOT="$UPSTREAM" AUTOAI_UPDATE_WORKTREE_PARENT="$TESTROOT/wts" \
    ${AUTOAI_REPO_SET:+AUTOAI_REPO=${AUTOAI_REPO_VALUE:-fixture/repo}} \
    "$BASH_BIN" "$RUN_SRC" "$inst" "$@" 2>&1
}
mkdir -p "$TESTROOT/fakehome"
AUTOAI_REPO_SET=1

echo "--- [0] syntax ---"
"$BASH_BIN" -n "$RUN_SRC"; check "check-updates-bash-n" $?

# ------------------------------------------------- (a) no diffs -> no PR ----
echo "--- [a] no diffs ---"
INST="$TESTROOT/inst-a"; UPSTREAM="$TESTROOT/up-same"
make_instance "$INST"; make_upstream "$UPSTREAM" same
: >"$GH_LOG"
OUT="$(run_cu "$INST" --pr)"; RC=$?
[ "$RC" = "0" ]; check "uptodate-exit-0" $?
printf '%s' "$OUT" | grep -q "up to date"; check "uptodate-reports-up-to-date" $?
git -C "$INST" branch -a | grep -q "agentops/update-"; [ $? -ne 0 ]; check "uptodate-no-branch" $?
grep -q "pr create" "$GH_LOG"; [ $? -ne 0 ]; check "uptodate-no-pr-create" $?

# ------------------------------------------------- (b) diffs -> PR branch ---
echo "--- [b] diffs -> worktree branch + PR create ---"
INST="$TESTROOT/inst-b"; UPSTREAM="$TESTROOT/up-diff"
make_instance "$INST"; make_upstream "$UPSTREAM" diff
BOARD_HASH_BEFORE="$(sha256sum "$INST/.agile_system/board.json" | cut -d' ' -f1)"
: >"$GH_LOG"
OUT="$(run_cu "$INST" --pr)"; RC=$?
[ "$RC" = "0" ]; check "diff-exit-0" $?
BRANCH="$(git -C "$INST" ls-remote --heads origin 'agentops/update-*' | awk '{print $2}' | sed 's#refs/heads/##' | head -1)"
[ -n "$BRANCH" ]; check "diff-branch-on-origin" $?
case "$BRANCH" in agentops/update-*) check "diff-branch-prefix-agentops-update" 0 ;; *) check "diff-branch-prefix-agentops-update" 1 ;; esac
git -C "$INST" show "origin/$BRANCH:scripts/ceremony.sh" 2>/dev/null | grep -q "ceremony v2"; check "diff-whitelisted-script-updated" $?
git -C "$INST" show "origin/$BRANCH:.agile_system/agents/ceo_agent.md" 2>/dev/null | grep -q "ceo agent v2"; check "diff-whitelisted-agent-updated" $?
git -C "$INST" cat-file -e "origin/$BRANCH:scripts/evil.sh" 2>/dev/null; [ $? -ne 0 ]; check "diff-nonwhitelist-script-absent" $?
git -C "$INST" show "origin/$BRANCH:docs/note.md" 2>/dev/null | grep -q "doc v1"; check "diff-docs-untouched" $?
grep -q "ceremony v1" "$INST/scripts/ceremony.sh"; check "diff-instance-tree-untouched" $?
BOARD_HASH_AFTER="$(sha256sum "$INST/.agile_system/board.json" | cut -d' ' -f1)"
[ "$BOARD_HASH_BEFORE" = "$BOARD_HASH_AFTER" ]; check "diff-state-board-json-hash-unchanged" $?
grep -qc "pr create" "$GH_LOG" && [ "$(grep -c 'pr create' "$GH_LOG")" = "1" ]; check "diff-pr-create-called-once" $?
grep "pr create" "$GH_LOG" | grep -q "chore(update): sync AutoAiStartup framework to"; check "diff-pr-title-shape" $?
grep "pr create" "$GH_LOG" | grep -q -- "--head $BRANCH"; check "diff-pr-head-branch" $?
git -C "$INST" worktree list | grep -q "autoai-update-pr\|/wts/"; [ $? -ne 0 ]; check "diff-worktree-cleaned-up" $?

# ------------------------------------------- (c) second run: PR already open
echo "--- [c] idempotency: open update PR exists ---"
printf '[{"number":42,"headRefName":"%s","title":"chore(update): sync AutoAiStartup framework to x"}]\n' "$BRANCH" >"$PR_LIST_JSON"
: >"$GH_LOG"
OUT="$(run_cu "$INST" --pr)"; RC=$?
[ "$RC" = "0" ]; check "second-exit-0" $?
printf '%s' "$OUT" | grep -q "already open"; check "second-reports-existing-pr" $?
grep -q "pr create" "$GH_LOG"; [ $? -ne 0 ]; check "second-no-duplicate-pr" $?
NBR="$(git -C "$INST" ls-remote --heads origin 'agentops/update-*' | wc -l | tr -d ' ')"
[ "$NBR" = "1" ]; check "second-no-stacked-branch" $?
printf '[]\n' >"$PR_LIST_JSON"

# ------------------------------------------------------- (d) --dry-run -------
echo "--- [d] dry-run writes nothing ---"
INST="$TESTROOT/inst-d"; UPSTREAM="$TESTROOT/up-diff"  # reuse diff upstream (paths fine)
make_instance "$INST"
: >"$GH_LOG"
OUT="$(run_cu "$INST" --pr --dry-run)"; RC=$?
[ "$RC" = "0" ]; check "dry-exit-0" $?
printf '%s' "$OUT" | grep -q "DRY-RUN plan"; check "dry-prints-plan" $?
printf '%s' "$OUT" | grep -q "agentops/update-"; check "dry-plan-names-branch" $?
git -C "$INST" branch -a | grep -q "agentops/update-"; [ $? -ne 0 ]; check "dry-no-branch" $?
grep -q "pr create" "$GH_LOG"; [ $? -ne 0 ]; check "dry-no-pr-create" $?
grep -q "ceremony v1" "$INST/scripts/ceremony.sh"; check "dry-tree-untouched" $?

# ------------------------------------------- (e) direct modes regression ---
echo "--- [e] --check/--apply regression ---"
INST="$TESTROOT/inst-e"; UPSTREAM="$TESTROOT/up-diff"
make_instance "$INST"
OUT="$(run_cu "$INST" --check)"; RC=$?
[ "$RC" = "0" ]; check "check-exit-0" $?
printf '%s' "$OUT" | grep -q "DIFFERS"; check "check-reports-differs" $?
grep -q "ceremony v1" "$INST/scripts/ceremony.sh"; check "check-writes-nothing" $?
OUT="$(run_cu "$INST" --apply)"; RC=$?
[ "$RC" = "0" ]; check "apply-exit-0" $?
grep -q "ceremony v2" "$INST/scripts/ceremony.sh"; check "apply-updates-tree-directly" $?
grep -q '"TASK-X"' "$INST/.agile_system/board.json"; check "apply-state-board-untouched" $?
git -C "$INST" branch -a | grep -q "agentops/update-"; [ $? -ne 0 ]; check "apply-no-update-branch" $?

# ------------------------------------------- (f) resolve_repo .git strip ---
echo "--- [f] resolve_repo strips .git suffix / trailing slash (TASK-C7-33) ---"
printf 'v0.1.0\n' >"$RELEASE_TAG_FILE"  # canned tag == fixture VERSION -> up-to-date line, no REMOTE_TAG side effects
INST="$TESTROOT/inst-f"; UPSTREAM="$TESTROOT/up-same"
make_instance "$INST"
AUTOAI_REPO_SET=
for spec in \
  "ssh-git|git@github.com:fixture-owner/fixture-repo.git" \
  "ssh-plain|git@github.com:fixture-owner/fixture-repo" \
  "https-git|https://github.com/fixture-owner/fixture-repo.git" \
  "https-plain|https://github.com/fixture-owner/fixture-repo" \
  "https-git-slash|https://github.com/fixture-owner/fixture-repo.git/" \
  "https-slash|https://github.com/fixture-owner/fixture-repo/" ; do
  label="${spec%%|*}"; url="${spec#*|}"
  git -C "$INST" remote set-url origin "$url"
  : >"$GH_LOG"
  OUT="$(run_cu "$INST" --check)"; RC=$?
  [ "$RC" = "0" ]; check "resolve-$label-exit-0" $?
  grep -q "gh api repos/fixture-owner/fixture-repo/releases/latest" "$GH_LOG"; check "resolve-$label-gh-slug-clean" $?
  grep -q "fixture-repo.git" "$GH_LOG"; [ $? -ne 0 ]; check "resolve-$label-no-git-suffix" $?
  printf '%s' "$OUT" | grep -q "release: fixture-owner/fixture-repo @ v0.1.0 (up to date"; check "resolve-$label-release-line-clean" $?
done
# non-GitHub remote: unresolved -> graceful SKIPPED, no release call at all
git -C "$INST" remote set-url origin "https://gitlab.example.com/fixture-owner/fixture-repo.git"
: >"$GH_LOG"
OUT="$(run_cu "$INST" --check)"; RC=$?
[ "$RC" = "0" ]; check "resolve-nongithub-exit-0" $?
printf '%s' "$OUT" | grep -q "release: SKIPPED (no GitHub repo"; check "resolve-nongithub-skipped" $?
grep -q "releases/latest" "$GH_LOG"; [ $? -ne 0 ]; check "resolve-nongithub-no-release-call" $?
# AUTOAI_REPO override: .git + trailing slash stripped defensively (choice in resolve_repo)
AUTOAI_REPO_SET=1; AUTOAI_REPO_VALUE='fixture-owner/fixture-repo.git/'
: >"$GH_LOG"
OUT="$(run_cu "$INST" --check)"; RC=$?
[ "$RC" = "0" ]; check "resolve-env-repo-git-exit-0" $?
grep -q "gh api repos/fixture-owner/fixture-repo/releases/latest" "$GH_LOG"; check "resolve-env-repo-git-stripped" $?
printf '%s' "$OUT" | grep -q "release: fixture-owner/fixture-repo @ v0.1.0 (up to date"; check "resolve-env-repo-git-release-line" $?
AUTOAI_REPO_SET=1; AUTOAI_REPO_VALUE='fixture/repo'
rm -f "$RELEASE_TAG_FILE"

# ------------------------------------------------- (g) scripts/lib propagation (TASK-C7-40)
echo "--- [g] scripts/lib/event-ledger.js propagation (TASK-C7-40) ---"
INST="$TESTROOT/inst-g"; UPSTREAM="$TESTROOT/up-lib"
make_instance "$INST"
mkdir -p "$UPSTREAM/scripts/lib" "$UPSTREAM/agents" "$UPSTREAM/templates"
printf 'ceremony v1\n' > "$UPSTREAM/scripts/ceremony.sh"
printf 'event-ledger v2\n' > "$UPSTREAM/scripts/lib/event-ledger.js"
printf 'evil lib\n' > "$UPSTREAM/scripts/lib/evil.js"
printf 'ceo agent v1\n' > "$UPSTREAM/agents/ceo-agent.md"
printf 'template board v1\n' > "$UPSTREAM/templates/board.json"
printf '0.1.0\n' > "$UPSTREAM/VERSION"
: >"$GH_LOG"
OUT="$(run_cu "$INST" --check)"; RC=$?
[ "$RC" = "0" ]; check "lib-check-exit-0" $?
printf '%s' "$OUT" | grep -q "scripts/lib/event-ledger.js"; check "lib-check-reports-missing-lib-file" $?
[ ! -e "$INST/scripts/lib/event-ledger.js" ]; check "lib-check-writes-nothing" $?
OUT="$(run_cu "$INST" --apply)"; RC=$?
[ "$RC" = "0" ]; check "lib-apply-exit-0" $?
grep -q "event-ledger v2" "$INST/scripts/lib/event-ledger.js" 2>/dev/null; check "lib-event-ledger-installed-via-whitelist" $?
[ ! -e "$INST/scripts/lib/evil.js" ]; check "lib-nonwhitelist-file-absent" $?
grep -q '"TASK-X"' "$INST/.agile_system/board.json"; check "lib-apply-state-board-untouched" $?

echo "=== check-updates-pr-test DONE pass=$PASS fail=$FAIL ==="
[ "$FAIL" = "0" ]
