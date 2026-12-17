part of '../lobby_screen.dart';

class _DialogShell extends StatelessWidget {
  final String title;
  final Color accent;
  final Widget body;

  const _DialogShell({
    required this.title,
    required this.accent,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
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
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                            color: accent.withValues(alpha: 0.30), width: 1),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: accent.withValues(alpha: 0.90),
                            fontSize: 10,
                            letterSpacing: 2.5,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () => Navigator.of(context).pop(),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Text(
                              '[X]',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: body,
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

Widget _dialogLabel(String text, Color accent) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          color: accent.withValues(alpha: 0.55),
          fontSize: 9,
          letterSpacing: 2,
          fontFamily: 'monospace',
        ),
      ),
    );

ButtonStyle _dialogSegStyle(Color accent) => ButtonStyle(
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? const Color(0xFF030A11)
            : accent.withValues(alpha: 0.55),
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? accent : Colors.transparent,
      ),
      side: WidgetStateProperty.all(
        BorderSide(color: accent.withValues(alpha: 0.40)),
      ),
    );

Widget _dialogButton(String label, Color accent, VoidCallback onTap) =>
    GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.10),
          border: Border.all(color: accent.withValues(alpha: 0.60)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: accent.withValues(alpha: 0.95),
            fontSize: 10,
            letterSpacing: 2,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
