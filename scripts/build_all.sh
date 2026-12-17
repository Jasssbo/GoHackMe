#!/usr/bin/env bash
# ── build_all.sh ──────────────────────────────────────────────────────────────
# Builds all GoHackMe release artifacts (Android APK + AAB, Linux AppImage +
# .deb) with WIRED_SERVER_URL injected and writes SHA-256 checksums to build/.
#
# Usage:
#   WIRED_SERVER_URL=https://your-server.onrender.com ./scripts/build_all.sh
#   ./scripts/build_all.sh --dart-define=WIRED_SERVER_URL=https://your-server.onrender.com
#   ./scripts/build_all.sh --skip-linux --dart-define=WIRED_SERVER_URL=https://...
#
# Flags:
#   --skip-android           Skip Android APK & AAB builds
#   --skip-aab               Skip Play Store .aab build (only build .apk)
#   --allow-debug-signing    Allow Android APK build without key.properties
#   --skip-linux             Skip Linux AppImage & .deb builds
#   --skip-verify            Skip running privacy_audit.sh before building
#   --allow-empty-wired-url  Allow building without WIRED_SERVER_URL set
#   -h, --help               Show this help message and exit
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="$REPO_ROOT/build"

APP_VER_FULL="$(grep -E '^version:' "$REPO_ROOT/app/pubspec.yaml" | awk '{print $2}')"
VERSION="${APP_VER_FULL%%+*}"

SKIP_ANDROID=0
SKIP_AAB=0
ALLOW_DEBUG_SIGNING=0
SKIP_LINUX=0
SKIP_VERIFY=0
ALLOW_EMPTY_URL=0
HAS_WIRED_DEFINE=0
FLUTTER_BUILD_ARGS=()

usage() {
  cat << 'EOF'
Usage: ./scripts/build_all.sh [options] [--dart-define=KEY=VAL ...]

Options:
  --skip-android           Skip Android APK & AAB release builds
  --skip-aab               Skip Play Store .aab build (build .apk only)
  --allow-debug-signing    Build debug-signed Android APK if key.properties is absent
  --skip-linux             Skip Linux AppImage & .deb release builds
  --skip-verify            Skip pre-build privacy_audit.sh check
  --allow-empty-wired-url  Allow building without WIRED_SERVER_URL configured
  -h, --help               Print this help and exit

Environment:
  WIRED_SERVER_URL         https://... URL of your Wired server (required unless
                           passed via --dart-define=WIRED_SERVER_URL=... or
                           --allow-empty-wired-url)

Outputs (in build/):
  GoHackMe-v<version>-android.apk
  GoHackMe-v<version>-android.aab
  GoHackMe-v<version>-x86_64.AppImage
  GoHackMe-v<version>-amd64.deb
  SHA256SUMS.txt
EOF
}

for arg in "$@"; do
  case "$arg" in
    --skip-android)
      SKIP_ANDROID=1
      ;;
    --skip-aab)
      SKIP_AAB=1
      ;;
    --allow-debug-signing)
      ALLOW_DEBUG_SIGNING=1
      ;;
    --skip-linux)
      SKIP_LINUX=1
      ;;
    --skip-verify)
      SKIP_VERIFY=1
      ;;
    --allow-empty-wired-url)
      ALLOW_EMPTY_URL=1
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    --dart-define=WIRED_SERVER_URL=*)
      HAS_WIRED_DEFINE=1
      FLUTTER_BUILD_ARGS+=("$arg")
      ;;
    *)
      FLUTTER_BUILD_ARGS+=("$arg")
      ;;
  esac
done

if [[ "$HAS_WIRED_DEFINE" -eq 0 && -n "${WIRED_SERVER_URL:-}" ]]; then
  FLUTTER_BUILD_ARGS+=("--dart-define=WIRED_SERVER_URL=${WIRED_SERVER_URL}")
  HAS_WIRED_DEFINE=1
fi

if [[ "$HAS_WIRED_DEFINE" -eq 0 && "$ALLOW_EMPTY_URL" -eq 0 ]]; then
  echo "ERROR: WIRED_SERVER_URL is not set — refusing to cut an unconfigured release build." >&2
  echo "       Export WIRED_SERVER_URL=https://... or pass --dart-define=WIRED_SERVER_URL=https://..." >&2
  echo "       (Pass --allow-empty-wired-url only for offline/Solo-only builds.)" >&2
  exit 1
fi

if [[ "$SKIP_ANDROID" -eq 1 && "$SKIP_LINUX" -eq 1 ]]; then
  echo "ERROR: Both --skip-android and --skip-linux were specified; nothing to build." >&2
  exit 2
fi

if [[ "$SKIP_VERIFY" -eq 0 ]]; then
  echo "=== [1/4] Running Privacy & Release Hygiene Audit ==="
  bash "$REPO_ROOT/.agent/skills/privacy-and-release/scripts/privacy_audit.sh"
fi

mkdir -p "$OUT_DIR"
ARTIFACTS=()

# ── Android (APK + AAB) ───────────────────────────────────────────────────────
if [[ "$SKIP_ANDROID" -eq 0 ]]; then
  if [[ ! -f "$REPO_ROOT/app/android/key.properties" ]]; then
    if [[ "$ALLOW_DEBUG_SIGNING" -eq 1 ]]; then
      echo "WARN: app/android/key.properties not found — signing APK with debug keystore." >&2
      echo "      Note: users cannot upgrade debug-signed APKs in-place to a future release key." >&2
      export ORG_GRADLE_PROJECT_allowDebugSigning=true
    else
      echo "ERROR: app/android/key.properties not found." >&2
      echo "       Release signing is required for in-place upgrades (see release-checklist.md)." >&2
      echo "       Pass --allow-debug-signing (and optionally --skip-aab) for debug-signed GitHub APK builds," >&2
      echo "       or --skip-android for Linux packages only." >&2
      exit 1
    fi
  fi

  echo "=== [2/4] Building Android release artifacts (v${VERSION}) ==="
  (
    cd "$REPO_ROOT/app"
    flutter build apk --release "${FLUTTER_BUILD_ARGS[@]}"
    if [[ "$SKIP_AAB" -eq 0 ]]; then
      flutter build appbundle --release "${FLUTTER_BUILD_ARGS[@]}"
    fi
  )

  APK_OUT="$OUT_DIR/GoHackMe-v${VERSION}-android.apk"
  cp "$REPO_ROOT/app/build/app/outputs/flutter-apk/app-release.apk" "$APK_OUT"
  ARTIFACTS+=("$(basename "$APK_OUT")")

  if [[ "$SKIP_AAB" -eq 0 ]]; then
    AAB_OUT="$OUT_DIR/GoHackMe-v${VERSION}-android.aab"
    cp "$REPO_ROOT/app/build/app/outputs/bundle/release/app-release.aab" "$AAB_OUT"
    ARTIFACTS+=("$(basename "$AAB_OUT")")
  fi
else
  echo "=== [2/4] Skipping Android builds (--skip-android) ==="
fi

# ── Linux (AppImage + .deb) ───────────────────────────────────────────────────
if [[ "$SKIP_LINUX" -eq 0 ]]; then
  echo "=== [3/4] Building Linux release AppImage & .deb (v${VERSION}) ==="
  "$REPO_ROOT/scripts/build_appimage.sh" "${FLUTTER_BUILD_ARGS[@]}"
  "$REPO_ROOT/scripts/build_deb.sh" --skip-build
  ARTIFACTS+=("GoHackMe-v${VERSION}-x86_64.AppImage" "GoHackMe-v${VERSION}-amd64.deb")
else
  echo "=== [3/4] Skipping Linux builds (--skip-linux) ==="
fi

# ── Checksums ─────────────────────────────────────────────────────────────────
echo "=== [4/4] Generating SHA-256 checksums ==="
(
  cd "$OUT_DIR"
  sha256sum "${ARTIFACTS[@]}" > "$OUT_DIR/SHA256SUMS.txt"
)

echo ""
echo "Release build complete (v${VERSION}):"
for name in "${ARTIFACTS[@]}"; do
  echo "  $OUT_DIR/$name ($(du -sh "$OUT_DIR/$name" | cut -f1))"
done
echo "  $OUT_DIR/SHA256SUMS.txt"
