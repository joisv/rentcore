import 'package:intl/intl.dart';

class DateFormatter {
  static const List<String> _idMonthsShort = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  /// Formats a single date in clean Indonesian (e.g. "1 Des 2026") without
  /// relying on global intl locale initialization.
  static String formatIndonesianShort(DateTime dt) {
    final local = dt.toLocal();
    final month = _idMonthsShort[local.month - 1];
    return '${local.day} $month ${local.year}';
  }

  /// Formats a date range in clean Indonesian:
  /// - Same day: "1 Des 2026"
  /// - Same month & year: "1 – 7 Des 2026"
  /// - Same year: "28 Nov – 4 Des 2026"
  /// - Cross-year: "30 Des 2025 – 2 Jan 2026"
  static String formatIndonesianRange(DateTime start, DateTime end) {
    final sLocal = start.toLocal();
    final eLocal = end.toLocal();
    final s = DateTime(sLocal.year, sLocal.month, sLocal.day);
    final e = DateTime(eLocal.year, eLocal.month, eLocal.day);
    if (s.isAtSameMomentAs(e)) {
      return formatIndonesianShort(s);
    }
    final sMonth = _idMonthsShort[s.month - 1];
    final eMonth = _idMonthsShort[e.month - 1];
    if (s.year == e.year && s.month == e.month) {
      return '${s.day} – ${e.day} $eMonth ${e.year}';
    }
    if (s.year == e.year) {
      return '${s.day} $sMonth – ${e.day} $eMonth ${e.year}';
    }
    return '${s.day} $sMonth ${s.year} – ${e.day} $eMonth ${e.year}';
  }

  /// Normalizes backend or filter date strings (including raw ISO like
  /// "2026-12-01 - 2026-12-01" or "2026-12-01 s/d 2026-12-07") into clean
  /// Indonesian date labels.
  static String formatReportDateLabel({
    String? rawDate,
    String? startDate,
    String? endDate,
  }) {
    final isoRegex = RegExp(r'\d{4}-\d{2}-\d{2}');
    if (rawDate != null && rawDate.trim().isNotEmpty) {
      final matches =
          isoRegex.allMatches(rawDate).map((m) => m.group(0)!).toList();
      if (matches.length >= 2) {
        final d1 = DateTime.tryParse(matches[0]);
        final d2 = DateTime.tryParse(matches[1]);
        if (d1 != null && d2 != null) {
          return formatIndonesianRange(d1, d2);
        }
      } else if (matches.length == 1) {
        final d1 = DateTime.tryParse(matches[0]);
        if (d1 != null) {
          return formatIndonesianShort(d1);
        }
      }
    }
    if (startDate != null && startDate.trim().isNotEmpty) {
      final d1 = DateTime.tryParse(startDate.trim());
      final d2 = endDate != null && endDate.trim().isNotEmpty
          ? DateTime.tryParse(endDate.trim())
          : d1;
      if (d1 != null && d2 != null) {
        return formatIndonesianRange(d1, d2);
      }
      if (d1 != null) {
        return formatIndonesianShort(d1);
      }
    }
    final trimmed = rawDate?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : 'Hari Ini';
  }

  /// Parses a timestamp once into local time without double-shifting local DateTime/naive strings.
  static DateTime? parseLocal(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value.toLocal();
    final raw = value.toString().trim();
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  /// Formats a [DateTime] in local time with explicit numeric UTC offset
  /// (e.g. `2026-12-02T20:15:00+07:00`) to avoid UTC wall-clock shifts.
  static String formatIsoWithOffset(DateTime dt) {
    final local = dt.toLocal();
    final offset = local.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absMinutes = offset.inMinutes.abs();
    final offHours = (absMinutes ~/ 60).toString().padLeft(2, '0');
    final offMins = (absMinutes % 60).toString().padLeft(2, '0');
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '$y-$m-${d}T$hh:$mm:$ss$sign$offHours:$offMins';
  }

  static String formatFull(dynamic dateTime) {
    if (dateTime == null) return '-';
    final dt = parseLocal(dateTime);
    if (dt == null) return dateTime.toString();
    try {
      return DateFormat('d MMM yyyy, HH:mm', 'id_ID').format(dt);
    } catch (_) {
      return DateFormat('d MMM yyyy, HH:mm').format(dt);
    }
  }

  static String formatShort(dynamic dateTime) {
    if (dateTime == null) return '-';
    final dt = parseLocal(dateTime);
    if (dt == null) return dateTime.toString();
    try {
      return DateFormat('d MMM yyyy', 'id_ID').format(dt);
    } catch (_) {
      return DateFormat('d MMM yyyy').format(dt);
    }
  }

  static String formatDayMonth(DateTime? dateTime) {
    if (dateTime == null) return '-';
    final local = dateTime.toLocal();
    try {
      return DateFormat('dd MMM', 'id_ID').format(local);
    } catch (_) {
      return DateFormat('dd MMM').format(local);
    }
  }

  static String formatTime(DateTime? dateTime) {
    if (dateTime == null) return '-';
    final local = dateTime.toLocal();
    try {
      return DateFormat('HH:mm', 'id_ID').format(local);
    } catch (_) {
      return DateFormat('HH:mm').format(local);
    }
  }

  static String formatRelative(DateTime? dateTime) {
    if (dateTime == null) return '-';
    final now = DateTime.now();
    final difference = dateTime.difference(now);

    if (difference.isNegative) {
      final lateDuration = difference.abs();
      final hours = lateDuration.inHours;
      final mins = lateDuration.inMinutes % 60;
      return 'Terlambat ${hours.toString().padLeft(2, '0')}j ${mins.toString().padLeft(2, '0')}m';
    } else {
      final hours = difference.inHours;
      final mins = difference.inMinutes % 60;
      return 'Sisa ${hours.toString().padLeft(2, '0')}j ${mins.toString().padLeft(2, '0')}m';
    }
  }
}
