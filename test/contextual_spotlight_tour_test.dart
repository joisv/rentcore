import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/theme/app_theme.dart';
import 'package:sewakasir/core/widgets/spotlight_tour_overlay.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/bookings_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/financial_hub_screen.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/data/dashboard_repository.dart';
import 'package:sewakasir/features/home/presentation/home_screen.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/organization/presentation/store_settings_screen.dart';
import 'package:sewakasir/features/printer/providers/printer_provider.dart';

class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() {
    return const AuthState(
      isAuthenticated: true,
      user: {
        'id': 1,
        'name': 'Owner SewaKasir',
        'email': 'owner@sewakasir.id',
        'role': 'owner',
      },
    );
  }
}

class _FakeBusinessNotifier extends BusinessNotifier {
  final BusinessState initialState;

  _FakeBusinessNotifier([BusinessState? state])
      : initialState = state ??
            const BusinessState(
              activeBusinessId: 1,
              activeBusinessName: 'SewaKasir Rental Utama',
              activeBranchId: 10,
              activeBranchName: 'Cabang Pusat',
              businesses: [
                {
                  'id': 1,
                  'name': 'SewaKasir Rental Utama',
                  'role': 'owner',
                  'branches': [
                    {'id': 10, 'name': 'Cabang Pusat', 'is_central': true},
                  ],
                },
              ],
            );

  @override
  BusinessState build() => initialState;
}

class _FakePrinterNotifier extends PrinterNotifier {
  @override
  PrinterState build() => const PrinterState();
}

class _FakeDashboardRepository extends DashboardRepository {
  @override
  Future<Map<String, dynamic>> fetchKpi({int? branchId}) async => {
        'is_empty_tenant': false,
        'branch_id': 10,
        'kpi': {
          'today_revenue': 1250000.0,
          'today_transactions_count': 3,
          'active_rentals': 2,
          'pending_pickup_count': 1,
          'due_today': 1,
          'overdue': 0,
          'units_ready': 5,
          'total_units_count': 7,
        },
        'overdue_alerts': const [],
      };
}

class _FakeAssetRepository extends AssetRepository {
  final List<Map<String, dynamic>> mockAssets;
  final List<Map<String, dynamic>> mockProducts;

  _FakeAssetRepository({
    this.mockAssets = const [],
    this.mockProducts = const [],
  });

  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async =>
      mockAssets;

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchAssetsPaginated({
    String? status,
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 25,
    CancelToken? cancelToken,
  }) async {
    return PaginatedResult<Map<String, dynamic>>(
      items: mockAssets,
      currentPage: 1,
      lastPage: 1,
      total: mockAssets.length,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async =>
      mockProducts;

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => const [
        {'id': 1, 'name': 'Kamera'},
      ];
}

class _FakeBookingRepository extends BookingRepository {
  final List<Map<String, dynamic>> bookings;
  _FakeBookingRepository([this.bookings = const []]);

  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async =>
      bookings;

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchBookingsPaginated({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 20,
    CancelToken? cancelToken,
  }) async {
    return PaginatedResult<Map<String, dynamic>>(
      items: bookings,
      currentPage: 1,
      lastPage: 1,
      total: bookings.length,
    );
  }
}

class _FakeCashierRepository extends CashierRepository {
  _FakeCashierRepository();

  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async {
    return {
      'breakdown_by_method': {
        'Tunai': {'total_amount': 350000, 'count': 2},
      },
      'cash_drawer_expenses': 25000,
      'cash_reconciliation': {
        'opening_cash_float': 100000,
        'expected_cash_in_drawer': 425000,
        'active_shift': {
          'id': 7,
          'shift_number': 7,
          'status': 'open',
          'cashier_name': 'Owner SewaKasir',
          'opening_cash_float': 100000,
          'expected_cash_now': 425000,
        },
      },
      'recent_transactions': const [],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    return {
      'data': {
        'shift': {
          'id': 7,
          'shift_number': 7,
          'status': 'open',
          'cashier_name': 'Owner SewaKasir',
          'opening_cash_float': 100000,
          'expected_cash_now': 425000,
        },
      },
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    ScreenTourManager.setActiveTabIndex(null);
    ScreenTourManager.dismissActiveTour();
  });

  tearDown(() {
    ScreenTourManager.setActiveTabIndex(null);
    ScreenTourManager.dismissActiveTour();
  });

  group('Contextual Per-Screen 3-Step Spotlight Tour System Tests', () {
    testWidgets(
      '1. Daftar Aset (Empty State) renders all 3 spotlight steps accurately and persists tour_seen_inventory',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final fakeRepo = _FakeAssetRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              assetRepositoryProvider.overrideWithValue(fakeRepo),
              inventoryListProvider.overrideWith((ref) => Future.value(const [])),
              productsProvider.overrideWith((ref) => Future.value(const [])),
              categoriesProvider.overrideWith((ref) => Future.value(const [])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const InventoryScreen(),
            ),
          ),
        );

        await tester.pump();
        // Verify empty state widgets are mounted
        expect(find.byKey(const Key('inventory_empty_steps_strip')), findsOneWidget);
        expect(find.byKey(const Key('inventory_empty_whatsapp_import_cta')), findsOneWidget);
        expect(find.byKey(const Key('inventory_empty_primary_cta')), findsOneWidget);

        // Wait for 450ms settle timer + 250ms cutout animation
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        // Step 1 dari 3: Bedakan Model & Unit Fisik
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Bedakan Model & Unit Fisik'), findsOneWidget);
        expect(
          find.text(
            'Model menyimpan nama barang & paket tarif sewa, sedangkan Unit adalah stok fisik nyata lengkap dengan kode stiker atau plat nomor.',
          ),
          findsOneWidget,
        );

        // Advance to Step 2 dari 3: Impor Sekaligus dari WA & Excel
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('2 dari 3'), findsOneWidget);
        expect(find.text('Impor Sekaligus dari WA & Excel'), findsOneWidget);
        expect(
          find.text(
            'Punya daftar stok di catatan WhatsApp atau file Excel? Tempel teks atau unggah spreadsheet untuk memasukkan puluhan unit dalam 30 detik.',
          ),
          findsOneWidget,
        );

        // Advance to Step 3 dari 3: Tambah Barang Secara Manual
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('3 dari 3'), findsOneWidget);
        expect(find.text('Tambah Barang Secara Manual'), findsOneWidget);
        expect(
          find.text(
            'Buat model barang baru satu per satu, atur tarif per jam atau harian, lalu daftarkan unit fisiknya secara manual.',
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('spotlight_tour_next_button')),
            matching: find.text('Selesai'),
          ),
          findsOneWidget,
        );

        // Finish tour via Selesai
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey),
          isTrue,
        );
      },
    );

    testWidgets(
      '2. Daftar Aset (Populated State) renders all 3 spotlight steps targeting populated header & AppBar actions, and ? icon replays tour on demand',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final sampleProduct = <String, dynamic>{
          'id': 10,
          'name': 'Sony Alpha A7 IV',
          'brand': 'Sony',
          'daily_rate': 350000,
          'assets_count': 1,
          'ready_units_count': 1,
          'category': {'id': 1, 'name': 'Kamera'},
        };
        final sampleAsset = <String, dynamic>{
          'id': 101,
          'model_id': 10,
          'asset_code': 'CAM-001',
          'serial_number': 'SN-A7IV-001',
          'status': 'ready',
          'condition_grade': 'A',
          'model': sampleProduct,
        };
        final fakeRepo = _FakeAssetRepository(
          mockAssets: [sampleAsset],
          mockProducts: [sampleProduct],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              assetRepositoryProvider.overrideWithValue(fakeRepo),
              inventoryListProvider.overrideWith(
                (ref) => Future.value([sampleAsset]),
              ),
              productsProvider.overrideWith(
                (ref) => Future.value([sampleProduct]),
              ),
              categoriesProvider.overrideWith(
                (ref) => Future.value(const [
                  {'id': 1, 'name': 'Kamera'},
                ]),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const InventoryScreen(),
            ),
          ),
        );

        await tester.pump();
        // Verify populated state AppBar buttons are mounted
        expect(find.byKey(const Key('inventory_import_button')), findsOneWidget);
        expect(find.byKey(const Key('inventory_add_model_button')), findsOneWidget);
        expect(find.byKey(const Key('inventory_tour_help_button')), findsOneWidget);

        // Wait for 450ms settle timer
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        // Step 1 dari 3 in Populated State
        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Bedakan Model & Unit Fisik'), findsOneWidget);

        // Advance to Step 2 dari 3 (AppBar Impor button)
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('2 dari 3'), findsOneWidget);
        expect(find.text('Impor Sekaligus dari WA & Excel'), findsOneWidget);

        // Advance to Step 3 dari 3 (AppBar + Model Baru button)
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('3 dari 3'), findsOneWidget);
        expect(find.text('Tambah Barang Secara Manual'), findsOneWidget);

        // Dismiss via Selesai
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey),
          isTrue,
        );

        // Tap the ? help icon button in AppBar -> replays the 3-step tour even though tour_seen_inventory is true
        await tester.tap(find.byKey(const Key('inventory_tour_help_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Bedakan Model & Unit Fisik'), findsOneWidget);

        // Dismiss via Lewati
        await tester.tap(find.byKey(const Key('spotlight_tour_skip_button')));
        await tester.pump();
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
      },
    );

    testWidgets(
      '3. ScreenTourManager.resetAllTours() clears all per-screen flags and StoreSettingsScreen reset row works end-to-end',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          ScreenTourManager.homeKey: true,
          ScreenTourManager.inventoryKey: true,
          ScreenTourManager.bookingsKey: true,
          ScreenTourManager.cashierKey: true,
          ScreenTourManager.legacyHomeKey: true,
        });

        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.homeKey), isTrue);
        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey), isTrue);
        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.bookingsKey), isTrue);
        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.cashierKey), isTrue);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              printerProvider.overrideWith(_FakePrinterNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const StoreSettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final helpRow = find.byKey(const Key('menu_help_support'));
        await tester.scrollUntilVisible(
          helpRow,
          200,
          scrollable: find.descendant(
            of: find.byKey(const Key('settings_screen_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.tap(helpRow);
        await tester.pumpAndSettle();

        final resetAllFinder = find.byKey(const Key('menu_reset_all_screen_tours'));
        await tester.scrollUntilVisible(
          resetAllFinder,
          200,
          scrollable: find.descendant(
            of: find.byKey(const Key('help_topics_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.ensureVisible(resetAllFinder);
        await tester.pumpAndSettle();
        expect(find.text('Putar Ulang Semua Panduan Layar'), findsOneWidget);

        await tester.tap(resetAllFinder);
        await tester.pumpAndSettle();

        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.homeKey), isFalse);
        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey), isFalse);
        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.bookingsKey), isFalse);
        expect(await ScreenTourManager.hasSeenTour(ScreenTourManager.cashierKey), isFalse);
      },
    );

    testWidgets(
      '4. Antrean Sewa (BookingsScreen) and Kasir & Shift (CashierShiftView) render their 3-step tours and ? replay triggers',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final fakeBookingRepo = _FakeBookingRepository([
          {
            'id': 1,
            'booking_code': 'RC-TOUR-001',
            'status': 'rented',
            'payment_status': 'paid',
            'total_bill': 150000,
            'end_at': DateTime.now().add(const Duration(hours: 4)).toIso8601String(),
            'customer': {'name': 'Budi Penyewa', 'phone': '08123456789'},
            'items': const [],
          },
        ]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              bookingRepositoryProvider.overrideWithValue(fakeBookingRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const BookingsScreen(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        // Bookings Tour: Step 1 -> Step 2 -> Step 3
        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Filter Jadwal & Status Sewa'), findsOneWidget);

        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('2 dari 3'), findsOneWidget);
        expect(find.text('Pantau Batas Kembali & Denda'), findsOneWidget);

        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('3 dari 3'), findsOneWidget);
        expect(find.text('Perpanjang, Tukar Unit, & Pengembalian'), findsOneWidget);

        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump();
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.bookingsKey),
          isTrue,
        );

        // Now test CashierScreen / CashierShiftView 3-step tour
        final fakeCashierRepo = _FakeCashierRepository();
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('cashier_tour_scope'),
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              cashierRepositoryProvider.overrideWithValue(fakeCashierRepo),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const FinancialHubScreen(initialTabIndex: 1),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Buka & Pantau Saldo Shift'), findsOneWidget);

        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('2 dari 3'), findsOneWidget);
        expect(find.text('Catat Pengeluaran Operasional'), findsOneWidget);

        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('3 dari 3'), findsOneWidget);
        expect(find.text('Tutup Shift & Cocokkan Laci Kas'), findsOneWidget);

        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump();
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.cashierKey),
          isTrue,
        );
      },
    );

    testWidgets(
      '5. Tab Isolation (IndexedStack): Mounting HomeScreen and InventoryScreen in IndexedStack only launches HomeScreen tour and never leaks InventoryScreen tour until tab switch',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final fakeAssetRepo = _FakeAssetRepository();
        final fakeBookingRepo = _FakeBookingRepository();
        final fakeDashboardRepo = _FakeDashboardRepository();

        int currentTab = 0;
        late StateSetter setShellState;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              dashboardRepositoryProvider.overrideWithValue(fakeDashboardRepo),
              bookingRepositoryProvider.overrideWithValue(fakeBookingRepo),
              assetRepositoryProvider.overrideWithValue(fakeAssetRepo),
              inventoryListProvider.overrideWith((ref) => Future.value(const [])),
              productsProvider.overrideWith((ref) => Future.value(const [])),
              categoriesProvider.overrideWith((ref) => Future.value(const [])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              navigatorObservers: [ScreenTourManager.routeObserver],
              home: StatefulBuilder(
                builder: (context, setState) {
                  setShellState = setState;
                  return Scaffold(
                    body: IndexedStack(
                      index: currentTab,
                      children: [
                        TickerMode(
                          enabled: currentTab == 0,
                          child: HomeScreen(onNavigateTab: (_) {}),
                        ),
                        TickerMode(
                          enabled: currentTab == 1,
                          child: const InventoryScreen(),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        // Only HomeScreen's tour is active; InventoryScreen's tour did NOT leak
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(find.text('Catat Transaksi Cepat'), findsOneWidget);
        expect(find.text('Bedakan Model & Unit Fisik'), findsNothing);
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.homeKey),
          isTrue,
        );
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey),
          isFalse,
        );

        // Now switch IndexedStack to Tab 1 (InventoryScreen) while HomeScreen tour is open
        setShellState(() => currentTab = 1);
        await tester.pump();
        expect(ScreenTourManager.controller.isActive, isFalse);
        await tester.pump();

        // HomeScreen tour is immediately dismissed on tab switch
        expect(find.text('Catat Transaksi Cepat'), findsNothing);

        // After 450ms settle delay on the newly active InventoryScreen tab, InventoryScreen tour launches
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(find.text('Bedakan Model & Unit Fisik'), findsOneWidget);
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey),
          isTrue,
        );
      },
    );

    testWidgets(
      '6. Fast Tab-Switch Race Condition: Switching tabs within 450ms startup delay cancels first tab pending tour cleanly without bleeding onto newly selected tab',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final fakeAssetRepo = _FakeAssetRepository();
        final fakeBookingRepo = _FakeBookingRepository();
        final fakeDashboardRepo = _FakeDashboardRepository();

        int currentTab = 0;
        late StateSetter setShellState;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              dashboardRepositoryProvider.overrideWithValue(fakeDashboardRepo),
              bookingRepositoryProvider.overrideWithValue(fakeBookingRepo),
              assetRepositoryProvider.overrideWithValue(fakeAssetRepo),
              inventoryListProvider.overrideWith((ref) => Future.value(const [])),
              productsProvider.overrideWith((ref) => Future.value(const [])),
              categoriesProvider.overrideWith((ref) => Future.value(const [])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              navigatorObservers: [ScreenTourManager.routeObserver],
              home: StatefulBuilder(
                builder: (context, setState) {
                  setShellState = setState;
                  return Scaffold(
                    body: IndexedStack(
                      index: currentTab,
                      children: [
                        TickerMode(
                          enabled: currentTab == 0,
                          child: HomeScreen(onNavigateTab: (_) {}),
                        ),
                        TickerMode(
                          enabled: currentTab == 1,
                          child: const InventoryScreen(),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );

        await tester.pump();
        // Advance only 200ms (< 450ms settle delay)
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);

        // User rapidly switches to InventoryScreen tab at t = 200ms
        setShellState(() => currentTab = 1);
        await tester.pump();

        // Advance another 300ms (t = 500ms total — past when Tab 0's 450ms timer would have fired)
        await tester.pump(const Duration(milliseconds: 300));

        // Tab 0's tour MUST NOT have bled onto Tab 1, and tour_seen_home remains false
        expect(find.text('Catat Transaksi Cepat'), findsNothing);
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.homeKey),
          isFalse,
        );

        // Advance remaining 200ms so Tab 1's 450ms settle timer completes
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(find.text('Bedakan Model & Unit Fisik'), findsOneWidget);
        expect(
          await ScreenTourManager.hasSeenTour(ScreenTourManager.inventoryKey),
          isTrue,
        );
      },
    );

    testWidgets(
      '7. Route / Modal Push Dismissal: Pushing a new route or modal while spotlight tour is open immediately removes OverlayEntry',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final fakeAssetRepo = _FakeAssetRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_FakeAuthNotifier.new),
              businessProvider.overrideWith(_FakeBusinessNotifier.new),
              assetRepositoryProvider.overrideWithValue(fakeAssetRepo),
              inventoryListProvider.overrideWith((ref) => Future.value(const [])),
              productsProvider.overrideWith((ref) => Future.value(const [])),
              categoriesProvider.overrideWith((ref) => Future.value(const [])),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              navigatorObservers: [ScreenTourManager.routeObserver],
              home: const InventoryScreen(),
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        // Tour is currently open
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(ScreenTourManager.controller.isActive, isTrue);

        // Push a modal bottom sheet while tour is open
        final invContext = tester.element(find.byType(InventoryScreen));
        showModalBottomSheet<void>(
          context: invContext,
          builder: (_) => const SizedBox(
            height: 200,
            child: Center(child: Text('Test Modal Sheet')),
          ),
        );
        await tester.pump();

        // Spotlight OverlayEntry is immediately removed
        expect(ScreenTourManager.controller.isActive, isFalse);
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);

        // Close modal sheet
        Navigator.of(invContext).pop();
        await tester.pumpAndSettle();

        // Replay tour via ? button, then push a full page route -> also immediately removes OverlayEntry
        await tester.tap(find.byKey(const Key('inventory_tour_help_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(ScreenTourManager.controller.isActive, isTrue);

        Navigator.of(invContext).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Center(child: Text('Pushed Page'))),
          ),
        );
        await tester.pump();

        expect(ScreenTourManager.controller.isActive, isFalse);
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
      },
    );
  });
}
