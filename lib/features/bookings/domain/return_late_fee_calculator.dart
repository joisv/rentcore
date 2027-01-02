import 'dart:math' as math;

import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';
import '../utils/duration_adjustment_calculator.dart';

/// Immutable breakdown of late-return penalty calculation and waiver state.
class ReturnLateFeeResult {
  final int lateMinutes;
  final int billableMinutes;
  final double billableHours;
  final double hourlyLateRate;
  final double calculatedPenalty;
  final int gracePeriodMinutes;
  final String graceMode;
  final String roundingMode;
  final String rateSourceLabel;
  final double? dailyRateCap;
  final bool wasCapped;
  final bool canWaiveLateFee;
  final double waivedAmount;
  final double penaltyAmount;
  final String breakdownFormulaText;
  final bool isLateFeeRateUnconfigured;

  const ReturnLateFeeResult({
    required this.lateMinutes,
    required this.billableMinutes,
    required this.billableHours,
    required this.hourlyLateRate,
    required this.calculatedPenalty,
    required this.gracePeriodMinutes,
    required this.graceMode,
    required this.roundingMode,
    required this.rateSourceLabel,
    required this.dailyRateCap,
    required this.wasCapped,
    required this.canWaiveLateFee,
    required this.waivedAmount,
    required this.penaltyAmount,
    required this.breakdownFormulaText,
    this.isLateFeeRateUnconfigured = false,
  });

  bool get isLateBeyondGrace => lateMinutes > gracePeriodMinutes;
}

/// Pure, stateless 4-step cascading late-fee policy calculator for rental returns.
///
/// Precedence: server preview -> contract snapshot (>0) -> unit/model override (>0)
/// -> business default (fixed or % daily) -> legacy extension rate -> Rp 15.000/jam.
class ReturnLateFeeCalculator {
  const ReturnLateFeeCalculator._();

  /// Price of the model's one-day (24 hour) tier, if configured.
  static double? resolveModelDailyPrice(Map? model) {
    final tiers =
        (model?['pricing_tiers'] ?? model?['pricingTiers']) as List?;
    if (tiers == null) return null;
    for (final t in tiers.whereType<Map>()) {
      final isOneDay =
          (t['duration_unit'] == 'day' &&
              int.tryParse(t['duration_value']?.toString() ?? '') == 1) ||
          int.tryParse(t['duration_hours']?.toString() ?? '') == 24;
      if (isOneDay && t['price'] != null) {
        final parsed = double.tryParse(t['price'].toString());
        if (parsed != null && parsed > 0) return parsed;
      }
    }
    return null;
  }

  /// Hourly late rate for a `percent_daily` store policy; null when no daily price exists.
  static double? calculatePercentDailyRate({
    required Map? model,
    required double percent,
  }) {
    final dailyPrice = resolveModelDailyPrice(model);
    if (dailyPrice == null || dailyPrice <= 0 || percent <= 0) return null;
    return (dailyPrice * percent / 100).roundToDouble();
  }

  static ReturnLateFeeResult calculate({
    required Map<String, dynamic> booking,
    Map<String, dynamic>? activeBusiness,
    Map<String, dynamic>? liveBreakdown,
    bool isCurrentUserOwner = false,
    bool enableWaiver = false,
    double requestedWaiverAmount = 0.0,
    DateTime? now,
  }) {
    final endAt = DateFormatter.parseLocal(booking['end_at']);
    final effectiveNow = now ?? DateTime.now();

    int lateMinutes = 0;
    int billableMinutes = 0;
    double billableHours = 0.0;
    double hourlyLateRate = defaultHourlyRateFallback;
    double calculatedPenalty = 0.0;
    int gracePeriodMinutes = 60;
    String graceMode = 'deductive';
    String roundingMode = 'hourly_ceil';
    String rateSourceLabel = 'Tarif Default Toko';
    double? dailyRateCap;
    double? modelDailyPrice;
    bool wasCapped = false;

    final activeItem = booking['active_item'] as Map?;
    final items = (booking['items'] as List?) ?? const [];
    final Map? primaryItem = activeItem ??
        items.cast<Map?>().firstWhere(
          (it) =>
              it != null &&
              (it['item_type'] == 'primary' || it['item_type'] == null) &&
              (it['status'] == 'active' || it['status'] == null),
          orElse: () =>
              items.isNotEmpty && items.first is Map ? items.first as Map : null,
        );

    final rateSnap = (primaryItem?['rate_snapshot'] as Map?) ??
        (activeItem?['rate_snapshot'] as Map?);
    final assetMap = primaryItem?['asset'] as Map?;
    final modelMap = (assetMap?['model'] as Map?) ??
        (primaryItem?['asset_model'] as Map?) ??
        (booking['asset_model'] as Map?);

    // Resolve model 1-day (24h) pricing tier if available
    final modelTiers = modelMap?['pricing_tiers'] as List?;
    modelDailyPrice = resolveModelDailyPrice(modelMap);

    // 1. Grace period & grace mode
    final rawAppliedGrace = primaryItem?['applied_grace_period_minutes'] ??
        rateSnap?['applied_grace_period_minutes'];
    if (rawAppliedGrace != null) {
      gracePeriodMinutes = int.tryParse(rawAppliedGrace.toString()) ?? 15;
    } else if (activeBusiness != null &&
        (activeBusiness['late_fee_grace_minutes'] != null ||
            activeBusiness['return_grace_period_minutes'] != null)) {
      final rawBizGrace = activeBusiness['late_fee_grace_minutes'] ??
          activeBusiness['return_grace_period_minutes'];
      gracePeriodMinutes = int.tryParse(rawBizGrace.toString()) ?? 15;
    }

    final rawGraceMode = (primaryItem?['applied_late_fee_grace_mode'] ??
            rateSnap?['applied_late_fee_grace_mode'] ??
            activeBusiness?['late_fee_grace_mode'])
        ?.toString();
    final bool hasCanonicalPolicyKeys = activeBusiness != null &&
        (activeBusiness.containsKey('late_fee_grace_mode') ||
            activeBusiness.containsKey('late_fee_grace_minutes') ||
            activeBusiness.containsKey('late_fee_rounding') ||
            activeBusiness.containsKey('late_fee_default_rate'));
    if (rawGraceMode == 'forfeit' || rawGraceMode == 'deductive') {
      graceMode = rawGraceMode!;
    } else {
      graceMode = hasCanonicalPolicyKeys ? 'forfeit' : 'deductive';
    }

    // 2. Rounding mode
    final rawRoundingMode = (primaryItem?['applied_late_fee_rounding_mode'] ??
            rateSnap?['applied_late_fee_rounding_mode'] ??
            activeBusiness?['late_fee_rounding'] ??
            activeBusiness?['late_fee_rounding_mode'])
        ?.toString();
    if (rawRoundingMode == 'half_hourly_ceil' ||
        rawRoundingMode == 'hourly_ceil' ||
        rawRoundingMode == 'exact_minute') {
      roundingMode = rawRoundingMode!;
    }

    // 3. Hourly late rate (applied snapshot >0 -> legacy unit >0 -> model >0 -> business default -> legacy tier rate)
    final double? parsedAppliedRate = double.tryParse(
      (primaryItem?['applied_hourly_late_fee'] ??
                  rateSnap?['applied_hourly_late_fee'])
              ?.toString() ??
          '',
    );
    final double? parsedAssetRate = assetMap != null
        ? double.tryParse(assetMap['hourly_late_fee']?.toString() ?? '')
        : null;
    final double? parsedModelRate = double.tryParse(
      (modelMap?['late_fee_per_hour'] ?? modelMap?['hourly_late_fee'])
              ?.toString() ??
          '',
    );
    final rawBusinessDefaultRate = activeBusiness?['late_fee_default_rate'] ??
        activeBusiness?['default_hourly_late_fee'];
    final double? parsedBusinessDefault = rawBusinessDefaultRate != null
        ? double.tryParse(rawBusinessDefaultRate.toString())
        : null;
    final String defaultRateType =
        activeBusiness?['late_fee_default_type']?.toString() ?? 'fixed';
    bool hasConfiguredRate = false;

    if (parsedAppliedRate != null && parsedAppliedRate > 0) {
      hourlyLateRate = parsedAppliedRate;
      rateSourceLabel = 'Kontrak Sewa';
      hasConfiguredRate = true;
    } else if (parsedAssetRate != null && parsedAssetRate > 0) {
      hourlyLateRate = parsedAssetRate;
      rateSourceLabel = 'Tarif Unit';
      hasConfiguredRate = true;
    } else if (parsedModelRate != null && parsedModelRate > 0) {
      hourlyLateRate = parsedModelRate;
      rateSourceLabel = 'Tarif Model';
      hasConfiguredRate = true;
    } else if (parsedBusinessDefault != null && parsedBusinessDefault > 0) {
      if (defaultRateType == 'percent_daily' && modelDailyPrice != null) {
        final percentRate = calculatePercentDailyRate(
          model: modelMap,
          percent: parsedBusinessDefault,
        );
        hourlyLateRate = percentRate ?? 0.0;
        rateSourceLabel = '% Tarif Harian (Default Toko)';
        hasConfiguredRate = hourlyLateRate > 0;
      } else if (defaultRateType != 'percent_daily') {
        hourlyLateRate = parsedBusinessDefault;
        rateSourceLabel = 'Tarif Default Toko';
        hasConfiguredRate = true;
      } else {
        hourlyLateRate = 0.0;
        rateSourceLabel = '% Tarif Harian (Default Toko)';
      }
    } else if (rateSnap != null && rateSnap['extension_hourly_rate'] != null) {
      final extRate =
          double.tryParse(rateSnap['extension_hourly_rate'].toString()) ?? 0.0;
      if (extRate > 0) {
        hourlyLateRate = extRate;
        rateSourceLabel = 'Tarif Ekstensi';
        hasConfiguredRate = true;
      } else if (rawBusinessDefaultRate != null) {
        // Explicit 0 business default + 0 extension rate means no late fee policy.
        hourlyLateRate = 0.0;
        rateSourceLabel = 'Tarif Default Toko';
      }
    } else if (modelTiers != null &&
        modelTiers.isNotEmpty &&
        modelTiers.first is Map &&
        (modelTiers.first as Map)['extension_hourly_rate'] != null) {
      final firstTier = modelTiers.first as Map;
      final extRate =
          double.tryParse(firstTier['extension_hourly_rate'].toString()) ?? 0.0;
      if (extRate > 0) {
        hourlyLateRate = extRate;
        rateSourceLabel = 'Tarif Ekstensi';
        hasConfiguredRate = true;
      } else if (rawBusinessDefaultRate != null) {
        hourlyLateRate = 0.0;
        rateSourceLabel = 'Tarif Default Toko';
      }
    } else if (rawBusinessDefaultRate != null) {
      hourlyLateRate = 0.0;
      rateSourceLabel = 'Tarif Default Toko';
    }

    // 4. Daily rate cap
    final hasSnapshotCapKey =
        (primaryItem != null && primaryItem.containsKey('applied_daily_rate_cap')) ||
        (rateSnap != null && rateSnap.containsKey('applied_daily_rate_cap'));
    if (hasSnapshotCapKey) {
      final rawCap = primaryItem?['applied_daily_rate_cap'] ??
          rateSnap?['applied_daily_rate_cap'];
      dailyRateCap = rawCap != null ? double.tryParse(rawCap.toString()) : null;
    } else if (activeBusiness?['late_fee_cap_daily'] == true ||
        activeBusiness?['cap_late_fee_at_daily_rate'] == true) {
      dailyRateCap = modelDailyPrice;
    }

    // Compute deterministic 4-step client preview first
    if (endAt != null && effectiveNow.isAfter(endAt)) {
      lateMinutes = effectiveNow.difference(endAt).inMinutes;
      if (lateMinutes > gracePeriodMinutes) {
        billableMinutes = graceMode == 'forfeit'
            ? lateMinutes
            : math.max(0, lateMinutes - gracePeriodMinutes);
        if (roundingMode == 'exact_minute') {
          billableHours = billableMinutes / 60.0;
          calculatedPenalty = (billableHours * hourlyLateRate).roundToDouble();
        } else if (roundingMode == 'half_hourly_ceil') {
          billableHours = (billableMinutes / 30).ceil() * 0.5;
          calculatedPenalty = (billableHours * hourlyLateRate).roundToDouble();
        } else {
          billableHours = (billableMinutes / 60).ceil().toDouble();
          calculatedPenalty = (billableHours * hourlyLateRate).roundToDouble();
        }

        if (dailyRateCap != null && dailyRateCap > 0 && calculatedPenalty > 0) {
          final fullCycles = billableHours ~/ 24;
          final remHours = math.max(0.0, billableHours - (fullCycles * 24));
          final fullCycleCost = math.min(24 * hourlyLateRate, dailyRateCap);
          final remCycleCost = math.min(remHours * hourlyLateRate, dailyRateCap);
          final cappedPenalty =
              ((fullCycles * fullCycleCost) + remCycleCost).roundToDouble();
          if (cappedPenalty < calculatedPenalty) {
            calculatedPenalty = cappedPenalty;
            wasCapped = true;
          }
        }
      }
    }

    // Reconcile with backend authoritative late_fee_breakdown / late_fee_preview when available
    final rawPreview = liveBreakdown ??
        booking['late_fee_breakdown'] ??
        booking['late_fee_preview'];
    if (rawPreview is Map) {
      final rawServerFee = rawPreview['calculated_fee'] ??
          rawPreview['calculated_late_fee'] ??
          rawPreview['late_fee'];
      final serverFee = rawServerFee != null
          ? double.tryParse(rawServerFee.toString())
          : null;
      final previewSource = rawPreview['rate_source']?.toString();
      final serverRate = double.tryParse(
        (rawPreview['applied_rate'] ?? rawPreview['hourly_rate'])?.toString() ??
            '',
      );
      final bool isExplicitZeroPolicy =
          previewSource == 'none' ||
          (previewSource != null && serverRate == 0);
      final bool localOverdueWithFee =
          lateMinutes > gracePeriodMinutes && calculatedPenalty > 0;
      final bool trustServerPreview =
          serverFee != null &&
          (serverFee > 0 || !localOverdueWithFee || isExplicitZeroPolicy);

      if (trustServerPreview) {
        lateMinutes = int.tryParse(
              (rawPreview['raw_overdue_minutes'] ??
                      rawPreview['overdue_minutes'])
                  ?.toString() ??
                  '',
            ) ??
            lateMinutes;
        billableMinutes = int.tryParse(
              (rawPreview['billable_minutes'] ??
                      rawPreview['chargeable_minutes'])
                  ?.toString() ??
                  '',
            ) ??
            0;
        billableHours =
            double.tryParse(rawPreview['billable_hours']?.toString() ?? '') ??
                (billableMinutes / 60.0);
        if (serverRate != null && (serverRate > 0 || isExplicitZeroPolicy)) {
          hourlyLateRate = serverRate;
          hasConfiguredRate = serverRate > 0 && previewSource != 'none';
        } else if (isExplicitZeroPolicy) {
          hourlyLateRate = 0.0;
          hasConfiguredRate = false;
        }
        calculatedPenalty = serverFee;
        wasCapped =
            rawPreview['cap_applied'] == true || rawPreview['was_capped'] == true;
        if (rawPreview['daily_rate_cap'] != null) {
          dailyRateCap =
              double.tryParse(rawPreview['daily_rate_cap'].toString());
        }
        final rawServerGrace =
            rawPreview['grace_minutes'] ?? rawPreview['grace_period_minutes'];
        if (rawServerGrace != null) {
          gracePeriodMinutes =
              int.tryParse(rawServerGrace.toString()) ?? gracePeriodMinutes;
        }
        if (rawPreview['grace_mode'] != null) {
          graceMode = rawPreview['grace_mode'].toString();
        }
        if (rawPreview['rounding_mode'] != null) {
          roundingMode = rawPreview['rounding_mode'].toString();
        }
        if (previewSource == 'model') {
          rateSourceLabel = 'Tarif Model';
        } else if (previewSource == 'unit' || previewSource == 'asset') {
          rateSourceLabel = 'Tarif Unit';
        } else if (previewSource == 'contract_snapshot' ||
            previewSource == 'snapshot') {
          rateSourceLabel = 'Kontrak Sewa';
        } else if (previewSource == 'business_percent_daily') {
          rateSourceLabel = '% Tarif Harian (Default Toko)';
        } else if (previewSource == 'business_default') {
          rateSourceLabel = 'Tarif Default Toko';
        } else if (previewSource == 'none') {
          rateSourceLabel = 'Tanpa Tarif Denda';
        }
      }
    }

    final bool allowCashierLateFeeWaiver =
        activeBusiness?['allow_cashier_late_fee_waiver'] != false;
    final bool canWaiveLateFee = allowCashierLateFeeWaiver || isCurrentUserOwner;

    final rawWaivedAmount =
        (canWaiveLateFee && enableWaiver) ? requestedWaiverAmount : 0.0;
    final double waivedAmount =
        math.max(0.0, math.min(calculatedPenalty, rawWaivedAmount));
    final double penaltyAmount = math.max(0.0, calculatedPenalty - waivedAmount);
    final String billableHoursLabel = billableHours % 1 == 0
        ? billableHours.toInt().toString()
        : billableHours.toStringAsFixed(1);
    final String billedUnitExpr = roundingMode == 'exact_minute'
        ? '$billableMinutes menit × ${CurrencyFormatter.format(hourlyLateRate)}/jam'
        : '$billableHoursLabel jam × ${CurrencyFormatter.format(hourlyLateRate)}';
    final String breakdownFormulaText = graceMode == 'deductive'
        ? 'Telat $lateMinutes menit - Toleransi $gracePeriodMinutes menit = $billedUnitExpr • $rateSourceLabel'
        : '$billedUnitExpr • $rateSourceLabel';

    return ReturnLateFeeResult(
      lateMinutes: lateMinutes,
      billableMinutes: billableMinutes,
      billableHours: billableHours,
      hourlyLateRate: hourlyLateRate,
      calculatedPenalty: calculatedPenalty,
      gracePeriodMinutes: gracePeriodMinutes,
      graceMode: graceMode,
      roundingMode: roundingMode,
      rateSourceLabel: rateSourceLabel,
      dailyRateCap: dailyRateCap,
      wasCapped: wasCapped,
      canWaiveLateFee: canWaiveLateFee,
      waivedAmount: waivedAmount,
      penaltyAmount: penaltyAmount,
      breakdownFormulaText: breakdownFormulaText,
      isLateFeeRateUnconfigured: !hasConfiguredRate || hourlyLateRate <= 0,
    );
  }
}
