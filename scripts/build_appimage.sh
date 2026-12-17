#!/usr/bin/env bash
# ── build_appimage.sh ─────────────────────────────────────────────────────────
# Packages the GoHackMe Flutter Linux build into a portable AppImage that runs
# on any x86_64 Linux distro (Ubuntu 20.04+, Fedora, Arch, Debian, etc.)
# without any installation or dependencies.
#
# Requirements: wget, appimagetool (already installed at /usr/local/bin)
# Usage:  ./scripts/build_appimage.sh [--skip-build]
#
# Output: build/GoHackMe-v<version>-x86_64.AppImage
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUNDLE_DIR="$REPO_ROOT/app/build/linux/x64/release/bundle"
APPDIR="$REPO_ROOT/build/AppDir"
OUT_DIR="$REPO_ROOT/build"
ICON_256_SRC="$REPO_ROOT/app/assets/images/app_icon_256.png"
ICON_512_SRC="$REPO_ROOT/app/web/icons/Icon-512.png"
APP_VER_FULL="$(grep -E "^version:" "$REPO_ROOT/app/pubspec.yaml" | awk "{print \$2}")"
VERSION="${APP_VER_FULL%%+*}"
FINAL="$OUT_DIR/GoHackMe-v${VERSION}-x86_64.AppImage"

# ── Parse args ────────────────────────────────────────────────────────────────
SKIP_BUILD=0
FLUTTER_BUILD_ARGS=()
HAS_WIRED_DEFINE=0
for arg in "$@"; do
  if [[ "$arg" == "--skip-build" ]]; then
    SKIP_BUILD=1
  else
    [[ "$arg" == --dart-define=WIRED_SERVER_URL=* ]] && HAS_WIRED_DEFINE=1
    FLUTTER_BUILD_ARGS+=("$arg")
  fi
done

if [[ "$HAS_WIRED_DEFINE" -eq 0 && -n "${WIRED_SERVER_URL:-}" ]]; then
  FLUTTER_BUILD_ARGS+=("--dart-define=WIRED_SERVER_URL=${WIRED_SERVER_URL}")
  HAS_WIRED_DEFINE=1
fi

# ── Step 1: Flutter build ─────────────────────────────────────────────────────
if [[ "$SKIP_BUILD" -eq 0 ]]; then
  if [[ "$HAS_WIRED_DEFINE" -eq 0 ]]; then
    echo "WARN: WIRED_SERVER_URL is not set — 'The Wired' online mode will be unconfigured."
    echo "      Pass WIRED_SERVER_URL=https://... or --dart-define=WIRED_SERVER_URL=https://..."
  fi
  echo "[1/4] Building Flutter Linux release..."
  cd "$REPO_ROOT/app"
  flutter build linux --release "${FLUTTER_BUILD_ARGS[@]}"
else
  echo "[1/4] Skipping Flutter build (--skip-build)"
fi

if [[ ! -f "$BUNDLE_DIR/gohackme" ]]; then
  echo "ERROR: Bundle not found at $BUNDLE_DIR — run without --skip-build first."
  exit 1
fi

# ── Step 2: Build AppDir ──────────────────────────────────────────────────────
echo "[2/4] Setting up AppDir..."
rm -rf "$APPDIR"
mkdir -p "$APPDIR/lib" \
         "$APPDIR/usr/share/icons/hicolor/256x256/apps" \
         "$APPDIR/usr/share/icons/hicolor/512x512/apps"

# Mirror the exact Flutter bundle layout (binary, data/, lib/ at the same level).
# Flutter's embedder resolves libapp.so as ./lib/libapp.so relative to the binary.
cp "$BUNDLE_DIR/gohackme"   "$APPDIR/gohackme"
cp -r "$BUNDLE_DIR/data"    "$APPDIR/data"
cp "$BUNDLE_DIR/lib/"*.so   "$APPDIR/lib/"     # libapp.so, libflutter_linux_gtk.so, plugin libs

# Icon + desktop
cp "$ICON_256_SRC"                           "$APPDIR/gohackme.png"
cp "$ICON_256_SRC"                           "$APPDIR/usr/share/icons/hicolor/256x256/apps/gohackme.png"
cp "$ICON_512_SRC"                           "$APPDIR/usr/share/icons/hicolor/512x512/apps/gohackme.png"
cp "$REPO_ROOT/app/linux/gohackme.desktop"   "$APPDIR/gohackme.desktop"

# ── Step 3: Bundle AppDir structure ──────────────────────────────────────────
echo "[3/4] AppDir structure ready (using Flutter bundle libraries)..."

# ── Step 4: Write AppRun ──────────────────────────────────────────────────────
# Flutter bundle contains libapp.so, libflutter_linux_gtk.so, and plugin libraries.
# System dependencies (GTK3, GLib, GStreamer, etc.) are safely loaded from the host OS.
cat > "$APPDIR/AppRun" << 'APPRUN_EOF'
#!/bin/bash
HERE="${APPDIR:-$(dirname "$(readlink -f "$0")")}"
export LD_LIBRARY_PATH="${HERE}/lib:${LD_LIBRARY_PATH:-}"
exec "${HERE}/gohackme" "$@"
APPRUN_EOF
chmod +x "$APPDIR/AppRun"

# ── Step 5: Package into AppImage ────────────────────────────────────────────
echo "[4/4] Creating AppImage..."
rm -f "$FINAL"

# Downloaded appimagetool is pinned by SHA-256 so a compromised or silently
# replaced upstream binary is never executed. Override both variables together
# when deliberately upgrading:
#   APPIMAGETOOL_URL=... APPIMAGETOOL_SHA256=... bash scripts/build_appimage.sh
APPIMAGETOOL_URL="${APPIMAGETOOL_URL:-https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage}"
APPIMAGETOOL_SHA256="${APPIMAGETOOL_SHA256:-a6d71e2b6cd66f8e8d16c37ad164658985e0cf5fcaa950c90a482890cb9d13e0}"

APPIMAGE_TOOL="appimagetool"
if ! command -v appimagetool &> /dev/null; then
  echo "appimagetool not found on PATH. Using pinned local copy..."
  LOCAL_TOOL="$OUT_DIR/appimagetool-x86_64.AppImage"
  if [[ ! -f "$LOCAL_TOOL" ]]; then
    mkdir -p "$OUT_DIR"
    wget -q --show-progress -O "$LOCAL_TOOL" "$APPIMAGETOOL_URL" || \
      curl -fLo "$LOCAL_TOOL" "$APPIMAGETOOL_URL"
  fi
  ACTUAL_SHA256="$(sha256sum "$LOCAL_TOOL" | cut -d' ' -f1)"
  if [[ "$ACTUAL_SHA256" != "$APPIMAGETOOL_SHA256" ]]; then
    echo "ERROR: appimagetool SHA-256 mismatch." >&2
    echo "  expected: $APPIMAGETOOL_SHA256" >&2
    echo "  actual  : $ACTUAL_SHA256" >&2
    echo "Upstream binary changed. Verify it, then set APPIMAGETOOL_SHA256 (and" >&2
    echo "optionally APPIMAGETOOL_URL to a numbered release). Removing download." >&2
    rm -f "$LOCAL_TOOL"
    exit 1
  fi
  chmod +x "$LOCAL_TOOL"
  APPIMAGE_TOOL="$LOCAL_TOOL"
fi

ARCH=x86_64 APPIMAGE_EXTRACT_AND_RUN=1 \
  "$APPIMAGE_TOOL" "$APPDIR" "$FINAL"

echo ""
echo "Done!"
echo "  Output : $FINAL"
echo "  Size   : $(du -sh "$FINAL" | cut -f1)"
echo ""
echo "  To run : chmod +x GoHackMe-v${VERSION}-x86_64.AppImage && ./GoHackMe-v${VERSION}-x86_64.AppImage"
echo "  Works on: Ubuntu 20.04+, Fedora 36+, Arch, Debian 11+, any x86_64 Linux"
