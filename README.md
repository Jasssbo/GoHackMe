# GoHackMe `v0.6.0`

A cyberpunk/hacking-themed multiplayer Go variant for mobile and desktop.
Players conquer subnets and launch cyberattacks on opponents' territory — wrapped in a neon-noir aesthetic inspired by *Serial Experiments Lain* and BitBurner's IPvGO minigame.

## Monorepo layout

```
app/          – Flutter app (mobile & desktop)
packages/
  go_engine/  – Pure Dart game engine (shared by app and server)
server/       – Dart Shelf WebSocket game server (Docker-ready)
scripts/      – Build and helper scripts
docs/         – Public privacy policy and web documentation
```

## Game modes

| Mode | How it works |
|---|---|
| **Solo** | Play against the built-in bot locally. No network required. |
| **LAN** | Host and guests connect over Wi-Fi/Ethernet on the same subnet. Rooms are auto-discovered via UDP beacon. |
| **The Wired** | Internet multiplayer through a self-hosted Dart WebSocket server (Render.com or any Docker host). Guests browse open rooms or enter a 6-character code. |

## How internet multiplayer works (The Wired)

The Wired mode is **server-authoritative WebSocket multiplayer** — no peer-to-peer, no WebRTC, no third-party signaling service.

```
App ──WebSocket──► Dart server (Render.com)
                        │
                        ├── validates every move via GameEngine
                        ├── broadcasts GameState to all players in room
                        └── exposes GET /rooms for the lobby browser
```

**Flow for a host:**
1. Taps **Host** → app generates a 6-char room code and opens a WebSocket to the server sending `joinRoom`.
2. The waiting room immediately shows **WAKING UP SERVER…** (Render.com cold-start detection), then **CONNECTING TO SERVER…** once the socket handshake succeeds, then the waiting room.
3. Once ≥ 2 players have joined the host can tap **START GAME** (or the room auto-starts when full).

**Flow for a guest:**
1. Taps **Join** → app fetches `GET /rooms` and shows a live-refreshing list of open rooms.
2. Guest can tap **JOIN** next to any room, or type a code manually.
3. After joining the guest waits for the host to start.

The server URL is injected at build time:
```bash
flutter run -d linux --dart-define=WIRED_SERVER_URL=https://your-app.onrender.com
```

## Privacy, Security & Zero-Telemetry TOS

GoHackMe strictly follows a **Zero-Data Privacy Protocol**:

- **No Third-Party Services or APIs**: Zero third-party web services, analytics SDKs, advertising trackers, or external IP geolocation APIs (e.g. no ip-api.com / ipapi.co pings) are bundled or contacted.
- **No Telemetry or Tracking**: No user accounts, telemetry, device metrics, or advertising identifiers (IDFA/GAID) are collected, stored, or sent.
- **Local Device Storage**: All game saves and preferences (display name, name history, self-reported country) remain strictly on your local device; individual saves can be deleted in-app, and all local data is removed by clearing app storage in device settings or uninstalling.
- **Transient RAM-Only Session Data & Zero Plaintext IP Logging**: In Wired multiplayer mode, room state, chat, and self-reported country pins live in server RAM only and are automatically purged when the room closes (max 2 hours). Connection IPs are hashed transiently in RAM with a per-boot cryptographic key strictly for rate limiting and DoS protection — never logged in plaintext or persisted to disk.

## What's new in v0.6.0

- **Territory holes:** boards now contain two 2×2 courtyards (9×9, 13×13, 19×19) that act as walls for liberties, capture and scoring. They are rendered as koi ponds (Austerity) or steam grates (Noir City). Saves and the wire format carry an optional `holes` array, so older saves still load.
- **Psyche is time-based:** the attack lasts 25 real seconds for all opponents (server-enforced), instead of 3 turns.
- **Two graphics presets:** `retro` (default, GLSL pixel dither) and `austerity` (1-bit stipple isometric), switchable in-game (where each preset's tweaks are saved on-device) or via NAVI `gfx preset <retro|austerity>`; `powerSave` stops all animation.
- **New worlds & HUD:** Noir City 3D and Austerity Iso boards with ambient actors, plus an XP-Luna-style HUD and message boxes.
- **Demo mode:** an interactive NAVI-guided sandbox teaches liberties and captures, then every hack from BACKDOOR.sh (3 SN) to PSYCHE.sh (10 SN), all resolved by the real engine. It opens automatically on your first visit to the lobby; replay it any time by typing `demo` in the NAVI terminal.
- **Audio:** rewritten `AudioService` (safe startup sound, re-encoded boot/typing samples).

Full release notes, including behaviour changes for LAN hosts and renamed reason codes, are in [CHANGELOG.md](CHANGELOG.md).

## Quick start

### Prerequisites
- [Flutter SDK](https://flutter.dev/docs/get-started/install) ≥ 3.5
- Git
- Android SDK / Android Studio (if targeting Android)
- Linux desktop deps (Ubuntu / Debian / Mint):
  ```bash
  sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev lld-18 libstdc++-14-dev
  ```
  > If `clang++` fails with `'type_traits' file not found`, install the `libstdc++-<N>-dev` package matching the highest GCC version present in `/usr/lib/gcc/x86_64-linux-gnu/`.

### Clone & bootstrap

```bash
git clone https://github.com/Jasssbo/GoHackMe.git
cd GoHackMe  # (rename folder to match repo, or use your local name)

cd app && flutter pub get && cd ..
cd packages/go_engine && dart pub get && cd ../..
cd server && dart pub get && cd ..
```

> **Android signing:** `key.properties` is not committed. Copy
> `app/android/key.properties.template` → `app/android/key.properties` and fill
> in your keystore details for signed release builds. Debug builds work without it.

### Run the server locally

```bash
cd server
dart run bin/server.dart
# Listens on ws://0.0.0.0:8080/ws  and  http://0.0.0.0:8080/rooms
```

### Run the app

```bash
cd app

# Without a Wired server (LAN + Solo modes only)
flutter run -d linux

# With a local Wired server
flutter run -d linux --dart-define=WIRED_SERVER_URL=http://localhost:8080

# With the production server on Render.com
flutter run -d android --dart-define=WIRED_SERVER_URL=https://your-app.onrender.com
```

## Deploying the server

### Docker (local / any VPS)

```bash
# From the repo root
docker build -t gohackme-server .
docker run -p 8080:8080 gohackme-server
```

### Render.com (recommended)

1. Push the repo to GitHub.
2. On Render → **New Web Service** → connect the repository.
3. Set **Root Directory** to `/` (the Dockerfile is at the repo root).
4. Environment: Docker. Port: `8080`.
5. Deploy. Copy the `https://your-app.onrender.com` URL.
6. Build the app with `--dart-define=WIRED_SERVER_URL=https://your-app.onrender.com`.

The `Dockerfile` at the repo root is a two-stage build:
- Stage 1: compiles the Dart server AOT binary inside `dart:stable`.
- Stage 2: copies the binary into a minimal `debian:bookworm-slim` image and runs it as an unprivileged non-root user (`gohackme`, UID `10001`).

## Building for release

```bash
cd app

# Android App Bundle
flutter build appbundle --release --dart-define=WIRED_SERVER_URL=https://...

# Universal APK
flutter build apk --release --dart-define=WIRED_SERVER_URL=https://...

# Linux desktop
flutter build linux --release --dart-define=WIRED_SERVER_URL=https://...

# Linux AppImage (after flutter build linux)
cd .. && ./scripts/build_appimage.sh --skip-build
# → build/GoHackMe-v<version>-x86_64.AppImage
```

## Running tests

```bash
# Engine unit tests
cd packages/go_engine && dart test

# App widget tests
cd app && flutter test

# Server tests
cd server && dart test
```

## Architecture & Libraries

- **`packages/go_engine`** — pure Dart (**zero runtime dependencies**, zero Flutter deps). Go rules (Zobrist superko, Chinese area scoring, interior territory holes), the 8-attack combat system, 3-tier Bot AI, and the shared `GameMessage` wire protocol.
- **`server`** — server-authoritative Dart HTTP + WebSocket server (`shelf`, `shelf_router`, `shelf_web_socket`, `web_socket_channel`, `crypto`, `go_engine`). Validates every move via `GameEngine`, broadcasts full `GameState` snapshots, enforces HTTP/WS rate limits, and runs in Docker.
- **`app`** — Flutter client (`flutter_riverpod`, `go_router`, `web_socket_channel`, `http`, `crypto`, `google_fonts` with local `ShareTechMono`, `audioplayers`, `shared_preferences`, `path_provider`, `url_launcher`, `uuid`, `go_engine`).

## Security & Privacy Highlights

The internet-facing server (Wired mode) applies defence-in-depth:

| Layer | Detail |
|---|---|
| **Transport** | TLS 1.3 + AES-256-GCM on all internet connections (`wss://`), cleartext blocked on Android/iOS |
| **Telemetry & IP Privacy** | **Zero** telemetry, ad SDKs, or external geolocation APIs; connection IPs are hashed in RAM with an ephemeral per-boot key and never logged in plaintext |
| **Connection & room limits** | Global (`200` WS / `50` rooms) and per-IP (`12` WS / `5` rooms) anti-DoS caps |
| **Message size** | 64 KB hard cap per message on both WebSocket and LAN TCP channels |
| **Rate limiting** | Per-connection WebSocket burst/chat limits and per-IP HTTP rate limiting |
| **Input & restore validation** | All IDs, coordinates, and `restoreGame` payloads validated, bounded, and host-gated before touching game logic |
| **Identity** | Server-verified socket-bound player identity on all game actions — client cannot spoof |
| **Chat safety (UGC)** | Server-side term filter plus in-game `[MUTE]`, `[BLOCK]`, and `[REPORT & BLOCK]` terminal controls |
| **Container isolation** | Multi-stage AOT Docker image runs as non-root user (`gohackme`, UID `10001`) |
| **Headers** | `X-Content-Type-Options`, `Strict-Transport-Security`, `Cache-Control: no-store`, suppressed `X-Powered-By` |
| **Secrets** | Server URL injected at compile time (`--dart-define`); keystore excluded via `.gitignore` |

LAN mode runs on a trusted local network. Rooms are protected against UDP beacon spoofing via authenticated beacon signatures.

## Credits

GoHackMe bundles three fonts, unmodified, each with its licence file in `app/assets/fonts/`. In the app, type `credits` in NAVI to see this list.

| Font | Author | Licence |
|---|---|---|
| Share Tech Mono (`ShareTechMono`) | Carrois Type Design | [SIL OFL 1.1](app/assets/fonts/OFL.txt) |
| [WindowsXPlike A](https://fontstruct.com/fontstructions/show/2827659) (`XpSans`) | Veika And Morie | [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) |
| [Windows XP Title Window](https://fontstruct.com/fontstructions/show/2777931) (`XpTitle`) | mariofan864 | [SIL OFL 1.1](app/assets/fonts/windows-xp-title-window/license.txt) |

The fonts keep their own licences; the AGPL below covers GoHackMe's code. If you modify a font, your modified font must keep that font's licence.

## License

Copyright (C) 2024-2026 GoHackMe Contributors.

GoHackMe is free software: you can redistribute it and/or modify it under the terms of the [GNU Affero General Public License](LICENSE) as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. It is distributed WITHOUT ANY WARRANTY; see the licence for details.

In practice: you can use, study, change and share GoHackMe freely. If you distribute a modified version, or run a modified Wired server that other people play on, you must offer them its source code under the same licence.

