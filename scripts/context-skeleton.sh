#!/data/data/com.termux/files/usr/bin/bash
# context-skeleton.sh — AST skeletonizer CLI driver (TASK-P2-01).
#
# Derives a structural skeleton from a source file: keeps signatures
# (function/class/import/export/comment lines), strips implementation bodies,
# and reports token savings. Designed for the context loader
# (.agile_system/skills/context_loader.md) to inject cheap, structure-only
# views of large agent RAM / source files.
#
# Usage: context-skeleton.sh <file>
#   - Skeleton goes to stdout (safe to pipe into prompts).
#   - Savings line goes to stderr (human readable).
#   - Exit 0 on success; 2 when the file is missing; 3 when node is unavailable.
#
# Example:
#   bash scripts/context-skeleton.sh src/engine/dag-validator.js
set -u

FILE="${1:?usage: context-skeleton.sh <file_path>}"
[ -f "$FILE" ] || { echo "context-skeleton: no such file: $FILE" >&2; exit 2; }

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRUNER="$ROOT/src/utils/ast-pruner.js"
if [ ! -f "$PRUNER" ]; then
  echo "context-skeleton: pruner module not found: $PRUNER" >&2
  exit 3
fi
if ! command -v node >/dev/null 2>&1; then
  echo "context-skeleton: node not available" >&2
  exit 3
fi

node - "$ROOT" "$FILE" <<'NODE'
"use strict";
const fs = require("fs");
const path = require("path");
const root = process.argv[2];
const file = process.argv[3];
const { generateCodeSkeleton, estimateTokenSavings } =
  require(path.join(root, "src/utils/ast-pruner.js"));
const src = fs.readFileSync(file, "utf8");
const skeleton = generateCodeSkeleton(src);
const est = estimateTokenSavings(src, skeleton);
process.stdout.write(skeleton);
process.stderr.write(
  `[context-skeleton] ${file}: ${est.originalChars} chars -> ${est.skeletonChars} chars (${est.savingsPercent}% saved)\n`
);
NODE