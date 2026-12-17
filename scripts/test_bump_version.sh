#!/usr/bin/env bash
# End-to-end test suite for scripts/bump_version.sh and scripts/git-hooks/pre-commit,
# run inside an isolated temporary git repo (never touches this checkout).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [[ "$expected" != "$actual" ]]; then
    fail "$msg (expected '$expected', got '$actual')"
  fi
}

setup_repo() {
  local root="$TMP_DIR/repo"
  rm -rf "$root"
  mkdir -p "$root/packages/go_engine" "$root/server" "$root/app/lib/features/auth/screens" \
           "$root/scripts/git-hooks" "$root/build"

  cp "$REPO_ROOT/scripts/bump_version.sh" "$root/scripts/bump_version.sh"
  cp "$REPO_ROOT/scripts/git-hooks/pre-commit" "$root/scripts/git-hooks/pre-commit"
  chmod +x "$root/scripts/bump_version.sh" "$root/scripts/git-hooks/pre-commit"

  cat > "$root/packages/go_engine/pubspec.yaml" <<'EOF'
name: go_engine
version: 0.6.0
EOF
  cat > "$root/server/pubspec.yaml" <<'EOF'
name: server
version: 0.6.0
EOF
  cat > "$root/app/pubspec.yaml" <<'EOF'
name: gohackme
version: 0.6.0
EOF
  cat > "$root/app/pubspec.lock" <<'EOF'
packages:
  go_engine:
    dependency: "direct main"
    description:
      path: "../packages/go_engine"
      relative: true
    source: path
    version: "0.6.0"
  record_use:
    dependency: transitive
    source: hosted
    version: "0.6.0"
EOF
  cat > "$root/server/pubspec.lock" <<'EOF'
packages:
  go_engine:
    dependency: "direct main"
    description:
      path: "../packages/go_engine"
      relative: true
    source: path
    version: "0.6.0"
EOF
  cat > "$root/app/lib/features/auth/screens/auth_screen.dart" <<'EOF'
const label = 'v0.6.0-β';
EOF
  cat > "$root/README.md" <<'EOF'
# GoHackMe `v0.6.0`
Some docs.
EOF
  cat > "$root/app/lib/main.dart" <<'EOF'
void main() {}
EOF
  cat > "$root/.gitignore" <<'EOF'
build/
EOF

  git -C "$root" init -q
  git -C "$root" config user.name "Test"
  git -C "$root" config user.email "test@example.com"
  git -C "$root" config core.hooksPath scripts/git-hooks
  git -C "$root" add -A
  git -C "$root" commit -q -m "release v0.6.0"
  echo "$root"
}

get_app_ver() {
  grep -E '^version:' "$1/app/pubspec.yaml" | awk '{print $2}'
}

get_lock_ver() {
  local file="$1"
  local pkg="$2"
  awk -v pkg="$pkg" '
    $0 ~ ("^  " pkg ":") { flag=1; next }
    flag && /^  [a-zA-Z0-9_]+:/ { flag=0 }
    flag && /^    version:/ { gsub(/"/, "", $2); print $2; exit }
  ' "$file"
}

ROOT="$(setup_repo)"

# 1. --if-needed on a tree still at HEAD's version bumps 0.6.0 -> 0.6.1 across all 7 files (no +N)
OUT="$(bash "$ROOT/scripts/bump_version.sh" --if-needed)"
[[ "$OUT" == *"Bumped 0.6.0 -> 0.6.1"* ]] || fail "Expected bump to 0.6.1, got: $OUT"
assert_eq "0.6.1" "$(get_app_ver "$ROOT")" "app/pubspec.yaml version"
assert_eq "0.6.1" "$(grep -E '^version:' "$ROOT/packages/go_engine/pubspec.yaml" | awk '{print $2}')" "go_engine pubspec"
assert_eq "0.6.1" "$(grep -E '^version:' "$ROOT/server/pubspec.yaml" | awk '{print $2}')" "server pubspec"
assert_eq "0.6.1" "$(get_lock_ver "$ROOT/app/pubspec.lock" "go_engine")" "app lock go_engine"
assert_eq "0.6.0" "$(get_lock_ver "$ROOT/app/pubspec.lock" "record_use")" "app lock record_use untouched"
assert_eq "0.6.1" "$(get_lock_ver "$ROOT/server/pubspec.lock" "go_engine")" "server lock go_engine"
grep -q "v0.6.1-β" "$ROOT/app/lib/features/auth/screens/auth_screen.dart" || fail "auth_screen.dart not updated to 0.6.1"
head -n 1 "$ROOT/README.md" | grep -q '`v0.6.1`' || fail "README.md not updated to 0.6.1"

# 2. A second --if-needed does not double-bump
OUT_IF="$(bash "$ROOT/scripts/bump_version.sh" --if-needed)"
[[ "$OUT_IF" == *"already bumped"* ]] || fail "Expected already bumped message, got: $OUT_IF"
assert_eq "0.6.1" "$(get_app_ver "$ROOT")" "Version must stay 0.6.1"

# 3. Unknown flags are rejected
if bash "$ROOT/scripts/bump_version.sh" --auto-on-dirty 2>/dev/null; then
  fail "bump_version.sh must reject unknown flags"
fi
assert_eq "0.6.1" "$(get_app_ver "$ROOT")" "Rejected flag must not change the version"

# 4. Explicit override before commit sets 0.7.0 (rejecting +N)
if bash "$ROOT/scripts/bump_version.sh" "0.7.0+9" 2>/dev/null; then
  fail "bump_version.sh must reject +N suffixes"
fi
OUT_EXPLICIT="$(bash "$ROOT/scripts/bump_version.sh" 0.7.0)"
[[ "$OUT_EXPLICIT" == *"Bumped 0.6.1 -> 0.7.0"* ]] || fail "Expected 0.7.0, got: $OUT_EXPLICIT"
assert_eq "0.7.0" "$(get_app_ver "$ROOT")" "Explicit override before commit"

# Commit 0.7.0
git -C "$ROOT" add -A
git -C "$ROOT" commit -q -m "release v0.7.0"
assert_eq "0.7.0" "$(get_app_ver "$ROOT")" "Committed 0.7.0"

# 5. Git pre-commit hook auto-bumps when committing code change on top of 0.7.0
echo "// post-0.7.0 change" >> "$ROOT/app/lib/main.dart"
git -C "$ROOT" add app/lib/main.dart
git -C "$ROOT" commit -q -m "post 0.7.0 change"
assert_eq "0.7.1" "$(get_app_ver "$ROOT")" "pre-commit should bump 0.7.0 -> 0.7.1"
assert_eq "0.7.1" "$(git -C "$ROOT" show HEAD:app/pubspec.yaml | grep -E '^version:' | awk '{print $2}')" "HEAD should contain 0.7.1"
assert_eq "0.7.1" "$(git -C "$ROOT" show HEAD:app/pubspec.lock | awk '/^  go_engine:/{f=1;next} f && /^    version:/{gsub(/"/,"",$2);print $2;exit}')" "HEAD lockfile should contain 0.7.1"

# 6. Legacy 0.5.3+4 migration drops +N cleanly
sed -i -E 's/^version:.*/version: 0.5.3+4/' "$ROOT/app/pubspec.yaml"
sed -i -E 's/^version:.*/version: 0.5.3/' "$ROOT/packages/go_engine/pubspec.yaml" "$ROOT/server/pubspec.yaml"
OUT_MIGRATE="$(bash "$ROOT/scripts/bump_version.sh")"
[[ "$OUT_MIGRATE" == *"Bumped 0.5.3 -> 0.5.4"* ]] || fail "Expected 0.5.3 -> 0.5.4, got: $OUT_MIGRATE"
assert_eq "0.5.4" "$(get_app_ver "$ROOT")" "Legacy +N must be stripped on bump"

echo "PASS: All version bump and git pre-commit tests passed."
