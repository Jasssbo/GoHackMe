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

## Audio & Haptics Conventions (`audio_service.dart`)

- Gameplay SFX: `place_node`, `capture`, `turn_start`, `pass_turn`, `game_win`, `game_over`, `timebomb_tick`.
- Attack SFX: `atk_ddos`, `atk_trojan`, `atk_mitm`, `atk_backdoor`, `atk_patch`, `atk_worm`, `atk_knightseye`, `atk_psyche`.
- UI/Boot SFX: `menu_select`, `connect`, `boot_beep`, `boot-sequence/*`.
- Haptics: `HapticFeedback.mediumImpact()` (stone placement), `lightImpact()` (attack launch), `heavyImpact()` (capture).
