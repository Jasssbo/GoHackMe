part of '../wired_game_screen.dart';

class _HostLobbyPanel extends StatelessWidget {
  final String roomCode;
  final List<ConnectedPlayer> players;
  final int maxPlayers;
  final List<String> logLines;
  final bool canStart;
  final VoidCallback onStart;
  final VoidCallback onBack;

  const _HostLobbyPanel({
    required this.roomCode,
    required this.players,
    required this.maxPlayers,
    required this.logLines,
    required this.canStart,
    required this.onStart,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Back
            GestureDetector(
              onTap: onBack,
              child: Row(children: [
                const Icon(Icons.arrow_back_ios_new,
                    size: 12, color: Colors.white),
                const SizedBox(width: 6),
                Text('BACK',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontFamily: 'monospace')),
              ]),
            ),
            const SizedBox(height: 24),
            const Text(
              '// HOST_LOBBY',
              style: TextStyle(
                  color: _kIndigo,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 3,
                  fontFamily: 'monospace'),
            ),
            const SizedBox(height: 20),
            // Room code — big and copy-friendly
            const Text('ROOM_CODE',
                style: TextStyle(
                    color: CyberpunkColors.textDim,
                    fontSize: 8,
                    letterSpacing: 2,
                    fontFamily: 'monospace')),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                  border: Border.all(
                      color: _kIndigo.withValues(alpha: 0.55), width: 1.5)),
              child: Text(
                roomCode,
                style: const TextStyle(
                  color: CyberpunkColors.textPrimary,
                  fontSize: 32,
                  fontFamily: 'monospace',
                  letterSpacing: 8,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Share this code with other players.',
              style: TextStyle(
                  color: CyberpunkColors.textDim,
                  fontSize: 8,
                  fontFamily: 'monospace'),
            ),
            const SizedBox(height: 24),
            // Player list
            Text(
              'PLAYERS  ${players.length}/$maxPlayers',
              style: const TextStyle(
                  color: CyberpunkColors.textSecondary,
                  fontSize: 9,
                  letterSpacing: 2,
                  fontFamily: 'monospace'),
            ),
            const SizedBox(height: 8),
            ...players.map(
              (p) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                          color: _kIndigo, shape: BoxShape.circle)),
                  const SizedBox(width: 8),
                  Text(p.displayName,
                      style: const TextStyle(
                          color: CyberpunkColors.textPrimary,
                          fontSize: 11,
                          fontFamily: 'monospace')),
                ]),
              ),
            ),
            const Spacer(),
            // Log
            if (logLines.isNotEmpty)
              SizedBox(
                height: 60,
                child: ListView(
                  children: logLines.reversed
                      .take(6)
                      .map((l) => Text(l,
                          style: TextStyle(
                              color: terminalLogColor(
                                l,
                                normalColor: CyberpunkColors.textDim,
                              ),
                              fontSize: 8,
                              fontFamily: 'monospace')))
                      .toList(),
                ),
              ),
            const SizedBox(height: 16),
            // Start button
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: canStart ? onStart : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: canStart ? _kIndigo : _kIndigoDim,
                  foregroundColor: _kIndigoBg,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const RoundedRectangleBorder(),
                ),
                child: Text(
                  canStart
                      ? 'START_GAME  [${players.length}/$maxPlayers]'
                      : 'WAITING_FOR_PLAYERS...',
                  style: const TextStyle(
                      fontSize: 11, fontFamily: 'monospace', letterSpacing: 2),
                ),
              ),
            ),
            if (!canStart) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: onBack,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: CyberpunkColors.error,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: const RoundedRectangleBorder(),
                  ),
                  child: const Text(
                    '[ABORT]',
                    style: TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        letterSpacing: 2),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GuestWaitingPanel extends StatelessWidget {
  final String roomCode;
  final List<ConnectedPlayer> players;
  final List<String> logLines;
  final VoidCallback onBack;

  const _GuestWaitingPanel({
    required this.roomCode,
    required this.players,
    required this.logLines,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: onBack,
              child: Row(children: [
                const Icon(Icons.arrow_back_ios_new,
                    size: 12, color: Colors.white),
                const SizedBox(width: 6),
                Text('BACK',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontFamily: 'monospace')),
              ]),
            ),
            const SizedBox(height: 24),
            const Text(
              '// UPLINK_ESTABLISHED',
              style: TextStyle(
                  color: _kIndigo,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 3,
                  fontFamily: 'monospace'),
            ),
            const SizedBox(height: 6),
            Text('ROOM: $roomCode',
                style: const TextStyle(
                    color: CyberpunkColors.textSecondary,
                    fontSize: 10,
                    letterSpacing: 2,
                    fontFamily: 'monospace')),
            const SizedBox(height: 24),
            const Row(children: [
              SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                      color: _kIndigo, strokeWidth: 1.5)),
              SizedBox(width: 10),
              Text(
                'Waiting for host to start...',
                style: TextStyle(
                    color: CyberpunkColors.textSecondary,
                    fontSize: 10,
                    fontFamily: 'monospace'),
              ),
            ]),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: onBack,
                style: ElevatedButton.styleFrom(
                  backgroundColor: CyberpunkColors.error,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const RoundedRectangleBorder(),
                ),
                child: const Text(
                  '[ABORT]',
                  style: TextStyle(
                      fontSize: 11, fontFamily: 'monospace', letterSpacing: 2),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (players.isNotEmpty) ...[
              Text('PLAYERS',
                  style: TextStyle(
                      color: CyberpunkColors.textDim,
                      fontSize: 8,
                      letterSpacing: 2,
                      fontFamily: 'monospace')),
              const SizedBox(height: 8),
              ...players.map((p) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                              color: _kIndigo, shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Text(p.displayName,
                          style: const TextStyle(
                              color: CyberpunkColors.textPrimary,
                              fontSize: 11,
                              fontFamily: 'monospace')),
                    ]),
                  )),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shown when the Render.com server is in sleep mode and the service is
/// automatically retrying.  Displays an animated status and a cancel button.
class _WakingPanel extends StatefulWidget {
  final VoidCallback onBack;
  const _WakingPanel({required this.onBack});

  @override
  State<_WakingPanel> createState() => _WakingPanelState();
}

class _WakingPanelState extends State<_WakingPanel> {
  int _dots = 0;
  Timer? _anim;

  @override
  void initState() {
    super.initState();
    _anim = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (mounted) setState(() => _dots = (_dots + 1) % 4);
    });
  }

  @override
  void dispose() {
    _anim?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                    color: _kIndigo, strokeWidth: 1.5),
              ),
              const SizedBox(height: 22),
              Text(
                'WAKING_UP_SERVER${'.' * _dots}',
                style: const TextStyle(
                  color: _kIndigo,
                  fontSize: 13,
                  letterSpacing: 2,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'The server is spinning up from sleep mode.\nRetrying automatically — this takes ~30 s.',
                style: TextStyle(
                  color: CyberpunkColors.textSecondary,
                  fontSize: 9,
                  fontFamily: 'monospace',
                  height: 1.8,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 28),
              TextButton(
                onPressed: widget.onBack,
                child: const Text(
                  '< CANCEL',
                  style: TextStyle(
                    color: _kIndigoDim,
                    fontSize: 9,
                    fontFamily: 'monospace',
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class _Spinner extends StatelessWidget {
  final String label;
  final VoidCallback? onCancel;
  const _Spinner({required this.label, this.onCancel});

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    color: _kIndigo, strokeWidth: 1.5)),
            const SizedBox(height: 16),
            Text(label,
                style: const TextStyle(
                    color: _kIndigo,
                    fontSize: 10,
                    letterSpacing: 2,
                    fontFamily: 'monospace')),
            if (onCancel != null) ...[
              const SizedBox(height: 24),
              TextButton(
                onPressed: onCancel,
                child: const Text(
                  '< CANCEL',
                  style: TextStyle(
                    color: _kIndigoDim,
                    fontSize: 9,
                    fontFamily: 'monospace',
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
}
