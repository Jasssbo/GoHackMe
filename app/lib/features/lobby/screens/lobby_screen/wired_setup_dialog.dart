part of '../lobby_screen.dart';

class _WiredSetupDialog extends StatefulWidget {
  final void Function(int boardSize, int maxPlayers) onHost;
  final void Function(String roomCode) onJoin;
  final VoidCallback? onChangeLocation;

  const _WiredSetupDialog({
    required this.onHost,
    required this.onJoin,
    this.onChangeLocation,
  });

  @override
  State<_WiredSetupDialog> createState() => _WiredSetupDialogState();
}

class _WiredSetupDialogState extends State<_WiredSetupDialog> {
  int _boardSize = 19;
  int _maxPlayers = 2;

  List<WiredRoomInfo> _rooms = [];
  Timer? _refreshTimer;
  LobbyMarker? _selected;

  static const _accent = Color(0xFF8B5CF6);

  @override
  void initState() {
    super.initState();
    _refresh();
    _refreshTimer =
        Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final rooms = await WiredServerService.fetchOpenRooms();
    if (mounted) {
      setState(() {
        _rooms = rooms;
        // Build markers only for rooms that have geo data.
        // If a selected room disappeared, clear selection.
        if (_selected != null && !rooms.any((r) => r.code == _selected!.code)) {
          _selected = null;
        }
      });
    }
  }

  List<LobbyMarker> get _markers => _rooms
      .where((r) => r.lat != null && r.lon != null)
      .map((r) => LobbyMarker(
            lat: r.lat!,
            lon: r.lon!,
            code: r.code,
            boardSize: r.boardSize,
            playerCount: r.playerCount,
            maxPlayers: r.maxPlayers,
            country: r.country ?? '',
          ))
      .toList();

  @override
  Widget build(BuildContext context) {
    return _DialogShell(
      title: '// THE_WIRED.uplink',
      accent: _accent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Globe ─────────────────────────────────────────────────────
          SizedBox(
            height: 260,
            child: Stack(
              children: [
                RepaintBoundary(
                  child: GlobeWidget(
                    lobbies: _markers,
                    onMarkerTap: (m) => setState(() => _selected = m),
                  ),
                ),
                // "no geo lobbies" hint overlay
                if (_rooms.isNotEmpty && _markers.isEmpty)
                  const Center(
                    child: Text(
                      'NODES FOUND — GEO PENDING...',
                      style: TextStyle(
                          color: Color(0xFF00FFCC),
                          fontSize: 11,
                          fontFamily: 'monospace'),
                    ),
                  ),
                if (_rooms.isEmpty)
                  const Center(
                    child: Text(
                      'NO_OPEN_NODES_DETECTED',
                      style: TextStyle(
                          color: Color(0xFF00FFCC),
                          fontSize: 11,
                          fontFamily: 'monospace'),
                    ),
                  ),
              ],
            ),
          ),

          // ── Location Info Bar ────────────────────────────────────────
          Consumer(builder: (ctx, ref, _) {
            final loc = ref.watch(userLocationProvider).valueOrNull;
            return Container(
              margin: const EdgeInsets.symmetric(vertical: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: _accent.withValues(alpha: 0.3)),
                color: _accent.withValues(alpha: 0.05),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      loc != null
                          ? 'NODE_ORIGIN: ${loc.countryName} (${loc.casualIp})'
                          : 'NODE_ORIGIN: UNKNOWN',
                      style: TextStyle(
                        color: _accent.withValues(alpha: 0.85),
                        fontSize: 9,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  if (widget.onChangeLocation != null)
                    GestureDetector(
                      onTap: widget.onChangeLocation,
                      child: const Text(
                        '[CHANGE]',
                        style: TextStyle(
                          color: CyberpunkColors.cyan,
                          fontSize: 9,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
            );
          }),

          // ── Selected lobby info card ───────────────────────────────────
          if (_selected != null)
            _SelectedLobbyCard(
              marker: _selected!,
              onJack: () => widget.onJoin(_selected!.code),
              accent: _accent,
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                _rooms.isEmpty
                    ? 'SCANNING THE_WIRED...'
                    : 'TAP A NODE ON THE GLOBE TO JACK_IN',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: _accent.withValues(alpha: 0.7),
                    fontSize: 10,
                    fontFamily: 'monospace'),
              ),
            ),

          const Divider(color: Color(0xFF1E293B), height: 24),

          // ── Host controls ──────────────────────────────────────────────
          _dialogLabel('NETWORK_SCALE', _accent),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 9, label: Text('9×9')),
              ButtonSegment(value: 13, label: Text('13×13')),
              ButtonSegment(value: 19, label: Text('19×19')),
            ],
            selected: {_boardSize},
            onSelectionChanged: (s) => setState(() => _boardSize = s.first),
            style: _dialogSegStyle(_accent),
          ),
          const SizedBox(height: 12),
          _dialogLabel('ENTITIES', _accent),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 2, label: Text('2')),
              ButtonSegment(value: 3, label: Text('3')),
              ButtonSegment(value: 4, label: Text('4')),
            ],
            selected: {_maxPlayers},
            onSelectionChanged: (s) => setState(() => _maxPlayers = s.first),
            style: _dialogSegStyle(_accent),
          ),
          const SizedBox(height: 16),
          _dialogButton('OPEN_LAYER', _accent,
              () => widget.onHost(_boardSize, _maxPlayers)),
          const SizedBox(height: 8),
          _dialogButton('JACK_IN (MANUAL)', CyberpunkColors.cyan,
              () => widget.onJoin('')),
        ],
      ),
    );
  }
}

class _SelectedLobbyCard extends StatelessWidget {
  final LobbyMarker marker;
  final VoidCallback onJack;
  final Color accent;

  const _SelectedLobbyCard({
    required this.marker,
    required this.onJack,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final location = marker.country;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        border: Border.all(color: accent.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(6),
        color: accent.withValues(alpha: 0.08),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NODE :: ${marker.code}',
                  style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      fontFamily: 'monospace'),
                ),
                const SizedBox(height: 2),
                Text(
                  '${marker.boardSize}×${marker.boardSize}  '
                  '${marker.playerCount}/${marker.maxPlayers} entities'
                  '${location.isNotEmpty ? '  |  $location' : ''}',
                  style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 10,
                      fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onJack,
            style: TextButton.styleFrom(
              foregroundColor: CyberpunkColors.cyan,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              side: BorderSide(
                  color: CyberpunkColors.cyan.withValues(alpha: 0.5)),
              textStyle: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold),
            ),
            child: const Text('[JACK_IN]'),
          ),
        ],
      ),
    );
  }
}
