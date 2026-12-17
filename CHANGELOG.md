# Changelog

All notable changes to GoHackMe are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/). One version number covers the engine, the server and the app; `scripts/bump_version.sh` keeps them in sync.

## [0.6.0] – 2026-12-17

### Added
- **Territory holes.** 9×9, 13×13 and 19×19 boards now have two fixed 2×2 courtyards. They act as walls for liberties, capture and scoring. Placing a stone, WORM or KNIGHTS_EYE on one returns `INTERSECTION_BLOCKED`. Saves and the wire format carry an optional `holes` array, so older saves still load.
- **Graphics presets.** `retro` (default, GLSL pixel dither) and `austerity` (1-bit stipple isometric). Switch them in-game through `DisplayPresetDialog` or with NAVI `gfx preset <retro|austerity>`. Each preset's tweaks are remembered on the device.
- **New worlds and HUD.** Noir City 3D and Austerity Iso boards with ambient actors, a Menger-sponge fractal backdrop with a time-dilated stone timeline, and an XP Luna HUD, taskbar and message boxes. Two fonts are now bundled: `XpSans` and `XpTitle`.
- **DEMO_PROTOCOL tutorial.** A NAVI-guided sandbox that teaches liberties and captures, then every hack from BACKDOOR (3 SN) to PSYCHE (10 SN), all resolved by the real engine. It opens on the first lobby visit; replay it with `demo` in NAVI.
- **Win/loss stingers** in all four game screens (local, resume, LAN, Wired) through `GameEndStinger`.
- **Flutter Web build support.** Services that use `dart:io` now pick `*_io.dart` / `*_web.dart` implementations through conditional exports.
- **Shared multiplayer turn driver.** `RoomTurnController` in `go_engine` runs turn timeouts, Psyche expiry, disconnect and elimination tracking, and forfeit for both the Wired `GameRoom` and the LAN host.
- `GameEngine.forfeitToScoring`, so forfeits increment `sequenceId` like any other action.
- **Dropped-player grace and purge.** A player who disconnects mid-game keeps their stones and slot for 45 s. Meanwhile their stones flicker with scanlines and the HUD shows `SIGNAL LOST m:ss`. If they don't return in time:
  - In a 2-player game the other player wins by forfeit, and the final board is kept.
  - In a 3–4 player game their stones dissolve into a stream of pixels, their subnets are deleted, and the points become free for everyone else. Their traps and pending hijacks are cancelled, and they can no longer be attacked (`TARGET_ELIMINATED`).
  - The rules live in `go_engine` (`GameEngine.markPlayerOffline` / `markPlayerOnline` / `eliminatePlayer`, run by `RoomTurnController`), so LAN and Wired behave the same.
  - `GameState` gains the optional wire keys `offlineUntil` and `eliminated`; older peers ignore them.
- NAVI `credits` page and a README **Credits** section listing the licence, the source link and each bundled font's author and licence. Font licences are also registered with Flutter's `LicenseRegistry`.
- Tooling: `scripts/bump_version.sh` and an opt-in pre-commit hook that keep all 7 version files in sync; the bump script tests run in CI.
- Tooling: the Docker image build runs in CI.
- Tooling: Claude Code support for the agent skills and the privacy/secret guard hook, sharing one pattern file with the CI privacy audit.

### Changed
- **Licence: MIT → GNU AGPL-3.0-or-later.** Modified copies, including modified Wired servers that others play on, must stay free and offer their source. All 106 Dart dependencies are BSD, MIT or Apache-2.0, which are compatible.
- **PSYCHE is time-based.** It now lasts 25 real seconds for all opponents (5 s turn timer) instead of a number of turns, and the server enforces it.
- **LAN turn timeout now passes**, as on the Wired server. Before, it ended the attack phase.
- **A disconnected LAN player keeps the normal turn clock** during the grace window. Before, their turn was skipped at once.
- **The reconnect grace window is now 45 s** (was 30 s) on both LAN and Wired. Client auto-retries now back off 3, 6, 9, 9, 9 s, so they all happen within the window.
- **The LAN host no longer gives a dropped player's subnets to the others when they disconnect.** Subnets are only deleted when the grace expires, the same as on the Wired server.
- **One forfeit rule everywhere.** When at most one non-eliminated player is left, the game goes to scoring. A disconnected player still inside the grace window counts as alive. Players who drop out are now marked as eliminated instead of being removed, so turn order and stone colours never shift in 3–4 player games.
- The LAN `gameOver` message now carries `scores`.
- **Reason codes** are now consistently `UPPER_SNAKE_CASE`, including `DDOS_ACTIVE`, `INSUFFICIENT_SUBNETS`, `HONEYPOT_WOULD_SUICIDE` and `UNKNOWN_ACTION`.
- **Linux application ID** is now `io.github.jasssbo.gohackme`. Desktop entries installed under the old ID need to be reinstalled.
- `AudioService` was rewritten. The startup sound respects the saved mute setting, and the boot and typing samples were re-encoded to the loudness spec.
- Performance: `GoRules.tryPlace` resolves captures and liberties in one pass. `BotPlayer` no longer clones the board about 1,100 times per move. The HTTP rate limiter uses a queue.
- Large files were split into `part` files: `board_painter`, `noir_city_environment`, `wired_game_screen`, `lobby_screen`, `resume_game_screen` and `game_layout`.
- Server tests run the real handler in-process on an ephemeral port.
- Packaging: the `appimagetool` download is pinned and SHA-256 verified, and the `.deb` metadata was fixed.

### Fixed
- `ActionSuccess` was sometimes wrapped twice, which increased `sequenceId` by 2 and dropped `HijackActivatedEvent`.
- `GameState` collections were mutable, and untrusted `boardHashes` from JSON were accepted. Collections are now unmodifiable and incoming `boardHashes` are ignored.
- Players could join a room after the game had started (`GAME_ALREADY_STARTED`).
- Forfeit game-overs did not advance `sequenceId`, so clients dropped them.
- The server sent the final state twice at game end.
- `SaveRestore.isValid` rejected saves that contained a permanent KNIGHTS_EYE trap.
- Bot heuristics: self-atari detection, saving-move capture order, intermediate TROJAN targeting, and the advanced attack priority guards.
- The LAN host could stall when a disconnected player's turn landed on a hole or a suicide point.
- Multi-byte UTF-8 characters split across TCP packets were corrupted. `LanLineFramer` now splits lines on raw bytes before decoding.
- `GameRoom.close()` changed its connection map while iterating over it.
- Rooms that were not empty but had been abandoned were never cleaned up. An idle sweep now closes them after 2 h.
- `GlitchOverlay` timers kept running while the app was in the background.
- The noir sign text cache grew without limit. It is now an LRU capped at 64 entries.
- The `ShareTechMono` license file (`OFL.txt`) was missing.

### Removed
- Unused server UDP discovery service (`server/lib/src/discovery_service.dart`, port 8081). It had no client.
- Unused engine and server symbols: `GamePhase.lobby`/`finished`, `ActiveEffect.hijackedByPlayerId`, `GameEngine.skipDdosVictim`, `AttackSystem.consumeHoneypot`, `GameState.psycheRemaining`, `Board.isAdjacentToHole`/`isEmpty`, `StoneColor.label`, `PlayerScore`/`Scorer.rankScore`, `TurnAdvancedEvent`/`DdosSkipEvent`, `GeoResult`/`trustProxy`.
- Duplicate `server/Dockerfile` and `server/.dockerignore`; the repo-root `Dockerfile` is the only build.
- Unused assets: `app_icon.png` (1.1 MB), `boot_beep.wav`, and fonts that were listed twice in `pubspec.yaml`.
- Out-of-date per-package `CHANGELOG.md` files, replaced by this file.
- The `bump_version.sh --auto-on-dirty` mode (dead since the per-edit auto-bump hook was removed).

### Known issues
- The Apple App Store adds DRM to every app, which conflicts with both the AGPL and `XpSans`'s CC BY-SA 3.0 licence. iOS/macOS releases are on hold anyway; revisit before publishing there.

## [0.5.3] and earlier

See the git history (`git log --oneline v0.5.3`).
