# `app/` — Package Rules

`app/` is the cross-platform Flutter client (Android, iOS, Linux, macOS, Windows, Web) for GoHackMe. Use the `flutter-ui-performance` skill for palette tokens, `PerformanceMode` rules, and UI decomposition guides.

## Architecture & State Management

- **State management**: Hand-written Riverpod `Notifier` / `NotifierProvider` (`flutter_riverpod`). Do NOT introduce `build_runner` codegen unless the project explicitly migrates to it.
- **Navigation**: `go_router` in `lib/core/router/app_router.dart` using `Routes.*` constants. Validate all route parameters cleanly (e.g., via `parseBotDifficulty`).
- **Multiplayer transport**: Abstract networking behind `IGameTransport` (`LanHostService`, `LanClientService`, `WiredServerService`).
  - Enforce monotonic `GameState.sequenceId` ordering in `WiredGameNotifier` to discard stale/out-of-order frames.
  - Seed turn countdowns from server `turnStartedAt` when available.
- **Persistence**: Local saves go through `SavedGameService` using atomic write-to-`.tmp` + flush + rename. Never sync saves to third-party clouds.

## UI, Performance & Privacy Invariants

1. **Theme & Fonts**: Use `CyberpunkColors` tokens and `CyberpunkTheme.dark` rather than ad-hoc hex literals. Keep `ShareTechMono` served from local `assets/fonts/` with `GoogleFonts.config.allowRuntimeFetching = false` in `main.dart`.
2. **Responsive scaling**: Use `UiScale` (`context.s()` / `context.sp()`) and `LayoutBuilder` so desktop/tablet viewports feel intentional alongside mobile.
3. **Thermal & Power-Save (`PerformanceMode`)**:
   - Watch `performanceModeProvider` in animated widgets; disable continuous tickers in `PerformanceMode.powerSave` so the GPU idles at 0 FPS when the board is static.
   - Wrap expensive `CustomPaint` trees (`BoardPainter`, `GlobeWidget`) in `RepaintBoundary` with tight `shouldRepaint` checks.
   - Respect `appLifecycleProvider` to pause active countdowns/tickers when backgrounded.
4. **Audio**: Route all SFX through `AudioService` (bounded 4-slot polyphonic pool, respects mute, isolates playback errors).
5. **Localization & Accessibility**: Add user-facing HUD strings to `AppStrings` across all 4 locales (`en`, `es`, `ja`, `zh`). Label interactive controls with `Semantics` and wrap purely decorative CRT/glitch overlays in `ExcludeSemantics`.
6. **Modularity**: Do not grow existing large screens/services (>400 LOC); extract cohesive widgets or pure helpers whenever modifying them.

## Required Verification

```bash
cd app && flutter analyze --fatal-infos && flutter test
```
