import 'package:flutter/material.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/string_formatter.dart';

enum ScheduledPaymentOption { full, dp, payLater }

class RentalTierOption {
  final int? id;
  final String unit; // 'hour', 'day', 'week', 'month'
  final int value;
  final int hours;
  final double price;
  final String label;

  const RentalTierOption({
    this.id,
    required this.unit,
    required this.value,
    required this.hours,
    required this.price,
    required this.label,
  });

  static String formatLabel(String unit, int value, int hours) {
    switch (unit.toLowerCase()) {
      case 'day':
        return '$value Hari ($hours Jam)';
      case 'week':
        return '$value Minggu';
      case 'month':
        return '$value Bulan';
      case 'hour':
      default:
        return '$value Jam';
    }
  }
}

int? parseDirectRentalId(dynamic raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw.toString());
}

String formatDirectRentalReturnTime({
  required int durationHours,
  required bool isScheduledBooking,
  DateTime? scheduledStartAt,
  bool includeWib = true,
}) {
  final baseStart =
      (isScheduledBooking && scheduledStartAt != null) ? scheduledStartAt : DateTime.now();
  final now = DateTime.now();
  final returnTime = baseStart.add(Duration(hours: durationHours));

  final isToday = returnTime.year == now.year &&
      returnTime.month == now.month &&
      returnTime.day == now.day;
  final tomorrow = now.add(const Duration(days: 1));
  final isTomorrow = returnTime.year == tomorrow.year &&
      returnTime.month == tomorrow.month &&
      returnTime.day == tomorrow.day;

  final hh = returnTime.hour.toString().padLeft(2, '0');
  final mm = returnTime.minute.toString().padLeft(2, '0');

  final String dayPrefix;
  if (isToday) {
    dayPrefix = 'Hari Ini';
  } else if (isTomorrow) {
    dayPrefix = 'Besok';
  } else {
    const days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
    final dayName = days[returnTime.weekday - 1];
    final monthName = months[returnTime.month - 1];
    dayPrefix = '$dayName, ${returnTime.day} $monthName';
  }

  return '$dayPrefix, $hh:$mm${includeWib ? ' WIB' : ''}';
}

String formatLast4Sn(String? sn) {
  if (sn == null || sn.trim().isEmpty) return '';
  final trimmed = sn.trim();
  if (trimmed.length <= 4) return trimmed;
  return '...${trimmed.substring(trimmed.length - 4)}';
}

IconData getDirectRentalCategoryIcon(String? categoryName) {
  final cat = (categoryName ?? '').toLowerCase();
  if (cat.contains('kamera') || cat.contains('camera')) return Icons.camera_alt_rounded;
  if (cat.contains('laptop') || cat.contains('komputer')) return Icons.laptop_mac_rounded;
  if (cat.contains('proyektor') || cat.contains('projector')) return Icons.videocam_rounded;
  if (cat.contains('game') || cat.contains('konsol') || cat.contains('playstation')) {
    return Icons.sports_esports_rounded;
  }
  if (cat.contains('tablet') || cat.contains('ipad')) return Icons.tablet_mac_rounded;
  if (cat.contains('kendaraan') || cat.contains('motor') || cat.contains('mobil')) {
    return Icons.directions_car_filled_outlined;
  }
  if (cat.contains('outdoor') || cat.contains('camping') || cat.contains('tenda')) {
    return Icons.terrain_rounded;
  }
  if (cat.contains('phone') ||
      cat.contains('iphone') ||
      cat.contains('smartphone') ||
      cat.contains('hp')) {
    return Icons.phone_iphone_rounded;
  }
  return Icons.inventory_2_outlined;
}

List<RentalTierOption> getAvailableTiersForModel(Map<String, dynamic>? model) {
  if (model == null) return [];
  final tiers = (model['pricing_tiers'] as List?) ?? (model['pricingTiers'] as List?) ?? [];
  final list = <RentalTierOption>[];
  for (final t in tiers) {
    if (t is! Map || t['is_active'] == false) continue;
    final tierId = t['id'] != null ? int.tryParse(t['id'].toString()) : null;
    final unit = switch ((t['duration_unit']?.toString() ?? 'hour').toLowerCase()) {
      'hari' => 'day',
      'minggu' => 'week',
      'bulan' => 'month',
      final u => u,
    };
    final rawHours = int.tryParse(t['duration_hours']?.toString() ?? '') ?? 0;
    var val = int.tryParse(t['duration_value']?.toString() ?? '') ?? 0;
    var hours = rawHours;
    if (hours <= 0 && val > 0) {
      hours = switch (unit) {
        'day' => val * 24,
        'week' => val * 168,
        'month' => val * 720,
        _ => val,
      };
    }
    if (val <= 0 && hours > 0) {
      val = switch (unit) {
        'day' => hours ~/ 24,
        'week' => hours ~/ 168,
        'month' => hours ~/ 720,
        _ => hours,
      };
    }
    final price = CurrencyFormatter.parse(t['price']);
    if (hours > 0) {
      list.add(RentalTierOption(
        id: tierId,
        unit: unit,
        value: val,
        hours: hours,
        price: price,
        label: RentalTierOption.formatLabel(unit, val, hours),
      ));
    }
  }
  list.sort((a, b) => a.hours.compareTo(b.hours));
  return list;
}

List<RentalTierOption> getAvailableTiers(Map<String, dynamic>? asset) {
  if (asset == null) return [];
  final model = asset['model'];
  return getAvailableTiersForModel(
    model is Map ? Map<String, dynamic>.from(model) : null,
  );
}

bool matchesUnitSearch(Map<String, dynamic> asset, String rawQuery) {
  final query = rawQuery.trim().toLowerCase();
  if (query.isEmpty) return true;
  final model = asset['model'] as Map? ?? const {};
  final fields = [
    model['name'],
    model['brand'],
    asset['name'],
    asset['asset_code'],
    asset['serial_number'],
  ];
  return fields.any(
    (field) => field != null && field.toString().toLowerCase().contains(query),
  );
}

String formatPrimaryUnitRateLabel(List<RentalTierOption> tiers) {
  if (tiers.isEmpty) return CurrencyFormatter.format(0);
  RentalTierOption primaryTier = tiers.first;
  for (final tier in tiers) {
    if (tier.hours == 24) {
      primaryTier = tier;
      break;
    }
  }
  final durationLabel = switch (primaryTier.unit) {
    'week' => '${primaryTier.value} Minggu',
    'month' => '${primaryTier.value} Bulan',
    _ => '${primaryTier.hours} Jam',
  };
  return '${CurrencyFormatter.format(primaryTier.price)} / $durationLabel';
}

String formatDirectRentalBranchTitle(String raw) => formatTitleCase(raw);

const Set<String> inactiveTurnaroundBookingStatuses = {
  'cancelled',
  'canceled',
  'completed',
  'returned',
  'no_show',
  'expired',
};

/// Evaluates whether [requestedStart, requestedEnd) overlaps or violates
/// the branch's [bufferMinutes] turnaround gap against existing bookings
/// embedded in [availabilityInfo]. Returns a clear Indonesian conflict
/// warning string when blocked, or null when clear.
String? checkTurnaroundBufferConflict({
  required DateTime requestedStart,
  required DateTime requestedEnd,
  required int bufferMinutes,
  required Map<String, dynamic> availabilityInfo,
}) {
  final explicitTurnaround =
      availabilityInfo['turnaround_conflict_reason']?.toString().trim();
  if (explicitTurnaround != null && explicitTurnaround.isNotEmpty) {
    return explicitTurnaround;
  }

  final rawGap =
      availabilityInfo['turnaround_gap_minutes'] ??
      availabilityInfo['gap_minutes'];
  final parsedGap = rawGap is num
      ? rawGap.toInt()
      : int.tryParse(rawGap?.toString().trim() ?? '');
  if (bufferMinutes > 0 && parsedGap != null && parsedGap < bufferMinutes) {
    return 'Jeda antar-booking kurang dari $bufferMinutes menit (butuh jeda minimal $bufferMinutes menit untuk persiapan unit).';
  }

  final candidates = <Map<String, dynamic>>[];
  for (final key in const [
    'overlapping_bookings',
    'conflicting_bookings',
    'upcoming_bookings',
    'bookings',
  ]) {
    final list = availabilityInfo[key];
    if (list is List) {
      for (final item in list) {
        if (item is Map) {
          candidates.add(Map<String, dynamic>.from(item));
        }
      }
    }
  }
  for (final key in const [
    'conflicting_booking',
    'active_booking',
    'next_booking',
    'previous_booking',
  ]) {
    final single = availabilityInfo[key];
    if (single is Map) {
      candidates.add(Map<String, dynamic>.from(single));
    }
  }

  DateTime? parseDt(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.toLocal();
    final str = raw.toString().trim();
    if (str.isEmpty) return null;
    return DateTime.tryParse(str)?.toLocal();
  }

  final reqStart = requestedStart.toLocal();
  final reqEnd = requestedEnd.toLocal();

  for (final b in candidates) {
    final status = b['status']?.toString().trim().toLowerCase();
    if (status != null &&
        status.isNotEmpty &&
        inactiveTurnaroundBookingStatuses.contains(status)) {
      continue;
    }
    final existingStart =
        parseDt(b['start_at']) ?? parseDt(b['scheduled_start_at']);
    final existingEnd =
        parseDt(b['end_at']) ??
        parseDt(b['expected_return_at']) ??
        parseDt(b['scheduled_end_at']);
    if (existingStart == null || existingEnd == null) continue;

    if (reqStart.isBefore(existingEnd) && reqEnd.isAfter(existingStart)) {
      final serverReason = availabilityInfo['conflict_reason']?.toString().trim();
      if (serverReason != null && serverReason.isNotEmpty) return serverReason;
      return 'Unit sudah dipesan pada jadwal tersebut.';
    }

    if (bufferMinutes > 0) {
      final bufferedStart = existingStart.subtract(
        Duration(minutes: bufferMinutes),
      );
      final bufferedEnd = existingEnd.add(Duration(minutes: bufferMinutes));
      if (reqStart.isBefore(bufferedEnd) && reqEnd.isAfter(bufferedStart)) {
        return 'Konflik jeda antar-booking: dibutuhkan jeda minimal $bufferMinutes menit antar booking untuk persiapan unit.';
      }
    }
  }

  return null;
}
