part of '../lobby_screen.dart';

/// Asks the user whether they want to resume via LAN or THE_WIRED.
class _ResumeModeDialog extends StatelessWidget {
  final SavedGame save;
  final void Function(ResumeGameMode mode) onChoose;

  const _ResumeModeDialog({required this.save, required this.onChoose});

  @override
  Widget build(BuildContext context) {
    const accent = CyberpunkColors.cyan;
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Material(
            color: Colors.transparent,
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF030A11),
                border:
                    Border.all(color: accent.withValues(alpha: 0.55), width: 1),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Color(0xFF0A2030), width: 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Text(
                          '// RESTORE_VIA',
                          style: TextStyle(
                            color: accent,
                            fontSize: 10,
                            letterSpacing: 2.5,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Text('[X]',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontFamily: 'monospace')),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          save.label,
                          style: TextStyle(
                            color: CyberpunkColors.textSecondary
                                .withValues(alpha: 0.70),
                            fontSize: 9,
                            fontFamily: 'monospace',
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 14),
                        _dialogButton(
                          'CLOSED_CIRCUIT  (solo)',
                          CyberpunkColors.magenta,
                          () => onChoose(ResumeGameMode.solo),
                        ),
                        const SizedBox(height: 10),
                        _dialogButton(
                          'LOCAL_WIRED  (LAN)',
                          CyberpunkColors.green,
                          () => onChoose(ResumeGameMode.lan),
                        ),
                        const SizedBox(height: 10),
                        _dialogButton(
                          'THE_WIRED  (Internet)',
                          const Color(0xFF8B5CF6),
                          () => onChoose(ResumeGameMode.wired),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SoloSetupDialog extends StatefulWidget {
  final void Function(int boardSize, BotDifficulty difficulty, int botCount)
      onConfirm;
  const _SoloSetupDialog({required this.onConfirm});

  @override
  State<_SoloSetupDialog> createState() => _SoloSetupDialogState();
}

class _SoloSetupDialogState extends State<_SoloSetupDialog> {
  int _boardSize = 9;
  BotDifficulty _difficulty = BotDifficulty.intermediate;
  int _botCount = 1;

  static const _accent = CyberpunkColors.magenta;

  @override
  Widget build(BuildContext context) {
    return _DialogShell(
      title: '// CLOSED_CIRCUIT.exe',
      accent: _accent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          const SizedBox(height: 14),
          _dialogLabel('ENTITY_LEVEL', _accent),
          SegmentedButton<BotDifficulty>(
            segments: const [
              ButtonSegment(
                  value: BotDifficulty.beginner, label: Text('LAYER_1')),
              ButtonSegment(
                  value: BotDifficulty.intermediate, label: Text('LAYER_2')),
              ButtonSegment(
                  value: BotDifficulty.advanced, label: Text('LAYER_3')),
            ],
            selected: {_difficulty},
            onSelectionChanged: (s) => setState(() => _difficulty = s.first),
            style: _dialogSegStyle(_accent),
          ),
          const SizedBox(height: 14),
          _dialogLabel('OPPONENTS', _accent),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 1,
                label: Text('1v1'),
                tooltip: 'One bot opponent',
              ),
              ButtonSegment(
                value: 2,
                label: Text('1v2'),
                tooltip: 'Two bot opponents',
              ),
              ButtonSegment(
                value: 3,
                label: Text('1v3'),
                tooltip: 'Three bot opponents',
              ),
            ],
            selected: {_botCount},
            onSelectionChanged: (s) => setState(() => _botCount = s.first),
            style: _dialogSegStyle(_accent),
          ),
          const SizedBox(height: 20),
          _dialogButton('JACK_IN', _accent,
              () => widget.onConfirm(_boardSize, _difficulty, _botCount)),
        ],
      ),
    );
  }
}

class _LanSetupDialog extends StatefulWidget {
  final void Function(int boardSize, int maxPlayers) onHost;
  final VoidCallback onJoin;
  const _LanSetupDialog({required this.onHost, required this.onJoin});

  @override
  State<_LanSetupDialog> createState() => _LanSetupDialogState();
}

class _LanSetupDialogState extends State<_LanSetupDialog> {
  int _boardSize = 19;
  int _maxPlayers = 2;

  static const _accent = CyberpunkColors.green;

  @override
  Widget build(BuildContext context) {
    return _DialogShell(
      title: '// LOCAL_WIRED.protocol',
      accent: _accent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
          const SizedBox(height: 14),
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
          const SizedBox(height: 20),
          _dialogButton('OPEN_LAYER', _accent,
              () => widget.onHost(_boardSize, _maxPlayers)),
          const SizedBox(height: 8),
          _dialogButton(
              'CONNECT_TO_LAYER', CyberpunkColors.cyan, widget.onJoin),
        ],
      ),
    );
  }
}

class _CountrySelectionDialog extends StatefulWidget {
  final VoidCallback onComplete;
  const _CountrySelectionDialog({required this.onComplete});

  @override
  State<_CountrySelectionDialog> createState() =>
      _CountrySelectionDialogState();
}

class _CountrySelectionDialogState extends State<_CountrySelectionDialog> {
  String _selectedCountry = 'United States';
  static const _accent = Color(0xFF8B5CF6);

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        return _DialogShell(
          title: '// WIRED_SETUP :: SELECT_ORIGIN',
          accent: _accent,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Where are you from? (yes, you can lie):',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 10,
                  height: 1.5,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 14),
              _dialogLabel('SELECT_COUNTRY', _accent),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  border: Border.all(color: _accent.withValues(alpha: 0.4)),
                  color: const Color(0xFF030A11),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value:
                        kCountryDatabase.any((c) => c.name == _selectedCountry)
                            ? _selectedCountry
                            : kCountryDatabase.first.name,
                    dropdownColor: const Color(0xFF030A11),
                    isExpanded: true,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                    items: kCountryDatabase
                        .map((c) => DropdownMenuItem(
                              value: c.name,
                              child: Text('${c.code} — ${c.name}'),
                            ))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setState(() => _selectedCountry = val);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _dialogButton('ESTABLISH_ORIGIN', _accent, () async {
                await ref
                    .read(userLocationProvider.notifier)
                    .setCountry(_selectedCountry);
                if (context.mounted) {
                  Navigator.of(context, rootNavigator: true).pop();
                  widget.onComplete();
                }
              }),
            ],
          ),
        );
      },
    );
  }
}
