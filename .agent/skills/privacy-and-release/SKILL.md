---
name: privacy-and-release
description: >-
  Audits GoHackMe's Zero-Data Privacy Protocol, secret hygiene, store
  compliance (Google Play, Apple App Store, EU GDPR) and version
  synchronization, and guides release builds for Android (AAB/APK), Linux
  (AppImage/.deb) and the Docker server image. Use before cutting a release or
  bumping the version, submitting to stores, or changing permissions, network
  config, fonts, privacy docs, the privacy hook patterns, or build configs.
---

# Privacy Protocol Audit & Release Engineering

The privacy and secret invariants live in the root [`AGENTS.md`](../../../AGENTS.md) (§3 Zero-Data, §4 Secrets, §7 Versions). This skill holds the procedures. Build commands and the store checklist are in [release-checklist.md](./references/release-checklist.md).

## 1. Run the privacy & secret audit

```bash
bash .agent/skills/privacy-and-release/scripts/privacy_audit.sh
```

It checks, in order:
1. No tracked secrets (`key.properties`, `*.keystore`, `*.jks`, `.env*`, `secrets.dart`, Firebase configs).
2. No forbidden telemetry, ad SDK or IP-geolocation reference in runtime code, pubspecs or Gradle files.
3. No hardcoded `*.onrender.com` URL in non-comment `app/lib/` code.
4. Android `network_security_config.xml` sets `base-config cleartextTrafficPermitted="false"`.
5. Fonts: `ShareTechMono` + `OFL.txt`, `XpSans` and `XpTitle` with their license/readme are bundled, no deprecated font files remain, and `GoogleFonts.config.allowRuntimeFetching = false` is set in `app/lib/main.dart`.
6. Version parity across all 7 version files (see §3), with no `+N` suffix.
7. Android `minSdk` is not pinned below API 21.

Check 2 and the `privacy_secret_guard.py` hook read the same pattern list, [`.agent/hooks/privacy_patterns.json`](../../hooks/privacy_patterns.json). To forbid a new SDK or domain, add it there once.

## 2. Keep the privacy documentation true

When data handling, permissions, storage or networking change:
- Update `docs/privacy.html` (served at `https://jasssbo.github.io/GoHackMe/privacy.html`).
- Check that `app/lib/core/privacy/privacy_dialog.dart` and the NAVI `privacy` / `tos` commands still match it and link to the live URL.
- Check that server logs still never contain plaintext IPs (per-boot HMAC in RAM only), and that the policy describes on-device storage accurately: no accounts, saves deletable in-app, preferences cleared via app storage settings or uninstall.

## 3. Synchronize versions

```bash
bash scripts/bump_version.sh          # patch +0.0.1
bash scripts/bump_version.sh 0.7.0    # explicit X.Y.Z
```

The script updates all 7 version files together, using plain `X.Y.Z`:

| File | Field |
|---|---|
| `packages/go_engine/pubspec.yaml`, `server/pubspec.yaml`, `app/pubspec.yaml` | `version:` |
| `app/pubspec.lock`, `server/pubspec.lock` | the `go_engine` stanza's `version:` |
| `app/lib/features/auth/screens/auth_screen.dart` | in-game label `vX.Y.Z-β` |
| `README.md` | line 1, `` # GoHackMe `vX.Y.Z` `` |

Android `versionCode` is derived from the version in `build.gradle.kts`, and artifact filenames come from `app/pubspec.yaml`. The optional pre-commit hook (`git config core.hooksPath scripts/git-hooks`) bumps the patch version when a commit would otherwise reuse HEAD's version. Add a `CHANGELOG.md` entry for every minor or major release.

## 4. Build release artifacts

Follow [release-checklist.md](./references/release-checklist.md#release-build-commands).

## Release readiness

A release candidate is ready only when:
1. `bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh` exits `0`. That includes this audit.
2. Every item in the [pre-release checklist](./references/release-checklist.md#pre-release-checklist) is ticked.
3. `git status` shows no secret files and no staged `build/` artifacts.
