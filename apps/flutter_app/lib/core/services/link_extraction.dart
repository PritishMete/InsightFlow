/// Keep this intent aligned with _secureLooksLikeIdentifierExtraction.
bool matchesLinkExtraction(String query) {
  final words = query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  return RegExp(r'\b(extract|split|slice|parse)\b').hasMatch(words) &&
      RegExp(r'\b(id|identifier|primary key)\b').hasMatch(words) &&
      RegExp(r'\b(url|link|path)\b').hasMatch(words);
}
