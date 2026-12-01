import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/utils/string_formatter.dart';
import 'package:sewakasir/features/bookings/utils/booking_priority.dart';
import 'package:sewakasir/features/bookings/utils/duration_adjustment_calculator.dart';

void main() {
  group('Batch 5 — formatTitleCase', () {
    test('title-cases all-lowercase strings and preserves mixed-case branding', () {
      expect(formatTitleCase('cabang mataram utara'), 'Cabang Mataram Utara');
      expect(formatTitleCase('  siliragung  '), 'Siliragung');
      expect(formatTitleCase('iPhone 15 Pro'), 'iPhone 15 Pro');
      expect(formatTitleCase('Cabang BALI'), 'Cabang BALI');
      expect(formatTitleCase(''), '');
    });
  });

  group('Batch 5 — bookingPriorityComparator', () {
    test('orders overdue -> due today -> awaiting handover -> active -> returned -> cancelled', () {
      final now = DateTime(2026, 12, 1, 12, 0);
      final list = <Map<String, dynamic>>[
        {'id': 1, 'status': 'cancelled', 'end_at': '2026-12-02T12:00:00'},
        {'id': 2, 'status': 'returned', 'end_at': '2026-12-01T10:00:00'},
        {'id': 3, 'status': 'rented', 'end_at': '2026-12-03T12:00:00'},
        {'id': 4, 'status': 'booked', 'end_at': '2026-12-02T12:00:00'},
        {'id': 5, 'status': 'rented', 'end_at': '2026-12-01T18:00:00'},
        {'id': 6, 'status': 'rented', 'end_at': '2026-12-01T10:00:00'},
      ];

      list.sort((a, b) => bookingPriorityComparator(a, b, now));
      expect(list.map((b) => b['id']).toList(), [6, 5, 4, 3, 2, 1]);
    });
  });

  group('Batch 5 — DurationAdjustmentCalculator', () {
    test('calculates multiplied extension, voucher clamp, and reduction refund accurately', () {
      final now = DateTime(2026, 12, 1, 10, 0);
      final currentEndAt = DateTime(2026, 12, 3, 10, 0);
      const target = DurationAdjustmentTarget(
        itemId: 10,
        label: 'Utama: iPhone 15',
        shortName: 'iPhone 15',
        isPrimary: true,
        currentDurationHours: 48,
        currentPrice: 300000,
      );
      const option = DurationOption(
        rateId: 1,
        hours: 24,
        price: 150000,
        label: '1 Hari (24 Jam)',
      );

      final extSummary = DurationAdjustmentCalculator.calculateSummary(
        isIncrease: true,
        target: target,
        option: option,
        multiplier: 2,
        originalTotalBill: 300000,
        alreadyPaidNet: 300000,
        currentEndAt: currentEndAt,
        now: now,
        hasValidReductionOptions: true,
        appliedVoucherCode: 'HEMAT50',
        appliedVoucherDiscount: 50000,
      );
      expect(extSummary.totalDeltaHours, 48);
      expect(extSummary.extensionSubtotal, 300000);
      expect(extSummary.netExtensionAmount, 250000);
      expect(extSummary.estimatedNewTotal, 550000);
      expect(extSummary.newEndAt, DateTime(2026, 12, 5, 10, 0));

      final redSummary = DurationAdjustmentCalculator.calculateSummary(
        isIncrease: false,
        target: target,
        option: option,
        multiplier: 1,
        originalTotalBill: 300000,
        alreadyPaidNet: 300000,
        currentEndAt: currentEndAt,
        now: now,
        hasValidReductionOptions: true,
      );
      expect(redSummary.isValidAdjustment, isTrue);
      expect(redSummary.estimatedNewTotal, 150000);
      expect(redSummary.refundDue, 150000);
      expect(redSummary.newEndAt, DateTime(2026, 12, 2, 10, 0));
    });
  });
}
