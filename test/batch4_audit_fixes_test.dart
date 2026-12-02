import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/network/network_status_provider.dart';
import 'package:sewakasir/core/utils/currency_formatter.dart';
import 'package:sewakasir/core/utils/date_formatter.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/add_branch_expense_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/notifications/models/notification_item.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/vouchers/data/voucher_repository.dart';
import 'package:sewakasir/features/vouchers/presentation/voucher_form_dialog.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState initialState;
  _TestBusinessNotifier(this.initialState);

  @override
  BusinessState build() => initialState;
}

class _SpyVoucherRepository extends VoucherRepository {
  int createCalls = 0;
  int updateCalls = 0;
  Map<String, dynamic>? lastPayload;
  Completer<Map<String, dynamic>>? pendingCreate;

  @override
  Future<List<Map<String, dynamic>>> fetchVouchers({
    String? status,
    String? search,
    dynamic branchId,
  }) async {
    return const [];
  }

  @override
  Future<Map<String, dynamic>> createVoucher(
    Map<String, dynamic> payload,
  ) async {
    createCalls++;
    lastPayload = Map<String, dynamic>.from(payload);
    if (pendingCreate != null) {
      return pendingCreate!.future;
    }
    return {'id': 99, ...payload};
  }

  @override
  Future<Map<String, dynamic>> updateVoucher(
    int id,
    Map<String, dynamic> payload,
  ) async {
    updateCalls++;
    lastPayload = Map<String, dynamic>.from(payload);
    return {'id': id, ...payload};
  }
}

class _SpyBookingRepository extends BookingRepository {
  String? lastExtendExternalRef;
  String? lastAdjustExternalRef;
  Map<String, dynamic>? lastReturnPayload;

  @override
  Future<Map<String, dynamic>> extendRental(
    int bookingId,
    int additionalHours, {
    double? fee,
    double? extensionSubtotal,
    String? voucherCode,
    int? voucherId,
    int? paymentMethodId,
    String? paymentMethodCode,
    double? cashReceived,
    String? externalReference,
    String? notes,
    String? idempotencyKey,
    int? branchId,
  }) async {
    lastExtendExternalRef = externalReference;
    return {
      'extension': {'id': 11},
      'payment': {'transaction_code': 'TX-EXT', 'cash_change': 0.0},
    };
  }

  @override
  Future<Map<String, dynamic>> adjustDuration({
    required int bookingId,
    int? bookingItemId,
    required String direction,
    required int hoursDelta,
    double? additionalFee,
    double? extensionSubtotal,
    String? voucherCode,
    int? voucherId,
    int? paymentMethodId,
    String? paymentMethodCode,
    double? cashReceived,
    String? externalReference,
    String? managerPin,
    String? reason,
    String? notes,
    String? idempotencyKey,
    int? branchId,
  }) async {
    lastAdjustExternalRef = externalReference;
    return {
      'adjustment': {'id': 12},
      'payment': {'transaction_code': 'TX-ADJ', 'cash_change': 0.0},
    };
  }

  @override
  Future<Map<String, dynamic>> processReturn(
    int bookingId,
    Map<String, dynamic> returnData, {
    String? idempotencyKey,
    int? branchId,
  }) async {
    lastReturnPayload = Map<String, dynamic>.from(returnData);
    return {
      'booking': {
        'id': bookingId,
        'payments': [
          {
            'type': 'penalty',
            'amount': returnData['late_fee'],
            'cash_received': returnData['cash_received'],
            'cash_change': 0.0,
            'transaction_code': 'TX-PEN',
            'receipt_number': 'REC-PEN',
          },
        ],
      },
    };
  }
}

class _SpyExpenseCashierRepository extends CashierRepository {
  final List<String?> capturedKeys = [];
  final List<String?> capturedPins = [];
  bool failNext = false;
  Completer<Map<String, dynamic>>? pendingCreate;

  @override
  Future<Map<String, dynamic>> createExpense({
    required String title,
    required double amount,
    required String category,
    required String paymentSource,
    int? branchId,
    String? notes,
    String? managerPin,
    String? receiptImageBase64,
    String? idempotencyKey,
  }) async {
    capturedKeys.add(idempotencyKey);
    capturedPins.add(managerPin);
    if (pendingCreate != null) {
      return pendingCreate!.future;
    }
    if (failNext) {
      failNext = false;
      throw Exception('Jaringan tidak stabil');
    }
    return {'id': 501, 'title': title, 'amount': amount};
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
  });

  group('Batch 4 Fix #1 — VoucherFormDialog hardening', () {
    testWidgets(
      'serializes UTC timestamps, parses Rupiah safely, and prevents duplicate submission',
      (tester) async {
        final spyRepo = _SpyVoucherRepository()
          ..pendingCreate = Completer<Map<String, dynamic>>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              voucherRepositoryProvider.overrideWithValue(spyRepo),
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(
                  const BusinessState(activeBusinessId: 1, activeBranchId: 2),
                ),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: VoucherFormDialog(
                  branches: [
                    {'id': 2, 'name': 'Cabang Pusat'},
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Fill required fields: Code, Name, Discount %, Max Cap, Min Spend
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Kode Voucher *'),
          'promo4',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Voucher *'),
          'Promo Batch 4',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Diskon (%) *'),
          '15',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Plafon Maksimal'),
          '50.000',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Minimal Transaksi *'),
          '300.000',
        );
        await tester.pump();

        final submitFinder = find.widgetWithText(
          ElevatedButton,
          'Terbitkan Voucher',
        );
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pump();

        // While request is in flight, button is disabled and shows spinner.
        final submitButton = tester.widget<ElevatedButton>(
          find.byType(ElevatedButton),
        );
        expect(submitButton.onPressed, isNull);
        expect(spyRepo.createCalls, 1);

        // Verify parsed Rupiah numbers and UTC ISO-8601 timestamps.
        expect(spyRepo.lastPayload, isNotNull);
        expect(spyRepo.lastPayload!['code'], 'PROMO4');
        expect(spyRepo.lastPayload!['max_discount_cap'], 50000.0);
        expect(spyRepo.lastPayload!['min_transaction_amount'], 300000.0);
        expect(spyRepo.lastPayload!['start_at'].toString(), endsWith('Z'));
        expect(spyRepo.lastPayload!['end_at'].toString(), endsWith('Z'));

        // Complete the pending request cleanly.
        spyRepo.pendingCreate!.complete({'id': 99});
        await tester.pumpAndSettle();
        expect(spyRepo.createCalls, 1);
      },
    );

    testWidgets('loads UTC voucher timestamps as local time in edit mode', (
      tester,
    ) async {
      final spyRepo = _SpyVoucherRepository();
      const utcStart = '2026-06-15T18:30:00.000Z';
      const utcEnd = '2026-06-20T18:30:00.000Z';

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            voucherRepositoryProvider.overrideWithValue(spyRepo),
            businessProvider.overrideWith(
              () => _TestBusinessNotifier(
                const BusinessState(activeBusinessId: 1, activeBranchId: 2),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: VoucherFormDialog(
                voucher: {
                  'id': 7,
                  'code': 'EDIT15',
                  'name': 'Edit Promo',
                  'discount_percentage': 15,
                  'max_discount_amount': 50000,
                  'min_transaction_amount': 100000,
                  'start_at': utcStart,
                  'end_at': utcEnd,
                  'barcode_type': 'qr_code',
                  'is_active': true,
                },
                branches: [],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitFinder = find.widgetWithText(
        ElevatedButton,
        'Simpan Perubahan',
      );
      await tester.ensureVisible(submitFinder);
      await tester.tap(submitFinder);
      await tester.pumpAndSettle();

      expect(spyRepo.updateCalls, 1);
      expect(
        DateTime.parse(spyRepo.lastPayload!['start_at'] as String).toUtc(),
        DateTime.parse(utcStart).toUtc(),
      );
      expect(
        DateTime.parse(spyRepo.lastPayload!['end_at'] as String).toUtc(),
        DateTime.parse(utcEnd).toUtc(),
      );
    });
  });

  group('Batch 4 Fix #2 — Local timezone formatting', () {
    test('DateFormatter converts UTC timestamps to local time consistently', () {
      final utc = DateTime.utc(2026, 6, 15, 17, 45);
      final local = utc.toLocal();

      expect(
        DateFormatter.formatTime(utc),
        DateFormatter.formatTime(local),
      );
      expect(
        DateFormatter.formatDayMonth(utc),
        DateFormatter.formatDayMonth(local),
      );
      expect(
        DateFormatter.formatIndonesianShort(utc),
        DateFormatter.formatIndonesianShort(local),
      );
      expect(
        DateFormatter.formatIndonesianRange(utc, utc.add(const Duration(hours: 6))),
        DateFormatter.formatIndonesianRange(local, local.add(const Duration(hours: 6))),
      );
    });

    test('NotificationItem.fromJson localizes UTC created_at and read_at', () {
      const utcIso = '2026-06-15T10:15:00Z';
      const utcReadIso = '2026-06-15T11:20:00Z';
      final item = NotificationItem.fromJson({
        'id': 1,
        'business_id': 10,
        'type': 'booking',
        'title': 'Sewa Baru',
        'body': 'Unit diserahkan',
        'created_at': utcIso,
        'read_at': utcReadIso,
      });

      expect(item.createdAt.isUtc, isFalse);
      expect(item.createdAt.toUtc(), DateTime.parse(utcIso).toUtc());
      expect(item.readAt, isNotNull);
      expect(item.readAt!.isUtc, isFalse);
      expect(item.readAt!.toUtc(), DateTime.parse(utcReadIso).toUtc());
    });
  });

  group('Batch 4 Fix #3 — external_reference forwarding', () {
    test('forwards externalReference on non-cash extension (extendRental)', () async {
      final bookingRepo = _SpyBookingRepository();
      final paymentRepo = PaymentRepository(
        bookingRepo: bookingRepo,
        cashierRepo: CashierRepository(),
      );

      await paymentRepo.executePayment(
        context: const PaymentContext(
          transactionType: PaymentTransactionType.extension,
          bookingId: 42,
          additionalHours: 12,
          totalAmountDue: 75000,
          remainingDue: 75000,
          customerName: 'Budi',
          deviceName: 'iPhone 15',
        ),
        paymentMethodId: 3,
        paymentMethodCode: 'TRANSFER',
        paymentMethodName: 'BCA',
        amountToPay: 75000,
        cashReceived: 75000,
        externalReference: '  TRF-EXT-998  ',
      );

      expect(bookingRepo.lastExtendExternalRef, 'TRF-EXT-998');
    });

    test('forwards externalReference on non-cash extension (adjustDuration) and omits on cash', () async {
      final bookingRepo = _SpyBookingRepository();
      final paymentRepo = PaymentRepository(
        bookingRepo: bookingRepo,
        cashierRepo: CashierRepository(),
      );

      await paymentRepo.executePayment(
        context: const PaymentContext(
          transactionType: PaymentTransactionType.extension,
          bookingId: 42,
          additionalHours: 6,
          totalAmountDue: 50000,
          remainingDue: 50000,
          customerName: 'Budi',
          deviceName: 'iPhone 15',
          extraPayload: {'booking_item_id': 77},
        ),
        paymentMethodId: 2,
        paymentMethodCode: 'QRIS',
        paymentMethodName: 'QRIS',
        amountToPay: 50000,
        cashReceived: 50000,
        externalReference: 'QRIS-ADJ-101',
      );
      expect(bookingRepo.lastAdjustExternalRef, 'QRIS-ADJ-101');

      await paymentRepo.executePayment(
        context: const PaymentContext(
          transactionType: PaymentTransactionType.extension,
          bookingId: 42,
          additionalHours: 6,
          totalAmountDue: 50000,
          remainingDue: 50000,
          customerName: 'Budi',
          deviceName: 'iPhone 15',
          extraPayload: {'booking_item_id': 77},
        ),
        paymentMethodId: 1,
        paymentMethodCode: 'CASH',
        paymentMethodName: 'Tunai',
        amountToPay: 50000,
        cashReceived: 50000,
        externalReference: 'SHOULD-NOT-FORWARD',
      );
      expect(bookingRepo.lastAdjustExternalRef, isNull);
    });

    test('forwards external_reference on non-cash return-workflow penalty', () async {
      final bookingRepo = _SpyBookingRepository();
      final paymentRepo = PaymentRepository(
        bookingRepo: bookingRepo,
        cashierRepo: CashierRepository(),
      );

      await paymentRepo.executePayment(
        context: const PaymentContext(
          transactionType: PaymentTransactionType.penalty,
          bookingId: 55,
          totalAmountDue: 40000,
          remainingDue: 40000,
          customerName: 'Siti',
          deviceName: 'PS5',
          extraPayload: {
            'is_return_workflow': true,
            'return_payload': {'condition': 'good'},
          },
        ),
        paymentMethodId: 3,
        paymentMethodCode: 'TRANSFER',
        paymentMethodName: 'Mandiri',
        amountToPay: 40000,
        cashReceived: 40000,
        externalReference: 'TRF-PEN-55',
      );

      expect(bookingRepo.lastReturnPayload?['external_reference'], 'TRF-PEN-55');
      expect(bookingRepo.lastReturnPayload?['payment_reference'], 'TRF-PEN-55');
    });
  });

  group('Batch 4 Fix #4 — CashierRepository idempotency & AddBranchExpenseModal retry', () {
    test('createExpense, voidTransaction, voidExpense, and openShift send X-Idempotency-Key and body key', () async {
      final dio = ApiClient().dio;
      final capturedRequests = <RequestOptions>[];
      final interceptor = InterceptorsWrapper(
        onRequest: (options, handler) {
          capturedRequests.add(options);
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'data': {'ok': true}},
            ),
          );
        },
      );
      dio.interceptors.insert(0, interceptor);
      addTearDown(() => dio.interceptors.remove(interceptor));

      final repo = CashierRepository();

      await repo.createExpense(
        title: 'Kertas Struk',
        amount: 25000,
        category: 'supplies',
        paymentSource: 'cash_drawer',
        idempotencyKey: 'exp-key-1',
      );
      await repo.voidTransaction(
        transactionId: 10,
        reason: 'Salah input',
        idempotencyKey: 'void-tx-key-2',
      );
      await repo.voidExpense(
        expenseId: 20,
        reason: 'Duplikat',
        idempotencyKey: 'void-exp-key-3',
      );
      await repo.openShift(
        openingCashFloat: 500000,
        branchId: 3,
        idempotencyKey: 'open-shift-key-4',
      );

      expect(capturedRequests, hasLength(4));
      final expectedKeys = [
        'exp-key-1',
        'void-tx-key-2',
        'void-exp-key-3',
        'open-shift-key-4',
      ];
      for (var i = 0; i < expectedKeys.length; i++) {
        final req = capturedRequests[i];
        expect(req.headers['X-Idempotency-Key'], expectedKeys[i]);
        expect((req.data as Map)['idempotency_key'], expectedKeys[i]);
      }
    });

    testWidgets(
      'AddBranchExpenseModal reuses idempotency key on retry and matches string business ID for PIN threshold (Fix #4 & #8)',
      (tester) async {
        final spyCashier = _SpyExpenseCashierRepository()..failNext = true;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(spyCashier),
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 5,
                    activeBranchId: 10,
                    businesses: [
                      {
                        'id': '5', // String ID vs int activeBusinessId
                        'name': 'Toko Rental',
                        'expense_pin_threshold': 25000,
                      },
                    ],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: AddBranchExpenseModal(branchId: 10)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Enter title and amount > 25,000 threshold (should require Manager PIN).
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Contoh: Token Listrik PLN 100k, Kertas Struk, dll.',
          ),
          'Beli Kertas Thermal',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, '0'),
          '50000',
        );
        await tester.pumpAndSettle();

        // Fix #8: PIN field must appear because string '5' matched activeBusinessId 5.
        expect(find.textContaining('Otorisasi Manager Diperlukan'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Masukkan 6 digit PIN Manager'),
          '123456',
        );
        await tester.pump();

        // First submit fails (network error).
        final submitFinder = find.widgetWithText(
          ElevatedButton,
          'Simpan Pengeluaran',
        );
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(spyCashier.capturedKeys, hasLength(1));
        final firstKey = spyCashier.capturedKeys.first;
        expect(firstKey, isNotNull);
        expect(firstKey, isNotEmpty);
        expect(spyCashier.capturedPins.first, '123456');

        // Retry submit must reuse the exact same idempotency key.
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(spyCashier.capturedKeys, hasLength(2));
        expect(spyCashier.capturedKeys[1], firstKey);
      },
    );
  });

  group('Batch 4 Fix #5 — CurrencyFormatter.format on dot-separated strings', () {
    test('formats dot-separated Indonesian strings and preserves Rp 0 fallback', () {
      expect(CurrencyFormatter.format('150.000'), 'Rp 150.000');
      expect(CurrencyFormatter.format('1.500.000'), 'Rp 1.500.000');
      expect(CurrencyFormatter.format('Rp 250.000'), 'Rp 250.000');
      expect(CurrencyFormatter.format(''), 'Rp 0');
      expect(CurrencyFormatter.format('abc'), 'Rp 0');
      expect(CurrencyFormatter.format(null), 'Rp 0');
    });
  });

  group('Batch 4 Fix #7 — NetworkStatusNotifier disposal & mounted guard', () {
    test('clears ApiClient callback on dispose and ignores stale callback', () {
      final container = ProviderContainer();
      expect(container.read(networkStatusProvider), NetworkStatus.online);

      final installedCallback = ApiClient().onConnectivityChanged;
      expect(installedCallback, isNotNull);

      installedCallback!(false);
      expect(container.read(networkStatusProvider), NetworkStatus.offline);

      container.dispose();

      // Callback on ApiClient singleton must be cleared on dispose.
      expect(ApiClient().onConnectivityChanged, isNull);
      // Calling a previously captured reference after dispose must not throw.
      expect(() => installedCallback(true), returnsNormally);
    });
  });
}
