import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/utils/collateral_helper.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/bookings_screen.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/direct_rental_helpers.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/bookings/utils/booking_priority.dart';
import 'package:sewakasir/features/vouchers/data/voucher_repository.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';

class _FakeBookingRepository extends BookingRepository {
  List<Map<String, dynamic>> bookings = [];

  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    return bookings;
  }
}

/// First validation resolves immediately; every later call stays pending so
/// the test can observe the in-flight revalidation UI state.
class _SequencedVoucherRepository extends VoucherRepository {
  int calls = 0;
  final Completer<Map<String, dynamic>> pending = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> validateVoucher(
    String code,
    double subtotal, {
    dynamic branchId,
    int? customerId,
  }) {
    calls++;
    if (calls == 1) {
      return Future.value({
        'voucher_id': 55,
        'code': code.trim().toUpperCase(),
        'calculated_discount': 60000.0,
      });
    }
    return pending.future;
  }
}

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState initialState;
  _TestBusinessNotifier(this.initialState);

  @override
  BusinessState build() => initialState;
}

const _businessState = BusinessState(
  activeBusinessId: 10,
  activeBusinessName: 'SewaKasir Store',
  activeBranchId: 1,
  activeBranchName: 'Cabang Pusat',
  businesses: [
    {
      'id': 10,
      'name': 'SewaKasir Store',
      'branches': [
        {'id': 1, 'name': 'Cabang Pusat'},
      ],
    },
  ],
);

void main() {
  group('booking_priority', () {
    final now = DateTime(2026, 12, 7, 12, 0);

    Map<String, dynamic> booking(
      String status, {
      DateTime? endAt,
      int id = 1,
    }) {
      return {
        'id': id,
        'status': status,
        'end_at': (endAt ?? now.add(const Duration(hours: 4))).toIso8601String(),
      };
    }

    test('maps returned/completed, expired/no-show, and cancelled to terminal buckets', () {
      expect(getBookingPriority(booking('returned'), now), 5);
      expect(getBookingPriority(booking('completed'), now), 5);
      expect(getBookingPriority(booking('no_show'), now), 6);
      expect(
        getBookingPriority(
          booking('expired', endAt: now.subtract(const Duration(days: 1))),
          now,
        ),
        6,
        reason: 'expired bookings must never be treated as overdue active rentals',
      );
      expect(getBookingPriority(booking('cancelled'), now), 7);
    });

    test('keeps late_pickup in the awaiting-handover bucket despite a past end_at', () {
      expect(
        getBookingPriority(
          booking('late_pickup', endAt: now.subtract(const Duration(hours: 3))),
          now,
        ),
        3,
      );
      expect(getBookingPriority(booking('booked'), now), 3);
      expect(getBookingPriority(booking('waiting_handover'), now), 3);
    });

    test('still ranks active rentals by overdue and due-today deadlines', () {
      expect(
        getBookingPriority(
          booking('rented', endAt: now.subtract(const Duration(hours: 1))),
          now,
        ),
        1,
      );
      expect(getBookingPriority(booking('rented'), now), 2);
      expect(
        getBookingPriority(
          booking('rented', endAt: now.add(const Duration(days: 2))),
          now,
        ),
        4,
      );
      expect(
        getBookingPriority(
          booking('unknown', endAt: now.add(const Duration(days: 2))),
          now,
        ),
        8,
      );
    });
  });

  group('collateral_helper', () {
    test('falls back to default presets only when no custom types exist', () {
      final defaults = resolveBusinessCollateralTypes(null);
      expect(defaults, isNotEmpty);
      expect(defaults.any((c) => c.id == 'ektp'), isTrue);

      final custom = resolveBusinessCollateralTypes({
        'collateral_types': [
          {'id': 'ktp', 'name': 'e-KTP', 'input_mode': 'vault_slot', 'is_active': true},
          {'id': 'motor_bpkb', 'name': 'BPKB Motor', 'input_mode': 'vault_slot', 'is_active': false},
        ],
      });
      expect(custom.map((c) => c.id).toList(), ['ktp', 'motor_bpkb']);
      expect(custom.last.isActive, isFalse);
      expect(custom.first.inputMode, CollateralInputMode.vaultSlot);
    });

    test('normalizes business flags and detects secured/no-collateral records', () {
      expect(resolveEnableCollateral({'enable_collateral': 1}), isTrue);
      expect(resolveEnableCollateral({'enable_collateral': 'true'}), isTrue);
      expect(resolveEnableCollateral({'enable_collateral': 0}), isFalse);
      expect(resolveRequireCollateral(null), isFalse);

      expect(
        hasCollateralRecord({'collateral_type_id': 'ektp'}),
        isTrue,
      );
      expect(
        hasCollateralRecord({'collateral_deposit_amount': 200000}),
        isTrue,
      );
      expect(hasCollateralRecord({}), isFalse);
      expect(
        isNoCollateralRecord({'collateral_type_name': 'Tanpa Jaminan'}),
        isTrue,
      );
    });

    test('formats deposit, slot, and no-collateral summaries', () {
      expect(
        formatCollateralSummary({
          'collateral_type_name': 'Deposit Tunai',
          'collateral_deposit_amount': 200000,
        }),
        'Deposit Tunai • Rp 200.000',
      );
      expect(
        formatCollateralSummary({
          'collateral_type_name': 'e-KTP',
          'collateral_storage_slot': 'Brankas A, Slot 05',
        }),
        'e-KTP • Brankas A, Slot 05',
      );
      expect(
        formatCollateralSummary({'collateral_type': 'Tanpa Jaminan'}),
        'Tanpa Jaminan',
      );
      expect(formatCollateralSummary(null), 'Brankas Cabang');
    });
  });

  group('direct_rental_helpers.getAvailableTiersForModel', () {
    test('returns no fabricated dummy tiers when the model has none', () {
      expect(getAvailableTiersForModel(null), isEmpty);
      expect(getAvailableTiersForModel({'name': 'No Pricing'}), isEmpty);
      expect(
        getAvailableTiersForModel({
          'pricing_tiers': [
            {'id': 1, 'duration_unit': 'day', 'duration_value': 1, 'duration_hours': 24, 'price': 100000, 'is_active': false},
          ],
        }),
        isEmpty,
        reason: 'inactive tiers must not fall back to invented Rp 350.000 prices',
      );
    });

    test('filters inactive tiers and keeps only real pricing', () {
      final tiers = getAvailableTiersForModel({
        'pricing_tiers': [
          {'id': 1, 'duration_unit': 'hour', 'duration_value': 3, 'duration_hours': 3, 'price': 30000, 'is_active': true},
          {'id': 2, 'duration_unit': 'day', 'duration_value': 1, 'duration_hours': 24, 'price': 150000, 'is_active': false},
          {'id': 3, 'duration_unit': 'day', 'duration_value': 2, 'duration_hours': 48, 'price': 280000, 'is_active': true},
        ],
      });
      expect(tiers.map((t) => t.id).toList(), [1, 3]);
      expect(tiers.map((t) => t.hours).toList(), [3, 48]);
    });

    test('derives duration_hours from duration_unit/duration_value when missing', () {
      final tiers = getAvailableTiersForModel({
        'pricing_tiers': [
          {'id': 1, 'duration_unit': 'day', 'duration_value': 2, 'price': 650000},
          {'id': 2, 'duration_unit': 'minggu', 'duration_value': 1, 'price': 1800000},
          {'id': 3, 'duration_unit': 'bulan', 'duration_value': 1, 'price': 6000000},
          {'id': 4, 'duration_unit': 'hari', 'duration_hours': 24, 'price': 150000},
        ],
      });
      expect(tiers.map((t) => t.hours).toList(), [24, 48, 168, 720]);
      expect(tiers[0].unit, 'day');
      expect(tiers[0].value, 1);
      expect(tiers[0].label, '1 Hari (24 Jam)');
      expect(tiers[1].label, '2 Hari (48 Jam)');
      expect(tiers[2].label, '1 Minggu');
      expect(tiers[3].label, '1 Bulan');
    });

    testWidgets('renders only real active tier labels in widgets', (tester) async {
      final tiers = getAvailableTiersForModel({
        'pricing_tiers': [
          {'id': 1, 'duration_unit': 'day', 'duration_value': 1, 'duration_hours': 24, 'price': 150000, 'is_active': false},
          {'id': 2, 'duration_unit': 'day', 'duration_value': 2, 'duration_hours': 48, 'price': 280000, 'is_active': true},
        ],
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(children: tiers.map((t) => Text(t.label)).toList()),
          ),
        ),
      );

      expect(find.text('2 Hari (48 Jam)'), findsOneWidget);
      expect(find.text('1 Hari (24 Jam)'), findsNothing);
    });
  });

  testWidgets(
    'duration extension clears the stale voucher discount and locks submit buttons while revalidating',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final bookingRepo = _FakeBookingRepository();
      final voucherRepo = _SequencedVoucherRepository();
      final now = DateTime.now();
      bookingRepo.bookings = [
        {
          'id': 701,
          'booking_code': 'RC-VOUCHER-701',
          'affiliate_id': 1,
          'business_id': 10,
          'status': 'rented',
          'duration_hours': 24,
          'start_at': now.subtract(const Duration(hours: 4)).toIso8601String(),
          'end_at': now.add(const Duration(hours: 20)).toIso8601String(),
          'primary_subtotal': 240000.0,
          'total_bill': 240000.0,
          'paid_amount': 240000.0,
          'customer': {'id': 10, 'name': 'Rizky Pratama'},
          'payments': [
            {'type': 'settlement', 'direction': 'inflow', 'amount': 240000.0},
          ],
          'items': [
            {
              'id': 91,
              'item_type': 'primary',
              'duration_value': 24,
              'unit_price': 240000.0,
              'asset': {
                'id': 501,
                'model': {
                  'id': 1,
                  'name': 'Kamera Sony A7 III',
                  'pricing_tiers': [
                    {'id': 1, 'duration_unit': 'hour', 'duration_value': 3, 'duration_hours': 3, 'price': 30000, 'is_active': true},
                    {'id': 2, 'duration_unit': 'hour', 'duration_value': 6, 'duration_hours': 6, 'price': 60000, 'is_active': true},
                    {'id': 3, 'duration_unit': 'day', 'duration_value': 1, 'duration_hours': 24, 'price': 240000, 'is_active': true},
                  ],
                },
              },
            },
          ],
        },
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(bookingRepo),
            voucherRepositoryProvider.overrideWithValue(voucherRepo),
            businessProvider.overrideWith(() => _TestBusinessNotifier(_businessState)),
          ],
          child: const MaterialApp(home: BookingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(OutlinedButton, 'Tambah Jam'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('extension_voucher_input')),
        'PROMO25',
      );
      await tester.tap(find.byKey(const Key('extension_voucher_apply_button')));
      await tester.pumpAndSettle();

      expect(find.text('Diskon Voucher (PROMO25)'), findsOneWidget);
      expect(find.text('- Rp 60.000'), findsOneWidget);

      // 24h -> 48h triggers a revalidation that never resolves in this test.
      await tester.tap(find.byKey(const Key('duration_multiplier_increment')));
      await tester.pump();

      expect(voucherRepo.calls, 2);
      expect(
        find.text('Diskon Voucher (PROMO25)'),
        findsNothing,
        reason: 'the previous subtotal discount must be cleared before validating',
      );
      expect(
        tester.widget<ElevatedButton>(
          find.byKey(const Key('duration_process_payment_button')),
        ).onPressed,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(
          find.byKey(const Key('duration_pay_later_button')),
        ).onPressed,
        isNull,
      );

      voucherRepo.pending.complete({
        'voucher_id': 55,
        'code': 'PROMO25',
        'calculated_discount': 120000.0,
      });
      await tester.pumpAndSettle();

      expect(find.text('Diskon Voucher (PROMO25)'), findsOneWidget);
      expect(find.text('- Rp 120.000'), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(
          find.byKey(const Key('duration_process_payment_button')),
        ).onPressed,
        isNotNull,
      );
    },
  );
}
