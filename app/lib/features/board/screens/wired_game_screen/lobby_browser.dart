part of '../wired_game_screen.dart';

/// Guest join screen: live-refreshing room list + manual code entry.
class _LobbyBrowserScreen extends StatefulWidget {
  final Future<void> Function(String code) onJoin;
  final VoidCallback onBack;
  const _LobbyBrowserScreen({required this.onJoin, required this.onBack});

  @override
  State<_LobbyBrowserScreen> createState() => _LobbyBrowserScreenState();
}

class _LobbyBrowserScreenState extends State<_LobbyBrowserScreen> {
  final _codeCtrl = TextEditingController();
  List<WiredRoomInfo> _rooms = [];
  bool _loading = true;
  bool _joining = false;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final rooms = await WiredServerService.fetchOpenRooms();
    if (mounted) {
      setState(() {
        _rooms = rooms;
        _loading = false;
      });
    }
  }

  Future<void> _join(String code) async {
    if (code.isEmpty) return;
    setState(() {
      _joining = true;
    });
    await widget.onJoin(code);
    if (mounted) setState(() => _joining = false);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header ─────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Row(
              children: [
                IconButton(
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_ios_new, size: 14),
                  color: Colors.white,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
                const SizedBox(width: 12),
                const Text(
                  '// THE_WIRED — OPEN_CHANNELS',
                  style: TextStyle(
                    color: _kIndigo,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                    fontFamily: 'monospace',
                  ),
                ),
                const Spacer(),
                if (_loading)
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                        color: _kIndigoDim, strokeWidth: 1.5),
                  )
                else
                  GestureDetector(
                    onTap: () {
                      setState(() => _loading = true);
                      _refresh();
                    },
                    child:
                        const Icon(Icons.refresh, size: 16, color: _kIndigoDim),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              AppConfig.isWiredConfigured
                  ? 'SCANNING WIRED CHANNELS...'
                  : 'NO_SERVER_URL — run with --dart-define=WIRED_SERVER_URL=...',
              style: TextStyle(
                color: AppConfig.isWiredConfigured
                    ? CyberpunkColors.textDim
                    : CyberpunkColors.error,
                fontSize: 8,
                fontFamily: 'monospace',
                letterSpacing: 1.2,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child:
                Container(height: 1, color: _kIndigo.withValues(alpha: 0.18)),
          ),

          // ── Room list ──────────────────────────────────────────────────
          Expanded(
            child: _rooms.isEmpty && !_loading
                ? Center(
                    child: Text(
                      'NO_OPEN_CHANNELS_FOUND\nBe the first to host.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: CyberpunkColors.textDim,
                        fontSize: 10,
                        fontFamily: 'monospace',
                        height: 1.9,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                    itemCount: _rooms.length,
                    separatorBuilder: (_, __) => Container(
                      height: 1,
                      color: _kIndigo.withValues(alpha: 0.10),
                    ),
                    itemBuilder: (_, i) => _RoomRow(
                      room: _rooms[i],
                      onJoin: _joining ? null : () => _join(_rooms[i].code),
                    ),
                  ),
          ),

          // ── Manual code entry ──────────────────────────────────────────
          Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border.all(color: _kIndigo.withValues(alpha: 0.28)),
              color: _kIndigoBg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'MANUAL UPLINK — enter ROOM_CODE',
                  style: TextStyle(
                    color: _kIndigoDim,
                    fontSize: 8,
                    fontFamily: 'monospace',
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _codeCtrl,
                        style: const TextStyle(
                          color: CyberpunkColors.textPrimary,
                          fontSize: 18,
                          fontFamily: 'monospace',
                          letterSpacing: 4,
                        ),
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 8,
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: 'ABCD12',
                          hintStyle: TextStyle(
                            color: CyberpunkColors.textDim,
                            fontSize: 18,
                            fontFamily: 'monospace',
                            letterSpacing: 4,
                          ),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    _joining
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                color: _kIndigo, strokeWidth: 1.5),
                          )
                        : TextButton(
                            onPressed: () =>
                                _join(_codeCtrl.text.trim().toUpperCase()),
                            style: TextButton.styleFrom(
                              foregroundColor: _kIndigoBg,
                              backgroundColor: _kIndigo,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 10),
                            ),
                            child: const Text(
                              'CONNECT',
                              style: TextStyle(
                                  fontSize: 10, fontFamily: 'monospace'),
                            ),
                          ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomRow extends StatelessWidget {
  final WiredRoomInfo room;
  final VoidCallback? onJoin;
  const _RoomRow({required this.room, required this.onJoin});

  @override
  Widget build(BuildContext context) {
    final full = room.playerCount >= room.maxPlayers;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          // Code
          Text(
            room.code,
            style: const TextStyle(
              color: CyberpunkColors.textPrimary,
              fontSize: 14,
              fontFamily: 'monospace',
              letterSpacing: 2,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 16),
          // Board size tag
          _Tag('${room.boardSize}×${room.boardSize}', CyberpunkColors.cyanDim),
          const SizedBox(width: 8),
          if (room.reconnecting) ...[
            _Tag('IN_PROGRESS', CyberpunkColors.warning),
            const SizedBox(width: 6),
          ] else ...[
            // Player pips
            Row(
              children: List.generate(
                  room.maxPlayers,
                  (i) => Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < room.playerCount
                                ? _kIndigo
                                : _kIndigo.withValues(alpha: 0.22),
                          ),
                        ),
                      )),
            ),
            const SizedBox(width: 6),
            Text(
              '${room.playerCount}/${room.maxPlayers}',
              style: TextStyle(
                color: full
                    ? CyberpunkColors.error
                    : CyberpunkColors.textSecondary,
                fontSize: 9,
                fontFamily: 'monospace',
              ),
            ),
          ],
          const Spacer(),
          if (room.reconnecting)
            TextButton(
              onPressed: onJoin,
              style: TextButton.styleFrom(
                foregroundColor: _kIndigoBg,
                backgroundColor: onJoin != null
                    ? CyberpunkColors.warning
                    : CyberpunkColors.warning.withValues(alpha: 0.4),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('RECONNECT',
                  style: TextStyle(fontSize: 9, fontFamily: 'monospace')),
            )
          else if (!full)
            TextButton(
              onPressed: onJoin,
              style: TextButton.styleFrom(
                foregroundColor: _kIndigoBg,
                backgroundColor: onJoin != null ? _kIndigo : _kIndigoDim,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('JOIN',
                  style: TextStyle(fontSize: 9, fontFamily: 'monospace')),
            )
          else
            _Tag('FULL', CyberpunkColors.error),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  final String text;
  final Color color;
  const _Tag(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Text(
          text,
          style: TextStyle(
              color: color,
              fontSize: 8,
              fontFamily: 'monospace',
              letterSpacing: 1),
        ),
      );
}
