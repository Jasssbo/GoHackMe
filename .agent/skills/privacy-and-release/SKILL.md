---
name: privacy-and-release
description: >-
  Audits GoHackMe's Zero-Data Privacy Protocol, store compliance (Google Play,
  Apple App Store, EU GDPR), secret hygiene, version synchronization, and guides
  reproducible release builds for Android (AAB/APK), Linux AppImage, and the
  Docker server image. Use before cutting a release, submitting to stores, or
  modifying permissions, privacy docs, or build configs.
---

# Privacy Protocol Audit & Release Engineering

GoHackMe adheres strictly to a **Zero-Data Privacy Protocol** (MIT License, zero telemetry, zero third-party geolocation APIs, local-only saves, RAM-only server sessions).

Consult [release-checklist.md](./references/release-checklist.md) for platform signing, store requirements, and release build commands.

## Workflow

### 1. Run the Automated Privacy & Secret Hygiene Audit
Execute the bundled audit script from the repository root:

```bash
bash .agent/skills/privacy-and-release/scripts/privacy_audit.sh
```

The script verifies:
1. No tracked secrets (`key.properties`, `*.keystore`, `*.jks`, `.env`, `secrets.dart`, `google-services.json`).
2. Zero forbidden third-party telemetry, ad SDKs, or external IP-geolocation domains (`ipapi.co`, `ip-api.com`, Firebase analytics/crashlytics, AdMob) in runtime source & `pubspec.yaml`.
3. Zero hardcoded production `WIRED_SERVER_URL` values in `app/lib/`.
4. Android `network_security_config.xml` enforces `cleartextTrafficPermitted="false"` at base config.
5. Local `ShareTechMono-Regular.ttf` is bundled and `GoogleFonts.config.allowRuntimeFetching = false` is set in `app/lib/main.dart`.
6. Version parity across `packages/go_engine/pubspec.yaml`, `server/pubspec.yaml`, and `app/pubspec.yaml`.

### 2. Verify Privacy & Legal Documentation Parity
Whenever changing data handling, permissions, or storage:
- Update `docs/privacy.html` (hosted via GitHub Pages at `https://jasssbo.github.io/GoHackMe/privacy.html`).
- Confirm `app/lib/core/privacy/privacy_dialog.dart` and NAVI `privacy` / `tos` commands stay accurate and point to the live URL.
- Confirm server logs emit zero plaintext client IPs (transient ephemeral per-boot HMAC hashing in RAM only) and `docs/privacy.html` accurately documents on-device storage (no accounts; individual saves deletable in-app; preferences cleared via device App Storage settings or uninstall).

### 3. Synchronize Versions Before Tagging
Keep semantic versions aligned across:
- `packages/go_engine/pubspec.yaml` (`version: X.Y.Z`)
- `server/pubspec.yaml` (`version: X.Y.Z`)
- `app/pubspec.yaml` (`version: X.Y.Z+N` — increment Android/iOS build number `N`)
- `README.md` header (`# GoHackMe \`vX.Y.Z\``)

### 4. Produce Release Artifacts
Follow [release-checklist.md](./references/release-checklist.md) to build:
- Android AAB / APK with `--dart-define=WIRED_SERVER_URL=https://...` and local `app/android/key.properties` (never committed).
- Linux desktop bundle + AppImage via `./scripts/build_appimage.sh --skip-build` (note: system libraries are intentionally not bundled to prevent C++ exception crashes).
- Docker AOT server image from repo root: `docker build -t gohackme-server .`.

## Validation

A release candidate is ready only when:
1. `privacy_audit.sh` exits `0` with zero failures.
2. `.agent/skills/monorepo-quality-gate/scripts/verify_all.sh` exits `0`.
3. `git status` shows no untracked secret files or stray build artifacts.
