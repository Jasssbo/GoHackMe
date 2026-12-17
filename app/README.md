# `gohackme` (Flutter Client)

Cross-platform Flutter client for GoHackMe (Android, iOS, Linux, macOS, Windows, Web).

## Libraries

- **State & Navigation**: `flutter_riverpod`, `go_router`
- **Networking**: `web_socket_channel`, `http`, `crypto`
- **UI & Audio**: `google_fonts` (local `ShareTechMono` asset only — zero CDN downloads), `audioplayers`
- **Storage & IDs**: `shared_preferences`, `path_provider`, `uuid`
- **External links**: `url_launcher` (opens the hosted privacy policy only)
- **Shared Core**: `go_engine` (`../packages/go_engine`)

## Running & Testing

```bash
flutter pub get

# Solo + LAN modes
flutter run -d linux

# With The Wired online server
flutter run -d linux --dart-define=WIRED_SERVER_URL=https://your-app.onrender.com

# Analyze & test
flutter analyze --fatal-infos
flutter test
```

See the root [README.md](../README.md) for Linux desktop build prerequisites and release build commands.
