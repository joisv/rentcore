import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/services/secure_token_storage.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/bookings/utils/duration_adjustment_calculator.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/pos_transaction_detail_sheet.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/notifications/providers/notification_provider.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';
import 'package:sewakasir/features/transfers/data/transfer_repository.dart';
import 'package:sewakasir/features/transfers/providers/transfer_provider.dart';
import 'package:sewakasir/main.dart';

class _MockAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _MockAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> body, int statusCode) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _StubAuthRepo extends AuthRepository {
  final List<Map<String, dynamic>> businesses;
  final Map<String, dynamic> user;
  Completer<List<dynamic>>? fetchCompleter;

  _StubAuthRepo({required this.user, required this.businesses});

  @override
  Future<Map<String, dynamic>?> checkSession() async => {
    'user': user,
    'businesses': businesses,
  };

  @override
  Future<List<dynamic>> fetchBusinesses() async {
    if (fetchCompleter != null) return fetchCompleter!.future;
    return businesses;
  }

  @override
  Future<bool> isWalkthroughCompleted({String? userId}) async => true;

  @override
  Future<Map<String, dynamic>> loadWizardDraft({String? userId}) async => {
    'step': 0,
  };

  @override
  Future<bool> isChecklistDismissed(int? businessId) async => false;

  @override
  Future<Map<String, dynamic>> updateProfile({
    required String name,
    String? phone,
  }) async => {
    'user': {...user, 'name': name},
  };
}

class _StubBookingRepo extends BookingRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => const [];
}

class _StubAssetRepo extends AssetRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => const [];
}

class _StubNotificationNotifier extends NotificationNotifier {
  @override
  NotificationState build() => const NotificationState();

  @override
  Future<void> fetchUnreadCountOnly() async {}
}

class _RecordingPaymentRepo extends PaymentRepository {
  final Completer<PaymentResult> completer;
  int executeCount = 0;
  int? lastPaymentMethodId;
  String? lastPaymentMethodCode;

  _RecordingPaymentRepo(this.completer);

  @override
  Future<PaymentResult> executePayment({
    required PaymentContext context,
    required int? paymentMethodId,
    required String paymentMethodCode,
    required String paymentMethodName,
    required double amountToPay,
    required double cashReceived,
    String? notes,
    String? externalReference,
    String? idempotencyKey,
  }) {
    executeCount++;
    lastPaymentMethodId = paymentMethodId;
    lastPaymentMethodCode = paymentMethodCode;
    return completer.future;
  }
}

class _SettlementCashierRepo extends CashierRepository {
  final Map<String, dynamic> response;
  _SettlementCashierRepo(this.response);

  @override
  Future<Map<String, dynamic>> processPayment({
    required int bookingId,
    required int? paymentMethodId,
    String? paymentMethodCode,
    double? cashReceived,
    double? amount,
    String? paymentType,
    String? notes,
    String? externalReference,
    String? idempotencyKey,
    bool? frpCleared,
    bool? accountRemoved,
    bool? isHandoverSettlement,
    int? assetUnitId,
    String? collateralType,
    String? collateralTypeId,
    String? collateralTypeName,
    String? collateralStorageSlot,
    double? collateralDepositAmount,
    bool? startNow,
    bool? keepOriginalEndAt,
    int? branchId,
  }) async => response;
}

class _RecordingVoidCashierRepo extends CashierRepository {
  final List<String?> capturedKeys = [];
  final Future<Map<String, dynamic>> Function(int callIndex) onVoid;
  int _calls = 0;

  _RecordingVoidCashierRepo(this.onVoid);

  @override
  Future<Map<String, dynamic>> voidTransaction({
    required int transactionId,
    required String reason,
    String? managerPin,
    String? idempotencyKey,
    int? branchId,
  }) {
    _calls++;
    capturedKeys.add(idempotencyKey);
    return onVoid(_calls);
  }
}

class _RecordingTransferRepo extends TransferRepository {
  int transferFetches = 0;
  int destinationFetches = 0;

  @override
  Future<List<Map<String, dynamic>>> fetchTransfers({
    String? direction,
    String? status,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
  }) async {
    transferFetches++;
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchDestinationAffiliates() async {
    destinationFetches++;
    return const [];
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    SecureTokenStorage().resetCache();
    ApiClient.isLoggingOut = false;
  });

  group('Batch 6 Must-Fix #2: AuthRoutingGate stays mounted on background refresh', () {
    testWidgets(
      'refreshSilently, refresh, and updateProfile do not unmount MainShellScreen',
      (tester) async {
        final authRepo = _StubAuthRepo(
          user: {
            'id': 'u-1',
            'name': 'Budi Owner',
            'email': 'budi@sewakasir.id',
            'role': 'owner',
            'has_completed_walkthrough_v1': true,
          },
          businesses: [
            {
              'id': 10,
              'name': 'Rental Utama',
              'role': 'owner',
              'branches': [
                {'id': 100, 'name': 'Cabang Pusat', 'is_central': true},
              ],
            },
          ],
        );

        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(authRepo),
              bookingRepositoryProvider.overrideWithValue(_StubBookingRepo()),
              assetRepositoryProvider.overrideWithValue(_StubAssetRepo()),
              dashboardKpiProvider.overrideWith(
                (ref) => Future.value(<String, dynamic>{}),
              ),
              dashboardQueueBookingsProvider.overrideWith(
                (ref) => Future.value(const []),
              ),
              notificationProvider.overrideWith(_StubNotificationNotifier.new),
              closingSummaryProvider.overrideWith(
                (ref) => Future.value(<String, dynamic>{}),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const MaterialApp(home: AuthRoutingGate());
              },
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(MainShellScreen), findsOneWidget);
        final initialShellElement = tester.element(find.byType(MainShellScreen));

        // 1. Trigger silent refresh while businesses fetch is in flight
        authRepo.fetchCompleter = Completer<List<dynamic>>();
        final silentFuture = container
            .read(businessProvider.notifier)
            .refreshSilently();
        await tester.pump();
        expect(container.read(businessProvider).isLoading, isFalse);
        expect(find.byType(MainShellScreen), findsOneWidget);
        expect(
          identical(
            tester.element(find.byType(MainShellScreen)),
            initialShellElement,
          ),
          isTrue,
        );
        authRepo.fetchCompleter!.complete(authRepo.businesses);
        await silentFuture;
        await tester.pump();

        // 2. Explicit businessProvider.refresh() also keeps MainShellScreen mounted
        authRepo.fetchCompleter = Completer<List<dynamic>>();
        final refreshFuture = container.read(businessProvider.notifier).refresh();
        await tester.pump();
        expect(find.byType(MainShellScreen), findsOneWidget);
        expect(
          identical(
            tester.element(find.byType(MainShellScreen)),
            initialShellElement,
          ),
          isTrue,
        );
        authRepo.fetchCompleter!.complete(authRepo.businesses);
        await refreshFuture;
        await tester.pump();

        // 3. updateProfile does not flip authState.isLoading or unmount shell
        final ok = await container
            .read(authProvider.notifier)
            .updateProfile(name: 'Budi Updated');
        expect(ok, isTrue);
        await tester.pump();
        expect(
          identical(
            tester.element(find.byType(MainShellScreen)),
            initialShellElement,
          ),
          isTrue,
        );
      },
    );
  });

  group('Batch 6 Must-Fix #3 & #5: PaymentPage in-flight guard & branch scoping', () {
    testWidgets(
      'blocks back pop and double submit while processing and uses paymentMethodsForBranchProvider(effectiveBranchId)',
      (tester) async {
        final paymentCompleter = Completer<PaymentResult>();
        final recordingRepo = _RecordingPaymentRepo(paymentCompleter);

        final branch2Methods = [
          {'id': 202, 'code': 'CASH', 'name': 'Tunai Cabang 2', 'is_active': true},
        ];
        final wrongGlobalMethods = [
          {'id': 999, 'code': 'CASH', 'name': 'Tunai Global Salah', 'is_active': true},
        ];

        final ctx = PaymentContext.booking(
          customerName: 'Andi',
          deviceName: 'iPhone 15',
          totalAmount: 100000,
          branchId: 2,
          branchName: 'Cabang 2',
        );

        PaymentResult? poppedResult;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentRepositoryProvider.overrideWithValue(recordingRepo),
              paymentMethodsForBranchProvider(2).overrideWith(
                (ref) => Future.value(branch2Methods),
              ),
              paymentMethodsProvider.overrideWith(
                (ref) => Future.value(wrongGlobalMethods),
              ),
              paymentSettingsProvider(2).overrideWith(
                (ref) => Future.value({
                  'config': {
                    'cash_enabled': true,
                    'qris_statis_enabled': false,
                    'bank_transfer_enabled': false,
                    'ewallet_enabled': false,
                  },
                }),
              ),
              currentShiftByBranchProvider(2).overrideWith(
                (ref) => Future.value({'has_active_shift': true}),
              ),
              currentShiftProvider.overrideWith(
                (ref) => Future.value({'has_active_shift': true}),
              ),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (navCtx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () async {
                      poppedResult = await Navigator.push<PaymentResult>(
                        navCtx,
                        MaterialPageRoute(
                          builder: (_) => PaymentPage(paymentContext: ctx),
                        ),
                      );
                    },
                    child: const Text('Open Pay'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Pay'));
        await tester.pumpAndSettle();

        // Tap Tunai -> opens cash sheet
        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();

        // Tap PROSES PEMBAYARAN -> sheet closes, request is now in flight
        await tester.tap(find.byKey(const Key('cash_sheet_process_button')));
        await tester.pump();

        expect(recordingRepo.executeCount, 1);
        expect(recordingRepo.lastPaymentMethodId, 202);
        expect(find.byKey(const Key('payment_processing_overlay')), findsOneWidget);

        // Attempt AppBar back press while processing -> must NOT pop
        await tester.tap(find.byTooltip('Batalkan Pembayaran'), warnIfMissed: false);
        await tester.pump();
        expect(find.byType(PaymentPage), findsOneWidget);
        expect(poppedResult, isNull);

        // Attempt tapping cash card through overlay -> must NOT fire a 2nd request
        await tester.tap(
          find.byKey(const Key('payment_method_card_cash')),
          warnIfMissed: false,
        );
        await tester.pump();
        expect(recordingRepo.executeCount, 1);

        // Complete payment -> transitions to success view cleanly
        paymentCompleter.complete(
          const PaymentResult(
            status: PaymentStatus.completed,
            amountPaid: 100000,
            cashReceived: 100000,
            cashChange: 0,
            paymentMethodCode: 'CASH',
            paymentMethodName: 'Tunai Cabang 2',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pembayaran Sukses'), findsOneWidget);
      },
    );

    test('CashierRepository sends X-Branch-Id header on payment methods & settings', () async {
      final capturedHeaders = <Map<String, dynamic>>[];
      final dio = ApiClient.createDioForTesting(
        adapter: _MockAdapter((options) async {
          capturedHeaders.add(Map<String, dynamic>.from(options.headers));
          if (options.path.contains('payment-methods')) {
            return _jsonBody({'data': []}, 200);
          }
          return _jsonBody({'data': {}}, 200);
        }),
      );
      final repo = CashierRepository(dio: dio);

      await repo.fetchPaymentMethods(branchId: 7);
      await repo.fetchPaymentMethods(branchId: null);
      await repo.fetchPaymentSettings(branchId: 7);
      await repo.fetchPaymentSettings(branchId: null);

      expect(capturedHeaders[0]['X-Branch-Id'], '7');
      expect(capturedHeaders[1]['X-Branch-Id'], '');
      expect(capturedHeaders[2]['X-Branch-Id'], '7');
      expect(capturedHeaders[3]['X-Branch-Id'], '');
    });
  });

  group('Batch 6 Must-Fix #4: checkSession preserves session on 5xx/network vs clears on 401', () {
    test('returns offline cached session on 503 and socket error', () async {
      SharedPreferences.setMockInitialValues({
        'user_id': '42',
        'user_name': 'Siti Kasir',
        'user_email': 'siti@sewakasir.id',
        'user_role': 'staff',
        'active_business_id': 5,
        'active_business_name': 'Rental Jaya',
        'active_branch_id': 12,
        'branch_name': 'Cabang Barat',
      });
      await SecureTokenStorage().saveToken('valid-token-123');

      final dio503 = ApiClient.createDioForTesting(
        maxRetries: 0,
        adapter: _MockAdapter(
          (_) async => _jsonBody({'message': 'Service Unavailable'}, 503),
        ),
      );
      final repo503 = AuthRepository(dio: dio503);
      final res503 = await repo503.checkSession();

      expect(res503, isNotNull);
      expect(res503!['is_offline_fallback'], isTrue);
      expect((res503['user'] as Map)['name'], 'Siti Kasir');
      expect((res503['businesses'] as List).length, 1);
      expect(await SecureTokenStorage().getToken(), 'valid-token-123');

      final dioNet = ApiClient.createDioForTesting(
        maxRetries: 0,
        adapter: _MockAdapter(
          (_) async => throw const SocketException('No internet'),
        ),
      );
      final repoNet = AuthRepository(dio: dioNet);
      final resNet = await repoNet.checkSession();
      expect(resNet, isNotNull);
      expect(resNet!['is_offline_fallback'], isTrue);
      expect(await SecureTokenStorage().getToken(), 'valid-token-123');
    });

    test('clears token and returns null on HTTP 401', () async {
      await SecureTokenStorage().saveToken('expired-token');
      final dio401 = ApiClient.createDioForTesting(
        maxRetries: 0,
        adapter: _MockAdapter(
          (_) async => _jsonBody({'message': 'Unauthenticated'}, 401),
        ),
      );
      final repo = AuthRepository(dio: dio401);
      final res = await repo.checkSession();

      expect(res, isNull);
      expect(await SecureTokenStorage().getToken(), isNull);
    });
  });

  group('Batch 6 Must-Fix #6: Unified calculateNetRentalPaid', () {
    test('excludes penalty inflows, includes exchange, and subtracts refunds', () {
      final booking = <String, dynamic>{
        'id': 1,
        'total_bill': 250000,
        'payments': [
          {'type': 'dp', 'direction': 'inflow', 'amount': 100000, 'status': 'paid'},
          {'type': 'settlement', 'direction': 'inflow', 'amount': 100000, 'status': 'paid'},
          {'type': 'exchange', 'amount': 50000, 'status': 'paid'},
          {'type': 'penalty', 'direction': 'inflow', 'amount': 75000, 'status': 'paid'},
          {'type': 'refund', 'direction': 'outflow', 'amount': 40000, 'status': 'paid'},
          {'type': 'rental', 'direction': 'inflow', 'amount': 999999, 'status': 'void'},
        ],
      };

      // Expected: 100k + 100k + 50k - 40k = 210k (penalty 75k excluded, void excluded)
      expect(calculateNetRentalPaid(booking), 210000.0);
      expect(DurationAdjustmentCalculator.calculateAlreadyPaidNet(booking), 210000.0);

      final settlementCtx = PaymentContext.settlement(
        booking: booking,
        remainingDue: 40000,
      );
      expect(settlementCtx.previouslyPaidAmount, 210000.0);
    });
  });

  group('Batch 6 Must-Fix #7: 403 server message, PIN lockout scope & void retry idempotency', () {
    test('ApiException preserves server 403 message and falls back when empty', () {
      final req = RequestOptions(path: '/cashier/transactions/1/void');
      DioException err403([dynamic data]) => DioException(
        requestOptions: req,
        response: Response(requestOptions: req, statusCode: 403, data: data),
        type: DioExceptionType.badResponse,
      );

      expect(
        ApiClient.mapDioException(
          err403({'message': 'PIN Manager tidak valid.'}),
        ).message,
        'PIN Manager tidak valid.',
      );
      expect(
        ApiClient.mapDioException(err403(null)).message,
        ApiException.forbiddenMessage,
      );
    });

    testWidgets(
      'void dialog reuses one idempotency key on retry and does not trigger PIN lockout on non-PIN 403',
      (tester) async {
        final req = RequestOptions(path: '/cashier/transactions/55/void');
        final voidRepo = _RecordingVoidCashierRepo((call) async {
          if (call == 1) {
            throw DioException(
              requestOptions: req,
              response: Response(
                requestOptions: req,
                statusCode: 403,
                data: {'message': 'Anda tidak memiliki izin void di cabang ini.'},
              ),
              type: DioExceptionType.badResponse,
            );
          }
          return {'status': 'void'};
        });

        final booking = <String, dynamic>{
          'id': 10,
          'booking_code': 'BK-10',
          'total_bill': 100000,
          'payments': [
            {
              'id': 55,
              'transaction_code': 'TX-55',
              'amount': 100000,
              'status': 'paid',
              'type': 'rental',
              'payment_method': {'name': 'Tunai'},
            },
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(voidRepo),
              bookingDetailProvider(10).overrideWith((ref) => Future.value(booking)),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: PosTransactionDetailSheet(booking: booking),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll down to Payment History and open void dialog
        final voidBtn = find.byTooltip('Batalkan Pembayaran (Void)');
        await tester.ensureVisible(voidBtn);
        await tester.pumpAndSettle();
        await tester.tap(voidBtn);
        await tester.pumpAndSettle();

        // Enter valid reason (>= 5 chars)
        await tester.enterText(
          find.byType(TextFormField).first,
          'Salah nominal input kasir',
        );

        // Attempt 1: non-PIN 403 -> shows server message, NO PIN lockout error
        await tester.tap(find.text('Void Transaksi'));
        await tester.pumpAndSettle();
        expect(find.textContaining('PIN Manager salah'), findsNothing);
        expect(
          find.textContaining('Anda tidak memiliki izin void di cabang ini.'),
          findsOneWidget,
        );

        // Attempt 2: retry succeeds and reuses the EXACT same UUID idempotency key
        await tester.tap(find.text('Void Transaksi'));
        await tester.pumpAndSettle();
        expect(voidRepo.capturedKeys.length, 2);
        expect(voidRepo.capturedKeys[0], isNotNull);
        expect(voidRepo.capturedKeys[0], equals(voidRepo.capturedKeys[1]));
      },
    );
  });

  group('Batch 6 Must-Fix #8: Branch switch reloads transfersListProvider & destinationAffiliatesProvider', () {
    test('re-fetches transfers and destinations when activeBranchId changes', () async {
      final transferRepo = _RecordingTransferRepo();
      final authRepo = _StubAuthRepo(
        user: {'id': '1', 'name': 'Owner', 'role': 'owner'},
        businesses: [
          {
            'id': 1,
            'name': 'Toko A',
            'role': 'owner',
            'branches': [
              {'id': 10, 'name': 'Cabang 1'},
              {'id': 20, 'name': 'Cabang 2'},
            ],
          },
        ],
      );

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(authRepo),
          transferRepositoryProvider.overrideWithValue(transferRepo),
        ],
      );
      addTearDown(container.dispose);

      await container.read(businessProvider.notifier).loadInitialContext();
      final sub1 = container.listen(transfersListProvider, (_, _) {});
      final sub2 = container.listen(destinationAffiliatesProvider, (_, _) {});
      addTearDown(() {
        sub1.close();
        sub2.close();
      });

      await container.read(transfersListProvider.future);
      await container.read(destinationAffiliatesProvider.future);
      expect(transferRepo.transferFetches, 1);
      expect(transferRepo.destinationFetches, 1);

      await container.read(businessProvider.notifier).selectBranch({
        'id': 20,
        'name': 'Cabang 2',
      });
      await container.read(transfersListProvider.future);
      await container.read(destinationAffiliatesProvider.future);
      expect(transferRepo.transferFetches, 2);
      expect(transferRepo.destinationFetches, 2);
    });
  });

  group('Batch 6 Must-Fix #10: Settlement cashChange fallback', () {
    test('reads nested payment.cash_change and falls back to cashReceived - amountToPay', () async {
      final ctx = PaymentContext.settlement(
        booking: {'id': 99, 'booking_code': 'BK-99', 'total_bill': 60000},
        remainingDue: 60000,
      );

      // Case 1: nested inside payment
      final nestedRepo = PaymentRepository(
        cashierRepo: _SettlementCashierRepo({
          'payment': {'transaction_code': 'TX-1', 'cash_change': 40000},
        }),
      );
      final nestedResult = await nestedRepo.executePayment(
        context: ctx,
        paymentMethodId: 1,
        paymentMethodCode: 'CASH',
        paymentMethodName: 'Tunai',
        amountToPay: 60000,
        cashReceived: 100000,
      );
      expect(nestedResult.cashChange, 40000.0);

      // Case 2: omitted by server -> computes cashReceived - amountToPay
      final omittedRepo = PaymentRepository(
        cashierRepo: _SettlementCashierRepo({
          'payment': {'transaction_code': 'TX-2'},
        }),
      );
      final omittedResult = await omittedRepo.executePayment(
        context: ctx,
        paymentMethodId: 1,
        paymentMethodCode: 'CASH',
        paymentMethodName: 'Tunai',
        amountToPay: 60000,
        cashReceived: 100000,
      );
      expect(omittedResult.cashChange, 40000.0);

      // Case 3: non-cash omitted -> 0.0
      final qrisResult = await omittedRepo.executePayment(
        context: ctx,
        paymentMethodId: 2,
        paymentMethodCode: 'QRIS',
        paymentMethodName: 'QRIS',
        amountToPay: 60000,
        cashReceived: 100000,
      );
      expect(qrisResult.cashChange, 0.0);
    });
  });
}
