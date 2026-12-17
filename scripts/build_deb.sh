#!/usr/bin/env bash
# ── build_deb.sh ──────────────────────────────────────────────────────────────
# Packages the GoHackMe Flutter Linux release build into a double-click .deb
# installer for Ubuntu, Linux Mint, Debian, and Pop!_OS.
#
# Usage:
#   WIRED_SERVER_URL=https://... ./scripts/build_deb.sh
#   ./scripts/build_deb.sh --skip-build
#
# Output: build/GoHackMe-v<version>-amd64.deb
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUNDLE_DIR="$REPO_ROOT/app/build/linux/x64/release/bundle"
OUT_DIR="$REPO_ROOT/build"
STAGE_DIR="$OUT_DIR/deb_stage"
ICON_256_SRC="$REPO_ROOT/app/assets/images/app_icon_256.png"
ICON_512_SRC="$REPO_ROOT/app/web/icons/Icon-512.png"

APP_VER_FULL="$(grep -E '^version:' "$REPO_ROOT/app/pubspec.yaml" | awk '{print $2}')"
VERSION="${APP_VER_FULL%%+*}"
FINAL="$OUT_DIR/GoHackMe-v${VERSION}-amd64.deb"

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
  echo "[1/3] Building Flutter Linux release..."
  cd "$REPO_ROOT/app"
  flutter build linux --release "${FLUTTER_BUILD_ARGS[@]}"
else
  echo "[1/3] Skipping Flutter build (--skip-build)"
fi

if [[ ! -f "$BUNDLE_DIR/gohackme" ]]; then
  echo "ERROR: Bundle not found at $BUNDLE_DIR — run without --skip-build first."
  exit 1
fi

if ! command -v dpkg-deb >/dev/null 2>&1; then
  echo "ERROR: dpkg-deb not found. Install dpkg (preinstalled on Ubuntu/Debian/Mint)."
  exit 1
fi

# ── Step 2: Stage Debian package tree ─────────────────────────────────────────
echo "[2/3] Staging .deb package (v${VERSION})..."
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/DEBIAN" \
         "$STAGE_DIR/opt/gohackme/lib" \
         "$STAGE_DIR/usr/bin" \
         "$STAGE_DIR/usr/share/applications" \
         "$STAGE_DIR/usr/share/icons/hicolor/256x256/apps" \
         "$STAGE_DIR/usr/share/icons/hicolor/512x512/apps"

cp "$BUNDLE_DIR/gohackme"    "$STAGE_DIR/opt/gohackme/gohackme"
cp -r "$BUNDLE_DIR/data"     "$STAGE_DIR/opt/gohackme/data"
cp "$BUNDLE_DIR/lib/"*.so    "$STAGE_DIR/opt/gohackme/lib/"
chmod 0755 "$STAGE_DIR/opt/gohackme/gohackme"

ln -s /opt/gohackme/gohackme "$STAGE_DIR/usr/bin/gohackme"

cp "$REPO_ROOT/app/linux/gohackme.desktop" "$STAGE_DIR/usr/share/applications/gohackme.desktop"
cp "$ICON_256_SRC" "$STAGE_DIR/usr/share/icons/hicolor/256x256/apps/gohackme.png"
cp "$ICON_512_SRC" "$STAGE_DIR/usr/share/icons/hicolor/512x512/apps/gohackme.png"
chmod 0644 "$STAGE_DIR/usr/share/applications/gohackme.desktop" \
           "$STAGE_DIR/usr/share/icons/hicolor/256x256/apps/gohackme.png" \
           "$STAGE_DIR/usr/share/icons/hicolor/512x512/apps/gohackme.png"

INSTALLED_KB="$(du -sk "$STAGE_DIR/opt" "$STAGE_DIR/usr" | awk '{sum += $1} END {print sum}')"

cat > "$STAGE_DIR/DEBIAN/control" << CONTROL_EOF
Package: gohackme
Version: ${VERSION}
Section: games
Priority: optional
Architecture: amd64
Installed-Size: ${INSTALLED_KB}
Maintainer: Jasssbo <noreply@users.noreply.github.com>
Homepage: https://github.com/Jasssbo/GoHackMe
Depends: libgtk-3-0t64 | libgtk-3-0, libgstreamer1.0-0, libgstreamer-plugins-base1.0-0, gstreamer1.0-plugins-good
Recommends: gstreamer1.0-plugins-ugly | gstreamer1.0-libav
Description: Cyberpunk multiplayer Go variant with hacking mechanics
 GoHackMe is a cyberpunk/hacking-themed multiplayer Go variant supporting
 Solo (vs bot), LAN, and online ("The Wired") multiplayer modes.
CONTROL_EOF
chmod 0644 "$STAGE_DIR/DEBIAN/control"
chmod 0755 "$STAGE_DIR/DEBIAN"

# ── Step 3: Build .deb ────────────────────────────────────────────────────────
echo "[3/3] Creating .deb package..."
mkdir -p "$OUT_DIR"
rm -f "$FINAL"
dpkg-deb --root-owner-group --build "$STAGE_DIR" "$FINAL"
rm -rf "$STAGE_DIR"

echo ""
echo "Done!"
echo "  Output : $FINAL"
echo "  Size   : $(du -sh "$FINAL" | cut -f1)"
echo ""
echo "  Players: Double-click the .deb to install (Ubuntu / Mint / Debian / Pop!_OS)"
