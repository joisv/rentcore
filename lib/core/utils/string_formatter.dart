/// Converts an all-lowercase string into Title Case while preserving
/// already-capitalized or mixed-case branding (e.g. "iPhone", "Cabang BALI").
String formatTitleCase(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed != trimmed.toLowerCase()) return trimmed;
  return trimmed
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');
}
