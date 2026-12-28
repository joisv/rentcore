import 'package:intl/intl.dart';

class CurrencyFormatter {
  static final NumberFormat _formatter = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp ',
    decimalDigits: 0,
  );

  static final RegExp _idDotThousands = RegExp(r'^-?\d{1,3}(\.\d{3})+(,\d+)?$');
  static final RegExp _commaThousands = RegExp(r'^-?\d{1,3}(,\d{3})+(\.\d+)?$');
  static final RegExp _idCommaDecimal = RegExp(r'^-?\d+,\d+$');

  static double parse(dynamic value) {
    if (value == null) return 0.0;
    if (value is num) return value.toDouble();
    if (value is String) {
      var cleaned = value
          .trim()
          .replaceFirstMapped(
            RegExp(r'^(-?)\s*Rp\.?\s*', caseSensitive: false),
            (m) => m.group(1) ?? '',
          )
          .replaceAll(' ', '');
      if (cleaned.isEmpty) return 0.0;
      if (_idDotThousands.hasMatch(cleaned)) {
        cleaned = cleaned.replaceAll('.', '').replaceAll(',', '.');
      } else if (_commaThousands.hasMatch(cleaned)) {
        cleaned = cleaned.replaceAll(',', '');
      } else if (_idCommaDecimal.hasMatch(cleaned)) {
        cleaned = cleaned.replaceAll(',', '.');
      }
      return double.tryParse(cleaned) ?? 0.0;
    }
    return 0.0;
  }

  /// Formats a numeric value with dot thousand-separators without currency symbol.
  /// Handles negative values cleanly (e.g. `-100000` -> `"-100.000"`, never `"-.100.000"`).
  static String formatNumber(num value) {
    final isNegative = value < 0;
    final digits = value.abs().round().toString();
    final formatted = digits.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
    return isNegative ? '-$formatted' : formatted;
  }

  static String format(dynamic amount) {
    if (amount == null) return 'Rp 0';
    if (amount is num) return _formatter.format(amount);
    if (amount is String) {
      final trimmed = amount.trim();
      if (trimmed.isEmpty) return 'Rp 0';
      return _formatter.format(parse(trimmed));
    }
    return 'Rp 0';
  }
}
