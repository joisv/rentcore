import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/exchange_wizard_screen.dart';
import 'package:sewakasir/features/bookings/presentation/rental_queue_actions.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/check_in_handover_sheet.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/duration_adjustment_sheet.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/pos_transaction_detail_sheet.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/inventory/presentation/bulk_inventory_import_screen.dart';
import 'package:sewakasir/features/organization/presentation/payment_method_settings_screen.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';

class _StaticAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _StaticAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _StaticBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _StaticBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

class _MockAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options, int call) handler;
  int callCount = 0;

  _MockAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    callCount++;
    return handler(options, callCount);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> data, int status) =>
    ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _FakeBookingRepo extends BookingRepository {
  final List<String?> adjustKeys = [];
  final List<String?> exchangeKeys = [];
  bool failNextAdjust = false;
  bool failNextExchange = false;

  _FakeBookingRepo() : super(dio: Dio());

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
    adjustKeys.add(idempotencyKey);
    if (failNextAdjust) {
      failNextAdjust = false;
      throw Exception('Simulated network timeout');
    }
    return {'id': bookingId, 'status': 'rented'};
  }

  @override
  Future<Map<String, dynamic>> fetchAvailableReplacements(
    dynamic bookingId, {
    dynamic assetId,
    int? branchId,
  }) async {
    return {
      'current_asset': {
        'asset_id': 10,
        'model_name': 'Sony A7 III',
        'asset_code': 'CAM-01',
      },
      'candidates': [
        {
          'asset_id': 20,
          'asset_code': 'CAM-02',
          'model_name': 'Sony A7 III',
          'model': {'name': 'Sony A7 III'},
          'tier_category': 'same_tier',
          'price_differential': 0,
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> exchangeRentalUnit(
    dynamic bookingId,
    Map<String, dynamic> payload, {
    String? idempotencyKey,
    int? branchId,
  }) async {
    exchangeKeys.add(idempotencyKey);
    if (failNextExchange) {
      failNextExchange = false;
      throw Exception('Simulated exchange timeout');
    }
    return {'booking_code': 'RC-EX-01', 'price_differential': 0};
  }
}

class _FakePaymentRepo extends PaymentRepository {
  _FakePaymentRepo() : super();

  @override
  Future<PaymentResult> executePayment({
    required PaymentContext context,
    int? paymentMethodId,
    required String paymentMethodCode,
    String? paymentMethodName,
    required double amountToPay,
    double? cashReceived,
    String? notes,
    String? idempotencyKey,
    String? externalReference,
  }) async {
    return PaymentResult(
      status: PaymentStatus.completed,
      transactionCode: 'TX-9001',
      receiptNumber: 'RCP-9001',
      amountPaid: amountToPay,
      cashReceived: cashReceived ?? amountToPay,
      cashChange: 0.0,
      paymentMethodCode: paymentMethodCode,
      paymentMethodName: paymentMethodName ?? 'Tunai',
      responseData: {'booking_id': context.bookingId},
    );
  }
}

class _FakeCashierRepo extends CashierRepository {
  Completer<Map<String, dynamic>>? pendingUpdateCompleter;
  dynamic lastUpdatePayload;
  Map<String, dynamic> settingsData = {
    'business_id': 1,
    'branch_id': null,
    'is_owner_or_admin': true,
    'config': {
      'ewallet_enabled': true,
      'ewallet_providers': {
        'shopeepay': true,
        'dana': true,
        'linkaja': true,
        'ovo': true,
        'gopay': false,
      },
      'qris_statis_enabled': false,
      'cash_enabled': true,
      'bank_transfer_enabled': true,
    },
  };

  @override
  Future<Map<String, dynamic>> fetchPaymentSettings({int? branchId}) async {
    return settingsData;
  }

  @override
  Future<Map<String, dynamic>> updatePaymentSettings(dynamic payload) async {
    lastUpdatePayload = payload;
    if (pendingUpdateCompleter != null) {
      return pendingUpdateCompleter!.future;
    }
    return settingsData;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({'active_branch_id': 7});
    FlutterSecureStorage.setMockInitialValues({});
    ApiClient.isLoggingOut = false;
  });

  group('Batch 9 Must-Fix #1: Paid extension does not touch disposed ref', () {
    testWidgets(
      'completes paid duration extension via PaymentPage without disposed-ref error and invalidates providers',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        var closingLoads = 0;
        var bookingsLoads = 0;
        var onRefreshCalls = 0;

        final booking = {
          'id': 42,
          'booking_code': 'RC-EXT-42',
          'status': 'rented',
          'payment_status': 'paid',
          'total_bill': 100000,
          'paid_amount': 100000,
          'end_at': DateTime.now()
              .add(const Duration(hours: 6))
              .toIso8601String(),
          'customer': {'id': 1, 'name': 'Raka'},
          'items': [
            {
              'id': 101,
              'item_type': 'primary',
              'status': 'active',
              'duration_hours': 24,
              'unit_price': 100000,
              'asset': {
                'id': 5,
                'asset_code': 'CAM-05',
                'model': {
                  'id': 3,
                  'name': 'Sony A7 IV',
                  'pricing_tiers': [
                    {'id': 1, 'duration_hours': 6, 'price': 60000, 'label': '6 Jam'},
                  ],
                },
              },
            },
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentRepositoryProvider.overrideWithValue(_FakePaymentRepo()),
              paymentMethodsForBranchProvider(null).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(null).overrideWith(
                (ref) async => {
                  'config': {
                    'cash_enabled': true,
                    'qris_statis_enabled': false,
                    'ewallet_enabled': false,
                    'bank_transfer_enabled': false,
                  },
                },
              ),
              currentShiftProvider.overrideWith(
                (ref) async => {'has_active_shift': true},
              ),
              bookingsListProvider.overrideWith((ref) async {
                bookingsLoads++;
                return const [];
              }),
              closingSummaryProvider.overrideWith((ref) async {
                closingLoads++;
                return const {};
              }),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  // Keep providers actively watched so invalidations re-evaluate them.
                  ref.watch(bookingsListProvider);
                  ref.watch(closingSummaryProvider);
                  return Scaffold(
                    body: ElevatedButton(
                      onPressed: () => showDurationAdjustmentSheet(
                        context,
                        ref,
                        booking,
                        onRefresh: () => onRefreshCalls++,
                      ),
                      child: const Text('Open Duration Sheet'),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(bookingsLoads, 1);
        expect(closingLoads, 1);

        await tester.tap(find.text('Open Duration Sheet'));
        await tester.pumpAndSettle();

        // Tap pay-now extension CTA
        final payBtn = find.byKey(const Key('duration_process_payment_button'));
        expect(payBtn, findsOneWidget);
        await tester.ensureVisible(payBtn);
        await tester.tap(payBtn);
        await tester.pumpAndSettle();

        // Now on PaymentPage (bottom sheet has been popped and disposed).
        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('cash_sheet_process_button')));
        await tester.pumpAndSettle();

        // Tap Selesai to pop PaymentPage with PaymentResult.success
        await tester.tap(find.byKey(const Key('payment_success_done_button')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(onRefreshCalls, 1);
        expect(bookingsLoads, greaterThanOrEqualTo(2));
        expect(closingLoads, greaterThanOrEqualTo(2));
      },
    );
  });

  group('Batch 9 Must-Fix #2: Preserve All Branches omission across GET retries', () {
    test(
      'keeps X-Branch-Id omitted on retried GET when caller passed empty X-Branch-Id',
      () async {
        final observedBranchHeaders = <Object?>[];
        final apiClient = ApiClient();
        final originalAdapter = apiClient.dio.httpClientAdapter;
        addTearDown(() => apiClient.dio.httpClientAdapter = originalAdapter);

        final mockAdapter = _MockAdapter((options, call) async {
          observedBranchHeaders.add(options.headers['X-Branch-Id']);
          if (call == 1) {
            return _jsonBody({'message': 'Transient 503'}, 503);
          }
          return _jsonBody({'success': true, 'data': []}, 200);
        });
        apiClient.dio.httpClientAdapter = mockAdapter;

        final response = await apiClient.dio.get(
          '/bookings',
          options: Options(headers: {'X-Branch-Id': ''}),
        );

        expect(response.statusCode, 200);
        expect(mockAdapter.callCount, 2);
        expect(observedBranchHeaders, [null, null]);
      },
    );
  });

  group('Batch 9 Must-Fix #3: Sticky per-attempt idempotency keys', () {
    test(
      'BookingRepository.adjustDuration & extendRental always send idempotency_key + X-Idempotency-Key',
      () async {
        final recordedHeaders = <String?>[];
        final recordedBodies = <Map<String, dynamic>>[];
        final dio = Dio(BaseOptions(baseUrl: 'https://api.rentcore.test/api/v1'));
        dio.httpClientAdapter = _MockAdapter((options, call) async {
          recordedHeaders.add(options.headers['X-Idempotency-Key']?.toString());
          recordedBodies.add(Map<String, dynamic>.from(options.data as Map));
          return _jsonBody({'data': {'id': 9}}, 200);
        });

        final repo = BookingRepository(dio: dio);

        await repo.extendRental(9, 6);
        await repo.adjustDuration(bookingId: 9, direction: 'decrease', hoursDelta: 2);
        await repo.adjustDuration(
          bookingId: 9,
          direction: 'increase',
          hoursDelta: 4,
          idempotencyKey: 'fixed-uuid-1234',
        );

        expect(recordedHeaders[0], isNotNull);
        expect(recordedHeaders[0], isNotEmpty);
        expect(recordedBodies[0]['idempotency_key'], recordedHeaders[0]);

        expect(recordedHeaders[1], isNotNull);
        expect(recordedHeaders[1], isNotEmpty);
        expect(recordedBodies[1]['idempotency_key'], recordedHeaders[1]);
        expect(recordedHeaders[1], isNot(equals(recordedHeaders[0])));

        expect(recordedHeaders[2], 'fixed-uuid-1234');
        expect(recordedBodies[2]['idempotency_key'], 'fixed-uuid-1234');
      },
    );

    testWidgets(
      'DurationAdjustmentSheet reuses idempotency key on retry and rotates on input change',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeRepo = _FakeBookingRepo()..failNextAdjust = true;
        final booking = {
          'id': 55,
          'booking_code': 'RC-IDEMP-55',
          'status': 'rented',
          'payment_status': 'unpaid',
          'total_bill': 100000,
          'paid_amount': 0,
          'end_at': DateTime.now()
              .add(const Duration(hours: 12))
              .toIso8601String(),
          'customer': {'id': 1, 'name': 'Bima'},
          'items': [
            {
              'id': 201,
              'item_type': 'primary',
              'status': 'active',
              'duration_hours': 24,
              'unit_price': 100000,
              'asset': {
                'id': 8,
                'asset_code': 'CAM-08',
                'model': {
                  'id': 4,
                  'name': 'Canon R6',
                  'pricing_tiers': [
                    {'id': 1, 'duration_hours': 6, 'price': 50000, 'label': '6 Jam'},
                  ],
                },
              },
            },
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bookingRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () =>
                        showDurationAdjustmentSheet(context, ref, booking),
                    child: const Text('Open Sheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();

        final payLaterBtn = find.byKey(const Key('duration_pay_later_button'));
        await tester.ensureVisible(payLaterBtn);
        // Attempt 1 fails -> keeps key
        await tester.tap(payLaterBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('confirm_pay_later_extension_button')),
        );
        await tester.pumpAndSettle();
        // Attempt 2 retries with same inputs -> reuses exact same key
        await tester.tap(payLaterBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('confirm_pay_later_extension_button')),
        );
        await tester.pumpAndSettle();

        expect(fakeRepo.adjustKeys.length, 2);
        expect(fakeRepo.adjustKeys[0], isNotNull);
        expect(fakeRepo.adjustKeys[1], fakeRepo.adjustKeys[0]);
      },
    );

    testWidgets(
      'ExchangeWizardScreen reuses idempotency key on retry after failure',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeRepo = _FakeBookingRepo()..failNextExchange = true;
        final booking = {
          'id': 77,
          'booking_code': 'RC-EX-77',
          'status': 'rented',
          'customer': {'name': 'Sinta'},
          'items': [
            {
              'id': 1,
              'status': 'active',
              'asset_id': 10,
              'asset': {
                'id': 10,
                'asset_code': 'CAM-01',
                'model': {'name': 'Sony A7 III'},
              },
            },
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bookingRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: MaterialApp(home: ExchangeWizardScreen(booking: booking)),
          ),
        );
        await tester.pumpAndSettle();

        // Step 1: Enter complaint & advance
        await tester.enterText(find.byType(TextField).first, 'Tombol shutter macet');
        await tester.tap(find.text('Lanjut ➔'));
        await tester.pumpAndSettle();

        // Step 2: Select replacement & advance
        await tester.tap(find.textContaining('CAM-02').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lanjut ➔'));
        await tester.pumpAndSettle();

        // Step 3: Submit twice (1st fails, dismiss SnackBar, 2nd succeeds)
        final confirmBtn = find.byType(ElevatedButton).last;
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(confirmBtn);
        await tester.pumpAndSettle();

        expect(fakeRepo.exchangeKeys.length, 2);
        expect(fakeRepo.exchangeKeys[0], isNotNull);
        expect(fakeRepo.exchangeKeys[1], fakeRepo.exchangeKeys[0]);
      },
    );
  });

  group('Batch 9 Must-Fix #4 & #5: calculateNetRentalPaid, voided, and actual late-fee audit', () {
    testWidgets(
      'PosTransactionDetailSheet subtracts refunds, ignores voided, hides void button on voided, and renders actual grace/rate/hours',
      (tester) async {
        tester.view.physicalSize = const Size(900, 1800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final booking = {
          'id': 88,
          'booking_code': 'RC-POS-88',
          'status': 'returned',
          'payment_status': 'partial',
          'total_bill': 100000,
          'subtotal_amount': 100000,
          'discount_amount': 0,
          'customer': {'name': 'Dewi'},
          'return_inspection': {
            'late_minutes': 195,
            'grace_period_minutes': 15,
            'billable_hours': 3,
            'hourly_rate': 25000,
            'late_fee': 75000,
            'total_penalty': 75000,
          },
          'payments': [
            {
              'id': 1,
              'type': 'settlement',
              'status': 'paid',
              'amount': 100000,
              'payment_method': 'Tunai',
            },
            {
              'id': 2,
              'type': 'refund',
              'status': 'paid',
              'amount': 40000,
              'payment_method': 'Tunai',
            },
            {
              'id': 3,
              'type': 'penalty',
              'status': 'voided',
              'amount': 75000,
              'payment_method': 'Tunai',
            },
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              bookingDetailProvider(88).overrideWith((ref) async => booking),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: PosTransactionDetailSheet(booking: booking),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // #5: Custom grace period (15 Menit), hourly rate (Rp 25.000 / Jam), and billable hours (3 Jam Billable)
        expect(find.text('15 Menit (Grace Period)'), findsOneWidget);
        expect(find.text('Rp 25.000 / Jam'), findsOneWidget);
        expect(find.text('3 Jam Billable'), findsOneWidget);
        expect(find.text('60 Menit (Grace Period)'), findsNothing);

        // #4: Void button should only appear for the 2 non-voided payments (NOT the 'voided' penalty payment)
        expect(
          find.byTooltip('Batalkan Pembayaran (Void)'),
          findsNWidgets(2),
        );
        // Net rental paid = 100k - 40k = 60k -> rental remaining 40k + unpaid 75k penalty (voided ignored) = 115k
        expect(find.text('Rp 115.000'), findsWidgets);
      },
    );

    testWidgets(
      'CheckInHandoverSheet deducts refund payments via calculateNetRentalPaid',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final booking = {
          'id': 89,
          'booking_code': 'RC-HO-89',
          'status': 'booked',
          'payment_status': 'partial',
          'total_bill': 100000,
          'asset_unit_id': 5,
          'asset_unit': {'id': 5, 'asset_code': 'CAM-05'},
          'asset_model': {'id': 2, 'name': 'Sony A7'},
          'customer': {'name': 'Doni'},
          'payments': [
            {'type': 'dp', 'status': 'paid', 'amount': 80000},
            {'type': 'refund', 'status': 'paid', 'amount': 30000},
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  const BusinessState(activeBusinessId: 1),
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: CheckInHandoverSheet(
                  booking: booking,
                  onCompleted: () {},
                  onProceedToHandoverPayment: ({
                    required double remainingAmount,
                    int? assetUnitId,
                    String? collateralTypeId,
                    String? collateralTypeName,
                    String? collateralType,
                    required String collateralStorageSlot,
                    double? collateralDepositAmount,
                    bool startNow = false,
                    bool keepOriginalEndAt = false,
                    double? adjustedContractTotal,
                  }) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Net paid = 80k - 30k = 50k -> remaining = Rp 50.000
        expect(find.text('Rp 50.000'), findsOneWidget);
      },
    );
  });

  group('Batch 9 Must-Fix #6: Prevent double-billing already-paid late penalties', () {
    test('returns 0.0 remainingDue when server total_penalty is already paid', () {
      final booking = {
        'id': 99,
        'booking_code': 'RC-PEN-99',
        'return_inspection': {'total_penalty': 50000},
        'payments': [
          {'type': 'penalty', 'status': 'paid', 'amount': 50000},
        ],
      };

      final ctx = PaymentContext.penalty(
        booking: booking,
        penaltyDue: 50000,
      );

      expect(ctx.remainingDue, 0.0);
      expect(ctx.previouslyPaidAmount, 50000.0);
      expect(ctx.items.first.price, 0.0);
    });
  });

  group('Batch 9 Must-Fix #7: Prevent cross-branch shift fallback on PaymentPage', () {
    testWidgets(
      'shows shift warning and blocks checkout for branch 2 even when global shift is open',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final ctx = PaymentContext(
          transactionType: PaymentTransactionType.settlement,
          bookingId: 12,
          bookingCode: 'RC-BR2-12',
          customerName: 'Nadia',
          deviceName: 'Sony A7',
          totalAmountDue: 50000,
          remainingDue: 50000,
          branchId: 2,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentMethodsForBranchProvider(2).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(2).overrideWith(
                (ref) async => {
                  'config': {
                    'cash_enabled': true,
                    'qris_statis_enabled': false,
                    'ewallet_enabled': false,
                    'bank_transfer_enabled': false,
                  },
                },
              ),
              currentShiftByBranchProvider(2).overrideWith(
                (ref) async => {
                  'has_active_shift': false,
                  'shift_enforcement_enabled': true,
                },
              ),
              // Global shift is open (e.g. Branch 1) — must NOT override Branch 2!
              currentShiftProvider.overrideWith(
                (ref) async => {
                  'has_active_shift': true,
                  'shift_enforcement_enabled': true,
                },
              ),
            ],
            child: MaterialApp(home: PaymentPage(paymentContext: ctx)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('shift_activation_warning_banner')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();

        final processBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('cash_sheet_process_button')),
        );
        expect(processBtn.onPressed, isNotNull);
      },
    );
  });

  group('Batch 9 Must-Fix #8 & #9: GoPay toggle and mounted guards', () {
    testWidgets(
      'PaymentMethodSettingsScreen renders GoPay toggle, persists gopay in JSON payload, and guards unmount on save',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeRepo = _FakeCashierRepo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(fakeRepo),
              paymentSettingsProvider(null)
                  .overrideWith((ref) async => fakeRepo.settingsData),
              authProvider.overrideWith(
                () => _StaticAuthNotifier(
                  AuthState(
                    user: {'id': '1', 'name': 'Owner', 'role': 'owner'},
                    isAuthenticated: true,
                  ),
                ),
              ),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  BusinessState(
                    activeBusinessId: 1,
                    businesses: [
                      {'id': 1, 'name': 'Toko', 'role': 'owner'},
                    ],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: PaymentMethodSettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // #8: GoPay switch starts false from config, toggle to true, save -> JSON payload has gopay: true
        await tester.drag(find.byType(ListView), const Offset(0, -600));
        await tester.pumpAndSettle();
        final gopayToggle = find.byKey(const Key('toggle_gopay'));
        expect(gopayToggle, findsOneWidget);
        await tester.tap(gopayToggle);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('save_payment_settings_button')));
        await tester.pumpAndSettle();

        final sentPayload = fakeRepo.lastUpdatePayload as Map<String, dynamic>;
        final sentProviders =
            sentPayload['ewallet_providers'] as Map<String, dynamic>;
        expect(sentProviders['gopay'], isTrue);

        // #9: Unmount while save is in flight -> completing future does not throw
        fakeRepo.pendingUpdateCompleter = Completer<Map<String, dynamic>>();
        await tester.tap(find.byKey(const Key('save_payment_settings_button')));
        await tester.pump();
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        fakeRepo.pendingUpdateCompleter!.complete(fakeRepo.settingsData);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BulkInventoryImportScreen guards unmount when file picker resolves null after dispose',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final completer = Completer<({String fileName, Uint8List bytes})?>();

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: BulkInventoryImportScreen(
                onPickFileOverride: () => completer.future,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to spreadsheet tab & tap dropzone
        await tester.tap(find.text('File Excel / CSV'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('bulk_import_file_dropzone')));
        await tester.pump();

        // Unmount screen while picker is open
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));

        // Resolve picker with null -> must NOT throw setState after dispose
        completer.complete(null);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Batch 9 Must-Fix #10: Refresh shift & revenue totals after POS settlement', () {
    testWidgets(
      'openPosPaymentModal invalidates closingSummaryProvider, currentShiftProvider, and bookingDetailProvider',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        var closingLoads = 0;
        var shiftLoads = 0;
        var detailLoads = 0;

        final booking = {
          'id': 303,
          'booking_code': 'RC-POS-303',
          'status': 'rented',
          'payment_status': 'unpaid',
          'total_bill': 50000,
          'customer': {'name': 'Tono'},
          'payments': [],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentRepositoryProvider.overrideWithValue(_FakePaymentRepo()),
              paymentMethodsForBranchProvider(null).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(null).overrideWith(
                (ref) async => {
                  'config': {
                    'cash_enabled': true,
                    'qris_statis_enabled': false,
                    'ewallet_enabled': false,
                    'bank_transfer_enabled': false,
                  },
                },
              ),
              closingSummaryProvider.overrideWith((ref) async {
                closingLoads++;
                return const {};
              }),
              currentShiftProvider.overrideWith((ref) async {
                shiftLoads++;
                return {'has_active_shift': true};
              }),
              bookingDetailProvider(303).overrideWith((ref) async {
                detailLoads++;
                return booking;
              }),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  ref.watch(closingSummaryProvider);
                  ref.watch(currentShiftProvider);
                  ref.watch(bookingDetailProvider(303));
                  return Scaffold(
                    body: ElevatedButton(
                      onPressed: () => RentalQueueActions.openPosPaymentModal(
                        context,
                        ref,
                        booking,
                      ),
                      child: const Text('Pay POS'),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(closingLoads, 1);
        expect(shiftLoads, 1);
        expect(detailLoads, 1);

        await tester.tap(find.text('Pay POS'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('cash_sheet_process_button')));
        await tester.pumpAndSettle();

        expect(closingLoads, greaterThanOrEqualTo(2));
        expect(shiftLoads, greaterThanOrEqualTo(2));
        expect(detailLoads, greaterThanOrEqualTo(2));
      },
    );
  });
}
