import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/bookings_screen.dart';
import 'package:sewakasir/features/bookings/presentation/direct_rental_screen.dart';
import 'package:sewakasir/features/bookings/presentation/exchange_wizard_screen.dart';
import 'package:sewakasir/features/bookings/presentation/rental_queue_actions.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/direct_rental_helpers.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/duration_adjustment_sheet.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/financial_hub_screen.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/add_branch_expense_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/presentation/widgets/home_active_queue_section.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/bulk_inventory_import_screen.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/presentation/widgets/add_asset_sheet.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/organization/presentation/widgets/organization_members_section.dart';
import 'package:sewakasir/features/organization/presentation/widgets/organization_rental_rules_tab.dart';
import 'package:sewakasir/features/organization/providers/organization_provider.dart';

class _StaticBusinessNotifier extends BusinessNotifier {
  final BusinessState _state;
  _StaticBusinessNotifier(this._state);

  @override
  BusinessState build() => _state;
}

class _StaticAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _StaticAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

class _FakeAuthRepo extends AuthRepository {
  @override
  Future<void> logout() async {}
}

class _RecordingAssetRepo extends AssetRepository {
  bool failCreateWithValidation = false;
  Object? deleteProductError;
  int deleteProductCalls = 0;
  Map<String, dynamic>? lastCreateAssetPayload;
  int? lastDeletedProductId;
  int? lastDeletedProductBranchId;
  Map<String, dynamic>? lastBulkImportCall;

  @override
  Future<Map<String, dynamic>> createAsset(Map<String, dynamic> payload) async {
    lastCreateAssetPayload = Map<String, dynamic>.from(payload);
    if (failCreateWithValidation) {
      throw DioException(
        requestOptions: RequestOptions(path: '/assets'),
        response: Response(
          requestOptions: RequestOptions(path: '/assets'),
          statusCode: 422,
          data: {'message': 'Kode unit sudah terdaftar di cabang ini.'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return {'id': 999, ...payload};
  }

  @override
  Future<Map<String, dynamic>> deleteProduct(int id, {int? branchId}) async {
    deleteProductCalls++;
    lastDeletedProductId = id;
    lastDeletedProductBranchId = branchId;
    final err = deleteProductError;
    if (err != null) throw err;
    return {'message': 'Model berhasil dihapus.'};
  }

  @override
  Future<Map<String, dynamic>> bulkImportInventory({
    required List<Map<String, dynamic>> items,
    int? branchId,
    String? idempotencyKey,
  }) async {
    lastBulkImportCall = {
      'items': items,
      'branch_id': branchId,
    };
    return {'created_count': items.length};
  }
}

class _RecordingCashierRepo extends CashierRepository {
  final List<int?> shiftCalls = [];
  final List<int?> historyCalls = [];
  Map<String, dynamic>? lastExpenseCall;

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    shiftCalls.add(branchId);
    return {
      'has_active_shift': true,
      'shift_enforcement_enabled': true,
      'shift': {
        'id': 10 + (branchId ?? 0),
        'status': 'open',
        'starting_cash': 500000,
        'expected_cash': 650000,
        'cash_in': 150000,
        'cash_out': 0,
        'opened_at': DateTime.now().toIso8601String(),
      },
    };
  }

  @override
  Future<List<Map<String, dynamic>>> fetchShiftHistory({
    String? startDate,
    String? endDate,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
  }) async {
    historyCalls.add(branchId);
    return [
      {
        'id': 500 + (branchId ?? 0),
        'status': 'closed',
        'branch_id': branchId,
        'starting_cash': 200000,
        'actual_ending_cash': 350000,
        'expected_cash': 350000,
        'opened_at': DateTime.now()
            .subtract(const Duration(hours: 8))
            .toIso8601String(),
        'closed_at': DateTime.now()
            .subtract(const Duration(hours: 1))
            .toIso8601String(),
      },
    ];
  }

  @override
  Future<Map<String, dynamic>> createExpense({
    required String title,
    required String category,
    required double amount,
    required String paymentSource,
    String? notes,
    String? receiptImageBase64,
    String? managerPin,
    String? idempotencyKey,
    int? branchId,
  }) async {
    lastExpenseCall = {
      'title': title,
      'amount': amount,
      'manager_pin': managerPin,
      'branch_id': branchId,
    };
    return {'id': 1};
  }

  @override
  Future<List<Map<String, dynamic>>> fetchPaymentMethods({int? branchId}) async {
    return [
      {'id': 1, 'name': 'Tunai', 'code': 'CASH'},
    ];
  }

  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    String? date,
    String? startDate,
    String? endDate,
    int? branchId,
    bool allBranches = false,
  }) async {
    return {
      'summary': {
        'total_revenue': 150000,
        'total_transactions': 1,
        'total_expenses': 0,
        'net_cash': 150000,
      },
      'payment_methods': const [],
      'transactions': const [],
      'expenses': const [],
    };
  }
}

class _Paginated203BookingRepo extends BookingRepository {
  @override
  bool get supportsPaginatedReadyAssets => true;

  final List<Map<String, dynamic>> paginatedCalls = [];
  int? lastCancelledBookingId;
  double? lastCancelledRefundAmount;
  String? lastCancelledManagerPin;
  int adjustDurationCalls = 0;
  Map<String, dynamic>? lastExchangePayload;
  Map<String, dynamic> mockReplacements = const {};

  late final List<Map<String, dynamic>> _allUnits = List.generate(203, (i) {
    final idx = i + 1;
    final code = idx == 203
        ? 'ast-609434'
        : 'AST-${idx.toString().padLeft(4, '0')}';
    return {
      'id': 1000 + idx,
      'affiliate_id': 20,
      'asset_code': code,
      'serial_number': 'SN-$idx',
      'status': 'ready',
      'model_id': 50,
      'model': {
        'id': 50,
        'name': idx == 203 ? 'iPhone 15 Pro Siliragung' : 'iPhone 13 Unit $idx',
        'brand': 'Apple',
        'category_id': 1,
        'category': {'id': 1, 'name': 'Smartphones'},
        'pricing_tiers': [
          {
            'id': 1,
            'duration_unit': 'day',
            'duration_value': 1,
            'duration_hours': 24,
            'price': 150000,
            'is_active': true,
          },
        ],
      },
    };
  });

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
    paginatedCalls.add({
      'branchId': branchId,
      'search': search,
      'page': page,
      'perPage': perPage,
      'turnaroundBufferMinutes': turnaroundBufferMinutes,
      'startAt': startAt,
      'endAt': endAt,
    });
    final q = (search ?? '').trim().toLowerCase();
    final filtered = q.isEmpty
        ? _allUnits
        : _allUnits.where((u) {
            final code = (u['asset_code'] ?? '').toString().toLowerCase();
            final name = ((u['model'] as Map)['name'] ?? '')
                .toString()
                .toLowerCase();
            return code.contains(q) || name.contains(q);
          }).toList();
    final startIdx = (page - 1) * perPage;
    final pageItems = startIdx >= filtered.length
        ? <Map<String, dynamic>>[]
        : filtered.sublist(
            startIdx,
            (startIdx + perPage).clamp(0, filtered.length),
          );
    final lastPage = (filtered.length / perPage).ceil().clamp(1, 999);
    return PaginatedResult(
      items: pageItems,
      currentPage: page,
      lastPage: lastPage,
      total: filtered.length,
      perPage: perPage,
      hasMore: page < lastPage,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAssetsForWindow({
    required int branchId,
    required DateTime startAt,
    required DateTime endAt,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchModelAvailability({
    required DateTime startAt,
    required DateTime endAt,
    int? branchId,
    int? categoryId,
    String? search,
    int? turnaroundBufferMinutes,
    CancelToken? cancelToken,
  }) async => [];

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
    lastCancelledBookingId = (bookingId as num).toInt();
    lastCancelledRefundAmount = refundAmount;
    lastCancelledManagerPin = managerPin;
    return {'id': bookingId, 'status': 'cancelled'};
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
    adjustDurationCalls++;
    return {'id': bookingId};
  }

  @override
  Future<Map<String, dynamic>> fetchAvailableReplacements(
    dynamic bookingId, {
    dynamic assetId,
    int? branchId,
  }) async => mockReplacements;

  @override
  Future<Map<String, dynamic>> exchangeRentalUnit(
    dynamic bookingId,
    Map<String, dynamic> payload, {
    String? idempotencyKey,
    int? branchId,
  }) async {
    lastExchangePayload = Map<String, dynamic>.from(payload);
    return {
      'data': {'id': bookingId},
      'receipt_data': {'price_differential': 0},
    };
  }
}

class _StubOrganizationNotifier extends OrganizationNotifier {
  final OrganizationState _initial;
  Map<String, dynamic>? savedRulesPayload;
  int? lastPinMemberId;
  String? lastPinValue;
  int? lastPinBranchId;

  _StubOrganizationNotifier(this._initial);

  @override
  OrganizationState build() => _initial;

  @override
  Future<bool> updateRentalRules(Map<String, dynamic> payload) async {
    savedRulesPayload = Map<String, dynamic>.from(payload);
    return true;
  }

  @override
  Future<bool> setManagerPin({
    required int memberId,
    required String pin,
    int? branchId,
  }) async {
    lastPinMemberId = memberId;
    lastPinValue = pin;
    lastPinBranchId = branchId;
    return true;
  }
}

DioException _deleteProductError(int statusCode, String message, String code) {
  final options = RequestOptions(path: '/products/77');
  return DioException(
    requestOptions: options,
    response: Response(
      requestOptions: options,
      statusCode: statusCode,
      data: {'message': message, 'code': code},
    ),
    type: DioExceptionType.badResponse,
  );
}

const Map<String, dynamic> _model77 = {
  'id': 77,
  'name': 'Sony A7 IV',
  'brand': 'Sony',
  'category': {'id': 2, 'name': 'Kamera'},
  'pricing_tiers': [
    {
      'id': 1,
      'duration_unit': 'day',
      'duration_value': 1,
      'duration_hours': 24,
      'price': 250000,
    },
  ],
};

BusinessState _consolidatedOwnerBiz() => const BusinessState(
  activeBusinessId: 1,
  activeBusinessName: 'SewaKasir HQ',
  activeBranchId: null,
  activeBranchName: 'Semua Cabang',
  businesses: [
    {
      'id': 1,
      'name': 'SewaKasir HQ',
      'role': 'owner',
      'expense_pin_threshold': 100000,
      'branches': [
        {
          'id': 10,
          'name': 'Cabang Pusat',
          'is_active': true,
          'is_central': true,
          'turnaround_buffer_minutes': 60,
        },
        {
          'id': 20,
          'name': 'Cabang Siliragung',
          'is_active': true,
          'is_central': false,
          'turnaround_buffer_minutes': 60,
        },
      ],
    },
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
  });

  group('Fix #1: Reset all UI filter & search providers on logout', () {
    test('AuthNotifier.logout resets date, booking, inventory, and POS filter providers', () async {
      final fakeAuthRepo = _FakeAuthRepo();
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuthRepo),
        ],
      );
      addTearDown(container.dispose);

      // Mutate every filter/search/date provider
      container.read(shiftHistoryDateRangeProvider.notifier).setDateRange(
            label: 'Kustom',
            startDate: '2025-01-01',
            endDate: '2025-01-05',
          );
      container.read(posDateRangeProvider.notifier).setDateRange(
            label: 'Kustom',
            startDate: '2025-01-01',
            endDate: '2025-01-05',
          );
      container.read(posFilterBranchIdProvider.notifier).setBranchId(20);
      container.read(bookingFilterStatusProvider.notifier).setFilter('overdue');
      container.read(bookingSearchQueryProvider.notifier).setQuery('budi');
      container.read(selectedAssetStatusFilterProvider.notifier).setFilter('rented');
      container.read(selectedAssetCategoryFilterProvider.notifier).setFilter(3);
      container.read(assetSearchQueryProvider.notifier).setSearch('ast-609');
      container.read(catalogSearchQueryProvider.notifier).setSearch('iphone');

      await container.read(authProvider.notifier).logout();

      expect(container.read(bookingFilterStatusProvider), 'rented');
      expect(container.read(bookingSearchQueryProvider), '');
      expect(container.read(selectedAssetStatusFilterProvider), isNull);
      expect(container.read(selectedAssetCategoryFilterProvider), isNull);
      expect(container.read(assetSearchQueryProvider), '');
      expect(container.read(catalogSearchQueryProvider), '');
      expect(container.read(posFilterBranchIdProvider), isNull);
      // Date range providers reset away from 2025 custom range back to default
      expect(container.read(shiftHistoryDateRangeProvider).label, isNot('Kustom'));
      expect(container.read(posDateRangeProvider).label, 'Hari Ini');
    });
  });

  group('Fix #2: Consolidated branch dropdowns, inline errors, Cashier scope & Owner PIN bypass', () {
    testWidgets('AddAssetSheet shows Cabang Tujuan dropdown and renders API validation error visibly inside sheet', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final assetRepo = _RecordingAssetRepo()..failCreateWithValidation = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            allCatalogModelsProvider.overrideWith((_) async => [
              {'id': 50, 'name': 'iPhone 15 Pro', 'has_serial_number': false},
            ]),
            productsProvider.overrideWith((_) async => [
              {'id': 50, 'name': 'iPhone 15 Pro', 'has_serial_number': false},
            ]),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: AddAssetSheet(initialModelId: 50, onSuccess: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('add_asset_branch_dropdown')), findsOneWidget);
      expect(find.text('Cabang Tujuan *'), findsOneWidget);

      // Select Cabang Siliragung (20)
      await tester.tap(find.byKey(const Key('add_asset_branch_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cabang Siliragung').last);
      await tester.pumpAndSettle();

      final saveBtn = find.text('Simpan & Daftarkan Unit');
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(assetRepo.lastCreateAssetPayload?['branch_id'], 20);
      expect(find.byKey(const Key('add_asset_error_banner')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('add_asset_error_banner')),
          matching: find.textContaining('Kode unit sudah terdaftar'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('BulkInventoryImportScreen displays Cabang Tujuan Impor dropdown in consolidated mode', (tester) async {
      final assetRepo = _RecordingAssetRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            assetRepositoryProvider.overrideWithValue(assetRepo),
          ],
          child: const MaterialApp(home: BulkInventoryImportScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('bulk_import_branch_dropdown')), findsOneWidget);
      expect(find.text('Cabang Tujuan Impor *'), findsOneWidget);
    });

    testWidgets('FinancialHubScreen Kasir tab in consolidated mode shows branch picker and scopes shift + history once selected', (tester) async {
      final cashierRepo = _RecordingCashierRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            cashierRepositoryProvider.overrideWithValue(cashierRepo),
          ],
          child: const MaterialApp(home: FinancialHubScreen(initialTabIndex: 1)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('cashier_consolidated_branch_bar')), findsOneWidget);
      expect(find.byKey(const Key('cashier_shift_branch_dropdown')), findsOneWidget);

      // Selecting a branch from the header scope pill scopes both Kasir and Riwayat Shift
      await tester.tap(find.text('Semua Cabang').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cabang Pusat').last);
      await tester.pumpAndSettle();

      expect(cashierRepo.shiftCalls, contains(10));

      // Switch to Riwayat Shift tab -> verifies fetchShiftHistory uses selected branchId 10
      await tester.tap(find.text('Riwayat Shift'));
      await tester.pumpAndSettle();
      expect(cashierRepo.historyCalls, contains(10));
    });

    testWidgets('AddBranchExpenseModal bypasses Manager PIN when current user is Owner', (tester) async {
      final cashierRepo = _RecordingCashierRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            cashierRepositoryProvider.overrideWithValue(cashierRepo),
          ],
          child: const MaterialApp(
            home: Scaffold(body: AddBranchExpenseModal(branchId: 10)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Beli Charger');
      await tester.enterText(find.byType(TextFormField).at(1), '250000');
      await tester.pumpAndSettle();

      // Owner bypass: PIN field must NOT appear
      expect(find.byKey(const Key('expense_manager_pin_field')), findsNothing);

      final submitBtn = find.text('Simpan Pengeluaran');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(cashierRepo.lastExpenseCall, isNotNull);
      expect(cashierRepo.lastExpenseCall!['manager_pin'], isNull);
      expect(cashierRepo.lastExpenseCall!['branch_id'], 10);
    });
  });

  group('Fix #3: Delete Model button with safe confirmation', () {
    const staffBiz = BusinessState(
      activeBusinessId: 1,
      activeBusinessName: 'SewaKasir HQ',
      activeBranchId: 10,
      activeBranchName: 'Cabang Pusat',
      businesses: [
        {
          'id': 1,
          'name': 'SewaKasir HQ',
          'role': 'staff',
          'branches': [
            {'id': 10, 'name': 'Cabang Pusat', 'is_active': true},
          ],
        },
      ],
    );
    const adminBiz = BusinessState(
      activeBusinessId: 1,
      activeBusinessName: 'SewaKasir HQ',
      activeBranchId: 10,
      activeBranchName: 'Cabang Pusat',
      businesses: [
        {
          'id': 1,
          'name': 'SewaKasir HQ',
          'role': 'admin',
          'branches': [
            {'id': 10, 'name': 'Cabang Pusat', 'is_active': true},
          ],
        },
      ],
    );

    testWidgets('Owner deletes a model, refreshes providers, and sees the success snackbar', (tester) async {
      final assetRepo = _RecordingAssetRepo();
      var productsFetches = 0;
      var inventoryFetches = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            productsProvider.overrideWith((_) async {
              productsFetches++;
              return [_model77];
            }),
            inventoryListProvider.overrideWith((_) async {
              inventoryFetches++;
              return [];
            }),
            categoriesProvider.overrideWith((_) async => [
              {'id': 2, 'name': 'Kamera'},
            ]),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final productsBefore = productsFetches;
      final inventoryBefore = inventoryFetches;

      await tester.tap(find.byKey(const Key('model_menu_btn_77')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus Model'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('menu Sampah'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('confirm_delete_model_button')));
      await tester.pumpAndSettle();

      expect(assetRepo.deleteProductCalls, 1);
      expect(assetRepo.lastDeletedProductId, 77);
      expect(assetRepo.lastDeletedProductBranchId, isNull);
      expect(productsFetches, greaterThan(productsBefore));
      expect(inventoryFetches, greaterThan(inventoryBefore));
      expect(find.text('Model berhasil dihapus.'), findsOneWidget);
    });

    testWidgets('Staff sees no Hapus Model, Edit Tarif, or + Model Baru', (tester) async {
      final assetRepo = _RecordingAssetRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(staffBiz)),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            productsProvider.overrideWith((_) async => [_model77]),
            inventoryListProvider.overrideWith((_) async => []),
            categoriesProvider.overrideWith((_) async => [
              {'id': 2, 'name': 'Kamera'},
            ]),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ElevatedButton, '+ Tambah Unit'), findsOneWidget);
      expect(find.byKey(const Key('inventory_add_model_button')), findsNothing);
      expect(find.text('+ Model Baru'), findsNothing);
      expect(find.byKey(const Key('model_menu_btn_77')), findsNothing);
      expect(find.text('Edit Tarif'), findsNothing);
      expect(find.text('Hapus Model'), findsNothing);
    });

    testWidgets('Admin sees Edit Tarif but not Hapus Model', (tester) async {
      final assetRepo = _RecordingAssetRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(adminBiz)),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            productsProvider.overrideWith((_) async => [_model77]),
            inventoryListProvider.overrideWith((_) async => []),
            categoriesProvider.overrideWith((_) async => [
              {'id': 2, 'name': 'Kamera'},
            ]),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('inventory_add_model_button')), findsOneWidget);
      await tester.tap(find.byKey(const Key('model_menu_btn_77')));
      await tester.pumpAndSettle();

      expect(find.text('Edit Tarif'), findsOneWidget);
      expect(find.text('Hapus Model'), findsNothing);
    });

    testWidgets('MODEL_HAS_UNITS failure shows the mapped snackbar without refreshing', (tester) async {
      final assetRepo = _RecordingAssetRepo()
        ..deleteProductError = _deleteProductError(
          422,
          'Model tidak dapat dihapus karena masih memiliki unit terdaftar.',
          'MODEL_HAS_UNITS',
        );
      var productsFetches = 0;
      var inventoryFetches = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            productsProvider.overrideWith((_) async {
              productsFetches++;
              return [_model77];
            }),
            inventoryListProvider.overrideWith((_) async {
              inventoryFetches++;
              return [];
            }),
            categoriesProvider.overrideWith((_) async => [
              {'id': 2, 'name': 'Kamera'},
            ]),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final productsBefore = productsFetches;
      final inventoryBefore = inventoryFetches;

      await tester.tap(find.byKey(const Key('model_menu_btn_77')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus Model'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_model_button')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'Model tidak dapat dihapus karena masih memiliki unit terdaftar.',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Unit mungkin berada di cabang lain'),
        findsOneWidget,
      );
      expect(productsFetches, productsBefore);
      expect(inventoryFetches, inventoryBefore);
    });

    testWidgets('OWNER_REQUIRED failure shows the mapped snackbar without refreshing', (tester) async {
      final assetRepo = _RecordingAssetRepo()
        ..deleteProductError = _deleteProductError(
          403,
          'Hanya Owner yang dapat menghapus model.',
          'OWNER_REQUIRED',
        );
      var productsFetches = 0;
      var inventoryFetches = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            productsProvider.overrideWith((_) async {
              productsFetches++;
              return [_model77];
            }),
            inventoryListProvider.overrideWith((_) async {
              inventoryFetches++;
              return [];
            }),
            categoriesProvider.overrideWith((_) async => [
              {'id': 2, 'name': 'Kamera'},
            ]),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final productsBefore = productsFetches;
      final inventoryBefore = inventoryFetches;

      await tester.tap(find.byKey(const Key('model_menu_btn_77')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hapus Model'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_delete_model_button')));
      await tester.pumpAndSettle();

      expect(find.text('Hanya Owner yang dapat menghapus model.'), findsOneWidget);
      expect(productsFetches, productsBefore);
      expect(inventoryFetches, inventoryBefore);
    });

    testWidgets('Orphan model group without an id hides Hapus Model', (tester) async {
      final assetRepo = _RecordingAssetRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            assetRepositoryProvider.overrideWithValue(assetRepo),
            productsProvider.overrideWith((_) async => []),
            inventoryListProvider.overrideWith((_) async => [
              {
                'id': 500,
                'asset_code': 'AST-ORPHAN',
                'status': 'ready',
                'model_id': null,
              },
            ]),
            categoriesProvider.overrideWith((_) async => []),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('model_menu_btn_orphan_ast-orphan')));
      await tester.pumpAndSettle();

      expect(find.text('Edit Tarif'), findsOneWidget);
      expect(find.text('Hapus Model'), findsNothing);
      expect(
        find.byKey(const Key('delete_model_btn_orphan_ast-orphan')),
        findsNothing,
      );
    });

    test('extractErrorMessage maps HTTP 405 to a friendly feature-unavailable message', () {
      final error = _deleteProductError(
        405,
        'The DELETE method is not supported for route api/v1/products/77. '
            'Supported methods: GET, HEAD, PUT, PATCH.',
        'METHOD_NOT_ALLOWED',
      );

      expect(
        ApiClient.extractErrorMessage(error),
        'Fitur ini belum tersedia di server. Silakan perbarui server.',
      );
    });
  });

  group('Fix #4 & #5: 203-unit paginated server search & truncation banner in DirectRentalScreen', () {
    testWidgets('DirectRentalScreen loads perPage 30, shows 203-unit truncation banner, and finds ast-609434 via server search', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final repo = _Paginated203BookingRepo();
      final cashierRepo = _RecordingCashierRepo();
      const siliragungBiz = BusinessState(
        activeBusinessId: 1,
        activeBusinessName: 'SewaKasir HQ',
        activeBranchId: 20,
        activeBranchName: 'Cabang Siliragung',
        businesses: [
          {
            'id': 1,
            'name': 'SewaKasir HQ',
            'role': 'owner',
            'branches': [
              {
                'id': 20,
                'name': 'Cabang Siliragung',
                'is_active': true,
                'allow_floating_unit_booking': true,
                'turnaround_buffer_minutes': 60,
              },
            ],
          },
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(siliragungBiz)),
            authProvider.overrideWith(() => _StaticAuthNotifier(const AuthState(isAuthenticated: true, user: {'id': 1, 'name': 'Owner'}))),
            bookingRepositoryProvider.overrideWithValue(repo),
            cashierRepositoryProvider.overrideWithValue(cashierRepo),
            categoriesProvider.overrideWith((_) async => []),
            readyAssetsProvider.overrideWith((_) async => []),
          ],
          child: const MaterialApp(home: DirectRentalScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Verified perPage: 30 and turnaroundBufferMinutes: 60
      expect(repo.paginatedCalls, isNotEmpty);
      expect(repo.paginatedCalls.first['perPage'], 30);
      expect(repo.paginatedCalls.first['turnaroundBufferMinutes'], 60);

      // Truncation banner visible with exact count copy
      expect(find.byKey(const Key('booking_units_truncation_banner')), findsOneWidget);
      expect(
        find.text('Menampilkan 5 dari 203 unit. Ketik nama atau kode unit di pencarian untuk menemukan unit lainnya.'),
        findsOneWidget,
      );

      // Server search finds unit #203 (ast-609434)
      await tester.enterText(
        find.byKey(const Key('booking_unit_search_field')),
        'ast-609434',
      );
      await tester.pumpAndSettle();

      expect(repo.paginatedCalls.last['search'], 'ast-609434');
      expect(find.text('iPhone 15 Pro Siliragung'), findsOneWidget);
      expect(find.text('ast-609434 • SN: ...-203'), findsOneWidget);
    });
  });

  group('Fix #6: Configurable Turnaround Buffer & Conflict Detection', () {
    test('checkTurnaroundBufferConflict blocks back-to-back bookings within buffer and ignores cancelled', () {
      final existingEnd = DateTime(2026, 5, 10, 14, 0);
      final availabilityInfo = {
        'bookings': [
          {
            'status': 'booked',
            'start_at': DateTime(2026, 5, 10, 10, 0).toIso8601String(),
            'end_at': existingEnd.toIso8601String(),
          },
        ],
      };

      // 30 min gap with 60 min buffer -> blocked
      final conflict = checkTurnaroundBufferConflict(
        requestedStart: DateTime(2026, 5, 10, 14, 30),
        requestedEnd: DateTime(2026, 5, 11, 14, 30),
        bufferMinutes: 60,
        availabilityInfo: availabilityInfo,
      );
      expect(conflict, isNotNull);
      expect(conflict, contains('60 menit'));

      // 30 min gap with 30 min buffer -> allowed
      final okWith30 = checkTurnaroundBufferConflict(
        requestedStart: DateTime(2026, 5, 10, 14, 30),
        requestedEnd: DateTime(2026, 5, 11, 14, 30),
        bufferMinutes: 30,
        availabilityInfo: availabilityInfo,
      );
      expect(okWith30, isNull);

      // Cancelled booking is ignored
      final cancelledInfo = {
        'bookings': [
          {
            'status': 'cancelled',
            'start_at': DateTime(2026, 5, 10, 10, 0).toIso8601String(),
            'end_at': existingEnd.toIso8601String(),
          },
        ],
      };
      expect(
        checkTurnaroundBufferConflict(
          requestedStart: DateTime(2026, 5, 10, 14, 15),
          requestedEnd: DateTime(2026, 5, 11, 14, 15),
          bufferMinutes: 60,
          availabilityInfo: cancelledInfo,
        ),
        isNull,
      );
    });

    testWidgets('OrganizationRentalRulesTab renders Jeda Antar-Booking chips and saves selected minutes', (tester) async {
      final orgNotifier = _StubOrganizationNotifier(
        const OrganizationState(isLoading: false),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            organizationProvider.overrideWith(() => orgNotifier),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OrganizationRentalRulesTab(
                businessId: 1,
                initialRules: {'turnaround_buffer_minutes': 60},
                isOwnerOrAdmin: true,
                isOwner: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chip90 = find.byKey(const Key('turnaround_buffer_chip_90'));
      await tester.ensureVisible(chip90);
      expect(find.text('Jeda Antar-Booking (Menit)'), findsOneWidget);
      await tester.tap(chip90);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Simpan Kebijakan Rental'));
      await tester.pumpAndSettle();

      expect(orgNotifier.savedRulesPayload?['turnaround_buffer_minutes'], 90);
    });
  });

  group('Fix #7: Cancel booking cash refund Manager PIN with Owner bypass', () {
    final paidBooking = {
      'id': 444,
      'booking_code': 'RC-444',
      'status': 'booked',
      'affiliate_id': 10,
      'paid_amount': 100000,
      'total_bill': 200000,
    };

    testWidgets('Non-owner requires valid 6-digit Manager PIN and sends manager_pin on cash refund cancel', (tester) async {
      final repo = _Paginated203BookingRepo();
      const staffBiz = BusinessState(
        activeBusinessId: 1,
        activeBranchId: 10,
        businesses: [
          {'id': 1, 'name': 'Toko', 'role': 'cashier'},
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(repo),
            businessProvider.overrideWith(() => _StaticBusinessNotifier(staffBiz)),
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

      expect(find.byKey(const Key('cancel_booking_manager_pin_field')), findsOneWidget);

      // Submitting without PIN is blocked
      await tester.tap(find.text('Konfirmasi Batal'));
      await tester.pumpAndSettle();
      expect(repo.lastCancelledBookingId, isNull);
      expect(find.byKey(const Key('cancel_booking_manager_pin_error')), findsOneWidget);

      // Enter 6-digit PIN and submit
      await tester.enterText(
        find.byKey(const Key('cancel_booking_manager_pin_field')),
        '654321',
      );
      await tester.tap(find.text('Konfirmasi Batal'));
      await tester.pumpAndSettle();

      expect(repo.lastCancelledBookingId, 444);
      expect(repo.lastCancelledRefundAmount, 100000);
      expect(repo.lastCancelledManagerPin, '654321');
    });

    testWidgets('Owner bypasses Manager PIN on cash refund cancel', (tester) async {
      final repo = _Paginated203BookingRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(repo),
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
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

      expect(find.byKey(const Key('cancel_booking_manager_pin_field')), findsNothing);

      await tester.tap(find.text('Konfirmasi Batal'));
      await tester.pumpAndSettle();

      expect(repo.lastCancelledBookingId, 444);
      expect(repo.lastCancelledManagerPin, isNull);
    });
  });

  group('Fix #8: DurationAdjustmentSheet model-only tiers, voucher padding & Catat ke Tagihan confirm dialog', () {
    testWidgets('Shows only model-configured tiers, proper voucher padding, and confirms Catat ke Tagihan', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final repo = _Paginated203BookingRepo();
      final now = DateTime.now();
      final booking = {
        'id': 808,
        'booking_code': 'RC-808',
        'status': 'rented',
        'duration_hours': 24,
        'start_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
        'end_at': now.add(const Duration(hours: 22)).toIso8601String(),
        'total_bill': 200000,
        'paid_amount': 200000,
        'customer': {'id': 1, 'name': 'Siti'},
        'items': [
          {
            'id': 11,
            'item_type': 'primary',
            'duration_value': 24,
            'unit_price': 200000,
            'asset': {
              'id': 201,
              'asset_code': 'CAM-01',
              'model': {
                'id': 3,
                'name': 'Sony ZV-E10',
                'pricing_tiers': [
                  {'id': 1, 'duration_unit': 'hour', 'duration_value': 6, 'duration_hours': 6, 'price': 90000, 'is_active': true},
                  {'id': 2, 'duration_unit': 'day', 'duration_value': 1, 'duration_hours': 24, 'price': 200000, 'is_active': true},
                ],
              },
            },
          },
        ],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(repo),
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => showDurationAdjustmentSheet(context, ref, booking),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Strictly model tiers only: 6 Jam and 1 Hari (24 Jam); NO hardcoded 1 Jam / 3 Jam / 12 Jam
      expect(find.textContaining('6 Jam •'), findsOneWidget);
      expect(find.textContaining('1 Hari (24 Jam)'), findsOneWidget);
      expect(find.textContaining('1 Jam •'), findsNothing);
      expect(find.textContaining('3 Jam •'), findsNothing);
      expect(find.textContaining('12 Jam •'), findsNothing);

      // Voucher TextField has exact horizontal: 14, vertical: 12 padding
      final voucherField = tester.widget<TextField>(
        find.byKey(const Key('extension_voucher_input')),
      );
      expect(
        voucherField.decoration?.contentPadding,
        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      );

      // Tapping Catat ke Tagihan shows confirmation dialog; cancel does not submit
      final payLaterBtn = find.byKey(const Key('duration_pay_later_button'));
      await tester.ensureVisible(payLaterBtn);
      await tester.tap(payLaterBtn);
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          'akan dicatat sebagai sisa tagihan (pembayaran belum tercatat masuk ke kas). Lanjutkan?',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('cancel_pay_later_extension_button')));
      await tester.pumpAndSettle();
      expect(repo.adjustDurationCalls, 0);

      // Tap again and confirm -> submits
      await tester.tap(payLaterBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirm_pay_later_extension_button')));
      await tester.pumpAndSettle();
      expect(repo.adjustDurationCalls, 1);
    });
  });

  group('Fix #9 & #10: Sisa Tagihan badge on queue cards & unit exchange with unpaid balance', () {
    testWidgets('HomeActiveQueueSection displays prominent Sisa Tagihan badge on active rental with unpaid balance', (tester) async {
      final now = DateTime.now();
      final unpaidRental = {
        'id': 901,
        'booking_code': 'RC-UNPAID-901',
        'status': 'rented',
        'payment_status': 'partial',
        'total_bill': 350000,
        'paid_amount': 200000,
        'remaining_balance': 150000,
        'branch': {'id': 20, 'name': 'Cabang Siliragung'},
        'start_at': now.subtract(const Duration(hours: 3)).toIso8601String(),
        'end_at': now.add(const Duration(hours: 21)).toIso8601String(),
        'customer': {'name': 'Doni', 'phone': '081111111'},
        'items': [],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            dashboardQueueBookingsProvider.overrideWith((_) async => [unpaidRental]),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: HomeActiveQueueSection(
                  sectionKey: GlobalKey(),
                  searchController: TextEditingController(),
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
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_queue_remaining_balance_901')), findsOneWidget);
      expect(find.text('Sisa Tagihan: Rp 150.000'), findsOneWidget);
    });

    testWidgets('BookingsScreen displays prominent Sisa Tagihan badge on active rental with unpaid balance', (tester) async {
      final now = DateTime.now();
      final unpaidRental = {
        'id': 902,
        'booking_code': 'RC-UNPAID-902',
        'status': 'rented',
        'payment_status': 'partial',
        'total_bill': 350000,
        'paid_amount': 200000,
        'remaining_balance': 150000,
        'start_at': now.subtract(const Duration(hours: 3)).toIso8601String(),
        'end_at': now.add(const Duration(hours: 21)).toIso8601String(),
        'customer': {'name': 'Doni', 'phone': '081111111'},
        'items': [],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
            bookingsListProvider.overrideWith((_) async => [unpaidRental]),
          ],
          child: const MaterialApp(home: BookingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('booking_remaining_balance_902')), findsOneWidget);
      expect(find.text('Sisa Tagihan: Rp 150.000'), findsOneWidget);
    });

    testWidgets('ExchangeWizardScreen allows swapping unpaid booking to equal unit at Rp 0 while carrying forward Sisa Tagihan Awal', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final repo = _Paginated203BookingRepo()
        ..mockReplacements = {
          'current_asset': {
            'asset_id': 10,
            'asset_code': 'AST-OLD',
            'model_name': 'iPhone 13',
            'unit_price': 150000,
            'requires_frp_check': false,
          },
          'candidates': [
            {
              'asset_id': 11,
              'asset_code': 'AST-NEW',
              'model_name': 'iPhone 13',
              'calculated_rate': 150000,
              'price_differential': 0,
              'tier_category': 'same_tier',
            },
          ],
        };

      final unpaidBooking = {
        'id': 903,
        'booking_code': 'RC-EX-UNPAID',
        'status': 'rented',
        'payment_status': 'partial',
        'total_bill': 300000,
        'paid_amount': 150000,
        'remaining_balance': 150000,
        'customer': {'name': 'Rina'},
        'items': [
          {
            'id': 1,
            'item_type': 'primary',
            'status': 'active',
            'asset_id': 10,
            'unit_price': 150000,
            'asset': {
              'id': 10,
              'asset_code': 'AST-OLD',
              'model': {'id': 1, 'name': 'iPhone 13'},
            },
          },
        ],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(repo),
            businessProvider.overrideWith(() => _StaticBusinessNotifier(_consolidatedOwnerBiz())),
          ],
          child: MaterialApp(home: ExchangeWizardScreen(booking: unpaidBooking)),
        ),
      );
      await tester.pumpAndSettle();

      // Enter complaint & toggle required iCloud / FRP sign-out check, then Step 1 -> Step 2
      await tester.enterText(find.byType(TextField).first, 'Baterai cepat habis');
      final frpSwitch = find.text('Akun sudah dikeluarkan (Sign Out)');
      await tester.ensureVisible(frpSwitch);
      await tester.tap(frpSwitch);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();

      // Pick equal-rate replacement AST-NEW
      await tester.tap(find.textContaining('AST-NEW'));
      await tester.pumpAndSettle();

      // Step 2 -> Step 3
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();

      // Equal swap costs Rp 0 while unpaid initial balance is transparently carried forward
      expect(find.text('Rp 0 (Setara)'), findsOneWidget);
      expect(find.byKey(const Key('exchange_carried_balance_row')), findsOneWidget);
      expect(find.text('Sisa Tagihan Awal (Dibawa)'), findsOneWidget);
      expect(find.text('Rp 150.000'), findsWidgets);
    });
  });

  group('Fix #11: setManagerPin uses staff assigned branch instead of Owner active branch', () {
    testWidgets('Owner viewing Cabang Pusat (10) sets Manager PIN for Siliragung staff (20) using branchId 20', (tester) async {
      const ownerViewingPusat = BusinessState(
        activeBusinessId: 1,
        activeBusinessName: 'SewaKasir HQ',
        activeBranchId: 10,
        activeBranchName: 'Cabang Pusat',
        businesses: [
          {
            'id': 1,
            'name': 'SewaKasir HQ',
            'role': 'owner',
            'branches': [
              {'id': 10, 'name': 'Cabang Pusat', 'is_active': true},
              {'id': 20, 'name': 'Cabang Siliragung', 'is_active': true},
            ],
          },
        ],
      );

      final siliragungStaff = <String, dynamic>{
        'id': 55,
        'role': 'manager',
        'user': {'id': 500, 'name': 'Budi Siliragung', 'email': 'budi@toko.id'},
        'branch_members': [
          {
            'affiliate_id': 20,
            'role': 'manager',
            'branch': {'id': 20, 'name': 'Cabang Siliragung'},
          },
        ],
      };
      final orgState = OrganizationState(
        businessId: 1,
        businessName: 'SewaKasir HQ',
        userRole: 'owner',
        isLoading: false,
        members: [siliragungStaff],
        branches: const [
          {'id': 10, 'name': 'Cabang Pusat'},
          {'id': 20, 'name': 'Cabang Siliragung'},
        ],
      );
      final orgNotifier = _StubOrganizationNotifier(orgState);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(() => _StaticBusinessNotifier(ownerViewingPusat)),
            organizationProvider.overrideWith(() => orgNotifier),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: OrganizationMembersTab(orgState: orgState),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open member action menu and select Atur PIN Manager
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('PIN Manager'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('member_manager_pin_field')),
        '012345',
      );
      await tester.tap(find.text('Simpan PIN'));
      await tester.pumpAndSettle();

      expect(orgNotifier.lastPinMemberId, 55);
      expect(orgNotifier.lastPinValue, '012345');
      expect(
        orgNotifier.lastPinBranchId,
        20,
        reason: 'Must pass staff assigned branch (20), NOT Owner active branch (10)',
      );
    });
  });
}
