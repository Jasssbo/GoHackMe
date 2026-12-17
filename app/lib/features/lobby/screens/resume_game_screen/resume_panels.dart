part of '../resume_game_screen.dart';

class _ResumeBootScreen extends StatelessWidget {
  final String label;
  final VoidCallback? onCancel;

  const _ResumeBootScreen({
    this.label = 'ESTABLISHING_UPLINK...',
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
                color: CyberpunkColors.cyan, strokeWidth: 1.5),
            const SizedBox(height: 16),
            Text(
              label,
              style: const TextStyle(
                color: CyberpunkColors.cyanDim,
                fontSize: 10,
                letterSpacing: 2,
                fontFamily: 'monospace',
              ),
            ),
            if (onCancel != null) ...[
              const SizedBox(height: 24),
              TextButton(
                onPressed: onCancel,
                child: const Text(
                  '< CANCEL',
                  style: TextStyle(
                    color: CyberpunkColors.cyanDim,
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

class _ResumeWaitingPanel extends StatelessWidget {
  final SavedGame save;
  final String roomCode;
  final int connectedCount;
  final VoidCallback onBack;

  const _ResumeWaitingPanel({
    required this.save,
    required this.roomCode,
    required this.connectedCount,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final totalPlayers = save.state.players.length;
    final needed = totalPlayers - connectedCount;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '// RESTORE_SESSION',
              style: TextStyle(
                color: CyberpunkColors.cyan,
                fontSize: 16,
                letterSpacing: 3,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              save.label,
              style: const TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 9,
                letterSpacing: 1.5,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 24),
            Container(
              height: 1,
              color: CyberpunkColors.cyanDim.withValues(alpha: 0.18),
            ),
            const SizedBox(height: 20),
            const Text(
              'ROOM_CODE:',
              style: TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 9,
                letterSpacing: 2,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 4),
            Text(
              roomCode,
              style: const TextStyle(
                color: CyberpunkColors.magenta,
                fontSize: 28,
                letterSpacing: 8,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              needed > 0
                  ? 'Waiting for $needed more ${needed == 1 ? 'player' : 'players'} to reconnect...'
                  : 'All players connected — restoring game...',
              style: const TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 10,
                letterSpacing: 1,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Original players:  ${save.state.players.map((p) => p.displayName).join('  ·  ')}',
              style: TextStyle(
                color: CyberpunkColors.cyanDim.withValues(alpha: 0.70),
                fontSize: 8.5,
                fontFamily: 'monospace',
                letterSpacing: 0.5,
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: onBack,
              child: const Text(
                '< BACK_TO_LOBBY',
                style: TextStyle(
                  color: CyberpunkColors.textDim,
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
}

class _ResumeGameOverPanel extends StatelessWidget {
  final GameState state;
  final List<String> logLines;
  final VoidCallback onBack;

  const _ResumeGameOverPanel({
    required this.state,
    this.logLines = const [],
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final scores = Scorer.areaScore(state.board);

    final playerScores = [
      for (int i = 0; i < state.players.length; i++)
        (
          player: state.players[i],
          score: (scores[StoneColor.fromIndex(i)] ?? 0) +
              (state.captureCount[state.players[i].id] ?? 0),
        ),
    ];
    playerScores.sort((a, b) => b.score.compareTo(a.score));
    final winner = playerScores.isNotEmpty ? playerScores.first : null;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: context.s(420)),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF050D15),
            border: Border.all(color: CyberpunkColors.cyanDim, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: CyberpunkColors.cyan.withValues(alpha: 0.15),
                blurRadius: 16,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '╔══ GAME_OVER.log ══╗',
                style: TextStyle(
                  color: CyberpunkColors.cyan,
                  fontSize: 15,
                  letterSpacing: 2,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              if (winner != null) ...[
                Text(
                  '>> WINNER: ${winner.player.displayName}',
                  style: const TextStyle(
                    color: CyberpunkColors.green,
                    fontSize: 13,
                    letterSpacing: 1.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                ...playerScores.map(
                  (ps) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Text(
                          '   ${ps.player.displayName.padRight(14)}',
                          style: TextStyle(
                            color: ps == winner
                                ? Colors.white
                                : CyberpunkColors.textSecondary,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${ps.score.toString().padLeft(4)} PTS',
                          style: TextStyle(
                            color: ps == winner
                                ? CyberpunkColors.amber
                                : CyberpunkColors.textDim,
                            fontSize: 11,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (logLines.isNotEmpty) ...[
                const SizedBox(height: 20),
                const Text(
                  '// TERMINAL_LOGS',
                  style: TextStyle(
                    color: CyberpunkColors.cyanDim,
                    fontSize: 9,
                    letterSpacing: 2,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  color: const Color(0xFF030810),
                  height: 80,
                  child: ListView(
                    reverse: true,
                    children: logLines.reversed
                        .take(6)
                        .map(
                          (l) => Text(
                            l,
                            style: TextStyle(
                              color: terminalLogColor(
                                l,
                                normalColor: CyberpunkColors.green
                                    .withValues(alpha: 0.75),
                              ),
                              fontSize: 8.5,
                              fontFamily: 'monospace',
                              height: 1.4,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D2535),
                    side: const BorderSide(color: CyberpunkColors.cyan),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: onBack,
                  child: const Text(
                    '< BACK_TO_LOBBY',
                    style: TextStyle(
                      color: CyberpunkColors.cyan,
                      fontSize: 11,
                      letterSpacing: 2,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResumeErrorPanel extends StatelessWidget {
  final String message;
  final VoidCallback onBack;

  const _ResumeErrorPanel({required this.message, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'RESTORE_FAILED',
              style: TextStyle(
                color: CyberpunkColors.error,
                fontSize: 16,
                letterSpacing: 3,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: const TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 10,
                fontFamily: 'monospace',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: onBack,
              child: const Text('< BACK_TO_LOBBY'),
            ),
          ],
        ),
      ),
    );
  }
}
