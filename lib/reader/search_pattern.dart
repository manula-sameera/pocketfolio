/// Finds [text] in any letter case, whatever invisible joiners and line breaks the document has.
///
/// The same Sinhala word may be stored with or without U+200D, and the user cannot see the difference.
RegExp searchPattern(String text) {
  const joiners = '[\u200B-\u200D]*';
  final words = text.replaceAll(RegExp('[\u200B-\u200D]'), '').trim().split(RegExp(r'\s+'));
  return RegExp(
    words.map((word) => word.runes.map((rune) => RegExp.escape(String.fromCharCode(rune))).join(joiners)).join(r'\s+'),
    caseSensitive: false,
    unicode: true,
  );
}
