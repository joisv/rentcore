import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/utils/date_formatter.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/presentation/login_screen.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/direct_rental_screen.dart';
import 'package:sewakasir/features/bookings/presentation/rental_queue_actions.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/add_branch_expense_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/presentation/widgets/home_active_queue_section.dart';
import 'package:sewakasir/features/home/presentation/widgets/progressive_checklist_banner.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/add_product_sheet.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/onboarding/providers/onboarding_provider.dart';
import 'package:sewakasir/features/transfers/data/transfer_repository.dart';
import 'package:sewakasir/features/transfers/presentation/transfers_screen.dart';
import 'package:sewakasir/features/transfers/providers/transfer_provider.dart';
import 'package:sewakasir/features/vouchers/data/voucher_repository.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';
import 'package:sewakasir/main.dart';

class _CapturingAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'data': {}}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _StaticAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _StaticAuthNotifier(this._state);
  @override
  AuthState build() => _state;
}

class _DelayedCheckSessionAuthRepo extends AuthRepository {
  final Future<Map<String, dynamic>?> _sessionFuture;
  _DelayedCheckSessionAuthRepo(this._sessionFuture);

  @override
  Future<Map<String, dynamic>?> checkSession() => _sessionFuture;
}

class _StaticBusinessNotifier extends BusinessNotifier {
  final BusinessState _state;
  _StaticBusinessNotifier(this._state);
  @override
  BusinessState build() => _state;
}

class _StaticOnboardingNotifier extends OnboardingNotifier {
  final OnboardingState _state;
  _StaticOnboardingNotifier(this._state);
  @override
  OnboardingState build() => _state;
}

class _ZeroPayBookingRepo extends BookingRepository {
  Map<String, dynamic>? createdPayload;
  double? cancelledRefundAmount;
  String? cancelledRefundMethod;
  int? cancelledBookingId;

  List<Map<String, dynamic>> _readyAssetsFor(int? branchId) => [
        {
          'id': 11,
          'affiliate_id': branchId ?? 1,
          'asset_code': 'AST-FREE-01',
          'serial_number': 'SN-FREE-01',
          'status': 'ready',
          'model_id': 5,
          'model': {
            'id': 5,
            'name': 'iPhone 15 Test',
            'brand': 'Apple',
            'category_id': 1,
            'category': {'id': 1, 'name': 'Smartphones'},
            'pricing_tiers': [
              {
                'id': 50,
                'duration_unit': 'day',
                'duration_value': 1,
                'duration_hours': 24,
                'price': 100000,
              },
            ],
          },
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchReadyAssets({int? branchId}) async =>
      _readyAssetsFor(branchId);

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchReadyAssetsPaginated({
    int? branchId,
    bool allBranches = false,
    String? search,
    int? categoryId,
    DateTime? startAt,
    DateTime? endAt,
    int? turnaroundBufferMinutes,
    int page = 1,
    int perPage = 30,
    CancelToken? cancelToken,
  }) async {
    final items = _readyAssetsFor(branchId);
    return PaginatedResult(
      items: items,
      currentPage: 1,
      lastPage: 1,
      total: items.length,
      perPage: perPage,
      hasMore: false,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAssetsForWindow({
    required int branchId,
    required DateTime startAt,
    required DateTime endAt,
  }) async =>
      [
        {
          'id': 11,
          'is_available_for_window': false,
          'conflict_reason': 'Bentrok dengan booking dibatalkan',
          'conflicting_booking': {'id': 99, 'status': 'cancelled'},
        },
      ];

  @override
  Future<Map<String, dynamic>> createRental(
    Map<String, dynamic> payload, {
    String? idempotencyKey,
  }) async {
    createdPayload = Map<String, dynamic>.from(payload);
    return {'id': 501, 'booking_code': 'RC-FREE-501', 'status': 'rented'};
  }

  @override
  Future<Map<String, dynamic>> cancelBooking(
    dynamic bookingId, {
    String? reason,
    double? refundAmount,
    String? refundMethod,
    String? managerPin,
    String? idempotencyKey,
    int? branchId,
  }) async {
    cancelledBookingId = (bookingId as num).toInt();
    cancelledRefundAmount = refundAmount;
    cancelledRefundMethod = refundMethod;
    return {'id': bookingId, 'status': 'cancelled'};
  }
}

class _FullDiscountVoucherRepo extends VoucherRepository {
  @override
  Future<Map<String, dynamic>> validateVoucher(
    String code,
    double totalAmount, {
    dynamic branchId,
    int? customerId,
  }) async =>
      {
        'valid': true,
        'calculated_discount': totalAmount,
        'discount_percentage': 100,
      };
}

class _CashPaymentCashierRepo extends CashierRepository {
  Map<String, dynamic>? lastExpenseCall;

  @override
  Future<List<Map<String, dynamic>>> fetchPaymentMethods({int? branchId}) async =>
      [
        {'id': 42, 'code': 'cash', 'name': 'Tunai', 'is_enabled': true},
        {'id': 43, 'code': 'qris', 'name': 'QRIS', 'is_enabled': true},
      ];

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async => {
        'has_active_shift': true,
        'shift_enforcement_enabled': false,
      };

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
    lastExpenseCall = {
      'title': title,
      'amount': amount,
      'branch_id': branchId,
      'manager_pin': managerPin,
      'payment_source': paymentSource,
    };
    return {'id': 77};
  }
}

class _ConsolidatedTransferRepo extends TransferRepository {
  Map<String, dynamic>? createdTransfer;

  @override
  Future<List<Map<String, dynamic>>> fetchTransfers({
    String? direction,
    String? status,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
  }) async =>
      [];

  @override
  Future<List<Map<String, dynamic>>> fetchDestinationAffiliates() async => [
        {'id': 1, 'name': 'Cabang Pusat', 'code': 'PST'},
        {'id': 2, 'name': 'Cabang Selatan', 'code': 'SLT'},
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchRecipients(int branchId) async => [
        {'id': 'staff-2', 'name': 'Rani', 'role': 'staff'},
      ];

  @override
  Future<Map<String, dynamic>> createTransfer({
    required int assetId,
    int? fromBranchId,
    required int toAffiliateId,
    required String recipientId,
    String? notes,
    String? idempotencyKey,
  }) async {
    createdTransfer = {
      'asset_id': assetId,
      'from_branch_id': fromBranchId,
      'to_affiliate_id': toAffiliateId,
      'recipient_id': recipientId,
    };
    return {'id': 888, 'transfer_code': 'TRF-888'};
  }
}

class _FailingAssetRepo extends AssetRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => [
        {'id': 1, 'name': 'Smartphones'},
      ];

  @override
  Future<Map<String, dynamic>> updateProduct(
    int id,
    Map<String, dynamic> payload,
  ) async {
    throw DioException(
      requestOptions: RequestOptions(path: '/products/$id'),
      response: Response(
        requestOptions: RequestOptions(path: '/products/$id'),
        statusCode: 422,
        data: {'message': 'Tarif tidak boleh duplikat.'},
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Fix #5: InventoryFileParser multi-duration columns & inline tiers', () {
    test('parses multi-duration columns from CSV and XLSX', () {
      const csv =
          'Nama Model,Kategori,Tarif 6 Jam,Tarif 12 Jam,Tarif 24 Jam,Tarif 3 Hari,Tarif 7 Hari,Tarif 30 Hari,Jumlah\n'
          'PS5 Digital,Konsol,35.000,60.000,95.000,250.000,500.000,1.5jt,2\n';

      final csvItems = InventoryFileParser.parseCsv(csv);
      expect(csvItems.length, 2);
      final first = csvItems.first;
      expect(first.dailyRate, 95000);
      expect(first.tiers.length, 6);
      expect(first.tiers.map((t) => t.durationHours).toList(), [6, 12, 24, 72, 168, 720]);
      expect(first.tiers.last.price, 1500000);

      final xlsxBytes = InventoryFileParser.buildSimpleXlsxBytes([
        [
          'Nama Model',
          'Tarif 6 Jam',
          'Tarif 12 Jam',
          'Tarif 24 Jam',
          'Tarif 3 Hari',
        ],
        ['Sony A7 IV', '75rb', '120rb', '200.000', '550.000'],
      ]);
      final xlsxItems = InventoryFileParser.parseXlsxBytes(xlsxBytes);
      expect(xlsxItems.length, 1);
      expect(xlsxItems.first.dailyRate, 200000);
      expect(
        xlsxItems.first.tiers.map((t) => '${t.durationHours}:${t.price.toInt()}').toList(),
        ['6:75000', '12:120000', '24:200000', '72:550000'],
      );
    });

    test('parses inline multi-duration text inside Tarif Sewa cell', () {
      const csv =
          'Nama Model;Tarif Sewa\n'
          'iPhone 13;3 Jam: 20.000, 6 Jam: 35.000, 12 Jam: 55.000, 24 Jam: 85.000\n'
          'GoPro Hero 12;4 Jam 40rb, 8 Jam 65rb\n';

      final items = InventoryFileParser.parseCsv(csv);
      expect(items.length, 2);
      expect(items[0].dailyRate, 85000);
      expect(
        items[0].tiers.map((t) => '${t.durationHours}:${t.price.toInt()}').toList(),
        ['3:20000', '6:35000', '12:55000', '24:85000'],
      );
      expect(items[1].dailyRate, 65000);
      expect(
        items[1].tiers.map((t) => '${t.durationHours}:${t.price.toInt()}').toList(),
        ['4:40000', '8:65000'],
      );
    });
  });

  group('Fix #1: Offline startup splash & cached walkthrough/checklist state', () {
    testWidgets('AuthRoutingGate stays on splash while isCheckingSession is true (never flashes LoginScreen)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              () => _StaticAuthNotifier(
                const AuthState(
                  isLoading: true,
                  isCheckingSession: true,
                  isAuthenticated: false,
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: AuthRoutingGate()),
        ),
      );

      // Starts strictly at 0% on initial frame
      expect(find.byKey(const Key('auth_bootstrap_splash')), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('SewaKasir'), findsOneWidget);
      expect(find.text('Smart Rental'), findsOneWidget);
      expect(find.text('POS'), findsOneWidget);
      expect(
        find.byKey(const Key('ceramic_light_progress_segments')),
        findsOneWidget,
      );
      expect(find.text('Time:Shine.world'), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);

      // Progress advances while session check is still running
      await tester.pumpAndSettle();
      expect(find.text('65%'), findsOneWidget);
    });

    testWidgets('AuthRoutingGate animates from 0% to 100% before transitioning when loading completes', (tester) async {
      SharedPreferences.setMockInitialValues({
        AuthRepository.introOnboardingSeenKey: true,
      });
      final sessionCompleter = Completer<Map<String, dynamic>?>();
      final delayedRepo = _DelayedCheckSessionAuthRepo(sessionCompleter.future);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(delayedRepo),
          ],
          child: const MaterialApp(home: AuthRoutingGate()),
        ),
      );

      // Frame 0 starts at 0%
      expect(find.byKey(const Key('auth_bootstrap_splash')), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      // Complete session loading and verify splash reaches 100% before routing to LoginScreen
      sessionCompleter.complete(null);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('auth_bootstrap_splash')), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);

      // After completion hold, routes cleanly to LoginScreen
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    test('Offline fallback preserves cached walkthrough & checklist completion flags', () async {
      SharedPreferences.setMockInitialValues({
        'user_id': 'u-99',
        'user_name': 'Owner Offline',
        'user_email': 'owner@offline.test',
        'user_role': 'owner',
        'active_business_id': 7,
        'active_business_name': 'Toko Offline',
        'active_business_role': 'owner',
        'active_branch_id': 3,
        'branch_name': 'Cabang Utama',
        'has_completed_walkthrough_v1_u-99': true,
        'checklist_completed_u-99_7': true,
      });
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'tok-offline'});

      final failingDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:1'));
      failingDio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException.connectionError(
              requestOptions: options,
              reason: 'Offline test',
            ),
          ),
        ),
      );
      final repo = AuthRepository(dio: failingDio);

      final session = await repo.checkSession();
      expect(session, isNotNull);
      expect(session!['is_offline_fallback'], true);
      expect(session['user']['has_completed_walkthrough_v1'], true);
      expect(await repo.isChecklistCompleted(7, userId: 'u-99'), true);
    });

    testWidgets('ProgressiveChecklistBanner stays hidden when isChecklistCompleted is true', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 7,
                  activeBusinessName: 'Toko Offline',
                  businesses: [
                    {'id': 7, 'name': 'Toko Offline', 'role': 'owner'},
                  ],
                ),
              ),
            ),
            onboardingProvider.overrideWith(
              () => _StaticOnboardingNotifier(
                const OnboardingState(
                  isLoading: false,
                  hasCompletedWalkthrough: true,
                  isChecklistCompleted: true,
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: ProgressiveChecklistBanner(
                totalModelCount: 0,
                totalAssetCount: 0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('owner_setup_checklist_card')), findsNothing);
    });
  });

  group('Fix #3: Dashboard queue card branch badge in consolidated mode', () {
    testWidgets('shows branch pill in consolidated mode and hides in single-branch mode', (tester) async {
      final sampleBookings = [
        {
          'id': 101,
          'booking_code': 'RC-101',
          'status': 'rented',
          'customer_name': 'Dina',
          'unit_name': 'iPhone 15',
          'total_bill': 150000,
          'branch': {'id': 2, 'name': 'Cabang Kemang'},
          'end_at': DateTime.now().add(const Duration(hours: 5)).toIso8601String(),
        },
      ];
      final searchCtrl = TextEditingController();
      addTearDown(searchCtrl.dispose);

      Widget buildSection(int? activeBranchId) {
        return ProviderScope(
          key: ValueKey('branch_scope_$activeBranchId'),
          overrides: [
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: activeBranchId,
                  businesses: const [
                    {
                      'id': 1,
                      'name': 'Toko',
                      'role': 'owner',
                      'branches': [
                        {'id': 1, 'name': 'Pusat'},
                        {'id': 2, 'name': 'Cabang Kemang'},
                      ],
                    },
                  ],
                ),
              ),
            ),
            dashboardQueueBookingsProvider.overrideWith(
              (ref) async => sampleBookings,
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: HomeActiveQueueSection(
                  sectionKey: GlobalKey(),
                  searchController: searchCtrl,
                  searchQuery: '',
                  selectedQueueFilter: 'Semua',
                  queueLimit: 10,
                  selectedDateRange: null,
                  onSearchChanged: (_) {},
                  onClearSearch: () {},
                  onPickDateRange: () {},
                  onResetDateRange: () {},
                  onSelectFilter: (_) {},
                  onResetFilters: () {},
                  onShowLimitSheet: () {},
                ),
              ),
            ),
          ),
        );
      }

      // Consolidated (activeBranchId == null): branch pill visible
      await tester.pumpWidget(buildSection(null));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home_queue_branch_pill_101')), findsOneWidget);
      expect(find.text('Cabang Kemang'), findsOneWidget);

      // Single branch (activeBranchId == 2): branch pill hidden
      await tester.pumpWidget(buildSection(2));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home_queue_branch_pill_101')), findsNothing);
    });
  });

  group('Fix #4 & #11: Repository branch headers & PIN formatting', () {
    test('updatePaymentSettings sends explicit branch_id & X-Branch-Id header', () async {
      final adapter = _CapturingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = adapter;
      final repo = CashierRepository(dio: dio);

      await repo.updatePaymentSettings({
        'branch_id': 7,
        'ewallet_providers': {'gopay': false},
      });

      expect(adapter.requests.length, 1);
      final req = adapter.requests.first;
      expect(req.headers['X-Branch-Id'], '7');
      expect(req.queryParameters['branch_id'], 7);
    });

    test('setManagerPin preserves leading-zero 6-digit string and sends branch_id', () async {
      final adapter = _CapturingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = adapter;
      final repo = AuthRepository(dio: dio);

      await repo.setManagerPin(10, 5, '012345', branchId: 3);

      expect(adapter.requests.length, 1);
      final req = adapter.requests.first;
      expect(req.data['pin'], '012345');
      expect(req.data['manager_pin'], '012345');
      expect(req.data['branch_id'], 3);
      expect(req.headers['X-Branch-Id'], '3');
    });

    test('DateFormatter.formatIsoWithOffset preserves local wall-clock time with offset', () {
      final localDt = DateTime(2026, 12, 2, 20, 15, 0);
      final formatted = DateFormatter.formatIsoWithOffset(localDt);
      expect(formatted, startsWith('2026-12-02T20:15:00'));
      expect(RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(formatted), isTrue);
    });
  });

  group('Fix #6 & #7: 100%-off voucher attaches payment_method_id & ignores cancelled conflicts', () {
    testWidgets('Zero-payable booking attaches default CASH payment_method_id', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final bookingRepo = _ZeroPayBookingRepo();
      final cashierRepo = _CashPaymentCashierRepo();
      final voucherRepo = _FullDiscountVoucherRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(bookingRepo),
            cashierRepositoryProvider.overrideWithValue(cashierRepo),
            voucherRepositoryProvider.overrideWithValue(voucherRepo),
            categoriesProvider.overrideWith((ref) async => [
                  {'id': 1, 'name': 'Smartphones', 'is_addon': false},
                ]),
            authProvider.overrideWith(
              () => _StaticAuthNotifier(
                const AuthState(isAuthenticated: true, user: {'id': 1, 'name': 'Kasir'}),
              ),
            ),
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: 1,
                  activeBranchName: 'Cabang Pusat',
                  businesses: [
                    {
                      'id': 1,
                      'name': 'Toko',
                      'role': 'owner',
                      'branches': [
                        {'id': 1, 'name': 'Cabang Pusat'},
                      ],
                    },
                  ],
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: DirectRentalScreen(showAppBar: false)),
        ),
      );
      await tester.pumpAndSettle();

      // Select unit (cancelled conflict from fetchAssetsForWindow must be ignored!)
      await tester.tap(find.textContaining('AST-FREE-01'));
      await tester.pumpAndSettle();

      // Apply 100%-off voucher
      await tester.enterText(
        find.widgetWithText(TextField, 'Kode voucher...'),
        'GRATIS100',
      );
      await tester.tap(find.text('Terapkan'));
      await tester.pumpAndSettle();

      // Step 1 -> Step 2
      await tester.tap(find.widgetWithText(ElevatedButton, 'Lanjut'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('step2_name_field')), 'Rina');
      await tester.enterText(find.byKey(const Key('step2_phone_field')), '08123456789');
      await tester.enterText(find.byKey(const Key('step2_address_field')), 'Jl. Merdeka');

      // Step 2 -> Step 3
      await tester.tap(find.widgetWithText(ElevatedButton, 'Lanjut'));
      await tester.pumpAndSettle();

      // Submit zero-payable booking directly
      await tester.tap(find.text('Buat Sewa'));
      await tester.pumpAndSettle();

      expect(bookingRepo.createdPayload, isNotNull);
      expect(bookingRepo.createdPayload!['paid_amount'], 0);
      expect(bookingRepo.createdPayload!['payment_method_id'], 42);
    });
  });

  group('Fix #8: Consolidated transfer source branch dropdown', () {
    testWidgets('TransfersScreen shows source branch picker in consolidated mode and submits fromBranchId', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final transferRepo = _ConsolidatedTransferRepo();
      final bookingRepo = _ZeroPayBookingRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transferRepositoryProvider.overrideWithValue(transferRepo),
            bookingRepositoryProvider.overrideWithValue(bookingRepo),
            authProvider.overrideWith(
              () => _StaticAuthNotifier(
                const AuthState(isAuthenticated: true, user: {'id': 1, 'name': 'Owner'}),
              ),
            ),
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: null,
                  businesses: [
                    {
                      'id': 1,
                      'name': 'Toko',
                      'role': 'owner',
                      'branches': [
                        {'id': 1, 'name': 'Cabang Pusat', 'code': 'PST'},
                        {'id': 2, 'name': 'Cabang Selatan', 'code': 'SLT'},
                      ],
                    },
                  ],
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: TransfersScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Open create transfer modal
      await tester.tap(find.byKey(const Key('transfer_kirim_unit_button')));
      await tester.pumpAndSettle();

      // Source branch dropdown must be visible
      expect(find.byKey(const Key('transfer_source_branch_dropdown')), findsOneWidget);

      // Pick Cabang Pusat (id: 1)
      await tester.tap(find.byKey(const Key('transfer_source_branch_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cabang Pusat (PST)').last);
      await tester.pumpAndSettle();

      // Pick loaded unit via searchable picker
      await tester.tap(find.byKey(const Key('transfer_asset_picker_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('transfer_unit_option_11')));
      await tester.pumpAndSettle();

      // Pick destination Cabang Selatan (id: 2)
      await tester.tap(find.byKey(const Key('transfer_destination_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Cabang Selatan').last);
      await tester.pumpAndSettle();

      // Submit (single recipient auto-selected)
      await tester.tap(find.byKey(const Key('transfer_submit_button')));
      await tester.pumpAndSettle();

      expect(transferRepo.createdTransfer, isNotNull);
      expect(transferRepo.createdTransfer!['from_branch_id'], 1);
      expect(transferRepo.createdTransfer!['to_affiliate_id'], 2);
      expect(transferRepo.createdTransfer!['asset_id'], 11);
    });
  });

  group('Fix #9, #10, #11, #12: Rate inline error, 360dp expense overflow/PIN, cancel refund', () {
    testWidgets('AddProductSheet displays inline error banner inside sheet on save failure', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final assetRepo = _FailingAssetRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(assetRepo),
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: 1,
                  businesses: [
                    {'id': 1, 'name': 'Toko', 'role': 'owner'},
                  ],
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AddProductSheet(
                initialProduct: const {
                  'id': 10,
                  'category_id': 1,
                  'brand': 'Apple',
                  'name': 'iPhone 15',
                  'pricing_tiers': [
                    {'duration_unit': 'day', 'duration_value': 1, 'price': 100000},
                  ],
                },
                onSuccess: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Simpan Perubahan Katalog'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('add_product_inline_error_banner')), findsOneWidget);
      expect(find.text('Tarif tidak boleh duplikat.'), findsOneWidget);
    });

    testWidgets('AddBranchExpenseModal has zero overflow on 360dp width and sends exact 6-digit leading-zero PIN', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final cashierRepo = _CashPaymentCashierRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cashierRepositoryProvider.overrideWithValue(cashierRepo),
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: 3,
                  businesses: [
                    {
                      'id': 1,
                      'name': 'Toko',
                      'role': 'cashier',
                      'expense_pin_threshold': 100000,
                    },
                  ],
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AddBranchExpenseModal(branchId: 3)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter title and nominal > threshold to trigger Manager PIN field
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Beli Kertas Thermal',
      );
      await tester.enterText(
        find.byType(TextFormField).at(1),
        '150000',
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('expense_manager_pin_field')),
        '012345',
      );

      final submitBtn = find.text('Simpan Pengeluaran');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(cashierRepo.lastExpenseCall, isNotNull);
      expect(cashierRepo.lastExpenseCall!['manager_pin'], '012345');
      expect(cashierRepo.lastExpenseCall!['branch_id'], 3);
    });

    testWidgets('Cancel booking dialog renders cash refund toggle/input and sends refund payload', (tester) async {
      final bookingRepo = _ZeroPayBookingRepo();
      final paidBooking = {
        'id': 333,
        'booking_code': 'RC-333',
        'status': 'booked',
        'affiliate_id': 2,
        'paid_amount': 75000,
        'total_bill': 150000,
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(bookingRepo),
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: 2,
                  businesses: [
                    {'id': 1, 'name': 'Toko', 'role': 'owner'},
                  ],
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => RentalQueueActions.showOverflowActionsSheet(
                    context,
                    ref,
                    paidBooking,
                  ),
                  child: const Text('Menu'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Batalkan Booking'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cancel_booking_refund_toggle')), findsOneWidget);
      expect(find.byKey(const Key('cancel_booking_refund_amount_field')), findsOneWidget);
      expect(find.text('75000'), findsOneWidget);

      await tester.tap(find.text('Konfirmasi Batal'));
      await tester.pumpAndSettle();

      expect(bookingRepo.cancelledBookingId, 333);
      expect(bookingRepo.cancelledRefundAmount, 75000);
      expect(bookingRepo.cancelledRefundMethod, 'cash');
    });
  });
}
