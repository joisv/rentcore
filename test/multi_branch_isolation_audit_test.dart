import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/data/dashboard_repository.dart';
import 'package:sewakasir/features/home/presentation/widgets/home_account_drawer.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/notifications/models/notification_item.dart';
import 'package:sewakasir/features/notifications/presentation/notification_center_screen.dart';
import 'package:sewakasir/features/notifications/providers/notification_provider.dart';
import 'package:sewakasir/features/transfers/data/transfer_repository.dart';
import 'package:sewakasir/features/transfers/providers/transfer_provider.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;
  _RecordingAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

Dio _dioFor(List<RequestOptions> captured, Map<String, dynamic> payload) {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
  dio.httpClientAdapter = _RecordingAdapter((options) async {
    captured.add(options);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  });
  return dio;
}

class _MutableBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  int? lastSelectedBranchId;
  bool lastSelectedConsolidated = false;

  _MutableBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;

  @override
  Future<void> selectContext({
    required Map<String, dynamic> business,
    Map<String, dynamic>? branch,
    bool isConsolidated = false,
  }) async {
    lastSelectedConsolidated = isConsolidated;
    lastSelectedBranchId = isConsolidated
        ? null
        : parseEntityIntId(branch?['id']);
    state = state.copyWith(
      activeBusinessId: parseEntityIntId(business['id']),
      activeBusinessName: business['name']?.toString(),
      activeBranchId: isConsolidated ? null : parseEntityIntId(branch?['id']),
      activeBranchName: isConsolidated ? null : branch?['name']?.toString(),
      clearBranch: isConsolidated,
    );
  }

  void switchToBranch(int? branchId, String? branchName) {
    state = state.copyWith(
      activeBranchId: branchId,
      activeBranchName: branchName,
      clearBranch: branchId == null,
    );
  }

  void setLoading(bool value) {
    state = state.copyWith(isLoading: value);
  }
}

class _CountingDashboardRepo extends DashboardRepository {
  int kpiCalls = 0;

  @override
  Future<Map<String, dynamic>> fetchKpi({int? branchId}) async {
    kpiCalls++;
    return {'branch_id': branchId, 'kpi': {'units_total': 0}};
  }
}

class _CountingBookingRepo extends BookingRepository {
  int bookingCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    bookingCalls++;
    return const [];
  }
}

class _EmptySubBranchAssetRepo extends AssetRepository {
  int assetsCalls = 0;
  int productsCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    assetsCalls++;
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    productsCalls++;
    return [
      {'id': 1, 'name': 'Playstation 4', 'is_active': true, 'assets_count': 0, 'ready_units_count': 0},
      {'id': 2, 'name': 'Kamera Sony A7 III', 'is_active': true, 'assets_count': 0, 'ready_units_count': 0},
      {'id': 3, 'name': 'PlayStation 5', 'is_active': true, 'assets_count': 0, 'ready_units_count': 0},
      {'id': 4, 'name': 'Lensa Sigma 35mm', 'is_active': true, 'assets_count': 0, 'ready_units_count': 0},
    ];
  }
}

class _CountingCashierRepo extends CashierRepository {
  int shiftCalls = 0;
  final List<int?> closingBranchCalls = [];

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    shiftCalls++;
    return {'has_active_shift': true};
  }

  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async {
    closingBranchCalls.add(branchId);
    return {'branch_id': branchId};
  }
}

class _BranchSwitchAssetRepo extends AssetRepository {
  Completer<List<Map<String, dynamic>>>? firstModelLoadGate;
  final List<({int? branchId, bool allBranches})> modelLoadCalls = [];
  int? lastApprovedBranchId;

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => [
    {
      'id': 10,
      'name': 'Sony A7 IV',
      'is_active': true,
      'assets_count': 2,
      'ready_units_count': 2,
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchModels({
    int? categoryId,
    int? branchId,
    bool allBranches = false,
  }) async => fetchProducts(branchId: branchId, allBranches: allBranches);

  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    if (status == 'pending_approval') {
      if (branchId == 2) {
        return [
          {
            'id': 99,
            'model_id': 10,
            'asset_code': 'CABANG-B-PENDING',
            'status': 'pending_approval',
            'affiliate': {'id': 2, 'name': 'Cabang B'},
            'model': {'id': 10, 'name': 'Sony A7 IV', 'is_active': true},
          },
        ];
      }
      return const [];
    }
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchAssetsForModel(
    int modelId, {
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    modelLoadCalls.add((branchId: branchId, allBranches: allBranches));
    if (modelLoadCalls.length == 1 && firstModelLoadGate != null) {
      return firstModelLoadGate!.future;
    }
    if (branchId == 2) {
      return [
        {
          'id': 202,
          'model_id': 10,
          'asset_code': 'UNIT-CABANG-B',
          'status': 'ready',
          'affiliate_id': 2,
          'model': {'id': 10, 'name': 'Sony A7 IV', 'is_active': true},
        },
      ];
    }
    return const [];
  }

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchAssetsPaginated({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 20,
    CancelToken? cancelToken,
  }) async => PaginatedResult.empty();

  @override
  Future<Map<String, dynamic>> approveAsset(int id, {int? branchId}) async {
    lastApprovedBranchId = branchId;
    return {'success': true};
  }
}

class _FakeNotificationNotifier extends NotificationNotifier {
  final NotificationState _initial;
  _FakeNotificationNotifier(this._initial);

  @override
  NotificationState build() => _initial;

  @override
  Future<void> fetchNotifications({bool refresh = false}) async {}

  @override
  Future<void> markAsRead(int id) async {}
}

class _StubTransferRepo extends TransferRepository {
  final List<({int? branchId, bool allBranches})> calls = [];

  @override
  Future<List<Map<String, dynamic>>> fetchTransfers({
    String? direction,
    String? status,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
  }) async {
    calls.add((branchId: branchId, allBranches: allBranches));
    return const [];
  }
}

BusinessState _multiBranchOwnerState({int? activeBranchId, String? branchName}) {
  return BusinessState(
    activeBusinessId: 1,
    activeBusinessName: 'SewaKasir HQ',
    activeBranchId: activeBranchId,
    activeBranchName: branchName,
    businesses: [
      {
        'id': 1,
        'name': 'SewaKasir HQ',
        'role': 'owner',
        'branches': [
          {'id': 1, 'name': 'Pusat', 'is_central': true},
          {'id': 2, 'name': 'Cabang B', 'is_central': false},
        ],
      },
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Repository branch headers & query params', () {
    test('fetchProducts and fetchModels send branch_id/X-Branch-Id or all_branches=1', () async {
      final captured = <RequestOptions>[];
      final repo = AssetRepository(dio: _dioFor(captured, {'data': <Object>[]}));

      await repo.fetchProducts(branchId: 2);
      expect(captured.last.queryParameters['branch_id'], 2);
      expect(captured.last.queryParameters.containsKey('all_branches'), isFalse);
      expect(captured.last.headers['X-Branch-Id'], '2');

      await repo.fetchProducts(branchId: 2, allBranches: true);
      expect(captured.last.queryParameters['all_branches'], 1);
      expect(captured.last.queryParameters.containsKey('branch_id'), isFalse);
      expect(captured.last.headers['X-Branch-Id'], '');

      await repo.fetchModels(branchId: 2);
      expect(captured.last.queryParameters['branch_id'], 2);
      expect(captured.last.headers['X-Branch-Id'], '2');

      await repo.fetchModels(allBranches: true);
      expect(captured.last.queryParameters['all_branches'], 1);
      expect(captured.last.queryParameters.containsKey('branch_id'), isFalse);
      expect(captured.last.headers['X-Branch-Id'], '');

      await repo.fetchAssets(branchId: 2, allBranches: true);
      expect(captured.last.queryParameters['all_branches'], 1);
      expect(captured.last.queryParameters.containsKey('branch_id'), isFalse);
      expect(captured.last.headers['X-Branch-Id'], '');
    });

    test('fetchCurrentShift sends both branch_id query param and X-Branch-Id header', () async {
      final captured = <RequestOptions>[];
      final repo = CashierRepository(dio: _dioFor(captured, {'data': {}}));

      await repo.fetchCurrentShift(branchId: 7);
      expect(captured.last.queryParameters['branch_id'], 7);
      expect(captured.last.headers['X-Branch-Id'], '7');
    });
  });

  group('Shift guards & POS branch override reset', () {
    test('currentShiftByBranchProvider(null) and unhydrated currentShiftProvider make zero HTTP calls', () async {
      final repo = _CountingCashierRepo();
      final container = ProviderContainer(
        overrides: [
          cashierRepositoryProvider.overrideWithValue(repo),
          businessProvider.overrideWith(
            () => _MutableBusinessNotifier(const BusinessState()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final byNullBranch = await container.read(
        currentShiftByBranchProvider(null).future,
      );
      final current = await container.read(currentShiftProvider.future);
      expect(byNullBranch, isEmpty);
      expect(current, isEmpty);
      expect(repo.shiftCalls, 0);
    });

    test('posFilterBranchIdProvider resets when global activeBranchId switches', () async {
      final repo = _CountingCashierRepo();
      final bizNotifier = _MutableBusinessNotifier(
        _multiBranchOwnerState(activeBranchId: 1, branchName: 'Pusat'),
      );
      final container = ProviderContainer(
        overrides: [
          cashierRepositoryProvider.overrideWithValue(repo),
          businessProvider.overrideWith(() => bizNotifier),
        ],
      );
      addTearDown(container.dispose);

      // Pin POS override to Pusat (1), then switch global branch to Cabang B (2).
      container.read(posFilterBranchIdProvider.notifier).setBranchId(1);
      expect(container.read(posFilterBranchIdProvider), 1);

      bizNotifier.switchToBranch(2, 'Cabang B');
      expect(container.read(posFilterBranchIdProvider), isNull);

      await container.read(closingSummaryProvider.future);
      expect(repo.closingBranchCalls.last, 2);
    });
  });

  group('Widget isolation checks', () {
    testWidgets('HomeAccountDrawer in Consolidated mode skips /cashier/shift/current', (tester) async {
      final repo = _CountingCashierRepo();
      final state = _multiBranchOwnerState(activeBranchId: null, branchName: null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cashierRepositoryProvider.overrideWithValue(repo),
            businessProvider.overrideWith(() => _MutableBusinessNotifier(state)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: HomeAccountDrawer(
                user: const {'name': 'Owner', 'role': 'owner'},
                businessState: state,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.shiftCalls, 0);
      expect(find.text('Mode Semua Cabang'), findsOneWidget);
    });

    testWidgets('InventoryScreen drops stale in-flight Pusat units and reloads on branch switch', (tester) async {
      final repo = _BranchSwitchAssetRepo();
      repo.firstModelLoadGate = Completer<List<Map<String, dynamic>>>();
      final bizNotifier = _MutableBusinessNotifier(
        _multiBranchOwnerState(activeBranchId: null, branchName: null),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(repo),
            businessProvider.overrideWith(() => bizNotifier),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Trigger lazy load in Consolidated mode, then switch to Cabang B before it completes.
      await tester.tap(find.byKey(const Key('load_units_btn_10')));
      await tester.pump();
      expect(repo.modelLoadCalls.length, 1);
      expect(repo.modelLoadCalls.first.allBranches, isTrue);

      bizNotifier.switchToBranch(2, 'Cabang B');
      await tester.pumpAndSettle();

      // Complete stale Consolidated response after switching to Cabang B.
      repo.firstModelLoadGate!.complete([
        {
          'id': 101,
          'model_id': 10,
          'asset_code': 'UNIT-PUSAT-STALE',
          'status': 'ready',
          'affiliate_id': 1,
          'model': {'id': 10, 'name': 'Sony A7 IV', 'is_active': true},
        },
      ]);
      await tester.pumpAndSettle();

      // Stale Pusat unit must NOT appear under Cabang B, and Muat unit must work again.
      expect(find.text('UNIT-PUSAT-STALE'), findsNothing);
      await tester.tap(find.byKey(const Key('load_units_btn_10')));
      await tester.pumpAndSettle();

      expect(repo.modelLoadCalls.length, 2);
      expect(repo.modelLoadCalls.last.branchId, 2);
      expect(repo.modelLoadCalls.last.allBranches, isFalse);
      expect(find.text('UNIT-CABANG-B'), findsOneWidget);
    });

    testWidgets('Owner cross-branch approval notification switches scope to target branch and approves with its X-Branch-Id', (tester) async {
      final assetRepo = _BranchSwitchAssetRepo();
      final transferRepo = _StubTransferRepo();
      final bizNotifier = _MutableBusinessNotifier(
        _multiBranchOwnerState(activeBranchId: 1, branchName: 'Pusat'),
      );
      final notifNotifier = _FakeNotificationNotifier(
        NotificationState(
          unreadCount: 2,
          notifications: [
            NotificationItem(
              id: 1,
              businessId: 1,
              affiliateId: 2,
              category: 'inventory',
              type: 'unit_approval_requested',
              title: 'Persetujuan Unit Baru',
              body: 'Staf Cabang B mendaftarkan unit baru.',
              createdAt: DateTime.now(),
            ),
            NotificationItem(
              id: 2,
              businessId: 1,
              affiliateId: null,
              category: 'transfer',
              type: 'transfer.requested',
              title: 'Pengajuan Mutasi',
              body: 'Mutasi antar cabang menunggu persetujuan.',
              createdAt: DateTime.now(),
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(assetRepo),
            transferRepositoryProvider.overrideWithValue(transferRepo),
            businessProvider.overrideWith(() => bizNotifier),
            notificationProvider.overrideWith(() => notifNotifier),
          ],
          child: const MaterialApp(home: NotificationCenterScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap unit approval notification for Cabang B while viewing Pusat (1).
      await tester.tap(find.textContaining('Persetujuan Unit Baru'));
      await tester.pumpAndSettle();

      expect(bizNotifier.lastSelectedBranchId, 2);
      expect(find.text('CABANG-B-PENDING'), findsOneWidget);

      // Approve unit whose branch ID is nested in affiliate['id'].
      await tester.tap(find.byKey(const Key('approve_unit_btn_99')));
      await tester.pumpAndSettle();
      expect(assetRepo.lastApprovedBranchId, 2);

      // 2. Pop back, switch to Pusat (1), and tap transfer notification with unknown branch -> Consolidated.
      Navigator.of(tester.element(find.byType(InventoryScreen))).pop();
      await tester.pumpAndSettle();
      bizNotifier.switchToBranch(1, 'Pusat');
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining('Pengajuan Mutasi'));
      await tester.pumpAndSettle();

      expect(bizNotifier.lastSelectedConsolidated, isTrue);
      expect(transferRepo.calls.last.allBranches, isTrue);
    });

    testWidgets('Empty sub-branch collapses 0-unit shared catalog models and expands on tap', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final assetRepo = _EmptySubBranchAssetRepo();
      final bizNotifier = _MutableBusinessNotifier(
        _multiBranchOwnerState(activeBranchId: 2, branchName: 'Test Cabang'),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assetRepositoryProvider.overrideWithValue(assetRepo),
            businessProvider.overrideWith(() => bizNotifier),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Active-branch bar & empty-branch state are visible; 4 shared catalog models stay collapsed.
      expect(find.textContaining('Test Cabang', findRichText: true), findsWidgets);
      expect(find.byKey(const Key('inventory_empty_branch_card')), findsOneWidget);
      expect(find.text('Belum ada unit terdaftar di Test Cabang'), findsOneWidget);
      expect(find.text('Katalog Model Usaha (Belum ada unit di cabang ini)'), findsOneWidget);
      expect(find.text('4 model'), findsOneWidget);
      expect(find.text('Kamera Sony A7 III'), findsNothing);
      expect(find.text('PlayStation 5'), findsNothing);

      // Tapping the collapsible section expands the shared business catalog models.
      await tester.tap(find.byKey(const Key('inventory_zero_unit_catalog_toggle')));
      await tester.pumpAndSettle();

      expect(find.text('Kamera Sony A7 III'), findsOneWidget);
      expect(find.text('Lensa Sigma 35mm'), findsOneWidget);
      expect(find.text('Playstation 4'), findsOneWidget);
      expect(find.text('PlayStation 5'), findsOneWidget);
    });

    test('businessProvider isLoading toggles do not re-trigger dashboard or inventory fetches', () async {
      final dashboardRepo = _CountingDashboardRepo();
      final bookingRepo = _CountingBookingRepo();
      final assetRepo = _EmptySubBranchAssetRepo();
      final bizNotifier = _MutableBusinessNotifier(
        _multiBranchOwnerState(activeBranchId: 2, branchName: 'Test Cabang'),
      );

      final container = ProviderContainer(
        overrides: [
          dashboardRepositoryProvider.overrideWithValue(dashboardRepo),
          bookingRepositoryProvider.overrideWithValue(bookingRepo),
          assetRepositoryProvider.overrideWithValue(assetRepo),
          businessProvider.overrideWith(() => bizNotifier),
        ],
      );
      addTearDown(container.dispose);

      // Keep providers alive like mounted screens do.
      final subKpi = container.listen(dashboardKpiProvider, (_, _) {});
      final subQueue = container.listen(dashboardQueueBookingsProvider, (_, _) {});
      final subAssets = container.listen(inventoryListProvider, (_, _) {});
      final subProducts = container.listen(productsProvider, (_, _) {});
      addTearDown(() {
        subKpi.close();
        subQueue.close();
        subAssets.close();
        subProducts.close();
      });

      await Future.wait([
        container.read(dashboardKpiProvider.future),
        container.read(dashboardQueueBookingsProvider.future),
        container.read(inventoryListProvider.future),
        container.read(productsProvider.future),
      ]);

      expect(dashboardRepo.kpiCalls, 1);
      expect(bookingRepo.bookingCalls, 1);
      expect(assetRepo.assetsCalls, 1);
      expect(assetRepo.productsCalls, 1);

      // Simulate BusinessNotifier.refresh() toggling isLoading true -> false without changing branch.
      bizNotifier.setLoading(true);
      bizNotifier.setLoading(false);
      await Future<void>.delayed(Duration.zero);

      expect(dashboardRepo.kpiCalls, 1);
      expect(bookingRepo.bookingCalls, 1);
      expect(assetRepo.assetsCalls, 1);
      expect(assetRepo.productsCalls, 1);
    });
  });
}
