import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/features/bookings/domain/return_late_fee_calculator.dart';

void main() {
  final baseEndAt = DateTime(2026, 12, 1, 10, 0);

  Map<String, dynamic> buildBooking({
    DateTime? endAt,
    Map<String, dynamic>? activeItem,
    Map<String, dynamic>? model,
    Map<String, dynamic>? lateFeeBreakdown,
  }) {
    final resolvedEndAt = endAt ?? baseEndAt;
    return {
      'id': 1,
      'booking_code': 'RC-2026-0001',
      'end_at': resolvedEndAt.toIso8601String(),
      'active_item': ?activeItem,
      'asset_model': ?model,
      'late_fee_breakdown': ?lateFeeBreakdown,
    };
  }

  group('ReturnLateFeeCalculator', () {
    test('on-time and early returns incur zero penalty', () {
      final exact = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(),
        now: baseEndAt,
      );
      expect(exact.lateMinutes, 0);
      expect(exact.calculatedPenalty, 0.0);
      expect(exact.penaltyAmount, 0.0);
      expect(exact.isLateBeyondGrace, isFalse);

      final early = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(),
        now: baseEndAt.subtract(const Duration(minutes: 30)),
      );
      expect(early.lateMinutes, 0);
      expect(early.calculatedPenalty, 0.0);
      expect(early.isLateBeyondGrace, isFalse);
    });

    test('grace-period boundary: exactly at grace is free; 1 min past bills deductive vs forfeit', () {
      final business = {
        'late_fee_grace_minutes': 30,
        'late_fee_grace_mode': 'deductive',
        'late_fee_rounding': 'hourly_ceil',
        'late_fee_default_rate': 20000,
      };

      final atBoundary = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(),
        activeBusiness: business,
        now: baseEndAt.add(const Duration(minutes: 30)),
      );
      expect(atBoundary.lateMinutes, 30);
      expect(atBoundary.isLateBeyondGrace, isFalse);
      expect(atBoundary.calculatedPenalty, 0.0);

      // 31 minutes late with 30m deductive grace -> 1 billable minute -> ceil to 1 hour = Rp 20.000
      final deductive = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(),
        activeBusiness: business,
        now: baseEndAt.add(const Duration(minutes: 31)),
      );
      expect(deductive.isLateBeyondGrace, isTrue);
      expect(deductive.billableMinutes, 1);
      expect(deductive.billableHours, 1.0);
      expect(deductive.calculatedPenalty, 20000.0);
      expect(deductive.breakdownFormulaText, contains('Telat 31 menit - Toleransi 30 menit'));

      // 75 minutes late with 30m forfeit grace -> full 75 billable minutes -> ceil to 2 hours = Rp 40.000
      final forfeit = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(),
        activeBusiness: {
          ...business,
          'late_fee_grace_mode': 'forfeit',
        },
        now: baseEndAt.add(const Duration(minutes: 75)),
      );
      expect(forfeit.billableMinutes, 75);
      expect(forfeit.billableHours, 2.0);
      expect(forfeit.calculatedPenalty, 40000.0);
    });

    test('supports hourly_ceil, half_hourly_ceil, exact_minute, and daily rate cap', () {
      final model = {
        'late_fee_per_hour': 30000,
        'pricing_tiers': [
          {'duration_unit': 'day', 'duration_value': 1, 'price': 150000},
        ],
      };

      // 75m overdue, 15m deductive grace -> 60m? Wait: 95m - 15m = 80m
      // half_hourly_ceil: ceil(80/30) * 0.5 = 1.5h -> 45,000
      final halfHourly = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(model: model),
        activeBusiness: {
          'late_fee_grace_minutes': 15,
          'late_fee_grace_mode': 'deductive',
          'late_fee_rounding': 'half_hourly_ceil',
        },
        now: baseEndAt.add(const Duration(minutes: 95)),
      );
      expect(halfHourly.rateSourceLabel, 'Tarif Model');
      expect(halfHourly.billableHours, 1.5);
      expect(halfHourly.calculatedPenalty, 45000.0);

      // exact_minute: 30m billable = 0.5h -> 15,000
      final exactMin = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(model: model),
        activeBusiness: {
          'late_fee_grace_minutes': 15,
          'late_fee_grace_mode': 'deductive',
          'late_fee_rounding': 'exact_minute',
        },
        now: baseEndAt.add(const Duration(minutes: 45)),
      );
      expect(exactMin.billableMinutes, 30);
      expect(exactMin.calculatedPenalty, 15000.0);
      expect(exactMin.breakdownFormulaText, contains('30 menit'));

      // Daily cap: 10h * 30,000 = 300,000 capped to 150,000/day
      final cappedSingleDay = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(model: model),
        activeBusiness: {
          'late_fee_grace_minutes': 0,
          'late_fee_grace_mode': 'forfeit',
          'late_fee_rounding': 'hourly_ceil',
          'late_fee_cap_daily': true,
        },
        now: baseEndAt.add(const Duration(hours: 10)),
      );
      expect(cappedSingleDay.dailyRateCap, 150000.0);
      expect(cappedSingleDay.wasCapped, isTrue);
      expect(cappedSingleDay.calculatedPenalty, 150000.0);

      // Multi-day cap: 26h = 1 full cycle (150k) + 2h remainder (60k < 150k) = 210,000
      final cappedMultiDay = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(model: model),
        activeBusiness: {
          'late_fee_grace_minutes': 0,
          'late_fee_grace_mode': 'forfeit',
          'late_fee_rounding': 'hourly_ceil',
          'late_fee_cap_daily': true,
        },
        now: baseEndAt.add(const Duration(hours: 26)),
      );
      expect(cappedMultiDay.wasCapped, isTrue);
      expect(cappedMultiDay.calculatedPenalty, 210000.0);
    });

    test('resolves cascading rate precedence and percent_daily business default', () {
      // Percent of daily rate: 10% of 200,000 = 20,000/jam
      final percentDaily = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(
          model: {
            'pricing_tiers': [
              {'duration_hours': 24, 'price': 200000},
            ],
          },
        ),
        activeBusiness: {
          'late_fee_grace_minutes': 0,
          'late_fee_grace_mode': 'forfeit',
          'late_fee_default_type': 'percent_daily',
          'late_fee_default_rate': 10,
        },
        now: baseEndAt.add(const Duration(hours: 2)),
      );
      expect(percentDaily.hourlyLateRate, 20000.0);
      expect(percentDaily.rateSourceLabel, '% Tarif Harian (Default Toko)');
      expect(percentDaily.calculatedPenalty, 40000.0);

      // Contract snapshot overrides model and business default
      final snapshotWins = ReturnLateFeeCalculator.calculate(
        booking: buildBooking(
          activeItem: {
            'applied_hourly_late_fee': 50000,
            'applied_grace_period_minutes': 0,
            'asset': {
              'hourly_late_fee': 35000,
              'model': {'late_fee_per_hour': 25000},
            },
          },
        ),
        activeBusiness: {'late_fee_default_rate': 10000},
        now: baseEndAt.add(const Duration(hours: 1)),
      );
      expect(snapshotWins.hourlyLateRate, 50000.0);
      expect(snapshotWins.rateSourceLabel, 'Kontrak Sewa');
      expect(snapshotWins.calculatedPenalty, 50000.0);
    });

    test('applies manager discount waivers with role permission and clamping', () {
      final booking = buildBooking(
        activeItem: {
          'applied_hourly_late_fee': 25000,
          'applied_grace_period_minutes': 0,
        },
      );
      final twoHoursLate = baseEndAt.add(const Duration(hours: 2)); // 50,000

      // Staff blocked when allow_cashier_late_fee_waiver is false
      final staffBlocked = ReturnLateFeeCalculator.calculate(
        booking: booking,
        activeBusiness: {'allow_cashier_late_fee_waiver': false},
        isCurrentUserOwner: false,
        enableWaiver: true,
        requestedWaiverAmount: 20000,
        now: twoHoursLate,
      );
      expect(staffBlocked.canWaiveLateFee, isFalse);
      expect(staffBlocked.waivedAmount, 0.0);
      expect(staffBlocked.penaltyAmount, 50000.0);

      // Owner can still waive even when cashier waiver is disabled
      final ownerPartial = ReturnLateFeeCalculator.calculate(
        booking: booking,
        activeBusiness: {'allow_cashier_late_fee_waiver': false},
        isCurrentUserOwner: true,
        enableWaiver: true,
        requestedWaiverAmount: 20000,
        now: twoHoursLate,
      );
      expect(ownerPartial.canWaiveLateFee, isTrue);
      expect(ownerPartial.waivedAmount, 20000.0);
      expect(ownerPartial.penaltyAmount, 30000.0);

      // Waiver exceeding calculated penalty clamps cleanly to full waiver (penalty = 0)
      final clampedHigh = ReturnLateFeeCalculator.calculate(
        booking: booking,
        activeBusiness: {'allow_cashier_late_fee_waiver': true},
        enableWaiver: true,
        requestedWaiverAmount: 999999,
        now: twoHoursLate,
      );
      expect(clampedHigh.waivedAmount, 50000.0);
      expect(clampedHigh.penaltyAmount, 0.0);
    });

    test('reconciles authoritative server breakdown while ignoring bogus zero on overdue item', () {
      final booking = buildBooking(
        activeItem: {
          'applied_hourly_late_fee': 20000,
          'applied_grace_period_minutes': 0,
        },
      );
      final twoHoursLate = baseEndAt.add(const Duration(hours: 2));

      final trusted = ReturnLateFeeCalculator.calculate(
        booking: booking,
        liveBreakdown: {
          'calculated_fee': 75000,
          'raw_overdue_minutes': 150,
          'billable_minutes': 150,
          'billable_hours': 2.5,
          'applied_rate': 30000,
          'rate_source': 'model',
          'cap_applied': true,
          'daily_rate_cap': 75000,
        },
        now: twoHoursLate,
      );
      expect(trusted.calculatedPenalty, 75000.0);
      expect(trusted.rateSourceLabel, 'Tarif Model');
      expect(trusted.wasCapped, isTrue);

      // Zero server preview ignored when local booking is overdue with positive fee
      final zeroIgnored = ReturnLateFeeCalculator.calculate(
        booking: booking,
        liveBreakdown: {'calculated_fee': 0},
        now: twoHoursLate,
      );
      expect(zeroIgnored.calculatedPenalty, 40000.0);
    });

    test(
      'respects explicit zero late-fee store policy and authoritative server rate_source=none',
      () {
        // Reproduces RC-261213-5P9PS3AE: store default = 0, snapshot extension_hourly_rate = 0,
        // daily cap = 50,000, overdue 15h -> must NOT invent Rp 15.000/jam fallback or Rp 50.000 penalty.
        final zeroRateBooking = buildBooking(
          activeItem: {
            'applied_hourly_late_fee': '0.00',
            'applied_daily_rate_cap': '50000.00',
            'applied_grace_period_minutes': 15,
            'applied_late_fee_grace_mode': 'forfeit',
            'applied_late_fee_rounding_mode': 'hourly_ceil',
            'rate_snapshot': {
              'applied_hourly_late_fee': '0',
              'extension_hourly_rate': '0',
              'applied_daily_rate_cap': '50000',
            },
          },
        );
        final fifteenHoursLate = baseEndAt.add(const Duration(hours: 15));

        final localOnly = ReturnLateFeeCalculator.calculate(
          booking: zeroRateBooking,
          activeBusiness: {
            'default_hourly_late_fee': '0.00',
            'late_fee_default_rate': 0,
            'late_fee_default_type': 'fixed',
            'late_fee_grace_minutes': 15,
            'late_fee_grace_mode': 'forfeit',
            'late_fee_rounding': 'hourly_ceil',
            'late_fee_cap_daily': true,
          },
          now: fifteenHoursLate,
        );
        expect(localOnly.hourlyLateRate, 0.0);
        expect(localOnly.calculatedPenalty, 0.0);
        expect(localOnly.penaltyAmount, 0.0);
        expect(localOnly.wasCapped, isFalse);

        // Even when local calculation would otherwise be non-zero, an explicit server
        // preview with rate_source: 'none' and applied_rate: 0 is authoritative.
        final serverNone = ReturnLateFeeCalculator.calculate(
          booking: buildBooking(
            activeItem: {'applied_hourly_late_fee': 20000},
          ),
          liveBreakdown: {
            'calculated_fee': 0,
            'calculated_late_fee': 0,
            'applied_rate': 0,
            'hourly_rate': 0,
            'rate_source': 'none',
            'is_late': true,
            'overdue_minutes': 900,
            'billable_minutes': 900,
            'billable_hours': 15,
            'cap_applied': false,
            'daily_rate_cap': 50000,
          },
          now: fifteenHoursLate,
        );
        expect(serverNone.hourlyLateRate, 0.0);
        expect(serverNone.calculatedPenalty, 0.0);
        expect(serverNone.penaltyAmount, 0.0);
        expect(serverNone.wasCapped, isFalse);
        expect(serverNone.rateSourceLabel, 'Tanpa Tarif Denda');
      },
    );
  });
}
