# GoHackMe — Codebase Guide

A bottom-up walkthrough of the architecture, data flow, and conventions
that keep everything consistent. Read it once; the code will make sense
forever after.

---

## 1. Repository Layout

```
GoHackMe_Flutter/
├── packages/go_engine/   ← Pure Dart. No Flutter. Shared by app and server.
├── server/               ← Dart Shelf HTTP + WebSocket server.
├── app/                  ← Flutter app.
└── Dockerfile            ← Multi-stage AOT server build.
```

`go_engine` is the source of truth for game logic.
Both `app` and `server` depend on it — neither duplicates logic the other has.

---

## 2. The Engine Package (`packages/go_engine`)

This is the most important part of the codebase. Everything else is just
plumbing around it.

### 2.1 The two rules

**Immutability** — every model is immutable. Mutations return a new instance.
**Pure functions** — every engine method is `static` and has no side effects.

These two rules together mean: given the same state and the same action, you
always get the same result. No hidden fields. No global variables. Trivially
testable.

### 2.2 The model stack (bottom to top)

```
Position          — an (x, y) grid coordinate. Value type with == / hashCode.
StoneColor        — enum p1 / p2 / p3 / p4. Index matches the player list index.
Board             — immutable Map<Position, StoneColor>. place() and remove()
                    return new Boards. operator== enables Ko detection.
Player            — id (UUID) + displayName. Identity only; no game data.
AttackType        — enum of all hacks (ddos, worm, patch, …).
AttackCard        — static catalogue mapping each AttackType to subnet cost + UI label.
AttackAction      — one attack submission: who attacked, who was targeted, where.
ActiveEffect      — a running effect with a remaining-turns counter.
GamePhase         — enum of turn phases (lobby → attack [or hijackedVictimPlacement] → scoring → finished).
GameState         — the entire, serialisable game state (see §2.3).
```

### 2.3 GameState — the single source of truth

`GameState` is one flat, serialisable record with `copyWith`. It holds:

| Field | What it is |
|---|---|
| `board` | The current `Board` snapshot. |
| `boardHashes` | Zobrist hash (62-bit) of every prior board position. Used for superko (full Ko rule). Never sent over the network — authority-only. |
| `players` | Ordered list of `Player` objects. Order never changes after game start. |
| `currentPlayerIndex` | Index into `players`. Determines whose turn it is. |
| `subnets` | `Map<playerId, int>`. The hack-point currency. |
| `captureCount` | `Map<playerId, int>`. Lifetime captures per player. |
| `patchShields` | `Map<playerId, int>`. Stacked firewall shields. |
| `backdoorBy` | `Map<victimId, attackerId?>`. Tracks the BACKDOOR hijack state. |
| `phase` | Current `GamePhase`. Controls what actions are legal right now. |
| `activeEffects` | List of ticking `ActiveEffect` objects (`ddos`, `backdoor`, `knightseye`, `psyche`, etc.). |
| `consecutivePasses` | Consecutive passes across all players = transition to `scoring`. |
| `sequenceId` | Monotonically increasing integer auto-incremented on every `ActionSuccess` for packet ordering validation. |

**Key helper methods on `GameState`:**
- `currentPlayerId` — shorthand for `players[currentPlayerIndex].id`.
- `subnetsOf(id)` — safe getter (defaults to 0).
- `hasEffect(id, type)` — checks `activeEffects` for a specific effect on a player.
- `currentPlayerColor(id)` — maps player ID to their `StoneColor` via list index.

### 2.4 The engine classes

```
GoRules         — pure Go: findGroup, libertiesOf, applyCapturesAfterPlacement, validatePlacement.
Scorer          — area scoring (Chinese rules): areaScore, territoryRegions, subnetsForPlacement.
AttackSystem    — validateAttack, applyAttack, tickEffectsForPlayer.
GameEngine      — the public API: placeStone, pass, endAttackPhase, launchAttack, skipDdosVictim.
BotPlayer       — pickMove, pickAttack (beginner, intermediate, advanced). Pure static functions; caller supplies Random.
```

**`GameEngine` is the only entry point for mutations.** You never call
`GoRules` or `AttackSystem` directly from the UI or server — everything goes
through `GameEngine`, which chains the lower-level calls internally.

Every `GameEngine` method returns a `sealed class ActionResult`:

```dart
sealed class ActionResult {}
class ActionSuccess extends ActionResult {
  final GameState newState;
  final String? logMessage;   // e.g. "CAPTURED 3 stones"
}
class ActionFailure extends ActionResult {
  final String reason;        // e.g. "SUICIDE_MOVE"
}
```

The caller pattern is always the same:

```dart
final result = GameEngine.placeStone(state, playerId, pos);
switch (result) {
  case ActionSuccess(:final newState, :final logMessage): …
  case ActionFailure(:final reason): …
}
```

Because it is sealed, the compiler forces you to handle both branches.

### 2.5 The wire protocol

`GameMessage` is the only type sent over the network. It contains:

```dart
class GameMessage {
  final MessageType type;    // enum: joinRoom, placeStone, gameStateUpdate, error, …
  final String? playerId;
  final String? roomId;
  final Map<String, dynamic> payload;  // type-specific data
  final int version;         // protocol version; defaults to 1 if absent
}
```

`GameMessage` lives in `go_engine` so both the app and server share the
exact same serialisation / deserialisation code. Neither side has its own
wire format.

The `version` field (key `"v"` on the wire) is `1` for the current format.
It is omitted from old messages during deserialisation and defaults to `1`
for backward compatibility. Increment it — and add a receiver-side guard —
before making any breaking change to the payload structure.

**Direction contract:**

| Direction | Types |
|---|---|
| Client → Server | `joinRoom`, `placeStone`, `pass`, `performAttack`, `endAttackPhase`, `ping` |
| Server → Client | `gameStateUpdate`, `playerJoined`, `playerLeft`, `error`, `gameOver`, `pong` |

The server always sends the entire `GameState` snapshot after every change.
There are no diffs, no partial updates. This keeps client state trivially
correct — it just replaces whatever it had.

---

## 3. The Server (`server/`)

### 3.1 Layers

```
bin/server.dart         ← Entry point. Shelf HTTP + CORS. Mounts WS handler.
lib/src/ws_handler.dart ← Upgrades HTTP → WebSocket. Global & per-IP connection/room
                          caps, ephemeral IP hashing (zero raw IP logging), rate-limiting,
                          64 KB size guard, UUID validation, chat filtering. Routes to GameRoom.
lib/src/chat_filter.dart← Lightweight word-boundary UGC filter for Wired chat & display names.
lib/src/room_manager.dart← HashMap<roomId, GameRoom>. Creates, looks up, and
                           reaps rooms. Enforces global (`50`) and per-IP (`5`) room caps.
lib/src/game_room.dart  ← One room. Holds the GameState. Fans out broadcasts.
                           Calls GameEngine on each client action. Gates startGame &
                           validated restoreGame on host identity.
lib/src/discovery_service.dart ← UDP beacon for LAN auto-discovery.
```

### 3.2 The server's job in one sentence

The server's only job is to be a **trusted relay**: it validates identity,
calls `GameEngine`, and broadcasts the result.

```
Client ──GameMessage──► ws_handler ──route──► GameRoom
                                                  │ GameEngine.placeStone(…)
                                                  │ → ActionSuccess(newState)
                                                  ▼
                     All connected clients ◄── gameStateUpdate(newState)
```

### 3.3 Security model

`ws_handler` applies six guards on every WebSocket message before it touches game logic:

1. **Connection & room caps (global + per-IP)** — caps concurrent WebSocket connections (`200` global → `SERVER_FULL`; `12` per IP → `TOO_MANY_CONNECTIONS`) and active rooms (`50` global → `SERVER_FULL`; `5` per IP → `TOO_MANY_ROOMS`) before allocating state.
2. **Size guard** — messages over 64 KB (`65536` bytes) are rejected (`MESSAGE_TOO_LARGE`). Prevents memory exhaustion.
3. **Rate limit** — connections exceeding `20` msg/s are dropped (`RATE_LIMITED`); chat is additionally capped at `100` msgs / 5 min (`CHAT_RATE_LIMITED`) and passed through `filterChatText()`.
4. **UUID & room format** — `playerId` must be a valid UUID v4 and `roomId` must match `^[A-Za-z0-9\-]{4,64}$`. Prevents log injection.
5. **Server-verified identity & host gating** — the server ignores the `playerId` field in action messages and uses the `connectedPlayerId` stored at `joinRoom` time. Both `startGame` and `restoreGame` require verified host identity (`NOT_HOST`), and `restoreGame` validates board size (`9..19`), player count (`2..4`), playable phase, and resource/effect bounds (`INVALID_RESTORE_STATE`).
6. **Single-room enforcement** — a WebSocket session may only call `joinRoom` once (`ALREADY_CONNECTED`).

Additionally, the HTTP pipeline (`bin/server.dart`) applies three middleware layers
before any request reaches the router:

- **CORS** — `Access-Control-Allow-Origin: *` (public game server; auth is at application layer).
- **Security headers** — `X-Content-Type-Options: nosniff`, `Cache-Control: no-store`,
  `Strict-Transport-Security: max-age=31536000; includeSubDomains`. `X-Powered-By`
  is suppressed to avoid stack fingerprinting.
- **HTTP rate limit** — per-IP rate limiting (`120` req/min) across `/rooms`, `/stats`, `/health`.
  Returns HTTP 429 with a `Retry-After` header on breach. WebSocket upgrades are excluded
  (they have their own per-IP and per-connection limits above).

Node geolocation (for the lobby globe pin) uses **self-reported country nodes**
with coarse jitter sent by the client in `joinRoom` — zero external IP
geolocation APIs (`ipapi.co`, `ip-api.com`, etc.) are ever contacted. Proxy-aware
IP extraction (`extractIp` in `geo_service.dart`) is immediately hashed in RAM
using a per-boot `Random.secure()` HMAC-SHA256 key strictly for HTTP rate
limiting and per-IP WebSocket/room caps — raw IP addresses are never logged to
stdout or persisted to disk. Optional bearer-token auth for `GET /stats` is
enabled via the `STATS_TOKEN` environment variable. Proxy IP headers are zero-trust by default and resolved via peer-gated, right-to-left hop counting (`TRUSTED_PROXY_HOPS`, `TRUST_CF_HEADER`, or auto-detected via Render's `RENDER=true` / `render.yaml`). The production Docker image
runs the AOT binary as an unprivileged non-root user (`gohackme`, UID `10001`).

**Host-only force-start:** `GameRoom.forceStart({required String requesterId})`
checks that the caller is the room's host (the first player to join). Any guest
sending `startGame` receives `NOT_HOST`.

**Mid-game reconnect authentication:** On initial `joinRoom`, `GameRoom` (and
`LanHostService`) generates a per-player secret `reconnectToken` via `Random.secure()`
and sends it privately to that socket only. Mid-game reconnects must supply the
matching `reconnectToken`, preventing slot hijacking via publicly broadcast UUIDs
(`INVALID_RECONNECT_TOKEN`).

**Room cap:** `getOrCreate()` returns `null` when the active room limit is reached.
`ws_handler` detects the `null` return and sends `SERVER_FULL`, then closes the
channel. The client translates this code to a human-readable message in the UI.
No partial state is written; the room is never added to the map.

### 3.4 Room lifecycle

```
Player sends joinRoom
    └─► RoomManager.getOrCreate(roomId)
           └─► GameRoom.addPlayer(player, channel)
                  ├─► broadcast playerJoined to all
                  └─► if isFull → _startGame()  (auto-starts when room fills)
                                                 (host can also call startGame() manually)

Game progresses (handleAction loop)

Player disconnects mid-game
    └─► GameRoom.removePlayer
           ├─► opens 30-second reconnect window (_reconnectTimers)
           ├─► broadcasts playerLeft (temporary)
           └─► on reconnect within 30 s:
                   addPlayer detects _disconnectedPlayerIds hit
                   → sends full gameStateUpdate (RECONNECTED)
                   → broadcasts playerJoined
               on timer expiry:
                   slot is permanently removed → isEmpty → onEmpty()

Last player disconnects AND all reconnect windows expire
    └─► onEmpty() → RoomManager._reap(roomId)  (garbage collect)
```

Rooms are also reaped after 2 hours of inactivity regardless of player count.

### 3.5 Reconnection — WebSocket mode

When a client's WebSocket drops, `WiredServerService` automatically retries the
full `connect()` call (including `joinRoom`) up to **5 times** with linear
backoff: 3 s, 6 s, 9 s, 12 s, 15 s.

### 3.6 Wired connection state machine

`WiredGameNotifier` transitions through three visible states before the waiting room:

```
User taps Host / Join
  └─► status = waking   → shows WAKING_UP_SERVER… panel immediately
        │  (Render.com cold-start: _openSocket() retries every 5 s up to 8 times)
        │
        └─► socket handshake succeeds → UPLINK_ESTABLISHED log event
              └─► status = connecting  → shows brief CONNECTING_TO_SERVER… spinner
                    └─► WiredServerService.connect() returns
                          └─► status = waiting  → lobby / guest wait panel
```

This ensures the user always sees feedback from the first tap, even during a
Render.com cold-start that can take 10–30 seconds.

```
WS drops (onDone / onError)
  └─► _scheduleReconnect()
        ├─► attempt 1 → wait 3 s → connect() → send joinRoom
        ├─► attempt 2 → wait 6 s → connect() → send joinRoom
        ├─► attempt 3 → wait 9 s → connect() → send joinRoom
        └─► all failed → emit SERVER_DISCONNECTED on errorStream
```

On the server, `GameRoom` holds the player slot open for **30 seconds** after
the WebSocket closes (`_reconnectTimers`). `addPlayer` detects the returning
UUID in `_disconnectedPlayerIds` and immediately syncs the full
`gameStateUpdate` with `log: 'RECONNECTED'`. If 30 seconds elapse before
reconnection the slot is permanently removed and `isEmpty` triggers room
reaping.

Key files: `app/lib/services/game_sync_service.dart`, `server/lib/src/game_room.dart`.

---

## 4. The Flutter App (`app/`)

### 4.1 Entry point chain

```
main.dart
  └─► ProviderScope (Riverpod root)
        └─► GoHackMeApp
              ├─► MaterialApp.router (appRouter = GoRouter)
              └─► builder wraps every screen in:
                    MediaQuery(textScaler: …)   ← scales ALL text globally
                    UiScale(scale: …)            ← scales layout dims via context.s()
```

You never touch `textScaleFactor` in individual widgets. All text scaling
happens in one place at the root.

### 4.2 Navigation

`app_router.dart` defines all named routes as constants on `Routes`:

```
/               → AuthScreen       (display name entry)
/lobby          → LobbyScreen
/solo           → LocalGameScreen  (vs bot)
/game/:roomId   → GameScreen       (WebSocket)
/lan/host       → LanHostScreen
/lan/join       → LanJoinScreen
/lan/game       → LanGameScreen
/wired/host     → WiredHostScreen
/wired/join     → WiredJoinScreen
/navi           → NaviTerminalScreen
```

Navigation always uses `context.push(Routes.xxx, extra: {…})` — never
`Navigator.push`. Route parameters come back through `state.pathParameters`
or `state.extra`.

### 4.3 State management (Riverpod)

Every stateful piece of the app is a `Notifier` or `AsyncNotifier`. There are
no `StatefulWidget` singletons holding game state.

| Provider | Type | What it holds |
|---|---|---|
| `authProvider` | `AsyncNotifier<AuthState>` | Local UUID + display name (SharedPreferences). |
| `gameStateProvider` | `AsyncNotifier<GameState?>` | WebSocket game (online mode). |
| `gameLogProvider` | `Notifier<List<String>>` | Last 50 log lines for the HUD terminal. |
| `lanGameProvider` | `Notifier<LanGameState>` | LAN session state (host or client role). |
| `wiredGameProvider` | `Notifier<WiredGameState>` | Wired internet session (host or client role). |
| `localGameProvider` | `Notifier<GameState?>` | Solo game (vs bot). |
| `localGameLogProvider` | `Notifier<List<String>>` | Solo game log lines. |

**Pattern used everywhere:**

```dart
// In Notifier:
void placeStone(Position pos) {
  final result = GameEngine.placeStone(state!, playerId, pos);
  if (result case ActionSuccess(:final newState)) state = newState;
}

// In Widget:
ref.read(localGameProvider.notifier).placeStone(pos);
```

The widget reads state with `ref.watch(…)` and dispatches actions with
`ref.read(…notifier).method()`. Widgets are pure view; no game logic lives
in them.

### 4.4 The transport abstraction

All multiplayer modes (WebSocket online, LAN, Wired internet) share the same
Riverpod notifier interface through `IGameTransport`:

```dart
abstract interface class IGameTransport {
  Stream<GameState>       get stateStream;
  Stream<String>          get logStream;
  Stream<String>          get errorStream;
  Stream<List<ConnectedPlayer>> get playerListStream;
  void sendAction(GameMessage msg);
  Future<void> dispose();
}
```

`LanHostService`, `LanClientService`, and `WiredServerService` all implement
this interface. The game notifiers store a single `IGameTransport? _transport`
field and never branch on host-vs-client for action dispatch — they just call
`_transport.sendAction(…)`.

The three modes and their transport implementations:

| Mode | Transport class | Notes |
|---|---|---|
| Solo | — (GameEngine called directly) | No network |
| LAN host | `LanHostService` | Runs embedded TCP server; calls GameEngine locally |
| LAN client | `LanClientService` | TCP socket to host |
| Wired (internet) | `WiredServerService` | WebSocket to Render.com server |

### 4.5 The board renderer

`BoardPainter` is a `CustomPainter` that draws the board in a 3D
orthographic (axonometric) projection. Two top-level helpers in
`board_painter.dart` are the mathematical core:

```
compute3dScale(size, boardSize, elevation, zoom)
  → float: how many pixels one board-unit takes given viewport + camera.

board3dHitTest(tap, size, boardSize, azimuth, elevation, zoom)
  → Position?: inverse-projects a screen tap back to a board coordinate.
```

The camera has three degrees of freedom: **azimuth** (horizontal rotation),
**elevation** (tilt), and **zoom**. `BoardWidget` owns these values and
updates them via `onScaleStart/Update/End` gestures (orbit + pinch).

Tap detection is not `onTap` but a manual check in `onScaleEnd`:
no drag + scale delta near 1.0 + elapsed < 350 ms = it was a tap.
This is needed because the same gesture system handles both orbit and tap.

Each player's stones are rendered with a distinct `_SignalIdentity`
(colour, glow radius, node shape index). The shape index selects one of four
vector symbols drawn on the stone surface, making players distinguishable
without relying on colour alone.

---

## 5. LAN Mode in Detail

LAN mode is the most complex flow in the app because one device is both a
server and a player.

### 5.1 UDP beacon authentication

The host broadcasts a UDP beacon every 2 seconds so clients can discover the
room without knowing the host's IP. Any device on the same subnet can receive
these packets, which creates a spoofing vector: a rogue device could broadcast
a fake beacon to redirect players to a different host.

**Mitigation:** every beacon payload is signed with an HMAC-SHA256 tag using
a static application-level key embedded in the binary.
The scanner discards any beacon whose tag doesn't match before parsing any
fields. (Replay attacks are harmless — the TCP connection always goes to
the actual UDP sender address, not to an address in the payload.)

**TCP buffer guard:** each client connection buffers incoming bytes in a
`StringBuffer` until a newline terminates a message. The buffer is capped at
`_kMaxLanMessageBytes = 65 536` bytes (64 KB). If a peer sends a frameless stream
beyond this limit the socket is destroyed immediately, preventing memory
exhaustion on the host device.

```
Host device                         Client device
───────────────────────────────     ─────────────────────────────────
LanHostService
  .startServer()
    │ binds TCP socket
    │ starts UDP beacon (port 8081)
    └─► LanDiscoveryService
          broadcasts "GOHACKME_DISCOVER"
                                    LanDiscoveryService (scan)
                                      receives "GOHACKME_SERVER:<port>"
                                    ↓
                                    LanClientService.connect()
                                      TCP connect to host
                                      send joinRoom message

Host receives joinRoom
  └─► applies as local engine action (no socket round-trip for the host)
      broadcasts gameStateUpdate to all clients

All connected devices receive GameState via stateStream
```

On the host device, `LanHostService.sendAction()` bypasses TCP entirely —
it runs `GameEngine` locally and broadcasts the result. On client devices,
`LanClientService.sendAction()` writes a JSON line over the TCP socket.
`LanGameNotifier` does not know or care which one it has.

### 5.1.1 LAN reconnection

If a client's TCP connection drops mid-game, `LanClientService` retries
`connect()` automatically up to **3 times** (3 s / 6 s / 9 s backoff). The
host keeps the player's game slot open for **30 seconds** via
`_reconnectTimers`. On reconnect the host's `_handleJoin` detects the
returning UUID in `_disconnectedPlayers`, cancels the timer, and sends a
full `gameStateUpdate(log: 'RECONNECTED')`. After 30 s the slot closes
permanently and subnets are redistributed.

Pre-game disconnects (lobby) remove the player immediately — no grace window.

---

## 5.2 The Wired — Internet Multiplayer

"The Wired" is **server-authoritative WebSocket internet multiplayer**.
There is no peer-to-peer, no WebRTC, and no third-party signaling service.
Every game action is validated by the Dart server before any client sees the result.

### Architecture

```
App (Flutter)  ──WebSocket──►  Dart server (Render.com / Docker)
                                      │
                                      ├── validates moves via GameEngine
                                      ├── broadcasts full GameState to all players
                                      └── GET /rooms  →  open room list (JSON)
```

This is the same architecture already used for LAN mode, just routing through
the internet instead of a local TCP socket. The client-side transport is
`WiredServerService` (implements `IGameTransport`), and the server is the
existing `room_manager.dart` / `game_room.dart` stack — no new server code was
needed beyond a `/rooms` HTTP endpoint.

### Server URL injection

The production server URL is baked into the app at build time:

```bash
flutter run --dart-define=WIRED_SERVER_URL=https://your-app.onrender.com
```

`AppConfig` reads this value:

```dart
// app/lib/core/config/app_config.dart
static const String wiredServerUrl =
    String.fromEnvironment('WIRED_SERVER_URL', defaultValue: '');
static bool get isWiredConfigured => wiredServerUrl.isNotEmpty;
```

If `WIRED_SERVER_URL` is empty, Wired mode is hidden in the lobby.

### Lobby browser — GET /rooms

The server exposes:

```
GET /rooms
→ 200 OK  Content-Type: application/json
[
  {"code": "A3F9C1", "boardSize": 9, "playerCount": 1, "maxPlayers": 2},
  …
]
```

`WiredServerService.fetchOpenRooms()` calls this endpoint.
`_LobbyBrowserScreen` polls it every 4 seconds and renders the result
as a live-refreshing room list. Guests can also enter a code manually.

### Host flow

```
Host taps "Host"
  └─► WiredGameNotifier.openAsHost()
        │ generates 6-char UUID-derived room code
        └─► WiredServerService.connect(roomCode, boardSize, maxPlayers)
              │ opens wss://{server}/ws
              └─► sends joinRoom message
                    server creates GameRoom, broadcasts playerJoined

_HostLobbyPanel shows:
  • the room code in large type
  • live-updating player list (from playerListStream)
  • START GAME button (enabled when connectedPlayers.length ≥ 2)

Host taps START GAME
  └─► WiredGameNotifier.startGame()
        └─► sends GameMessage(type: MessageType.startGame, …)
              server: GameRoom.forceStart() → _startGame() → broadcasts gameStateUpdate
```

The room also auto-starts when it fills to `maxPlayers`.

### Guest flow

```
Guest taps "Join"
  └─► _LobbyBrowserScreen fetches GET /rooms every 4 s
        shows room rows with board size, player count, JOIN button

Guest taps JOIN (or types a code)
  └─► WiredGameNotifier.joinWithCode(roomCode, playerId, displayName)
        └─► WiredServerService.connect(roomCode)
              sends joinRoom → server broadcasts playerJoined to all in room
        _GuestWaitingPanel shows spinner + player list

Host starts game → server broadcasts gameStateUpdate
  └─► WiredGameNotifier._onGameState() → status = playing
        _WiredGameScreenState._buildBody → GameLayout widget
```

### WiredServerService

`app/lib/services/wired_server_service.dart` implements `IGameTransport`:

```
connect(playerId, displayName, roomCode, boardSize?, maxPlayers?)
  └─► WebSocket to wss://{WIRED_SERVER_URL}/ws
        sends joinRoom
        begins listening:
          gameStateUpdate → stateStream
          playerJoined / playerLeft → playerListStream
          error → errorStream
          all → logStream

sendAction(GameMessage) → serialise to JSON → send over WebSocket

static fetchOpenRooms() → GET /rooms → List<WiredRoomInfo>

Auto-reconnect: up to 5 attempts, linear backoff (3 s, 6 s, 9 s, 12 s, 15 s)
```

### Reconnection

`WiredServerService` schedules a reconnect automatically when the WebSocket
closes unexpectedly:

```
WS closes (onDone / onError)
  └─► _scheduleReconnect()  (up to 5 attempts)
        attempt 1 → wait  3 s → connect() → send joinRoom
        attempt 2 → wait  6 s → connect() → send joinRoom
        attempt 3 → wait  9 s → connect() → send joinRoom
        attempt 4 → wait 12 s → connect() → send joinRoom
        attempt 5 → wait 15 s → connect() → send joinRoom
        all failed → emit SERVER_DISCONNECTED on errorStream
```

On the server, `GameRoom` holds each player slot open for **30 seconds**
after their WebSocket closes (`_reconnectTimers`). When the player reconnects
within 30 s, `addPlayer` detects the returning UUID in `_disconnectedPlayerIds`,
cancels the timer, and immediately sends a full `gameStateUpdate(log: 'RECONNECTED')`.

### LAN mode vs Wired mode

| | LAN | Wired |
|---|---|---|
| Transport | TCP over local subnet | WebSocket over TLS 1.3 (internet) |
| Discovery | UDP beacon (same subnet) | `GET /rooms` live lobby browser + 6-char code |
| Server authority | Host device runs `GameEngine` locally | Dedicated server runs `GameEngine` |
| External dependency | None | Render.com (or any Docker host) |
| NAT / firewall sensitivity | None | None — client always initiates outbound WS |
| Encryption | None (trusted LAN assumed) | TLS mandatory (`wss://`) |
| Message size cap | 64 KB (TCP buffer guard) | 64 KB (WebSocket guard) |
| Rate limiting | None (trusted peers) | Per-connection WS burst/chat + per-IP WS/room/HTTP caps |
| Identity verification | Socket-bound `playerId` | Socket-bound `playerId` + UUID v4 regex |



---

## 6. Consistency Conventions

These are the rules the codebase follows to stay coherent. If you add code,
follow them.

### Immutable state

Never mutate a `GameState`, `Board`, or any model in place.
Always call `.copyWith(…)` or a method that returns a new instance.
Riverpod enforces this at the provider level — assigning `state =` triggers
a rebuild; mutating a field inside the current `state` does not.

### GameEngine is the only mutation gate

All state changes, whether in the server's `GameRoom`, in
`LocalGameNotifier`, or in `LanGameNotifier`, go through one of:

```dart
GameEngine.placeStone(…)
GameEngine.pass(…)
GameEngine.launchAttack(…)
GameEngine.endAttackPhase(…)
GameEngine.skipDdosVictim(…)
```

Never write game rules inline in a provider or widget. Always call the engine.

### ActionResult handling

Always use a `switch` on `ActionResult`. The sealed class prevents missing
a branch at compile time:

```dart
switch (result) {
  case ActionSuccess(:final newState): state = newState;
  case ActionFailure(:final reason): log.append('ERR: $reason');
}
```

### Server is authoritative

The server never trusts the `playerId` field in action messages — it uses the
identity established at `joinRoom` time. The client cannot lie about who it is.
This applies to both the Wired server (`ws_handler.dart`) and the LAN host
(`lan_host_service.dart`): both overwrite `attackerPlayerId` in `performAttack`
payloads with the socket-verified identity before passing to the engine.

### GameState is the full snapshot

The server sends the complete `GameState` after every mutation. There are no
delta updates, no client-side predictions to reconcile. Whatever `stateStream`
emits is the ground truth; the client replaces its state wholesale.

### Shared protocol

`GameMessage` and the entire `go_engine` package are shared. If you change
the serialisation of any model (e.g. add a field to `GameState`), update
`toJson` / `fromJson` in one place and both the app and server pick it up
automatically. Never define a second JSON format.

### Streams, not callbacks

Inter-service communication uses `Stream`. Services expose `stateStream`,
`logStream`, `errorStream`. Providers subscribe in their `build()` method
and cancel subscriptions in `ref.onDispose`. No callbacks, no global
event buses.

### UiScale for layout, textScaler for text

- Text sizes: set them once in `CyberpunkTheme` or inline `style: TextStyle(fontSize: 12)`.
  The `textScaler` at the root handles screen-density scaling automatically.
- Layout dimensions (padding, container height, icon size): use `context.s(value)`.
  This multiplies by `UiScale.of(context)` which scales from 1.0 on phones
  up to 1.8 on 4K desktops.

---

## 7. File Map

```
app/lib/
  main.dart                          Entry point. ProviderScope + UiScale setup.
  core/
    config/app_config.dart           Compile-time config (WIRED_SERVER_URL via --dart-define).
    router/app_router.dart           All GoRouter routes and the Routes constants.
    theme/
      cyberpunk_colors.dart          All colour constants (CyberpunkColors.cyan etc.).
      cyberpunk_theme.dart           Full ThemeData. Used once in main.dart.
      ui_scale.dart                  UiScale InheritedWidget + context.s() extension.
    widgets/
      glitch_overlay.dart            CRT scanline + glitch burst animation wrapper.
  features/
    auth/
      providers/auth_provider.dart   UUID + display name. Loaded from SharedPreferences.
      screens/auth_screen.dart       Name entry screen shown on first launch.
    lobby/
      screens/lobby_screen.dart      Mode selector (solo / LAN / Wired).
      screens/navi_terminal_screen.dart  Lore/help terminal (NAVI).
    board/
      providers/
        game_provider.dart           Online (WebSocket) game state + log.
        lan_game_provider.dart       LAN game state (unified host+client).
        wired_game_provider.dart     Wired internet game state (host or client).
        local_game_provider.dart     Solo vs bot game state + log.
      screens/
        game_screen.dart             Online game screen.
        lan_game_screen.dart         LAN game screen.
        wired_game_screen.dart       Wired game screen (lobby browser, host panel,
                                     guest wait, playing, game over).
        local_game_screen.dart       Solo game screen.
        lan_join_screen.dart         LAN discovery scan + room list.
      widgets/
        board_widget.dart            GestureDetector wrapper; owns camera state.
        board_painter.dart           CustomPainter; 3D projection math.
        game_layout.dart             Full game UI (board + HUD + attack picker).
  services/
    i_game_transport.dart            Transport interface (IGameTransport).
    lan_client_service.dart          TCP client implementation of IGameTransport.
    lan_host_service.dart            TCP server implementation of IGameTransport.
    lan_discovery_service.dart       UDP beacon broadcaster + scanner.
    game_sync_service.dart           WebSocket client for online mode.
    wired_server_service.dart        WebSocket client for Wired internet mode.
                                     Also provides static fetchOpenRooms().

packages/go_engine/lib/
  go_engine.dart                     Barrel export. Import this everywhere.
  src/models/
    position.dart                    (x, y) value type.
    stone_color.dart                 p1–p4 enum.
    board.dart                       Immutable grid.
    player.dart                      id + displayName.
    attack.dart                      AttackType, AttackCard, AttackAction, ActiveEffect.
    game_state.dart                  Full game snapshot + GamePhase.
  src/engine/
    go_rules.dart                    Pure Go rules (group, liberty, capture, Ko).
    scorer.dart                      Area scoring + subnet bonus.
    attack_system.dart               Attack validation + effect application.
    game_engine.dart                 Public API. ActionResult sealed type.
    bot_player.dart                  Local AI (beginner + intermediate).
  src/messages/
    game_message.dart                Wire protocol. Shared by app and server.
                                     MessageType includes: joinRoom, placeStone, pass,
                                     performAttack, endAttackPhase, startGame,
                                     gameStateUpdate, playerJoined, playerLeft, error.

server/lib/src/
  ws_handler.dart                    WebSocket upgrade. 6 security guards (connection cap,
                                     size, rate limit, UUID format, server-verified identity,
                                     single-room enforcement). Routes to GameRoom.
  game_room.dart                     One room. GameState. Fan-out broadcasts.
                                     Host-only forceStart(); 30 s reconnect grace window.
  room_manager.dart                  Room lifecycle (create, reap, cap).
                                     openRooms getter for GET /rooms.
server/bin/
  server.dart                        Entry point. Mounts WS handler + GET /rooms + CORS.

Dockerfile                           Repo root. Two-stage AOT build for Render.com.
```

---

## 8. Adding a New Feature — Checklist

1. **New game mechanic?** — Add logic to `go_engine`. Pure static function.
   Update `GameState.copyWith` if new state is needed. Add tests.

2. **New attack type?** — Add to `AttackType` enum, add an `AttackCard` entry,
   handle the new case in `AttackSystem.applyAttack` and `tickEffectsForPlayer`.

3. **New screen?** — Add a `Routes.xxx` constant, add a `GoRoute` in
   `app_router.dart`, create the screen file under `features/`.

4. **New provider?** — Use `Notifier` for sync state, `AsyncNotifier` for
   async state. Expose actions as plain methods, not as streams or callbacks.

5. **New network message?** — Add the type to `MessageType`, handle it in
   `ws_handler.dart` (server) and in the relevant service's `_handleLine` /
   `_handleJson` (client).
