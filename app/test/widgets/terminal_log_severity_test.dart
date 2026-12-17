import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gohackme/core/theme/cyberpunk_colors.dart';
import 'package:gohackme/core/theme/xp_luna_theme.dart';
import 'package:gohackme/features/board/widgets/layout/terminal_hud_widget.dart';

void main() {
  group('classifyTerminalLogLine & terminalLogColor', () {
    test('classifies suicide and gameplay rule errors as warning (yellow)', () {
      const warningLines = [
        'ERR: SUICIDE_NOT_ALLOWED',
        '[19:22:01] ACTION_ERROR: SUICIDE_NOT_ALLOWED',
        '[19:22:01] ERROR: SUICIDE_NOT_ALLOWED',
        '[19:22:01] SERVER_ERROR: SUICIDE_NOT_ALLOWED',
        'ERR: WORM_WOULD_SUICIDE',
        'ERR: HONEYPOT_WOULD_SUICIDE',
        '[19:22:02] ERROR: KO_VIOLATION',
        'ERR: INTERSECTION_OCCUPIED',
        '[19:22:03] SERVER_ERROR: NOT_YOUR_TURN',
        'ERR: INSUFFICIENT_SUBNETS',
        '[19:22:04] ERROR: MITM_ALREADY_ACTIVE',
      ];

      for (final line in warningLines) {
        expect(
          classifyTerminalLogLine(line),
          TerminalLogSeverity.warning,
          reason: 'Expected warning severity for "$line"',
        );
        expect(
          terminalLogColor(line, normalColor: CyberpunkColors.green),
          XpLunaColors.consoleYellow,
          reason: 'Expected yellow color for "$line"',
        );
      }
    });

    test('classifies connection failures and player disconnections as fatal (red)',
        () {
      const fatalLines = [
        '[19:22:05] PLAYER_DISCONNECTED: Bob',
        '[19:22:05] >> SIGNAL_LOST :: Bob DISCONNECTED',
        '[19:22:05] PLAYER_LEFT: Bob',
        '[19:22:05] PLAYER_LEFT_LOBBY: 550e8400-e29b-41d4-a716-446655440902',
        '[19:22:06] DISCONNECTED',
        '[19:22:06] DISCONNECTED — RECONNECTING...',
        '[19:22:07] ERROR: CONNECTION_FAILED',
        '[19:22:07] ERROR: SERVER_DISCONNECTED',
        '[19:22:07] ERROR: HOST_DISCONNECTED',
        '[19:22:07] ERROR: ROOM_CLOSED',
        '[19:22:07] ERROR: INVALID_RECONNECT_TOKEN',
        '[19:22:08] WS_ERROR: WebSocketChannelException',
        '[19:22:08] TCP_ERROR: SocketException — RECONNECTING...',
        '[19:22:09] RECONNECT_TIMEOUT: p2 — slot permanently closed',
        '[19:22:09] PING_TIMEOUT: p2',
        '[19:22:09] >> AUTO_SKIP :: Bob OFFLINE',
      ];

      for (final line in fatalLines) {
        expect(
          classifyTerminalLogLine(line),
          TerminalLogSeverity.fatal,
          reason: 'Expected fatal severity for "$line"',
        );
        expect(
          terminalLogColor(line, normalColor: CyberpunkColors.green),
          XpLunaColors.noirNeonRed,
          reason: 'Expected red color for "$line"',
        );
      }
    });

    test('keeps normal gameplay, player joins, and chat lines normal (green)',
        () {
      const normalLines = [
        '[19:22:00] PLAYER_JOINED: Bob',
        '[19:22:00] PLAYER_RECONNECTED: Bob',
        '[19:22:00] UPLINK_ESTABLISHED',
        '[19:22:00] HOST_READY port=41234 ROOM:ABCD1234',
        '[19:22:01] NODE_PLACED (3,3)',
        '>> LOCAL GAME STARTED 9x9  [1v1]',
        '[19:22:02] CHAT>Bob>SUICIDE_NOT_ALLOWED DISCONNECTED ERROR',
      ];

      for (final line in normalLines) {
        expect(
          classifyTerminalLogLine(line),
          TerminalLogSeverity.normal,
          reason: 'Expected normal severity for "$line"',
        );
        expect(
          terminalLogColor(line, normalColor: CyberpunkColors.green),
          CyberpunkColors.green,
          reason: 'Expected green color for "$line"',
        );
      }
    });
  });

  group('GameTerminalLog widget colors', () {
    testWidgets(
        'renders suicide error in yellow, player disconnect in red, and join/move in green',
        (tester) async {
      const joinLine = '[12:00:00] PLAYER_JOINED: Bob';
      const moveLine = '[12:00:01] NODE_PLACED D4';
      const suicideLine = '[12:00:02] ERROR: SUICIDE_NOT_ALLOWED';
      const disconnectLine = '[12:00:03] PLAYER_DISCONNECTED: Bob';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 260,
              height: 220,
              child: GameTerminalLog(
                lines: [
                  joinLine,
                  moveLine,
                  suicideLine,
                  disconnectLine,
                ],
              ),
            ),
          ),
        ),
      );

      final disconnectText = tester.widget<Text>(find.text(disconnectLine));
      final suicideText = tester.widget<Text>(find.text(suicideLine));
      final moveText = tester.widget<Text>(find.text(moveLine));
      final joinText = tester.widget<Text>(find.text(joinLine));

      expect(disconnectText.style?.color, XpLunaColors.noirNeonRed);
      expect(suicideText.style?.color, XpLunaColors.consoleYellow);
      expect(
        (moveText.style!.color!.toARGB32()) & 0x00FFFFFF,
        CyberpunkColors.green.toARGB32() & 0x00FFFFFF,
      );
      expect(
        (joinText.style!.color!.toARGB32()) & 0x00FFFFFF,
        CyberpunkColors.green.toARGB32() & 0x00FFFFFF,
      );
    });
  });
}
