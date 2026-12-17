---
name: flutter-ui-performance
description: >-
  Procedures for Flutter UI work in app/: screens, BoardPainter, GlobeWidget,
  the XP Luna theme and XP widgets, graphics presets (DisplayPresetDialog,
  retro/austerity), fragment shaders and the Menger fractal backdrop, the noir
  city environment, the DEMO_PROTOCOL tutorial, NAVI terminal commands,
  animations, PerformanceMode power-save, audio/haptics and win/loss stingers,
  i18n (AppStrings), accessibility, and splitting large widgets into part files.
  Use when creating or refactoring any of these.
---

# Flutter UI, Aesthetics & Performance (`app/`)

The non-negotiable rules (theme tokens, `UiScale`, `PerformanceMode`, `AudioService`, 4-locale `AppStrings`, `Semantics`, 400-LOC modularity) live in [`app/AGENTS.md`](../../../app/AGENTS.md). This skill holds the procedures that go with them; the facts and tables are in [ui-standards.md](./references/ui-standards.md).

## Procedures

### 1. Adding or changing an animated widget
1. Follow the `PerformanceMode` checklist in [ui-standards.md](./references/ui-standards.md#performancemode-contract-performance_providerdart). Every animation needs a static fallback that still shows whose turn it is.
2. For the Menger backdrop / `FractalTimelineController`, pass `timelineClock < 0` under `staticAtmosphere` or power-save, and only upload timeline textures when the board snapshot changes.
3. Pause timers while `appLifecycleProvider` reports paused/inactive (see `GlitchOverlay` for the pattern).

### 2. Adding a sound or haptic moment
1. Add the asset under `app/assets/audio/` and make sure a rule in `scripts/audio_loudness_spec.json` matches it. The audio gate (`verify_all.sh --package audio`, `--strict-categories`) fails any file without a matching rule.
2. Boot-sequence clips are found at runtime by filename prefix (`1-3-*`, `3-*`, ...), so keep that naming scheme.
3. Win/loss stingers go through `GameEndStinger`, which wraps the game-over panel and not `GameLayout`.

### 3. Graphics presets
- Use the single `DisplayPresetDialog` (`core/widgets/display_preset_dialog.dart`). It is in-game only, and there are only the two built-in presets.
- Store per-preset tweaks on the device under `gfx_<presetId>_*` keys. NAVI `gfx` may only switch presets.

### 4. Splitting a large file
Use the `part`-file pattern described in [ui-standards.md](./references/ui-standards.md#large-file-decomposition-part-files): a sibling folder named after the library, private extensions or `abstract final class` holders, and `setState` kept on the `State` class.

## Validation

Run the `app` gate: `bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh --package app`.
