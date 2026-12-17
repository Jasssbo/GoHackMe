part of '../lobby_screen.dart';

class _TerminalEntry extends StatefulWidget {
  final String index;
  final String command;
  final String description;
  final Color accent;
  final VoidCallback onTap;

  const _TerminalEntry({
    required this.index,
    required this.command,
    required this.description,
    required this.accent,
    required this.onTap,
  });

  @override
  State<_TerminalEntry> createState() => _TerminalEntryState();
}

class _TerminalEntryState extends State<_TerminalEntry> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.accent;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: _hovered ? a.withValues(alpha: 0.07) : Colors.transparent,
            border: Border(
              left: BorderSide(
                color: a.withValues(alpha: _hovered ? 0.85 : 0.40),
                width: 2,
              ),
              bottom: BorderSide(
                color: a.withValues(alpha: 0.08),
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              Text(
                '[${widget.index}]',
                style: TextStyle(
                  color: a.withValues(alpha: 0.45),
                  fontSize: 9,
                  letterSpacing: 1,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '// ${widget.command}',
                      style: TextStyle(
                        color: a.withValues(alpha: _hovered ? 1.0 : 0.85),
                        fontSize: 11,
                        letterSpacing: 2,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.description,
                      style: TextStyle(
                        color: CyberpunkColors.textSecondary
                            .withValues(alpha: 0.65),
                        fontSize: 8.5,
                        letterSpacing: 0.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                _hovered ? '[ENTER]' : '[>_]',
                style: TextStyle(
                  color: a.withValues(alpha: _hovered ? 0.85 : 0.30),
                  fontSize: 9,
                  letterSpacing: 1,
                  fontFamily: 'monospace',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
