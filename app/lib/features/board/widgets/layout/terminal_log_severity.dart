import 'package:flutter/material.dart';

import '../../../../core/theme/xp_luna_theme.dart';

/// Severity bucket for terminal log lines across HUD and lobby/game-over views.
enum TerminalLogSeverity {
  /// Normal gameplay events, status notices, and normal player joins (green).
  normal,

  /// Non-fatal gameplay, Go-rule, or attack validation rejections such as
  /// suicide moves, ko violations, occupied nodes, or insufficient subnets (yellow).
  warning,

  /// Fatal connection/room failures and player disconnections (red).
  fatal,
}

/// Fatal connection failure and player disconnection substrings (matched against
/// the uppercased log content after stripping any leading `[HH:MM:SS]` stamp).
const List<String> _kFatalLogTokens = [
  // Player disconnections & connection drops
  'DISCONNECTED',
  'SIGNAL_LOST',
  'PLAYER_LEFT',
  'LAUNCH_ABORTED',
  'RECONNECT_TIMEOUT',
  'RECONNECT_ATTEMPT',
  'RECONNECTING',
  'PING_TIMEOUT',
  'JOIN_TIMEOUT',
  'HOST_TIMEOUT',
  'OFFLINE',
  'LAST_ENTITY_STANDING',
  // Connection, socket, room & protocol failures
  'CONNECTION_FAILED',
  'CONNECT_FAILED',
  'HOST_START_FAILED',
  'WS_ERROR',
  'TCP_ERROR',
  'SEND_ERROR',
  'TCP_OVERFLOW',
  'SOCKET_CAP',
  'SERVER_FULL',
  'TOO_MANY_CONNECTIONS',
  'TOO_MANY_ROOMS',
  'ROOM_CLOSED',
  'ROOM_NOT_FOUND',
  'ROOM_FULL',
  'VERSION_MISMATCH',
  'INVALID_RECONNECT_TOKEN',
  'DUPLICATE_PLAYER_ID',
  'ALREADY_CONNECTED',
  'INVALID_PLAYER_ID_FORMAT',
  'MISSING_PLAYER_ID_OR_ROOM_ID',
  'JOIN_ROOM_FIRST',
  'INVALID_SERVER_URL',
  'INSECURE_SERVER_URL',
  'HOST_MESSAGE_TOO_LARGE',
  'MESSAGE_TOO_LARGE',
  'STATE_PARSE_ERROR',
  'INVALID_JSON',
  'UNKNOWN_ERROR',
];

/// Non-fatal gameplay, move, attack, and restore validation rejection tokens.
const List<String> _kGameplayWarningTokens = [
  'SUICIDE_NOT_ALLOWED',
  'WORM_WOULD_SUICIDE',
  'SUICIDE',
  'KO_VIOLATION',
  'INTERSECTION_OCCUPIED',
  'POSITION_OCCUPIED',
  'INTERSECTION_BLOCKED',
  'OUT_OF_BOUNDS',
  'POSITION_OUT_OF_BOUNDS',
  'POSITION_REQUIRED',
  'INVALID_COORDINATES',
  'NOT_YOUR_TURN',
  'DDOS_ACTIVE',
  'NOT_IN_HIJACK_PHASE',
  'NO_HIJACK_EFFECT_FOUND',
  'NOT_IN_ATTACK_PHASE',
  'CANNOT_ATTACK_SELF',
  'TARGET_PLAYER_NOT_FOUND',
  'INSUFFICIENT_SUBNETS',
  'NO_ENEMY_STONE_AT_POSITION',
  'HONEYPOT_WOULD_SUICIDE',
  'MITM_ALREADY_ACTIVE',
  'BACKDOOR_ALREADY_ACTIVE',
  'GAME_NOT_STARTED',
  'GAME_ALREADY_STARTED',
  'NOT_ENOUGH_PLAYERS',
  'INVALID_ATTACK_PAYLOAD',
  'UNKNOWN_ACTION',
  'NOT_HOST',
  'RESTORE_ALREADY_SEEDED',
  'INVALID_RESTORE_PAYLOAD',
  'INVALID_RESTORE_STATE',
  'INVALID_HOST_SLOT',
  'NOT_A_RESTORE_ROOM',
  'MISSING_SLOT_INDEX',
  'INVALID_SLOT',
  'SLOT_ALREADY_CLAIMED',
  'ALREADY_CLAIMED_SLOT',
  'NOT_IN_ROOM',
  'RATE_LIMITED',
  'CHAT_RATE_LIMITED',
];

/// Strips an optional leading `[HH:MM]` or `[HH:MM:SS]` timestamp prefix.
String stripTerminalLogTimestamp(String rawLine) {
  if (rawLine.startsWith('[')) {
    final idx = rawLine.indexOf('] ');
    if (idx > 0 && idx <= 12) {
      return rawLine.substring(idx + 2).trimLeft();
    }
  }
  return rawLine.trimLeft();
}

/// Classifies [rawLine] into [TerminalLogSeverity.normal], [warning], or [fatal].
TerminalLogSeverity classifyTerminalLogLine(String rawLine) {
  final content = stripTerminalLogTimestamp(rawLine);
  if (content.isEmpty || content.startsWith('CHAT>')) {
    return TerminalLogSeverity.normal;
  }

  final upper = content.toUpperCase();

  for (final token in _kFatalLogTokens) {
    if (upper.contains(token)) {
      return TerminalLogSeverity.fatal;
    }
  }

  if (upper.startsWith('ERR:') ||
      upper.startsWith('ACTION_ERROR:') ||
      upper.startsWith('ATTACK_PARSE_ERROR:') ||
      upper.startsWith('RESTORE_ERROR:')) {
    return TerminalLogSeverity.warning;
  }

  for (final token in _kGameplayWarningTokens) {
    if (upper.contains(token)) {
      return TerminalLogSeverity.warning;
    }
  }

  if (upper.startsWith('ERROR:') ||
      upper.startsWith('SERVER_ERROR:') ||
      upper.startsWith('INVALID_PAYLOAD') ||
      upper.contains('ERROR:')) {
    return TerminalLogSeverity.fatal;
  }

  return TerminalLogSeverity.normal;
}

/// Resolves the console text color for [rawLine]:
/// - [TerminalLogSeverity.warning] → [warningColor] (`XpLunaColors.consoleYellow`)
/// - [TerminalLogSeverity.fatal]   → [fatalColor] (`XpLunaColors.noirNeonRed`)
/// - [TerminalLogSeverity.normal]  → [normalColor]
Color terminalLogColor(
  String rawLine, {
  required Color normalColor,
  Color warningColor = XpLunaColors.consoleYellow,
  Color fatalColor = XpLunaColors.noirNeonRed,
}) {
  return switch (classifyTerminalLogLine(rawLine)) {
    TerminalLogSeverity.warning => warningColor,
    TerminalLogSeverity.fatal => fatalColor,
    TerminalLogSeverity.normal => normalColor,
  };
}
