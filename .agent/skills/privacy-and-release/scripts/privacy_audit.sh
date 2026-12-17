#!/usr/bin/env bash
# Audits GoHackMe for Zero-Data Privacy Protocol compliance, secret hygiene,
# Android transport security, local font locking, and monorepo version parity.
#
# Usage:
#   bash .agent/skills/privacy-and-release/scripts/privacy_audit.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../../../.." && pwd)"
cd "${REPO_ROOT}"

FAILURES=0
WARNINGS=0

# Shared with .agent/hooks/privacy_secret_guard.py so the agent guard and CI
# can never disagree about what is forbidden.
PATTERNS_FILE=".agent/hooks/privacy_patterns.json"
pattern() {
  python3 -c '
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
val = data[sys.argv[2]]
if sys.argv[2] == "forbidden_runtime_tokens":
    val = [t["pattern"] for t in val]
print("|".join(val) if isinstance(val, list) else val)
' "${PATTERNS_FILE}" "$1"
}

pass() { echo "[PASS] $1"; }
warn() { echo "[WARN] $1"; WARNINGS=$((WARNINGS + 1)); }
fail() { echo "[FAIL] $1"; FAILURES=$((FAILURES + 1)); }

echo "=== GoHackMe Privacy & Release Hygiene Audit ==="

# 1. Check git-tracked secret files
TRACKED_SECRETS="$(git ls-files | grep -iE "$(pattern secret_paths)" || true)"
if [[ -n "${TRACKED_SECRETS}" ]]; then
  fail "Tracked secret files detected:"
  echo "${TRACKED_SECRETS}"
else
  pass "No secret or keystore files tracked in git."
fi

# 2. Check runtime code & pubspecs for forbidden third-party tracking / IP geolocation
FORBIDDEN_REGEX="$(pattern forbidden_runtime_tokens)"
RUNTIME_HITS="$(grep -rniE --include='*.dart' --include='pubspec.yaml' --include='*.gradle*' "${FORBIDDEN_REGEX}" \
  app/lib app/android server/lib server/bin packages/go_engine/lib \
  app/pubspec.yaml server/pubspec.yaml packages/go_engine/pubspec.yaml 2>/dev/null || true)"
if [[ -n "${RUNTIME_HITS}" ]]; then
  fail "Forbidden telemetry or external IP-geolocation reference found in runtime code:"
  echo "${RUNTIME_HITS}"
else
  pass "Zero forbidden telemetry, ad SDK, or IP-geolocation references in runtime code."
fi

# 3. Check all of app/lib/ for hardcoded Render URLs in non-comment code
RENDER_HITS="$(python3 - "$(pattern hardcoded_server_url)" <<'PY'
import pathlib, re, sys
block_re = re.compile(r"/\*.*?\*/", re.DOTALL)
url_re = re.compile(sys.argv[1], re.IGNORECASE)
hits = []
for p in sorted(pathlib.Path("app/lib").rglob("*.dart")):
    text = block_re.sub("", p.read_text(encoding="utf-8", errors="ignore"))
    for idx, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("//"):
            continue
        if url_re.search(line):
            hits.append(f"{p.as_posix()}:{idx}: {line.strip()}")
print("\n".join(hits))
PY
)"
if [[ -n "${RENDER_HITS}" ]]; then
  fail "Hardcoded onrender.com URL detected in app/lib/:"
  echo "${RENDER_HITS}"
else
  pass "No hardcoded production server URL in app/lib/."
fi

# 4. Verify Android network_security_config.xml blocks global cleartext
NSC_FILE="app/android/app/src/main/res/xml/network_security_config.xml"
if [[ -f "${NSC_FILE}" ]]; then
  if grep -q 'base-config cleartextTrafficPermitted="false"' "${NSC_FILE}"; then
    pass "Android network_security_config.xml enforces cleartextTrafficPermitted=\"false\"."
  else
    fail "Android network_security_config.xml does not enforce base-config cleartextTrafficPermitted=\"false\"."
  fi
else
  warn "Android network_security_config.xml not found at ${NSC_FILE}."
fi

# 5. Verify local font bundling and runtime CDN fetch lock
if [[ -f "app/assets/fonts/ShareTechMono-Regular.ttf" && -f "app/assets/fonts/OFL.txt" ]]; then
  pass "ShareTechMono font + OFL.txt license are bundled locally in app/assets/fonts/."
else
  fail "Local ShareTechMono-Regular.ttf or its OFL.txt license is missing — risk of CDN font downloads / unlicensed font."
fi

if [[ -f "app/assets/fonts/windowsxplike-a/windowsxplike-a.otf" && -f "app/assets/fonts/windowsxplike-a/license.txt" && -f "app/assets/fonts/windowsxplike-a/readme.txt" ]]; then
  pass "XpSans (windowsxplike-a.otf + license/readme) is bundled locally."
else
  fail "Local XpSans (windowsxplike-a) font or companion license/readme missing."
fi

if [[ -f "app/assets/fonts/windows-xp-title-window/windows-xp-title-window.otf" && -f "app/assets/fonts/windows-xp-title-window/license.txt" && -f "app/assets/fonts/windows-xp-title-window/readme.txt" ]]; then
  pass "XpTitle (windows-xp-title-window.otf + license/readme) is bundled locally."
else
  fail "Local XpTitle (windows-xp-title-window) font or companion license/readme missing."
fi

DEPRECATED_FONTS="$(find app/assets/fonts -maxdepth 3 \( -iname '*LiberationSans*' -o -iname '*Pixeloid*' \) 2>/dev/null || true)"
if [[ -n "${DEPRECATED_FONTS}" ]]; then
  fail "Deprecated font files found in app/assets/fonts/:"
  echo "${DEPRECATED_FONTS}"
else
  pass "Zero deprecated font files remain in app/assets/fonts/."
fi

if grep -qE 'GoogleFonts\.config\.allowRuntimeFetching[[:space:]]*=[[:space:]]*false' app/lib/main.dart; then
  pass "GoogleFonts runtime CDN fetching is disabled in app/lib/main.dart."
else
  fail "GoogleFonts.config.allowRuntimeFetching = false is missing from app/lib/main.dart."
fi

# 6. Check monorepo version parity (pubspecs, lockfiles, UI label, README header)
ENG_VER="$(grep -E '^version:' packages/go_engine/pubspec.yaml | awk '{print $2}')"
SRV_VER="$(grep -E '^version:' server/pubspec.yaml | awk '{print $2}')"
APP_VER_FULL="$(grep -E '^version:' app/pubspec.yaml | awk '{print $2}')"
APP_VER="${APP_VER_FULL%%+*}"
if [[ "${APP_VER_FULL}" == *+* ]]; then
  fail "app/pubspec.yaml version (${APP_VER_FULL}) must be plain X.Y.Z without a +N suffix."
fi
if [[ "${ENG_VER}" == "${SRV_VER}" && "${ENG_VER}" == "${APP_VER}" ]]; then
  pass "Monorepo pubspec versions aligned (${ENG_VER})."
else
  fail "Version mismatch: go_engine=${ENG_VER}, server=${SRV_VER}, app=${APP_VER_FULL}."
fi

# 6b. In-game version label must match the pubspec version
if grep -q "v${APP_VER}-β" app/lib/features/auth/screens/auth_screen.dart; then
  pass "In-game version label matches v${APP_VER}."
else
  fail "auth_screen.dart version label does not match v${APP_VER} (run scripts/bump_version.sh)."
fi

# 6c. README.md line 1 must match the pubspec version
if head -n 1 README.md | grep -q "\`v${APP_VER}\`"; then
  pass "README.md title matches v${APP_VER}."
else
  fail "README.md line 1 does not match v${APP_VER} (run scripts/bump_version.sh)."
fi

# 6d. Lockfiles must record go_engine at the matching version
LOCK_OK=true
for LOCK_FILE in app/pubspec.lock server/pubspec.lock; do
  if [[ -f "${LOCK_FILE}" ]]; then
    LOCK_VER="$(awk '/^  go_engine:/{flag=1;next} flag && /^  [a-zA-Z0-9_]+:/{flag=0} flag && /^    version:/{gsub(/"/,"",$2); print $2; exit}' "${LOCK_FILE}")"
    if [[ "${LOCK_VER}" != "${APP_VER}" ]]; then
      fail "${LOCK_FILE} go_engine version (${LOCK_VER:-missing}) != ${APP_VER} (run scripts/bump_version.sh)."
      LOCK_OK=false
    fi
  fi
done
if [[ "${LOCK_OK}" == "true" ]]; then
  pass "Lockfile go_engine versions match ${APP_VER}."
fi

# 7. Verify Android minSdk is not pinned below API 21
GRADLE_FILE="app/android/app/build.gradle.kts"
if [[ -f "${GRADLE_FILE}" ]]; then
  EXPLICIT_MIN_SDK="$(grep -Eo 'minSdk[[:space:]]*=[[:space:]]*[0-9]+' "${GRADLE_FILE}" | grep -Eo '[0-9]+' || true)"
  if [[ -n "${EXPLICIT_MIN_SDK}" && "${EXPLICIT_MIN_SDK}" -lt 21 ]]; then
    fail "Android minSdk (${EXPLICIT_MIN_SDK}) is below API 21."
  else
    pass "Android minSdk configuration is valid (API 21+ / flutter.minSdkVersion)."
  fi
fi

echo "=== Summary: ${FAILURES} failure(s), ${WARNINGS} warning(s) ==="
if [[ "${FAILURES}" -gt 0 ]]; then
  exit 1
fi
