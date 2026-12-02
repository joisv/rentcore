import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/constants/api_constants.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/utils/currency_formatter.dart';
import 'package:sewakasir/core/utils/date_formatter.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/direct_rental_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/organization/providers/organization_provider.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';
import 'package:sewakasir/features/vouchers/data/voucher_repository.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';

class _SpyCashierRepo extends CashierRepository {
  int? lastPaymentMethodId;
  String? lastPaymentMethodCode;
  double? lastAmount;

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async => {
    'has_active_shift': true,
    'shift_enforcement_enabled': false,
  };

  @override
  Future<List<Map<String, dynamic>>> fetchPaymentMethods({int? branchId}) async => [
    {'id': 1, 'name': 'Tunai', 'code': 'CASH', 'is_active': true},
    {'id': 2, 'name': 'QRIS', 'code': 'QRIS', 'is_active': true},
    {'id': 3, 'name': 'Transfer Bank', 'code': 'TRANSFER', 'is_active': true},
  ];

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
  }) async {
    lastPaymentMethodId = paymentMethodId;
    lastPaymentMethodCode = paymentMethodCode;
    lastAmount = amount;
    return {
      'transaction_code': 'TX-BATCH1-001',
      'receipt_number': 'REC-BATCH1-001',
      'cash_change': 0.0,
      'payment': {'id': 10, 'transaction_code': 'TX-BATCH1-001'},
    };
  }
}

class _StubBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _StubBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

class _StubAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _StubAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _StubAuthRepo extends AuthRepository {
  bool logoutCalled = false;

  @override
  Future<Map<String, dynamic>?> checkSession() async => null;

  @override
  Future<void> logout() async {
    logoutCalled = true;
  }

  @override
  Future<List<dynamic>> fetchBranches(int businessId) async => [];

  @override
  Future<List<dynamic>> fetchMembers(int businessId) async => [];

  @override
  Future<List<dynamic>> fetchResignationRequests(int businessId, {String? status}) async => [];

  @override
  Future<Map<String, dynamic>> fetchRentalRules(int businessId) async => {};
}

class _SpyVoucherRepo extends VoucherRepository {
  int callCount = 0;
  dynamic lastBranchId;
  int? lastCustomerId;
  double? lastSubtotal;

  @override
  Future<Map<String, dynamic>> validateVoucher(
    String code,
    double subtotal, {
    dynamic branchId,
    int? customerId,
  }) async {
    callCount++;
    lastBranchId = branchId;
    lastCustomerId = customerId;
    lastSubtotal = subtotal;
    return {
      'calculated_discount': (subtotal * 0.2).roundToDouble(),
      'discount_percentage': 20,
    };
  }
}

class _SpyBookingRepo extends BookingRepository {
  bool shouldThrow = false;
  bool? lastAllBranches;
  int? lastBranchId;

  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    lastBranchId = branchId;
    lastAllBranches = allBranches;
    if (shouldThrow) {
      throw Exception('Server 500');
    }
    return [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAssetsForWindow({
    required int branchId,
    required DateTime startAt,
    required DateTime endAt,
  }) async => [];
}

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

ResponseBody _jsonResp(Map<String, dynamic> body, int status) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {Headers.contentTypeHeader: ['application/json']},
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Fix #2: CurrencyFormatter.parse handles Indonesian dot separators', () {
    test('parses Indonesian thousand dots while preserving API decimals', () {
      expect(CurrencyFormatter.parse('150.000'), 150000.0);
      expect(CurrencyFormatter.parse('1.500.000'), 1500000.0);
      expect(CurrencyFormatter.parse('Rp 250.000'), 250000.0);
      expect(CurrencyFormatter.parse('150.000,50'), 150000.5);
      expect(CurrencyFormatter.parse('150,000'), 150000.0);
      expect(CurrencyFormatter.parse('15.00'), 15.0);
      expect(CurrencyFormatter.parse('300000.50'), 300000.5);
    });
  });

  group('Fix #6: DateFormatter.formatFull & formatShort convert UTC to local', () {
    test('formats UTC ISO timestamp using local device timezone', () {
      const utcIso = '2026-12-01T17:30:00.000000Z';
      final expectedLocal = DateTime.parse(utcIso).toLocal();
      final expectedFull = DateFormat('d MMM yyyy, HH:mm', 'id_ID').format(expectedLocal);
      final expectedShort = DateFormat('d MMM yyyy', 'id_ID').format(expectedLocal);

      expect(DateFormatter.formatFull(utcIso), expectedFull);
      expect(DateFormatter.formatShort(utcIso), expectedShort);
    });
  });

  group('Fix #5: ApiClient 401 login error preservation & AuthNotifier onUnauthorized wiring', () {
    test('preserves server message on /auth/login 401 and skips onUnauthorized', () async {
      var unauthorizedCalled = false;
      final dio = ApiClient.createDioForTesting(
        adapter: _MockAdapter(
          (_) async => _jsonResp({'message': 'Email atau kata sandi salah.'}, 401),
        ),
        sleep: (_) async {},
        onUnauthorized: () => unauthorizedCalled = true,
      );

      DioException? caught;
      try {
        await dio.post(ApiConstants.login, data: {'email': 'a@b.c', 'password': 'wrong'});
      } on DioException catch (e) {
        caught = e;
      }

      expect(unauthorizedCalled, isFalse);
      expect(caught, isNotNull);
      expect(ApiClient.extractErrorMessage(caught!), 'Email atau kata sandi salah.');
    });

    test('AuthNotifier wires ApiClient.onUnauthorized and logs out authenticated user', () async {
      final repo = _StubAuthRepo();
      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      container.read(authProvider.notifier);
      container.read(authProvider.notifier).state = const AuthState(
        isAuthenticated: true,
        user: {'id': 1, 'name': 'Kasir'},
      );

      expect(ApiClient().onUnauthorized, isNotNull);
      ApiClient().onUnauthorized!.call();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(repo.logoutCalled, isTrue);
      expect(container.read(authProvider).isAuthenticated, isFalse);
    });
  });

  group('Fix #1, #3, #4: PaymentPage non-cash IDs, dummy data removal, Detail Sewa confirm', () {
    Widget buildPaymentApp({
      Key? key,
      required _SpyCashierRepo repo,
      required PaymentContext ctx,
      bool cashEnabled = true,
    }) {
      return ProviderScope(
        key: key,
        overrides: [
          cashierRepositoryProvider.overrideWithValue(repo),
          paymentSettingsProvider(1).overrideWith(
            (ref) => Future.value({
              'config': {
                'cash_enabled': cashEnabled,
                'qris_statis_enabled': true,
                'qris_image_url': 'https://example.com/qris.png',
                'ewallet_enabled': true,
                'bank_transfer_enabled': true,
              },
            }),
          ),
          businessProvider.overrideWith(
            () => _StubBusinessNotifier(
              const BusinessState(
                activeBusinessId: 1,
                activeBranchId: 1,
                businesses: [
                  {
                    'id': 1,
                    'name': 'Toko Uji',
                    'role': 'staff',
                    'branches': [
                      {'id': 1, 'name': 'Cabang 1'},
                    ],
                  },
                ],
              ),
            ),
          ),
        ],
        child: MaterialApp(home: PaymentPage(paymentContext: ctx)),
      );
    }

    testWidgets('non-cash e-wallet sends null methodId (never Cash ID 1) and bank uses TRANSFER ID 3', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final repo = _SpyCashierRepo();
      final ctx = PaymentContext.settlement(
        booking: {
          'id': 10,
          'booking_code': 'BK-001',
          'affiliate_id': 1,
          'affiliate': {'id': 1, 'name': 'Pusat'},
          'customer': {'name': 'Budi'},
          'total_bill': 100000.0,
        },
        remainingDue: 100000,
      );

      await tester.pumpWidget(buildPaymentApp(repo: repo, ctx: ctx));
      await tester.pumpAndSettle();

      // Tap Lainnya -> default ShopeePay -> never sends Cash ID 1
      await tester.tap(find.byKey(const Key('payment_method_card_other')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('ewallet_sheet_process_button')));
      await tester.tap(find.byKey(const Key('ewallet_sheet_process_button')));
      await tester.pumpAndSettle();

      expect(repo.lastPaymentMethodCode, 'SHOPEEPAY');
      expect(repo.lastPaymentMethodId, isNull);

      // Re-mount fresh PaymentPage and pick BCA -> sends TRANSFER ID 3
      final repo2 = _SpyCashierRepo();
      await tester.pumpWidget(buildPaymentApp(key: UniqueKey(), repo: repo2, ctx: ctx));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('payment_method_card_other')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('tile_BCA')));
      await tester.tap(find.byKey(const ValueKey('tile_BCA')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('ewallet_sheet_process_button')));
      await tester.tap(find.byKey(const Key('ewallet_sheet_process_button')));
      await tester.pumpAndSettle();

      expect(repo2.lastPaymentMethodCode, 'BCA');
      expect(repo2.lastPaymentMethodId, 3);
    });

    testWidgets('Detail Sewa omits dummy customer data and closes cleanly when cash is disabled', (tester) async {
      final repo = _SpyCashierRepo();
      final ctx = PaymentContext.booking(
        customerName: '',
        deviceName: '',
        totalAmount: 100000,
        branchId: 1,
      );

      await tester.pumpWidget(buildPaymentApp(repo: repo, ctx: ctx, cashEnabled: false));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Detail Sewa'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Dimas Jois'), findsNothing);
      expect(find.textContaining('0831-4683-8432'), findsNothing);
      expect(find.textContaining('Sempu Gambiran'), findsNothing);
      expect(find.textContaining('Sukonatar'), findsNothing);
      expect(find.textContaining('RC-2610-20-0002'), findsNothing);
      expect(find.textContaining('iPhone XR Hijau'), findsNothing);

      // Tapping confirm when cash is disabled closes detail sheet without opening Cash sheet
      await tester.tap(find.byKey(const Key('detail_sheet_confirm_button')));
      await tester.pumpAndSettle();
      expect(find.text('PEMBAYARAN TUNAI'), findsNothing);
    });
  });

  group('Fix #7: DirectRentalScreen resets stale voucher discount on edit', () {
    testWidgets('clears voucher discount when voucher text or multiplier changes and passes branchId/customerId', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final spyVoucher = _SpyVoucherRepo();
      final spyBooking = _SpyBookingRepo();
      final readyAssets = [
        {
          'id': 11,
          'asset_code': 'CAM-01',
          'status': 'ready',
          'model_id': 101,
          'is_addon': false,
          'model': {
            'id': 101,
            'name': 'Sony A7 III',
            'is_addon': false,
            'pricing_tiers': [
              {'id': 1, 'duration_unit': 'day', 'duration_value': 1, 'duration_hours': 24, 'price': 200000.0},
            ],
          },
        },
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            voucherRepositoryProvider.overrideWithValue(spyVoucher),
            bookingRepositoryProvider.overrideWithValue(spyBooking),
            readyAssetsProvider.overrideWith((ref) => Future.value(readyAssets)),
            categoriesProvider.overrideWith((ref) => Future.value([])),
            authProvider.overrideWith(
              () => _StubAuthNotifier(
                const AuthState(isAuthenticated: true, user: {'id': 7, 'name': 'Kasir'}),
              ),
            ),
            businessProvider.overrideWith(
              () => _StubBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: 5,
                  activeBranchName: 'Cabang Selatan',
                  businesses: [
                    {
                      'id': 1,
                      'name': 'Toko Kamera',
                      'role': 'owner',
                      'branches': [
                        {'id': 5, 'name': 'Cabang Selatan'},
                      ],
                    },
                  ],
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: DirectRentalScreen(
              customerId: 42,
              customerName: 'Rina',
              customerPhone: '08123456789',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select unit
      await tester.tap(find.textContaining('Sony A7 III').first);
      await tester.pumpAndSettle();

      // Enter voucher and tap Terapkan
      final voucherField = find.widgetWithText(TextField, 'Kode voucher...');
      await tester.ensureVisible(voucherField);
      await tester.enterText(voucherField, 'HEMAT20');
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();

      expect(spyVoucher.callCount, 1);
      expect(spyVoucher.lastBranchId, 5);
      expect(spyVoucher.lastCustomerId, 42);
      expect(find.textContaining('Voucher aktif: Hemat'), findsOneWidget);

      // Edit voucher text -> clears discount & message
      await tester.enterText(voucherField, '');
      await tester.pumpAndSettle();
      expect(find.textContaining('Voucher aktif: Hemat'), findsNothing);

      // Re-apply then change multiplier -> clears discount without stale state
      await tester.enterText(voucherField, 'HEMAT20');
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Voucher aktif: Hemat'), findsOneWidget);

      final plusBtn = find.byIcon(Icons.add_rounded).first;
      await tester.ensureVisible(plusBtn);
      await tester.tap(plusBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Voucher aktif: Hemat'), findsNothing);
    });
  });

  group('Fix #9: Queue providers propagate errors and pass allBranches when consolidated', () {
    test('dashboardQueueBookingsProvider surfaces errors and passes allBranches=true', () async {
      final spyBooking = _SpyBookingRepo();
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          bookingRepositoryProvider.overrideWithValue(spyBooking),
          businessProvider.overrideWith(
            () => _StubBusinessNotifier(
              const BusinessState(
                activeBusinessId: 1,
                activeBranchId: null, // consolidated mode
                businesses: [
                  {'id': 1, 'name': 'Toko', 'role': 'owner', 'branches': []},
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(dashboardQueueBookingsProvider, (_, _) {});
      addTearDown(sub.close);

      await container.read(dashboardQueueBookingsProvider.future);
      expect(spyBooking.lastBranchId, isNull);
      expect(spyBooking.lastAllBranches, isTrue);

      spyBooking.shouldThrow = true;
      container.invalidate(dashboardQueueBookingsProvider);
      await expectLater(
        container.read(dashboardQueueBookingsProvider.future),
        throwsException,
      );
    });
  });

  group('Fix #10: Role defaults to non-owner staff when missing or mismatched', () {
    test('BusinessState defaults missing role to staff and isCurrentUserOwner is false', () {
      const missingRoleState = BusinessState(
        activeBusinessId: 1,
        businesses: [
          {'id': 1, 'name': 'Toko Tanpa Role'},
        ],
      );
      expect(missingRoleState.currentUserRole, 'staff');
      expect(missingRoleState.isCurrentUserOwner, isFalse);

      const ownerState = BusinessState(
        activeBusinessId: 1,
        businesses: [
          {'id': 1, 'name': 'Toko Owner', 'role': 'owner'},
        ],
      );
      expect(ownerState.currentUserRole, 'owner');
      expect(ownerState.isCurrentUserOwner, isTrue);
    });

    test('OrganizationNotifier matches string/int IDs and defaults unknown business to staff', () async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_StubAuthRepo()),
          businessProvider.overrideWith(
            () => _StubBusinessNotifier(
              const BusinessState(
                activeBusinessId: 5,
                businesses: [
                  {'id': '5', 'name': 'Toko String ID', 'role': 'cashier'},
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(organizationProvider.notifier).loadOrganization(5);
      expect(container.read(organizationProvider).userRole, 'cashier');
      expect(container.read(organizationProvider).isOwner, isFalse);

      // Unmatched business ID must default to 'staff', never 'owner'
      await container.read(organizationProvider.notifier).loadOrganization(999);
      expect(container.read(organizationProvider).userRole, 'staff');
      expect(container.read(organizationProvider).isOwner, isFalse);
    });
  });
}
