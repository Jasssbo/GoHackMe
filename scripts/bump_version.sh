#!/usr/bin/env bash
# Bump the GoHackMe version everywhere in one step.
#
# Usage:
#   scripts/bump_version.sh --if-needed  # bump patch (+0.0.1) only if version == HEAD
#                                        # (used by scripts/git-hooks/pre-commit)
#   scripts/bump_version.sh              # always bump patch (+0.0.1)
#   scripts/bump_version.sh 0.7.0        # set explicit X.Y.Z version
#
# Updates: packages/go_engine/pubspec.yaml, server/pubspec.yaml,
# app/pubspec.yaml (plain X.Y.Z without +N), go_engine stanza in
# app/pubspec.lock & server/pubspec.lock, the in-game label in
# app/lib/features/auth/screens/auth_screen.dart, and the README title.
# Release artifact names (GoHackMe-v<version>-*) are derived from
# app/pubspec.yaml by scripts/build_*.sh, so they follow automatically.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

APP_PUBSPEC=app/pubspec.yaml
CUR_FULL="$(grep -E '^version:' "$APP_PUBSPEC" | awk '{print $2}')"
CUR="${CUR_FULL%%+*}"

HEAD_FULL="$(git show "HEAD:$APP_PUBSPEC" 2>/dev/null | grep -E '^version:' | awk '{print $2}' || true)"
HEAD_VER="${HEAD_FULL%%+*}"

ARG="${1:-}"
if [[ $# -gt 1 ]]; then
  echo "Usage: $0 [--if-needed | X.Y.Z]" >&2
  exit 2
fi

if [[ "$ARG" == "--if-needed" ]]; then
  if [[ -n "$HEAD_VER" && "$HEAD_VER" != "$CUR" ]]; then
    echo "Version already bumped since last commit ($HEAD_VER -> $CUR). Nothing to do."
    exit 0
  fi
  ARG=""
fi

if [[ -n "$ARG" ]]; then
  if [[ ! "$ARG" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "ERROR: Invalid version '$ARG'. Expected plain X.Y.Z without +N (or --if-needed)." >&2
    exit 2
  fi
  NEW="$ARG"
else
  IFS=. read -r MAJ MIN PAT <<<"$CUR"
  NEW="$MAJ.$MIN.$((PAT + 1))"
fi

sed -i -E "s/^version:.*/version: $NEW/" packages/go_engine/pubspec.yaml server/pubspec.yaml "$APP_PUBSPEC"
sed -i -E "s/v[0-9]+\.[0-9]+\.[0-9]+-β/v$NEW-β/" app/lib/features/auth/screens/auth_screen.dart
sed -i -E "1s/\`v[0-9]+\.[0-9]+\.[0-9]+\`/\`v$NEW\`/" README.md

python3 - "$NEW" <<'PY'
import pathlib
import re
import sys

new_ver = sys.argv[1]
pattern = re.compile(r'(^  go_engine:\n(?:    .*\n)*?    version: )"[^"]+"', re.MULTILINE)
for lock_rel in ("app/pubspec.lock", "server/pubspec.lock"):
    lock_path = pathlib.Path(lock_rel)
    if not lock_path.is_file():
        continue
    text = lock_path.read_text(encoding="utf-8")
    updated, count = pattern.subn(rf'\1"{new_ver}"', text, count=1)
    if count:
        lock_path.write_text(updated, encoding="utf-8")
PY

echo "Bumped $CUR -> $NEW"
