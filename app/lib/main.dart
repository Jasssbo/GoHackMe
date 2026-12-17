import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/router/app_router.dart';
import 'core/theme/cyberpunk_theme.dart';
import 'core/theme/ui_scale.dart';
import 'services/audio_service.dart';

void main() {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    // Enforce Zero-Data Privacy Protocol: never fetch fonts from Google CDN at runtime.
    GoogleFonts.config.allowRuntimeFetching = false;
    _registerBundledFontLicenses();

    // ── Global Error Handlers ────────────────────────────────────────────────
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      debugPrint(
          '[GLOBAL_FLUTTER_ERROR] ${details.exceptionAsString()}\n${details.stack}');
    };

    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('[GLOBAL_PLATFORM_ERROR] $error\n$stack');
      return true; // Error handled gracefully
    };

    // ── 1-1: Fire startup sound before any UI frame renders ──────────────────
    AudioService.playStartupSound();
    runApp(const ProviderScope(child: GoHackMeApp()));
  }, (error, stack) {
    debugPrint('[GLOBAL_ZONED_ERROR] $error\n$stack');
  });
}

void _registerBundledFontLicenses() {
  const entries = [
    ('ShareTechMono', 'assets/fonts/OFL.txt'),
    (
      'Windows XP Title Window (XpTitle)',
      'assets/fonts/windows-xp-title-window/license.txt',
    ),
    (
      'WindowsXPlike A (XpSans)',
      'assets/fonts/windowsxplike-a/license.txt',
    ),
  ];
  for (final (package, assetPath) in entries) {
    LicenseRegistry.addLicense(() async* {
      try {
        final text = await rootBundle.loadString(assetPath);
        yield LicenseEntryWithLineBreaks([package], text);
      } catch (_) {
        // Minimal test harnesses without root asset bundle skip gracefully.
      }
    });
  }
}

class GoHackMeApp extends StatelessWidget {
  const GoHackMeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'GoHackMe',
      debugShowCheckedModeBanner: false,
      theme: CyberpunkTheme.dark,
      routerConfig: appRouter,
      // ── Responsive scaling ────────────────────────────────────────────────
      // Scales all Text widgets automatically via textScaler, and injects
      // UiScale so individual widgets can scale non-text dimensions with
      // context.s() / context.sp().
      builder: (context, child) {
        final scale = UiScale.fromContext(context);
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
          ),
          child: UiScale(scale: scale, child: child!),
        );
      },
    );
  }
}
