# GoHackMe Flutter UI & Performance Standards

## Color Tokens (`app/lib/core/theme/cyberpunk_colors.dart`)

| Token | Hex | Usage |
|---|---|---|
| `background` / `surface` / `surfaceAlt` | `#060A0D` / `#0B1018` / `#101620` | Primary dark surfaces |
| `wiredIndigo` / `wiredIndigoBg` | `#080A14` / `#0A0614` | The Wired lobby/protocol views |
| `signalP1` (`stoneP1`) | `#38C8D8` | Player 1 — vivid cold teal |
| `signalP2` (`stoneP2`) | `#B840E0` | Player 2 — electric neon violet (3D depth `#28103A`) |
| `signalP3` (`stoneP3`) | `#72B83C` | Player 3 — bright phosphor green |
| `signalP4` (`stoneP4`) | `#CC7030` | Player 4 — warm copper-orange |
| `cyan` / `violet` / `green` / `amber` | `#4DDADA` / `#8B5CF6` / `#3DBA50` / `#BB8830` | UI accents & status |
| `error` / `success` / `warning` | `#CC2840` / `#3DBA50` / `#BB8830` | Feedback states |
| `textPrimary` / `textSecondary` / `textDim` | `#D0E4E4` / `#809898` / `#405858` | Terminal typography hierarchy |

## PerformanceMode Contract (`performance_provider.dart`)

| Mode | Code | Required Behavior |
|---|---|---|
| `PerformanceMode.high` | `high` | 60 FPS ambient pulses, turn-glow breathing, CRT flicker |
| `PerformanceMode.powerSave` | `save` | Static borders/glows, zero active animation tickers when idle (0 FPS GPU) |

Checklist for any animated widget:
1. Read `final perfMode = ref.watch(performanceModeProvider);`.
2. Stop or skip `AnimationController.repeat()` when `perfMode == PerformanceMode.powerSave`.
3. Render a clean static fallback border/glow so active-turn state remains unmistakable.
4. For the Menger fractal backdrop (`MengerSpongeBackdrop` + `FractalTimelineController`), pass `timelineClock < 0` whenever `staticAtmosphere` / `PerformanceMode.powerSave` is active so time-dilated stone drift freezes cleanly at 0 FPS, and only upload timeline textures when a board snapshot changes.

## Audio & Haptics Conventions (`audio_service.dart`)

- Gameplay SFX: `place_node`, `capture`, `turn_start`, `pass_turn`, `game_win`, `game_over`, `timebomb_tick`.
- Attack SFX: `atk_ddos`, `atk_trojan`, `atk_mitm`, `atk_backdoor`, `atk_patch`, `atk_worm`, `atk_knightseye`, `atk_psyche`.
- UI/Boot SFX: `menu_select`, `connect`, `boot-sequence/*`.
- Haptics: `HapticFeedback.mediumImpact()` (stone placement), `lightImpact()` (attack launch), `heavyImpact()` (capture).
- Mute is persisted on-device (`audio_muted` SharedPreferences key) and also suppresses the startup sound.
- Win/loss stingers: game screens swap `GameLayout` for a game-over panel, so wrap that panel in `GameEndStinger` (`features/board/widgets/game_end_stinger.dart`) rather than triggering stingers from `GameLayout`.

## Large-File Decomposition (`part` files)

- `BoardPainter`, `noir_city_environment`, `GameLayout`, `wired_game_screen`, `lobby_screen`, and `resume_game_screen` are split into `part` files in a sibling folder named after the library (e.g. `board_painter/board_geometry.dart`).
- Painter helpers become private extensions on the painter (`extension _BoardGeometry on BoardPainter`) or `abstract final class` static holders (`NoirWorldQueue`, `NoirCourtyardQueue`). Qualify class statics explicitly (`BoardPainter._plazaMargin`).
- Keep `setState` calls on the `State` class itself (wrap them in a private method) — `setState` is `@protected` and must not be called from an extension.
- Noir sign `TextPainter`s are cached in a bounded LRU (64 entries); `BoardWidget.dispose` calls `clearSignCache()`.
- Display-preset UI goes through the single XP-skinned `DisplayPresetDialog` (`core/widgets/display_preset_dialog.dart`), reachable only in-game (no lobby settings button). Only the two built-in presets exist (no user-created presets); tweaks are remembered per preset on-device (`gfx_<presetId>_*` keys). NAVI's `gfx` command can only switch presets (`gfx preset <retro|austerity>`).
