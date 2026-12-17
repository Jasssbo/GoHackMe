/// Pure command parser and static knowledge base for the NAVI terminal.
///
/// Extracted from `NaviTerminalScreen` so command parsing and documentation
/// parity with `go_engine` can be unit-tested independently of Flutter widgets.
library;

// ── Static terminal copy ──────────────────────────────────────────────────

const List<String> naviGreeting = [
  '> NAVI PROTOCOL v7.1 — CONNECTING...',
  '> CARRIER SIGNAL: DETECTED.',
  '> WIRED HANDSHAKE: COMPLETE.',
  '> ENTITY LINK: ESTABLISHED.',
  '',
  '  No matter where you are,',
  '  everyone is always connected.',
  '',
  '  I am NAVI. I am your guide to the Wired.',
  '  You are holding a protocol — Go,',
  '  played as a conflict between entities across the network.',
  '  The board is real. The attacks are real.',
  '  The separation between game and network is an illusion.',
  '',
  '  Type [help] if you feel lost.',
  '  Type [exit] to jack out.',
  '',
];

const Map<String, List<String>> naviResponses = {
  'help': [
    '> AVAILABLE QUERIES:',
    '',
    '  [1]        — what is GoHackMe?',
    '  [2]        — how do i play?',
    '  [3]        — what are the attacks?',
    '  [4]        — how do i play with others?',
    '  [demo]     — guided sandbox: rules, captures & every hack',
    '  [location] — set/view Wired map location (location <country>)',
    '  [lang]     — language settings (lang en/es/ja/zh)',
    '  [perf]     — GPU performance mode (perf high/save)',
    '  [gfx]      — switch visual preset (gfx preset retro/austerity)',
    '  [privacy]  — view zero-data privacy policy',
    '  [lain]     — what is the wired?',
    '  [tos]      — terms of service / legal protocol',
    '  [credits]  — licence, source code & font credits',
    '',
  ],
  '1': [
    '> LOADING: PROTOCOL_CONTEXT...',
    '',
    '  GoHackMe exists on two layers simultaneously.',
    '',
    '  THE WIRED — the substrate:',
    '  The Wired is the network beneath the network.',
    '  The place where consciousness, data, and identity dissolve into one.',
    '  It predates the internet. It predates language.',
    '  It is where this game is played.',
    '',
    '  THE BOARD — the protocol:',
    '  Go is the oldest strategy game on Earth.',
    '  Entities alternate placing stones on a grid,',
    '  claiming territory by surrounding it.',
    '  No randomness. No hidden information. Infinite depth.',
    '  Each intersection is a node.',
    '  Each group of stones, a subnet.',
    '  Capture or be captured.',
    '',
    '  THE HACKS — the breach:',
    '  You earn subnets by controlling the board.',
    '  Spend them to run attack scripts against opponents.',
    '  DDOS. WORM. BACKDOOR. PSYCHE.',
    '  Defend your firewall. Breach theirs.',
    '  The board is both the game and the battlefield.',
    '',
  ],
  '2': [
    '> LOADING: RULESET_v7.1...',
    '',
    '  Standard Go with a hacker layer on top.',
    '',
    '  CORE RULES:',
    '  • Entities alternate placing stones on intersections.',
    '  • A group with no empty adjacent points (liberties)',
    '    is captured and removed from the board.',
    '  • You cannot recreate a previous board state (superko).',
    '  • PASS ends your turn.',
    '  • Two consecutive passes end the game.',
    '',
    '  BOARD SIZES:',
    '  • 9×9  — fast. aggressive. good for learning.',
    '  • 13×13 — medium depth.',
    '  • 19×19 — full protocol. the real Wired.',
    '',
    '  PLAYERS: 2 to 4 entities per session.',
    '',
    '  SCORING (area / Chinese rules):',
    '  Count your stones + empty intersections you fully surround.',
    '  Most territory wins.',
    '',
    '  SUBNETS:',
    '  • +1 SN each turn automatically.',
    '  • +1 SN for placing on a star point (hoshi).',
    '  • +1 SN per enemy stone captured.',
    '  Subnets fund your attacks. Hoard them wisely.',
    '',
    '  TURN TIMER:',
    '  Each entity has 15 seconds per turn.',
    '  Exceed it and the system will auto-skip your turn.',
    '  The Wired waits for no one.',
    '',
  ],
  '3': [
    '> LOADING: ATTACK_CODEX_v7.1...',
    '',
    '  All attacks are executed during the attack phase,',
    '  before you place your stone.',
    '  You may chain multiple attacks in one turn.',
    '',
    '  BACKDOOR.sh      — 3 SN',
    '  Self-exploit. Place 2 stones this turn instead of 1.',
    '',
    '  PATCH.sh         — 3 SN',
    '  Apply security patch. Block next incoming attack (except PSYCHE). Stacks.',
    '',
    '  WORM.sh          — 4 SN',
    '  Inject worm. Overwrite one enemy stone with yours.',
    '  Target a specific enemy stone on the board.',
    '',
    '  TROJAN.sh        — 5 SN',
    '  Deploy trojan. Steal half their subnets.',
    '  You gain what they lose.',
    '',
    '  KNIGHTS_EYE.sh   — 6 SN',
    '  Deploy trap on your own stone.',
    '  If that stone is captured, it reclaims itself',
    '  and captures all adjacent enemy stones.',
    '',
    '  DDOS.sh          — 7 SN',
    '  Flood target node. Target skips next placement.',
    '',
    '  MITM.sh          — 8 SN',
    '  Hijack next turn. You place the enemy\'s stone.',
    '  They skip their attack phase.',
    '',
    '  PSYCHE.sh        — 10 SN',
    '  Initiate countdown protocol.',
    '  For 25 seconds all enemies must act within 5 seconds',
    '  or be auto-skipped. Bypasses PATCH.sh shields.',
    '  Use when you\'re winning. Make them panic.',
    '',
  ],
  '4': [
    '> LOADING: NETWORK_PROTOCOLS...',
    '',
    '  Three ways to run a session:',
    '',
    '  CLOSED_CIRCUIT — solo:',
    '  • 1v1 to 1v3 against local bot entities.',
    '  • No network required.',
    '  • LAYER_1 — beginner bot. forgiving.',
    '  • LAYER_2 — intermediate bot. captures & defends.',
    '  • LAYER_3 — advanced bot. evaluates territory & chains hacks.',
    '  • Full attack system active.',
    '  • 15-second turn timer enforced.',
    '',
    '  LOCAL_WIRED — LAN:',
    '  • All entities must share the same local network.',
    '  • One entity opens a LAYER (TCP server on their device).',
    '  • Others are discovered automatically — no IPs needed.',
    '  • 2 to 4 players. 15-second turn timer.',
    '  • Zero latency. Fully isolated from the internet.',
    '',
    '  THE_WIRED — online:',
    '  • Connects to a remote server over WebSocket.',
    '  • One entity opens a LAYER and receives a room code.',
    '  • Share the code. Others jack in with it.',
    '  • 2 to 4 players. 15-second turn timer.',
    '  • Works anywhere. The Wired has no walls.',
    '',
  ],
  'lain': [
    '> ACCESSING: /lain/iwakura.log',
    '',
    '  Present day. Present time.',
    '',
    '  MESSAGE FROM: Chisa Yomoda',
    '',
    '  "...I have only given up my body..."',
    '  "...I can use this system to explain to you..."',
    '  "...that I am still alive..."',
    '  "...Here, there is a God."',
    '',
  ],
  'tos': [
    '> LOADING: LEGAL_PROTOCOL_v1.0...',
    '',
    '  TERMS OF SERVICE — GoHackMe',
    '  Last updated: 2026',
    '',
    '  — ACCEPTANCE —',
    '  By jacking in you agree to these terms.',
    '  If you do not agree, jack out now.',
    '',
    '  — THE SOFTWARE —',
    '  GoHackMe is provided free of charge, as-is.',
    '  It is free software under the GNU AGPL v3 or later:',
    '  you may copy, change and share it under that licence.',
    '  Type [credits] for licences and font credits.',
    '  No warranty is expressed or implied.',
    '  We are not liable for any damages arising from use.',
    '',
    '  — ONLINE MULTIPLAYER (THE WIRED) —',
    '  The Wired mode transmits your display name and',
    '  self-reported country node location. No third-party',
    '  IP-API services are ever pinged.',
    '  All server room data is erased within 2 hours.',
    '',
    '  — CHAT —',
    '  In-game chat is visible to all entities in your room.',
    '  You agree not to transmit:',
    '  • Hate speech or harassment of any kind.',
    '  • Personal data of others without their consent.',
    '  • Content that is illegal in your jurisdiction.',
    '  We reserve the right to block entities who violate',
    '  these rules without prior notice.',
    '',
    '  — USER CONTENT —',
    '  Display names and chat messages are user-generated.',
    '  You are solely responsible for what you transmit.',
    '  Basic automated filtering is applied on The Wired,',
    '  and you can mute chat or block/report entities',
    '  directly from the in-game terminal.',
    '',
    '  — CHILDREN —',
    '  GoHackMe is rated 12+.',
    '  Do not use The Wired mode if you are under 13 (US)',
    '  or under 16 (EU) without parental consent.',
    '',
    '  — CHANGES —',
    '  These terms may be updated at any time.',
    '  Continued use after an update means acceptance.',
    '',
    '  — GOVERNING LAW —',
    '  These terms are governed by applicable local law.',
    '  Disputes shall be resolved in your jurisdiction.',
    '',
    '  — PUBLIC LEGAL & PRIVACY PROTOCOL —',
    '  Public Web Privacy Policy:',
    '  https://jasssbo.github.io/GoHackMe/privacy.html',
    '',
    '  — CONTACT & ISSUES —',
    '  To report a violation, request data purge, or open an issue:',
    '  https://github.com/Jasssbo/GoHackMe_Flutter',
    '',
    '  End of protocol. The Wired remembers.',
    '',
  ],
  'credits': [
    '> LOADING: CREDITS_MANIFEST...',
    '',
    '  — GOHACKME —',
    '  Copyright (C) 2024-2026 GoHackMe Contributors.',
    '  Free software: GNU Affero General Public License,',
    '  version 3 or later. No warranty.',
    '  Source: https://github.com/Jasssbo/GoHackMe_Flutter',
    '  Licence: https://www.gnu.org/licenses/agpl-3.0.html',
    '',
    '  — FONTS —',
    '  Share Tech Mono, by Carrois Type Design',
    '  SIL Open Font License 1.1',
    '',
    '  WindowsXPlike A (XpSans), by Veika And Morie',
    '  https://fontstruct.com/fontstructions/show/2827659',
    '  CC BY-SA 3.0:',
    '  https://creativecommons.org/licenses/by-sa/3.0/',
    '',
    '  Windows XP Title Window (XpTitle), by mariofan864',
    '  https://fontstruct.com/fontstructions/show/2777931',
    '  SIL Open Font License 1.1',
    '',
    '  Fonts are bundled unmodified, with their licence files.',
    '',
  ],
};

// ── Command AST ───────────────────────────────────────────────────────────

sealed class NaviCommand {
  const NaviCommand();
}

final class NaviExitCommand extends NaviCommand {
  const NaviExitCommand();
}

final class NaviPrivacyCommand extends NaviCommand {
  const NaviPrivacyCommand();
}

/// Opens the interactive DEMO_PROTOCOL tutorial (`demo` / `tutorial`).
final class NaviDemoCommand extends NaviCommand {
  const NaviDemoCommand();
}

final class NaviLocationCommand extends NaviCommand {
  /// Null when the user asked to view current location (`location`).
  final String? query;
  const NaviLocationCommand(this.query);
}

final class NaviLangCommand extends NaviCommand {
  /// Null when the user asked to list supported languages (`lang`).
  final String? code;
  const NaviLangCommand(this.code);
}

final class NaviPerfCommand extends NaviCommand {
  /// Null when the user asked to view current performance mode (`perf`).
  final String? modeCode;
  const NaviPerfCommand(this.modeCode);
}

final class NaviGfxCommand extends NaviCommand {
  /// Subcommand (`preset`, or a preset name shorthand like `austerity`).
  final String? subcommand;

  /// Optional argument value (the preset name after `preset`).
  final String? value;

  const NaviGfxCommand(this.subcommand, this.value);
}

final class NaviStaticResponseCommand extends NaviCommand {
  final String key;
  final List<String> lines;
  const NaviStaticResponseCommand(this.key, this.lines);
}

final class NaviUnknownCommand extends NaviCommand {
  final String input;
  const NaviUnknownCommand(this.input);
}

/// Parses a raw NAVI terminal input string into a typed [NaviCommand].
NaviCommand parseNaviCommand(String rawInput) {
  final raw = rawInput.trim().toLowerCase();
  if (raw.isEmpty) return const NaviUnknownCommand('');

  if (raw == 'exit') return const NaviExitCommand();
  if (raw == 'privacy') return const NaviPrivacyCommand();
  if (raw == 'demo' || raw == 'tutorial') return const NaviDemoCommand();

  final parts = raw.split(RegExp(r'\s+'));
  final head = parts.first;

  if (head == 'location' || head == 'loc') {
    final query = parts.length > 1 ? parts.sublist(1).join(' ') : null;
    return NaviLocationCommand(query);
  }
  if (head == 'lang') {
    return NaviLangCommand(parts.length > 1 ? parts[1] : null);
  }
  if (head == 'perf') {
    return NaviPerfCommand(parts.length > 1 ? parts[1] : null);
  }
  if (head == 'gfx' || head == 'graphics' || head == 'video') {
    return NaviGfxCommand(
      parts.length > 1 ? parts[1] : null,
      parts.length > 2 ? parts[2] : null,
    );
  }

  final response = naviResponses[raw];
  if (response != null) {
    return NaviStaticResponseCommand(raw, response);
  }
  return NaviUnknownCommand(raw);
}
