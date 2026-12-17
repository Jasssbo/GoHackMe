# GoHackMe Release & Store Compliance Checklist

## Pre-Release Checklist

- [ ] `bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh` exits 0 (it includes `privacy_audit.sh`, which enforces font locking, cleartext config and 7-file version parity).
- [ ] Version bumped with `scripts/bump_version.sh` and a matching `CHANGELOG.md` entry written.
- [ ] `LICENSE` is the verbatim GNU AGPL v3 text, and the three pubspecs say `license: AGPL-3.0-or-later`. Google Play and F-Droid are fine; the Apple App Store's DRM conflicts with the AGPL and CC BY-SA 3.0 (see `CHANGELOG.md` → Known issues).
- [ ] A new dependency or asset has an AGPLv3-compatible licence (MIT, BSD, Apache-2.0, OFL; not GPLv2-only, not "non-commercial"/"no-derivatives").
- [ ] Every bundled font is credited in three places: its licence file in `app/assets/fonts/`, `LicenseRegistry` (`app/lib/main.dart`), and the NAVI `credits` page + README → Credits. `XpSans` is CC BY-SA 3.0: ship it unmodified, or release a modified font under CC BY-SA too.
- [ ] `docs/privacy.html` accurately reflects current data handling (Zero-Data Protocol, self-reported country node, 2h RAM-only server reap).
- [ ] Android `app/android/app/build.gradle.kts`: `applicationId = "io.github.jasssbo.gohackme"`, `targetSdk = 35`, `minSdk` ≥ API 21 (`flutter.minSdkVersion`), R8 `isMinifyEnabled = true`, `isShrinkResources = true`.
- [ ] iOS `PRODUCT_BUNDLE_IDENTIFIER` matches `io.github.jasssbo.gohackme` and App Store icon is 1024×1024 PNG with no alpha channel.
- [ ] Android signing: `app/android/key.properties` exists locally ONLY (verify `git status` does not list it). Release builds now FAIL without it; CI/GitHub smoke builds may pass `-PallowDebugSigning=true` or `ORG_GRADLE_PROJECT_allowDebugSigning=true` (debug-signed, cannot upgrade in-place later).

## Release Build Commands

### Build All Releases (Android APK/AAB + Linux AppImage/.deb)
```bash
WIRED_SERVER_URL=https://YOUR-SERVER.onrender.com ./scripts/build_all.sh
# Outputs in build/: GoHackMe-v<ver>-android.apk, -android.aab, GoHackMe-v<version>-x86_64.AppImage, -amd64.deb, SHA256SUMS.txt
```

### Android (Play Store AAB & Universal APK)
```bash
cd app
flutter build appbundle --release --dart-define=WIRED_SERVER_URL=https://YOUR-SERVER.onrender.com
flutter build apk --release --dart-define=WIRED_SERVER_URL=https://YOUR-SERVER.onrender.com
```

### Linux Desktop & AppImage
```bash
cd app
flutter build linux --release --dart-define=WIRED_SERVER_URL=https://YOUR-SERVER.onrender.com
cd ..
./scripts/build_appimage.sh --skip-build
# Output: build/GoHackMe-v<version>-x86_64.AppImage
```

### Wired Server (Docker / Render.com)
```bash
# Run from repo root so both packages/go_engine/ and server/ are in context
docker build -t gohackme-server .
docker run --rm -p 8080:8080 gohackme-server
```

## Post-Build Smoke Tests
1. Hit `GET /health` → `200 {"status":"ok"}` and verify `X-Content-Type-Options: nosniff` & `Cache-Control: no-store`.
2. Launch release app binary: test Solo match (including `advanced` bot), Undo, Save & Resume, NAVI `perf save` / `lang` / `privacy`, and Wired host/join lobby flow.
