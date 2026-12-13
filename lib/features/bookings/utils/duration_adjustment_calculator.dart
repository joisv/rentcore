import '../../../core/utils/currency_formatter.dart';
import '../../../core/utils/date_formatter.dart';

/// Shared fallback hourly rate used only when no configured rate exists
/// (late fee, extension pricing, or handover hourly calc). One constant so
/// the three silent fallbacks never drift apart.
const double defaultHourlyRateFallback = 15000.0;

/// Represents a primary rental unit or add-on item eligible for duration adjustment.
class DurationAdjustmentTarget {
  final int? itemId;
  final String label;
  final String shortName;
  final bool isPrimary;
  final int currentDurationHours;
  final double currentPrice;
  final Map<String, dynamic>? model;

  const DurationAdjustmentTarget({
    this.itemId,
    required this.label,
    required this.shortName,
    required this.isPrimary,
    required this.currentDurationHours,
    required this.currentPrice,
    this.model,
  });
}

/// Represents a single duration rate chip (configured pricing tier or prorated quick-hour).
class DurationOption {
  final int? rateId;
  final int hours;
  final double price;
  final String label;
  final bool isQuickHour;

  const DurationOption({
    this.rateId,
    required this.hours,
    required this.price,
    required this.label,
    this.isQuickHour = false,
  });
}

/// Pure calculation output rendered by the duration adjustment summary and CTA buttons.
class DurationAdjustmentSummary {
  final int maxAllowedMultiplier;
  final int effectiveMultiplier;
  final int totalDeltaHours;
  final double totalAdjustmentAmount;
  final double extensionSubtotal;
  final bool hasAppliedVoucher;
  final double effectiveVoucherDiscount;
  final double netExtensionAmount;
  final double fee;
  final double deltaFee;
  final DateTime? newEndAt;
  final bool isEndAtInPast;
  final bool isBelowMinimumDuration;
  final bool isValidAdjustment;
  final double estimatedNewTotal;
  final double refundDue;

  const DurationAdjustmentSummary({
    required this.maxAllowedMultiplier,
    required this.effectiveMultiplier,
    required this.totalDeltaHours,
    required this.totalAdjustmentAmount,
    required this.extensionSubtotal,
    required this.hasAppliedVoucher,
    required this.effectiveVoucherDiscount,
    required this.netExtensionAmount,
    required this.fee,
    required this.deltaFee,
    required this.newEndAt,
    required this.isEndAtInPast,
    required this.isBelowMinimumDuration,
    required this.isValidAdjustment,
    required this.estimatedNewTotal,
    required this.refundDue,
  });
}

/// Computes net rental amount paid for [booking] across non-void payments:
/// sums rental inflows (`settlement`, `dp`, `rental`, `extension`, `exchange`,
/// explicitly excluding `penalty`) minus `refund` / outflow payments.
double calculateNetRentalPaid(
  Map<String, dynamic> booking, {
  bool fallbackToPaidAmount = false,
}) {
  final payments = (booking['payments'] as List?) ?? const [];
  double netPaid = 0.0;
  for (final p in payments) {
    if (p is! Map) continue;
    final status = p['status']?.toString().toLowerCase();
    if (status == 'void' || status == 'voided') continue;

    final type = p['type']?.toString().toLowerCase() ?? '';
    final dir = p['direction']?.toString().toLowerCase() ?? '';
    if (type == 'penalty') continue;

    final amt = CurrencyFormatter.parse(p['amount'] ?? 0);
    final isRefundOrOutflow = dir == 'outflow' || type == 'refund';
    final isRentalType = type == 'settlement' ||
        type == 'dp' ||
        type == 'rental' ||
        type == 'extension' ||
        type == 'exchange';

    if (isRefundOrOutflow) {
      netPaid -= amt.abs();
    } else if (isRentalType || (type.isEmpty && dir == 'inflow')) {
      netPaid += amt;
    }
  }
  if (fallbackToPaidAmount && payments.isEmpty && booking['paid_amount'] != null) {
    netPaid = CurrencyFormatter.parse(booking['paid_amount']);
  }
  return netPaid < 0 ? 0.0 : netPaid;
}

/// Resolves total penalty due for [booking], summing `late_fee + damage_fee`
/// whenever `return_inspection.total_penalty` is not explicitly provided.
double resolveTotalPenaltyDue(Map<String, dynamic> booking) {
  final returnInspection =
      (booking['return_inspection'] as Map?) ??
      (booking['returnInspection'] as Map?) ??
      const {};
  final inspectionLateFee = CurrencyFormatter.parse(
    returnInspection['late_fee'],
  );
  final inspectionDamageFee = CurrencyFormatter.parse(
    returnInspection['damage_fee'],
  );
  final fallbackInspectionPenalty = inspectionLateFee + inspectionDamageFee;
  return CurrencyFormatter.parse(
    returnInspection['total_penalty'] ??
        (fallbackInspectionPenalty > 0
            ? fallbackInspectionPenalty
            : (returnInspection['penalty_amount'] ??
                  booking['total_penalty'] ??
                  booking['penalty_amount'] ??
                  booking['late_fee'] ??
                  0)),
  );
}

/// Sums non-void `penalty` payments already recorded for [booking].
double calculatePenaltyPaid(Map<String, dynamic> booking) {
  final payments = (booking['payments'] as List?) ?? const [];
  double paid = 0.0;
  for (final p in payments) {
    if (p is! Map) continue;
    final status = p['status']?.toString().toLowerCase();
    if (status == 'void' || status == 'voided') continue;
    if (p['type']?.toString().toLowerCase() == 'penalty') {
      paid += CurrencyFormatter.parse(p['amount'] ?? 0);
    }
  }
  return paid;
}

/// Computes remaining unpaid rental balance for a booking queue card or exchange flow.
double calculateBookingRemainingBalance(Map<String, dynamic> booking) {
  final rawExplicit =
      booking['remaining_balance'] ?? booking['unpaid_balance'];
  if (rawExplicit != null) {
    final parsed = CurrencyFormatter.parse(rawExplicit);
    return parsed > 0 ? parsed : 0.0;
  }

  final totalBill = CurrencyFormatter.parse(
    booking['total_bill'] ??
        booking['total_amount'] ??
        booking['total_price'] ??
        0,
  );
  if (totalBill <= 0) return 0.0;

  final payments = (booking['payments'] as List?) ?? const [];
  final hasPaymentDetails =
      payments.isNotEmpty || booking['paid_amount'] != null;
  final payStatus =
      booking['payment_status']?.toString().trim().toLowerCase() ?? '';
  if (!hasPaymentDetails &&
      (payStatus.isEmpty || payStatus == 'paid' || payStatus == 'lunas')) {
    return 0.0;
  }

  final netPaid = calculateNetRentalPaid(booking, fallbackToPaidAmount: true);
  final remaining = totalBill - netPaid;
  return remaining > 0 ? remaining : 0.0;
}

/// Pure pricing, proration, voucher, boundary, and refund calculator for rental duration adjustments.
class DurationAdjustmentCalculator {
  const DurationAdjustmentCalculator._();

  static const int maxMultiplierCap = 30;

  static Map<String, dynamic>? resolvePrimaryModel(Map<String, dynamic> booking) {
    final rawItems = booking['items'] as List?;
    if (rawItems != null && rawItems.isNotEmpty) {
      final first = rawItems.first;
      if (first is Map) {
        final asset = first['asset'] as Map?;
        if (asset != null && asset['model'] is Map) {
          return Map<String, dynamic>.from(asset['model'] as Map);
        }
      }
    }
    final primaryAsset =
        (booking['primary_asset'] as Map?) ??
        (booking['active_asset'] as Map?) ??
        (booking['device'] as Map?) ??
        {};
    if (primaryAsset['model'] is Map) {
      return Map<String, dynamic>.from(primaryAsset['model'] as Map);
    }
    if (primaryAsset['asset_model'] is Map) {
      return Map<String, dynamic>.from(primaryAsset['asset_model'] as Map);
    }
    return null;
  }

  static List<DurationAdjustmentTarget> buildTargets(
    Map<String, dynamic> booking,
    Map<String, dynamic>? resolvedModel,
  ) {
    final deviceModel = resolvedModel?['name']?.toString() ?? 'Unit Sewa';
    final rawItems = booking['items'] as List?;
    final targets = <DurationAdjustmentTarget>[];

    if (rawItems != null && rawItems.isNotEmpty) {
      Map? primaryItem;
      for (final it in rawItems) {
        if (it is Map && it['item_type'] == 'primary') {
          primaryItem = it;
          break;
        }
      }
      primaryItem ??= rawItems.first is Map ? (rawItems.first as Map) : null;
      if (primaryItem != null) {
        final pAsset = primaryItem['asset'] as Map? ?? {};
        final pModel = pAsset['model'] as Map? ?? resolvedModel;
        final pName = pModel?['name']?.toString() ?? deviceModel;
        final pDur =
            int.tryParse(primaryItem['duration_value']?.toString() ?? '') ??
            int.tryParse(booking['duration_hours']?.toString() ?? '24') ??
            24;
        final pPrice = (primaryItem['unit_price'] != null)
            ? CurrencyFormatter.parse(primaryItem['unit_price'])
            : CurrencyFormatter.parse(
                booking['primary_subtotal'] ?? booking['total_bill'] ?? 0,
              );

        targets.add(
          DurationAdjustmentTarget(
            itemId: primaryItem['id'] as int?,
            label: 'Utama: $pName',
            shortName: pName,
            isPrimary: true,
            currentDurationHours: pDur,
            currentPrice: pPrice,
            model: pModel != null ? Map<String, dynamic>.from(pModel) : null,
          ),
        );
      }

      for (final it in rawItems) {
        if (it is Map && it['item_type'] == 'addon') {
          final aAsset = it['asset'] as Map? ?? {};
          final aModel = aAsset['model'] as Map?;
          final aName = aModel?['name']?.toString() ?? 'Aksesoris';
          final aDur =
              int.tryParse(it['duration_value']?.toString() ?? '') ??
              int.tryParse(booking['duration_hours']?.toString() ?? '24') ??
              24;
          final aPrice = CurrencyFormatter.parse(it['unit_price'] ?? 0);

          targets.add(
            DurationAdjustmentTarget(
              itemId: it['id'] as int?,
              label: 'Add-on: $aName',
              shortName: aName,
              isPrimary: false,
              currentDurationHours: aDur,
              currentPrice: aPrice,
              model: aModel != null ? Map<String, dynamic>.from(aModel) : null,
            ),
          );
        }
      }
    }

    if (targets.isEmpty) {
      final pDur =
          int.tryParse(booking['duration_hours']?.toString() ?? '24') ?? 24;
      final pPrice = CurrencyFormatter.parse(
        booking['primary_subtotal'] ?? booking['total_bill'] ?? 0,
      );
      targets.add(
        DurationAdjustmentTarget(
          itemId: null,
          label: 'Utama: $deviceModel',
          shortName: deviceModel,
          isPrimary: true,
          currentDurationHours: pDur,
          currentPrice: pPrice,
          model: resolvedModel,
        ),
      );
    }

    return targets;
  }

  static List<DurationOption> durationOptionsForTarget(
    Map<String, dynamic>? model, {
    double? fallbackCurrentPrice,
    int? fallbackCurrentHours,
  }) {
    final rawTiers =
        (model?['pricing_tiers'] as List?) ??
        (model?['pricingTiers'] as List?) ??
        [];
    final tierOptions = <DurationOption>[];

    for (final t in rawTiers) {
      if (t is Map) {
        final rateId = (t['id'] is num)
            ? (t['id'] as num).toInt()
            : int.tryParse(t['id']?.toString() ?? '');
        final val = int.tryParse(t['duration_value']?.toString() ?? '') ?? 0;
        final unit = (t['duration_unit']?.toString() ?? 'hour').toLowerCase();
        var hours = int.tryParse(t['duration_hours']?.toString() ?? '0') ?? 0;
        if (hours <= 0 && val > 0) {
          if (unit == 'day' || unit == 'hari') {
            hours = val * 24;
          } else if (unit == 'week' || unit == 'minggu') {
            hours = val * 168;
          } else {
            hours = val;
          }
        }
        final price = (t['price'] is num)
            ? (t['price'] as num).toDouble()
            : (double.tryParse(t['price']?.toString() ?? '0') ?? 0.0);
        final isActive = t['is_active'] != false;
        if (hours > 0 && isActive) {
          final effectiveVal = val > 0
              ? val
              : (hours % 24 == 0 ? hours ~/ 24 : hours);
          String lbl;
          if (unit == 'day' ||
              unit == 'hari' ||
              (hours >= 24 && hours % 24 == 0 && unit != 'hour')) {
            final days = (unit == 'day' || unit == 'hari')
                ? effectiveVal
                : (hours ~/ 24);
            lbl = '$days Hari ($hours Jam)';
          } else if (unit == 'week' || unit == 'minggu') {
            lbl = '$effectiveVal Minggu ($hours Jam)';
          } else {
            lbl = '$hours Jam';
          }
          tierOptions.add(
            DurationOption(
              rateId: rateId,
              hours: hours,
              price: price,
              label: lbl,
              isQuickHour: false,
            ),
          );
        }
      }
    }

    tierOptions.sort((a, b) => a.hours.compareTo(b.hours));

    if (tierOptions.isNotEmpty) {
      return tierOptions;
    }

    double? baseHourlyRate;
    final rawTierHourly = model?['tier']?['hourly_rate'] ?? model?['hourly_rate'];
    if (rawTierHourly is num && rawTierHourly > 0) {
      baseHourlyRate = rawTierHourly.toDouble();
    }
    if (baseHourlyRate == null &&
        fallbackCurrentPrice != null &&
        fallbackCurrentPrice > 0 &&
        fallbackCurrentHours != null &&
        fallbackCurrentHours > 0) {
      baseHourlyRate = fallbackCurrentPrice / fallbackCurrentHours;
    }
    baseHourlyRate ??= defaultHourlyRateFallback;

    return [
      DurationOption(
        hours: 24,
        price: (baseHourlyRate * 24).roundToDouble(),
        label: '1 Hari (24 Jam)',
        isQuickHour: false,
      ),
    ];
  }

  static double calculateAlreadyPaidNet(Map<String, dynamic> booking) {
    return calculateNetRentalPaid(booking, fallbackToPaidAmount: true);
  }

  static bool isOptionValidForReduction(
    DurationOption option,
    DurationAdjustmentTarget target,
    DateTime? currentEndAt,
    DateTime now,
  ) {
    if (target.currentDurationHours - option.hours < 1) {
      return false;
    }
    if (target.isPrimary && currentEndAt != null) {
      final candidateEndAt = currentEndAt.subtract(
        Duration(hours: option.hours),
      );
      if (!candidateEndAt.isAfter(now)) {
        return false;
      }
    }
    return true;
  }

  static int computeMaxMultiplier({
    required bool isIncrease,
    required int optionHours,
    required int currentDurationHours,
    required bool isPrimary,
    required DateTime? currentEndAt,
    DateTime? now,
  }) {
    if (isIncrease || optionHours <= 0) {
      return maxMultiplierCap;
    }
    var maxAllowedHours = (currentDurationHours - 1).clamp(0, 100000);
    if (isPrimary && currentEndAt != null) {
      final remainingMinutes = currentEndAt
          .difference(now ?? DateTime.now())
          .inMinutes;
      final maxByDeadline = remainingMinutes > 0 ? (remainingMinutes ~/ 60) : 0;
      if (maxByDeadline < maxAllowedHours) {
        maxAllowedHours = maxByDeadline;
      }
    }
    return (maxAllowedHours ~/ optionHours).clamp(1, maxMultiplierCap);
  }

  static DurationAdjustmentSummary calculateSummary({
    required bool isIncrease,
    required DurationAdjustmentTarget target,
    required DurationOption option,
    required int multiplier,
    required double originalTotalBill,
    required double alreadyPaidNet,
    required DateTime? currentEndAt,
    required DateTime now,
    required bool hasValidReductionOptions,
    String? appliedVoucherCode,
    double appliedVoucherDiscount = 0.0,
  }) {
    final maxAllowedMultiplier = computeMaxMultiplier(
      isIncrease: isIncrease,
      optionHours: option.hours,
      currentDurationHours: target.currentDurationHours,
      isPrimary: target.isPrimary,
      currentEndAt: currentEndAt,
      now: now,
    );
    final effectiveMultiplier = multiplier.clamp(1, maxAllowedMultiplier);
    final totalDeltaHours = option.hours * effectiveMultiplier;
    final totalAdjustmentAmount = option.price * effectiveMultiplier;
    final extensionSubtotal = totalAdjustmentAmount;
    final hasAppliedVoucher =
        isIncrease &&
        appliedVoucherCode != null &&
        appliedVoucherCode.isNotEmpty;
    final effectiveVoucherDiscount = hasAppliedVoucher
        ? appliedVoucherDiscount.clamp(0.0, extensionSubtotal)
        : 0.0;
    final netExtensionAmount =
        (extensionSubtotal - effectiveVoucherDiscount).clamp(
          0.0,
          double.infinity,
        );
    final fee = isIncrease ? netExtensionAmount : totalAdjustmentAmount;
    final deltaFee = isIncrease ? netExtensionAmount : -totalAdjustmentAmount;

    DateTime? newEndAt;
    bool isEndAtInPast = false;
    if (target.isPrimary && currentEndAt != null) {
      if (isIncrease) {
        newEndAt = currentEndAt.add(Duration(hours: totalDeltaHours));
      } else {
        newEndAt = currentEndAt.subtract(Duration(hours: totalDeltaHours));
        isEndAtInPast = !newEndAt.isAfter(now);
      }
    } else if (currentEndAt != null) {
      newEndAt = currentEndAt;
    }

    final isBelowMinimumDuration =
        !isIncrease && (target.currentDurationHours - totalDeltaHours < 1);
    final isValidAdjustment =
        isIncrease ||
        (hasValidReductionOptions &&
            !isEndAtInPast &&
            !isBelowMinimumDuration);

    final estimatedNewTotal = (originalTotalBill + deltaFee).clamp(
      0.0,
      double.infinity,
    );
    final refundDue =
        (!isIncrease && isValidAdjustment && alreadyPaidNet > estimatedNewTotal)
        ? (alreadyPaidNet - estimatedNewTotal)
        : 0.0;

    return DurationAdjustmentSummary(
      maxAllowedMultiplier: maxAllowedMultiplier,
      effectiveMultiplier: effectiveMultiplier,
      totalDeltaHours: totalDeltaHours,
      totalAdjustmentAmount: totalAdjustmentAmount,
      extensionSubtotal: extensionSubtotal,
      hasAppliedVoucher: hasAppliedVoucher,
      effectiveVoucherDiscount: effectiveVoucherDiscount,
      netExtensionAmount: netExtensionAmount,
      fee: fee,
      deltaFee: deltaFee,
      newEndAt: newEndAt,
      isEndAtInPast: isEndAtInPast,
      isBelowMinimumDuration: isBelowMinimumDuration,
      isValidAdjustment: isValidAdjustment,
      estimatedNewTotal: estimatedNewTotal,
      refundDue: refundDue,
    );
  }

  static DateTime? parseBookingEndAt(Map<String, dynamic> booking) {
    return DateFormatter.parseLocal(booking['end_at']);
  }
}
