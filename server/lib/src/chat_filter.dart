/// Lightweight server-side UGC filter for Wired chat and display names.
///
/// Masks severe slurs, hate speech, and explicit harassment terms with `***`
/// using word boundaries so ordinary words (e.g. "pass", "class", "knight")
/// are never altered.
final RegExp _kBlockedTermsPattern = RegExp(
  r'\b(?:'
  r'n[i1!|]gg[e3a@4]r?s?|'
  r'f[a@4]gg?[o0]ts?|'
  r'k[i1!]k[e3]s?|'
  r'ch[i1!]nks?|'
  r'sp[i1!]cs?|'
  r'tr[a@4]nn(?:y|ies)|'
  r'r[e3]t[a@4]rds?|'
  r'kys|'
  r'kill\s+your\s*self|'
  r'c[u\*]nts?|'
  r'wh[o0]r[e3]s?|'
  r'sl[u\*]ts?|'
  r'f[u\*]ck(?:ing|er|ers|ed|s)?|'
  r'b[i1!]tch(?:es|ing)?|'
  r'sh[i1!]t(?:ty|ting|s)?|'
  r'a[s5$][s5$]h[o0]l[e3]s?'
  r')\b',
  caseSensitive: false,
);

/// Replaces blocked terms in [input] with `***`, preserving surrounding text.
String filterChatText(String input) {
  if (input.isEmpty) return input;
  return input.replaceAll(_kBlockedTermsPattern, '***');
}
