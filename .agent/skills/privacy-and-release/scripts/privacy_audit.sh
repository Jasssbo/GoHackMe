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

pass() { echo "[PASS] $1"; }
warn() { echo "[WARN] $1"; WARNINGS=$((WARNINGS + 1)); }
fail() { echo "[FAIL] $1"; FAILURES=$((FAILURES + 1)); }

echo "=== GoHackMe Privacy & Release Hygiene Audit ==="

# 1. Check git-tracked secret files
TRACKED_SECRETS="$(git ls-files | grep -E '(^|/)key\.properties$|\.(keystore|jks)$|(^|/)\.env(\.[^/]+)?$|(^|/)secrets\.dart$|google-services\.json|GoogleService-Info\.plist' || true)"
if [[ -n "${TRACKED_SECRETS}" ]]; then
  fail "Tracked secret files detected:"
  echo "${TRACKED_SECRETS}"
else
  pass "No secret or keystore files tracked in git."
fi

# 2. Check runtime code & pubspecs for forbidden third-party tracking / IP geolocation
FORBIDDEN_REGEX='ipapi\.co|ip-api\.com|firebase_analytics|firebase_crashlytics|firebase-analytics|firebase-crashlytics|google_mobile_ads|play-services-ads|appsflyer|facebook_app_events'
RUNTIME_HITS="$(grep -rnE --include='*.dart' --include='pubspec.yaml' --include='*.gradle*' "${FORBIDDEN_REGEX}" \
  app/lib app/android server/lib server/bin packages/go_engine/lib \
  app/pubspec.yaml server/pubspec.yaml packages/go_engine/pubspec.yaml 2>/dev/null || true)"
if [[ -n "${RUNTIME_HITS}" ]]; then
  fail "Forbidden telemetry or external IP-geolocation reference found in runtime code:"
  echo "${RUNTIME_HITS}"
else
  pass "Zero forbidden telemetry, ad SDK, or IP-geolocation references in runtime code."
fi

# 3. Check app_config.dart for hardcoded Render URLs in non-comment lines
if grep -E '^[[:space:]]*[^/]' app/lib/core/config/app_config.dart | grep -qiE 'onrender\.com'; then
  fail "Hardcoded onrender.com URL detected in app/lib/core/config/app_config.dart."
else
  pass "No hardcoded production server URL in app_config.dart."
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
if [[ -f "app/assets/fonts/ShareTechMono-Regular.ttf" ]]; then
  pass "ShareTechMono font is bundled locally in app/assets/fonts/."
else
  fail "Local ShareTechMono-Regular.ttf font missing — risk of CDN font downloads."
fi

if grep -qE 'GoogleFonts\.config\.allowRuntimeFetching[[:space:]]*=[[:space:]]*false' app/lib/main.dart; then
  pass "GoogleFonts runtime CDN fetching is disabled in app/lib/main.dart."
else
  fail "GoogleFonts.config.allowRuntimeFetching = false is missing from app/lib/main.dart."
fi

# 6. Check monorepo version parity (pubspecs + README header)
ENG_VER="$(grep -E '^version:' packages/go_engine/pubspec.yaml | awk '{print $2}')"
SRV_VER="$(grep -E '^version:' server/pubspec.yaml | awk '{print $2}')"
APP_VER_FULL="$(grep -E '^version:' app/pubspec.yaml | awk '{print $2}')"
APP_VER="${APP_VER_FULL%%+*}"
if [[ "${ENG_VER}" == "${SRV_VER}" && "${ENG_VER}" == "${APP_VER}" ]]; then
  pass "Monorepo pubspec versions aligned (${ENG_VER}, app build ${APP_VER_FULL})."
else
  warn "Version mismatch: go_engine=${ENG_VER}, server=${SRV_VER}, app=${APP_VER_FULL}."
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
