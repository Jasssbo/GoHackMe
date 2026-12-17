/// The colour / owner of a stone on the board.
///
/// GoHackMe supports up to 4 simultaneous players, so instead of the
/// traditional Black/White we use player-index colours.  The UI maps
/// each colour to a cyberpunk palette entry.
enum StoneColor {
  p1, // Player 1 – cyan
  p2, // Player 2 – magenta
  p3, // Player 3 – yellow-green
  p4; // Player 4 – red-orange

  /// Mapping from zero-based player index to [StoneColor].
  static StoneColor fromIndex(int index) => StoneColor.values[index % 4];
}
