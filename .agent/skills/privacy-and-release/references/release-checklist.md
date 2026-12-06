# GoHackMe Release & Store Compliance Checklist

## Pre-Release Checklist

- [ ] `bash .agent/skills/privacy-and-release/scripts/privacy_audit.sh` passes with 0 failures.
- [ ] `bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh` passes with 0 errors/infos.
- [ ] Versions aligned across `packages/go_engine/pubspec.yaml`, `server/pubspec.yaml`, `app/pubspec.yaml` (`+buildNumber` bumped), and `README.md`.
- [ ] `LICENSE` is MIT (compatible with both Google Play and Apple App Store).
- [ ] `docs/privacy.html` accurately reflects current data handling (Zero-Data Protocol, self-reported country node, 2h RAM-only server reap).
- [ ] Android `app/android/app/build.gradle.kts`: `applicationId = "io.github.jasssbo.gohackme"`, `targetSdk = 35`, `minSdk` ≥ API 21 (`flutter.minSdkVersion`), R8 `isMinifyEnabled = true`, `isShrinkResources = true`.
- [ ] `GoogleFonts.config.allowRuntimeFetching = false` is set in `app/lib/main.dart` so fonts never fall back to Google CDN.
- [ ] iOS `PRODUCT_BUNDLE_IDENTIFIER` matches `io.github.jasssbo.gohackme` and App Store icon is 1024×1024 PNG with no alpha channel.
- [ ] Android signing: `app/android/key.properties` exists locally ONLY (verify `git status` does not list it). Release builds now FAIL without it; CI/GitHub smoke builds may pass `-PallowDebugSigning=true` or `ORG_GRADLE_PROJECT_allowDebugSigning=true` (debug-signed, cannot upgrade in-place later).

## Release Build Commands

### Build All Releases (Android APK/AAB + Linux AppImage/.deb)
```bash
WIRED_SERVER_URL=https://YOUR-SERVER.onrender.com ./scripts/build_all.sh
# Outputs in build/: GoHackMe-v<ver>-android.apk, -android.aab, GoHackMe-x86_64.AppImage, -amd64.deb, SHA256SUMS.txt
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
# Output: build/GoHackMe-x86_64.AppImage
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
