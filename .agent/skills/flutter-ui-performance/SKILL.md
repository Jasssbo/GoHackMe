---
name: flutter-ui-performance
description: >-
  Guides Flutter UI, rendering performance, thermal efficiency, audio/haptics,
  localization, accessibility, and Riverpod state patterns in app/. Use when
  creating or refactoring screens, BoardPainter, GlobeWidget, animations,
  PerformanceMode power-save behavior, responsive desktop/mobile layouts, or
  NAVI terminal features.
---

# Flutter UI, Aesthetics & Performance (`app/`)

Consult [ui-standards.md](./references/ui-standards.md) for palette tokens, `PerformanceMode` rules, and audio/haptics conventions.

## App-Specific Procedures

### 1. Visual, Responsive & Font Standards
- Use `CyberpunkColors` and `CyberpunkTheme.dark` rather than ad-hoc hex literals.
- Scale non-text dimensions with `UiScale` (`context.s(...)`, `context.sp(...)`) and use `LayoutBuilder` for desktop/tablet (`width >= 600`) side-by-side layouts.
- Keep `ShareTechMono` served from local `assets/fonts/ShareTechMono-Regular.ttf` with `GoogleFonts.config.allowRuntimeFetching = false` in `app/lib/main.dart`.

### 2. Thermal & Power-Save (`PerformanceMode`)
- Watch `performanceModeProvider` in animated widgets; stop/skip continuous `AnimationController` tickers in `PerformanceMode.powerSave` so the GPU idles at 0 FPS when idle.
- Wrap `BoardPainter` and `GlobeWidget` in `RepaintBoundary` with tight `shouldRepaint` checks.
- Watch `appLifecycleProvider` to pause active countdowns/tickers when backgrounded.

### 3. Audio, Haptics, Localization & Accessibility
- Trigger SFX through `AudioService` (`audioServiceProvider`, 4-slot polyphonic pool); pair board actions with `HapticFeedback`.
- Add user-facing HUD strings to `AppStrings` in `app/lib/core/localization/app_localizations.dart` for all 4 locales (`en`, `es`, `ja`, `zh`).
- Label interactive controls with `Semantics` and wrap decorative CRT/glitch overlays (`GlitchOverlay`) in `ExcludeSemantics`.

## Validation

```bash
cd app && flutter analyze --fatal-infos && flutter test
```
