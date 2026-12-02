/// Shared string formatting utilities (title casing and avatar initials).
class StringFormatters {
  StringFormatters._();

  /// Converts an all-lowercase string into Title Case while preserving
  /// already-capitalized or mixed-case branding (e.g. "iPhone", "Cabang BALI").
  static String titleCase(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed != trimmed.toLowerCase()) return trimmed;
    return trimmed
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  /// Extracts 1–2 uppercase initials from [name], returning [fallback] when empty.
  static String initials(
    String name, {
    String fallback = 'U',
    bool twoLettersForSingleWord = false,
  }) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return fallback;
    if (parts.length == 1) {
      final len = twoLettersForSingleWord && parts.first.length >= 2 ? 2 : 1;
      return parts.first.substring(0, len).toUpperCase();
    }
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }
}

/// Top-level convenience alias for [StringFormatters.titleCase].
String formatTitleCase(String raw) => StringFormatters.titleCase(raw);
