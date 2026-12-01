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
    final tierId = t['id'] != null ? int.tryParse(t['id'].toString()) : null;
    final unit = (t['duration_unit']?.toString() ?? 'hour').toLowerCase();
    final hours = int.tryParse(t['duration_hours']?.toString() ?? '0') ?? 0;
    final val = int.tryParse(t['duration_value']?.toString() ?? '') ?? hours;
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
  if (list.isEmpty) {
    return const [
      RentalTierOption(unit: 'hour', value: 12, hours: 12, price: 200000.0, label: '12 Jam'),
      RentalTierOption(unit: 'day', value: 1, hours: 24, price: 350000.0, label: '1 Hari (24 Jam)'),
      RentalTierOption(unit: 'day', value: 2, hours: 48, price: 650000.0, label: '2 Hari (48 Jam)'),
    ];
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
