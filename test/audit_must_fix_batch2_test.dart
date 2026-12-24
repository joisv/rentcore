import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/pos_transaction_detail_sheet.dart';
import 'package:sewakasir/features/cashier/presentation/revenue_report_screen.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/cashier_shift_view.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/shift_history_view.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/transfers/data/transfer_repository.dart';
import 'package:sewakasir/features/transfers/presentation/transfers_screen.dart';
import 'package:sewakasir/features/transfers/providers/transfer_provider.dart';

Dio _createRecordingDio(List<RequestOptions> recordedRequests) {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.sewakasir.local/api/v1'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        recordedRequests.add(options);
        dynamic payload;
        if (options.path.endsWith('/available-units') ||
            options.path == '/assets' ||
            options.path == '/transfers' ||
            options.path == '/cashier/shifts/history') {
          payload = {
            'data': <Map<String, dynamic>>[],
            'meta': {'current_page': 1, 'last_page': 1, 'total': 0, 'per_page': 50},
          };
        } else {
          payload = {'data': <String, dynamic>{'id': 1}};
        }
        handler.resolve(
          Response(
            requestOptions: options,
            statusCode: 200,
            data: payload,
          ),
        );
      },
    ),
  );
  return dio;
}

class _FixedAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _FixedAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _FixedBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _FixedBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

class _RecordingCashierRepo extends CashierRepository {
  final List<({int? branchId, bool allBranches, String? startDate, String? endDate})>
      closingSummaryCalls = [];
  final List<int?> currentShiftCalls = [];
  final List<int> shiftHistoryPages = [];
  final bool isBlindClose;
  final Map<String, dynamic>? activeShift;

  _RecordingCashierRepo({
    this.isBlindClose = false,
    this.activeShift,
  });

  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async {
    closingSummaryCalls.add((
      branchId: branchId,
      allBranches: allBranches,
      startDate: startDate,
      endDate: endDate,
    ));
    return {
      'is_blind_close': isBlindClose,
      'total_revenue': 1250000.0,
      'total_transactions': 4,
      'breakdown_by_method': {
        'Tunai': {'total': 750000.0, 'count': 2, 'type': 'cash'},
        'QRIS': {'total': 500000.0, 'count': 2, 'type': 'qris'},
      },
      'shift_reconciliation': activeShift == null
          ? {'has_active_shift': false, 'is_blind_close': isBlindClose}
          : {
              'has_active_shift': true,
              'is_blind_close': isBlindClose,
              'active_shift': activeShift,
            },
      'expenses': {'total_expenses': 0.0, 'items': []},
    };
  }

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    currentShiftCalls.add(branchId);
    return {
      'has_active_shift': activeShift != null,
      'is_blind_close': isBlindClose,
      'active_shift': activeShift,
    };
  }

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchShiftHistoryPaginated({
    int? branchId,
    bool allBranches = false,
    String? startDate,
    String? endDate,
    int page = 1,
    int perPage = 50,
  }) async {
    shiftHistoryPages.add(page);
    return PaginatedResult<Map<String, dynamic>>(
      items: [
        {
          'id': 2001,
          'shift_number': 'SHF-PAGE2-001',
          'status': 'closed',
          'cashier_name': 'Kasir Halaman 2',
          'opening_cash_float': 100000.0,
          'total_sales': 300000.0,
          'actual_cash_counted': 400000.0,
          'expected_cash_total': 400000.0,
          'cash_difference': 0.0,
        },
      ],
      currentPage: page,
      lastPage: page,
      total: 51,
      perPage: perPage,
      hasMore: false,
    );
  }
}

class _PaginatedFakeTransferRepo extends TransferRepository {
  final List<int> fetchedPages = [];

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchTransfersPaginated({
    String? direction,
    String? status,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
  }) async {
    fetchedPages.add(page);
    return PaginatedResult<Map<String, dynamic>>(
      items: [
        {
          'id': 9001,
          'transfer_code': 'TRF-PAGE2-9001',
          'status': 'received',
          'asset': {
            'asset_code': 'UNIT-P2',
            'serial_number': 'SN-P2',
            'model': {'name': 'Sony FX3'},
          },
          'from_affiliate': {'id': 1, 'name': 'Cabang Pusat'},
          'to_affiliate': {'id': 2, 'name': 'Cabang Selatan'},
          'sender': {'id': 1, 'name': 'Owner'},
          'recipient': {'id': 2, 'name': 'Rani'},
        },
      ],
      currentPage: page,
      lastPage: page,
      total: 51,
      perPage: perPage,
      hasMore: false,
    );
  }
}

class _SearchRecordingAssetRepo extends AssetRepository {
  final List<String?> assetSearches = [];
  final List<String?> productSearches = [];

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    productSearches.add(search);
    return [
      {
        'id': 1,
        'name': 'iPhone 15 Pro',
        'brand': 'Apple',
        'category': {'id': 1, 'name': 'Smartphone'},
      },
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    assetSearches.add(search);
    return [
      {
        'id': 10,
        'asset_code': 'IP15-001',
        'status': 'ready',
        'model': {'id': 1, 'name': 'iPhone 15 Pro'},
      },
    ];
  }
}

BusinessState _makeBusinessState({
  required int? activeBranchId,
  required String role,
}) {
  return BusinessState(
    activeBusinessId: 1,
    activeBusinessName: 'RentCore Studio',
    activeBranchId: activeBranchId,
    activeBranchName: activeBranchId == null
        ? 'Semua Cabang'
        : (activeBranchId == 1 ? 'Cabang Pusat' : 'Cabang Selatan'),
    businesses: [
      {
        'id': 1,
        'name': 'RentCore Studio',
        'role': role,
        'branches': [
          {'id': 1, 'name': 'Cabang Pusat', 'is_central': true},
          {'id': 2, 'name': 'Cabang Selatan', 'is_central': false},
        ],
      },
    ],
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'tour_seen_cashier_shift': true,
      'tour_seen_inventory': true,
    });
  });

  group('#8 X-Branch-Id overrides on all 9 branch-scoped repo calls + consolidated transfers', () {
    test('all 9 repository methods attach explicit X-Branch-Id header', () async {
      final requests = <RequestOptions>[];
      final dio = _createRecordingDio(requests);
      final cashierRepo = CashierRepository(dio: dio);
      final bookingRepo = BookingRepository(dio: dio);

      await cashierRepo.fetchBookingDetail(101, branchId: 7);
      await cashierRepo.fetchReceipt('RCP-101', branchId: 7);
      await cashierRepo.updateShiftSchedule(
        {'shift_enforcement_enabled': true},
        branchId: 7,
      );

      await bookingRepo.fetchBookingDetail(101, branchId: 7);
      await bookingRepo.rescheduleBooking(
        101,
        newStartAt: DateTime(2026, 12, 10, 10, 0),
        branchId: 7,
      );
      await bookingRepo.extendGracePeriod(
        101,
        additionalMinutes: 30,
        branchId: 7,
      );
      await bookingRepo.fetchLateFeePreview(101, branchId: 7);
      await bookingRepo.fetchAvailableReplacements(
        101,
        assetId: 5,
        branchId: 7,
      );
      await bookingRepo.fetchAvailableUnitsForBooking(101, branchId: 7);

      expect(requests.length, 9);
      for (final req in requests) {
        expect(
          req.headers['X-Branch-Id'],
          '7',
          reason: 'Expected X-Branch-Id=7 on ${req.method} ${req.path}',
        );
      }
    });

    test('TransferRepository.fetchTransfers sends all_branches=1 and empty X-Branch-Id in consolidated mode', () async {
      final requests = <RequestOptions>[];
      final dio = _createRecordingDio(requests);
      final transferRepo = TransferRepository(dio: dio);

      await transferRepo.fetchTransfers(allBranches: true, page: 2, perPage: 25);
      await transferRepo.fetchTransfers(branchId: 7, page: 1, perPage: 50);

      expect(requests.length, 2);
      expect(requests[0].queryParameters['all_branches'], 1);
      expect(requests[0].queryParameters['page'], 2);
      expect(requests[0].queryParameters['per_page'], 25);
      expect(requests[0].headers['X-Branch-Id'], '');

      expect(requests[1].queryParameters.containsKey('all_branches'), isFalse);
      expect(requests[1].headers['X-Branch-Id'], '7');
    });

    test('BookingRepository.fetchReadyAddons sends is_addon=1, search, and X-Branch-Id', () async {
      final requests = <RequestOptions>[];
      final dio = _createRecordingDio(requests);
      final bookingRepo = BookingRepository(dio: dio);

      await bookingRepo.fetchReadyAddons(branchId: 4, search: 'tripod');

      expect(requests.length, 1);
      expect(requests[0].path, '/assets');
      expect(requests[0].queryParameters['status'], 'ready');
      expect(requests[0].queryParameters['is_addon'], '1');
      expect(requests[0].queryParameters['search'], 'tripod');
      expect(requests[0].headers['X-Branch-Id'], '4');
    });
  });

  group('#8 PosTransactionDetailSheet surfaces error state instead of false Lunas', () {
    testWidgets('shows ApiClient error message and retry button on 403 error', (tester) async {
      final dio403 = DioException(
        requestOptions: RequestOptions(path: '/bookings/55'),
        response: Response(
          requestOptions: RequestOptions(path: '/bookings/55'),
          statusCode: 403,
          data: {'message': 'Anda tidak memiliki akses ke cabang ini.'},
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _FixedBusinessNotifier(
                _makeBusinessState(activeBranchId: 1, role: 'staff'),
              ),
            ),
            bookingDetailProvider(55).overrideWith((ref) async {
              throw dio403;
            }),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: PosTransactionDetailSheet(
                booking: {
                  'id': 55,
                  'booking_code': 'BK-55',
                  'affiliate_id': 1,
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('pos_detail_error_message')), findsOneWidget);
      expect(
        find.text('Anda tidak memiliki akses ke cabang ini.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('pos_detail_retry_button')), findsOneWidget);
      expect(find.text('Lunas'), findsNothing);
    });
  });

  group('#6 CashierShiftView single-branch & today-only scoping', () {
    testWidgets('consolidated mode requires BranchTargetDropdown selection and never queries all_branches or multi-day ranges', (tester) async {
      final repo = _RecordingCashierRepo();
      final todayStr = DateTime.now().toIso8601String().substring(0, 10);

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(
            () => _FixedAuthNotifier(
              const AuthState(
                isAuthenticated: true,
                user: {'id': 1, 'name': 'Owner', 'role': 'owner'},
              ),
            ),
          ),
          businessProvider.overrideWith(
            () => _FixedBusinessNotifier(
              _makeBusinessState(activeBranchId: null, role: 'owner'),
            ),
          ),
          cashierRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);

      // Simulate user selecting a multi-day range on Omset tab.
      container.read(posDateRangeProvider.notifier).setDateRange(
            label: 'Bulan Ini',
            startDate: '2026-01-01',
            endDate: '2026-01-31',
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: CashierShiftView(embedded: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('cashier_shift_branch_dropdown')),
        findsOneWidget,
      );
      expect(find.text('Pilih Cabang Operasional'), findsOneWidget);
      expect(repo.closingSummaryCalls, isEmpty);

      // Select Branch 2 via BranchTargetDropdown
      await tester.tap(find.byKey(const Key('cashier_shift_branch_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cabang Selatan').last);
      await tester.pumpAndSettle();

      expect(repo.closingSummaryCalls, isNotEmpty);
      final lastCall = repo.closingSummaryCalls.last;
      expect(lastCall.branchId, 2);
      expect(lastCall.allBranches, isFalse);
      expect(lastCall.startDate, todayStr);
      expect(lastCall.endDate, todayStr);
    });
  });

  group('#7 RevenueReportView Blind Close masking on Omset tab', () {
    testWidgets('non-owner staff sees Disembunyikan on Hero Tunai & breakdown when is_blind_close=true', (tester) async {
      final repo = _RecordingCashierRepo(
        isBlindClose: true,
        activeShift: {'id': 11, 'is_blind_close': true},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              () => _FixedAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  user: {'id': 2, 'name': 'Kasir Staff', 'role': 'staff'},
                ),
              ),
            ),
            businessProvider.overrideWith(
              () => _FixedBusinessNotifier(
                _makeBusinessState(activeBranchId: 1, role: 'staff'),
              ),
            ),
            cashierRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(body: RevenueReportView(embedded: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('omset_hero_cash_hidden')), findsOneWidget);
      expect(find.text('Disembunyikan'), findsWidgets);
      expect(find.textContaining('750.000'), findsNothing);
    });

    testWidgets('owner still sees Tunai amount even when is_blind_close=true', (tester) async {
      final repo = _RecordingCashierRepo(
        isBlindClose: true,
        activeShift: {'id': 11, 'is_blind_close': true},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              () => _FixedAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  user: {'id': 1, 'name': 'Owner', 'role': 'owner'},
                ),
              ),
            ),
            businessProvider.overrideWith(
              () => _FixedBusinessNotifier(
                _makeBusinessState(activeBranchId: 1, role: 'owner'),
              ),
            ),
            cashierRepositoryProvider.overrideWithValue(repo),
          ],
          child: const MaterialApp(
            home: Scaffold(body: RevenueReportView(embedded: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('omset_hero_cash_hidden')), findsNothing);
      expect(find.textContaining('750.000'), findsWidgets);
    });
  });

  group('#13 Server search & load-more pagination', () {
    testWidgets('InventoryScreen search updates assetSearchQueryProvider & catalogSearchQueryProvider', (tester) async {
      final assetRepo = _SearchRecordingAssetRepo();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(
            () => _FixedAuthNotifier(
              const AuthState(
                isAuthenticated: true,
                user: {'id': 1, 'name': 'Owner', 'role': 'owner'},
              ),
            ),
          ),
          businessProvider.overrideWith(
            () => _FixedBusinessNotifier(
              _makeBusinessState(activeBranchId: 1, role: 'owner'),
            ),
          ),
          assetRepositoryProvider.overrideWithValue(assetRepo),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Sony');
      await tester.pumpAndSettle();

      expect(container.read(assetSearchQueryProvider), 'Sony');
      expect(container.read(catalogSearchQueryProvider), 'Sony');
      expect(assetRepo.assetSearches.contains('Sony'), isTrue);
      expect(assetRepo.productSearches.contains('Sony'), isTrue);
    });

    testWidgets('ShiftHistoryView loads page 2 when Muat Lebih Banyak is tapped', (tester) async {
      final repo = _RecordingCashierRepo();
      final pageOne = List.generate(
        50,
        (i) => {
          'id': i + 1,
          'shift_number': 'SHF-P1-${i + 1}',
          'status': 'closed',
          'cashier_name': 'Kasir 1',
          'opening_cash_float': 100000.0,
          'total_sales': 200000.0,
          'actual_cash_counted': 300000.0,
          'expected_cash_total': 300000.0,
          'cash_difference': 0.0,
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _FixedBusinessNotifier(
                _makeBusinessState(activeBranchId: 1, role: 'owner'),
              ),
            ),
            cashierRepositoryProvider.overrideWithValue(repo),
            shiftHistoryProvider.overrideWith((ref) async => pageOne),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ShiftHistoryView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final loadMoreFinder = find.byKey(const Key('shift_history_load_more_button'));
      await tester.ensureVisible(loadMoreFinder);
      await tester.tap(loadMoreFinder);
      await tester.pumpAndSettle();

      expect(repo.shiftHistoryPages, [2]);
      expect(find.text('Shift #SHF-PAGE2-001'), findsOneWidget);
      expect(loadMoreFinder, findsNothing);
    });

    testWidgets('TransfersScreen loads page 2 when Muat Lebih Banyak is tapped', (tester) async {
      final repo = _PaginatedFakeTransferRepo();
      final pageOne = List.generate(
        50,
        (i) => {
          'id': i + 1,
          'transfer_code': 'TRF-P1-${i + 1}',
          'status': 'received',
          'asset': {
            'asset_code': 'U-${i + 1}',
            'serial_number': 'SN-${i + 1}',
            'model': {'name': 'iPhone 15'},
          },
          'from_affiliate': {'id': 1, 'name': 'Cabang Pusat'},
          'to_affiliate': {'id': 2, 'name': 'Cabang Selatan'},
          'sender': {'id': 1, 'name': 'Owner'},
          'recipient': {'id': 2, 'name': 'Rani'},
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              () => _FixedAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  user: {'id': 1, 'name': 'Owner', 'role': 'owner'},
                ),
              ),
            ),
            businessProvider.overrideWith(
              () => _FixedBusinessNotifier(
                _makeBusinessState(activeBranchId: 1, role: 'owner'),
              ),
            ),
            transferRepositoryProvider.overrideWithValue(repo),
            transfersListProvider.overrideWith((ref) async => pageOne),
          ],
          child: const MaterialApp(home: TransfersScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final loadMoreFinder = find.byKey(const Key('transfers_load_more_button'));
      await tester.scrollUntilVisible(
        loadMoreFinder,
        800,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(loadMoreFinder);
      await tester.pumpAndSettle();

      expect(repo.fetchedPages, [2]);
      await tester.scrollUntilVisible(
        find.text('TRF-PAGE2-9001'),
        400,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('TRF-PAGE2-9001'), findsOneWidget);
    });
  });
}
