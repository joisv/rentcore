import 'package:flutter/material.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/utils/currency_formatter.dart';

// ==========================================
// SHARED MODEL DISPLAY HELPERS
// ==========================================
String? extractModelImageUrl(Map<String, dynamic>? model) {
  if (model == null) return null;
  final candidates = [
    model['image_url'],
    model['image'],
    model['photo_url'],
    model['thumbnail'],
    model['image_path'],
  ];
  for (final candidate in candidates) {
    final resolved = ApiConstants.resolveMediaUrl(candidate?.toString());
    if (resolved != null && resolved.isNotEmpty) {
      return resolved;
    }
  }
  return null;
}

String? extractModelPrimaryRate(
  Map<String, dynamic> model, {
  List<Map<String, dynamic>>? tiersOverride,
}) {
  final rawTiers = tiersOverride ?? model['pricing_tiers'] ?? model['pricingTiers'];
  final tiers = rawTiers is List
      ? rawTiers.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  if (tiers.isNotEmpty) {
    final day1Tier = tiers.firstWhere(
      (t) {
        final unit = t['duration_unit']?.toString().toLowerCase();
        final val = t['duration_value']?.toString();
        return unit == 'day' && (val == '1' || val == null);
      },
      orElse: () => tiers.firstWhere(
        (t) => t['duration_unit']?.toString().toLowerCase() == 'day',
        orElse: () => tiers.first,
      ),
    );

    final priceVal = day1Tier['price'];
    if (priceVal != null) {
      final priceNum = num.tryParse(priceVal.toString()) ?? 0;
      final unitStr = day1Tier['duration_unit']?.toString().toLowerCase();
      final valStr = day1Tier['duration_value']?.toString() ?? '1';
      final suffix = switch (unitStr) {
        'day' => valStr == '1' ? '/ hari' : '/ $valStr hari',
        'hour' => valStr == '1' ? '/ jam' : '/ $valStr jam',
        'week' => valStr == '1' ? '/ minggu' : '/ $valStr minggu',
        'month' => valStr == '1' ? '/ bulan' : '/ $valStr bulan',
        _ => '/ hari',
      };
      return '${CurrencyFormatter.format(priceNum)} $suffix';
    }
  }

  final dailyRate =
      model['daily_rate'] ?? model['price'] ?? model['rental_price'];
  if (dailyRate != null) {
    final priceNum = num.tryParse(dailyRate.toString()) ?? 0;
    if (priceNum > 0) {
      return '${CurrencyFormatter.format(priceNum)} / hari';
    }
  }

  return null;
}

Widget buildModelThumbnailWidget(
  String name,
  String? imageUrl, {
  double size = 44,
}) {
  Widget fallback() {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.inventory_2_outlined,
        color: const Color(0xFF64748B),
        size: size * 0.48,
      ),
    );
  }

  final resolvedUrl = ApiConstants.resolveMediaUrl(imageUrl);
  if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        resolvedUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        loadingBuilder: (_, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return fallback();
        },
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  }
  return fallback();
}

/// Calm read-only info chip showing the active late fee rate inherited by a physical unit
/// under the unified 2-level hierarchy (`Model Override` -> `Store Default`).
Widget buildInheritedLateFeeChip({
  required Map<String, dynamic>? model,
  required Map<String, dynamic>? business,
}) {
  final rawModelRate = model?['late_fee_per_hour'] ?? model?['hourly_late_fee'];
  final modelRate = rawModelRate != null
      ? double.tryParse(rawModelRate.toString())
      : null;

  final rawBizRate = business?['late_fee_default_rate'] ??
      business?['default_hourly_late_fee'];
  final bizDefaultRate =
      rawBizRate != null ? double.tryParse(rawBizRate.toString()) : null;
  final bizDefaultType =
      business?['late_fee_default_type']?.toString() ?? 'fixed';

  double? modelDailyPrice;
  final rawTiers = model?['pricing_tiers'] ?? model?['pricingTiers'];
  if (rawTiers is List) {
    for (final t in rawTiers.whereType<Map>()) {
      final isOneDay = (t['duration_unit']?.toString().toLowerCase() == 'day' &&
              int.tryParse(t['duration_value']?.toString() ?? '') == 1) ||
          int.tryParse(t['duration_hours']?.toString() ?? '') == 24;
      if (isOneDay && t['price'] != null) {
        final parsed = double.tryParse(t['price'].toString());
        if (parsed != null && parsed > 0) {
          modelDailyPrice = parsed;
          break;
        }
      }
    }
  }

  final String rateLabel;
  if (modelRate != null && modelRate > 0) {
    rateLabel = 'Tarif Denda Model: ${CurrencyFormatter.format(modelRate)}/jam';
  } else if (bizDefaultRate != null && bizDefaultRate > 0) {
    if (bizDefaultType == 'percent_daily') {
      if (modelDailyPrice != null && modelDailyPrice > 0) {
        final computed = ((modelDailyPrice * bizDefaultRate) / 100).roundToDouble();
        rateLabel = 'Mengikuti Tarif Toko: ${CurrencyFormatter.format(computed)}/jam';
      } else {
        final pctText = bizDefaultRate % 1 == 0
            ? bizDefaultRate.toInt().toString()
            : bizDefaultRate.toString();
        rateLabel = 'Mengikuti Tarif Toko: $pctText% tarif harian/jam';
      }
    } else {
      rateLabel =
          'Mengikuti Tarif Toko: ${CurrencyFormatter.format(bizDefaultRate)}/jam';
    }
  } else {
    rateLabel = 'Mengikuti Tarif Toko: Rp 0/jam (Belum diatur)';
  }

  return Container(
    key: const Key('unit_inherited_late_fee_chip'),
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFC),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: const Color(0xFFE2E8F0), width: 1),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.info_outline_rounded,
          size: 15,
          color: Color(0xFF64748B),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            rateLabel,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

// ==========================================
// ADAPTIVE FIELD HELPERS
// ==========================================
bool checkImeiRelevant(
  Map<String, dynamic>? model,
  List<String> bizCategories,
) {
  if (model != null) {
    if (model['requires_frp_check'] == true) return true;
    final cat = model['category'];
    final catSlug = (cat is Map ? cat['slug']?.toString() ?? '' : '')
        .toLowerCase();
    final catName = (cat is Map ? cat['name']?.toString() ?? '' : '')
        .toLowerCase();
    final modelName = (model['name']?.toString() ?? '').toLowerCase();
    if (catSlug.contains('phone') ||
        catSlug.contains('cellular') ||
        catSlug.contains('hp') ||
        catName.contains('phone') ||
        catName.contains('hp') ||
        catName.contains('ponsel') ||
        catName.contains('smartphone') ||
        modelName.contains('iphone') ||
        modelName.contains('galaxy') ||
        modelName.contains('pixel')) {
      return true;
    }
    if (catSlug.contains('tenda') ||
        catSlug.contains('kursi') ||
        catSlug.contains('meja') ||
        catSlug.contains('mobil') ||
        catSlug.contains('motor') ||
        catSlug.contains('perkakas') ||
        catSlug.contains('alat') ||
        catSlug.contains('kamera') ||
        catSlug.contains('drone')) {
      return false;
    }
  }
  return bizCategories.isEmpty ||
      bizCategories.contains('electronics') ||
      bizCategories.contains('other');
}

bool checkBatteryRelevant(
  Map<String, dynamic>? model,
  List<String> bizCategories,
) {
  if (model != null) {
    final cat = model['category'];
    final catSlug = (cat is Map ? cat['slug']?.toString() ?? '' : '')
        .toLowerCase();
    final catName = (cat is Map ? cat['name']?.toString() ?? '' : '')
        .toLowerCase();
    final combined = '$catSlug $catName ${(model['name'] ?? '')}'.toLowerCase();
    if (combined.contains('tenda') ||
        combined.contains('kursi') ||
        combined.contains('meja') ||
        combined.contains('panggung') ||
        combined.contains('dekor') ||
        combined.contains('kostum') ||
        combined.contains('mobil') ||
        combined.contains('motor') ||
        combined.contains('sepeda') ||
        combined.contains('kabel') ||
        combined.contains('tripod') ||
        combined.contains('stand')) {
      return false;
    }
    if (combined.contains('phone') ||
        combined.contains('kamera') ||
        combined.contains('camera') ||
        combined.contains('drone') ||
        combined.contains('laptop') ||
        combined.contains('tablet') ||
        combined.contains('gadget') ||
        combined.contains('audio') ||
        combined.contains('speaker') ||
        combined.contains('gimbal')) {
      return true;
    }
  }
  if (bizCategories.isNotEmpty) {
    final hasElectronic =
        bizCategories.contains('electronics') ||
        bizCategories.contains('cameras') ||
        bizCategories.contains('other');
    if (!hasElectronic) return false;
  }
  return true;
}

// ==========================================
// AIRY MODAL SHARED HELPERS & FILTER SHEET
// ==========================================
Widget buildAiryModalHeader(
  BuildContext context, {
  required String title,
  String? subtitle,
  Widget? trailingAction,
  Key? closeKey,
}) {
  return Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Center(
        child: Container(
          width: 36,
          height: 4,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFCBD5E1),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    color: Color(0xFF0F172A),
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailingAction != null) ...[
            trailingAction,
            const SizedBox(width: 8),
          ],
          InkWell(
            key: closeKey,
            onTap: () => Navigator.pop(context),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 32,
              height: 32,
              decoration: const BoxDecoration(
                color: Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 18,
                color: Color(0xFF475569),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

InputDecoration airyAssetInputDecoration({
  String? hintText,
  String? prefixText,
  String? helperText,
  int? helperMaxLines,
}) {
  return InputDecoration(
    hintText: hintText,
    hintStyle: const TextStyle(fontSize: 13.5, color: Color(0xFF94A3B8)),
    prefixText: prefixText,
    helperText: helperText,
    helperMaxLines: helperMaxLines,
    helperStyle: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
    filled: true,
    fillColor: const Color(0xFFF8FAFC),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0), width: 1),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFF0F172A), width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.danger, width: 1),
    ),
    focusedErrorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
    ),
  );
}
