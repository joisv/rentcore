import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/widgets/spotlight_tour_overlay.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/data/dashboard_repository.dart';
import 'package:sewakasir/features/home/presentation/home_screen.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/notifications/providers/notification_provider.dart';
import 'package:sewakasir/features/organization/presentation/store_settings_screen.dart';
import 'package:sewakasir/main.dart';

class _TestSpotlightAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        isAuthenticated: true,
        isLoading: false,
        user: {'id': '1', 'name': 'Owner SewaKasir', 'role': 'owner'},
      );
}

class _TestSpotlightBusinessNotifier extends BusinessNotifier {
  @override
  BusinessState build() => const BusinessState(
        isLoading: false,
        activeBusinessId: 10,
        activeBusinessName: 'SewaKasir Rental',
        activeBranchId: 1,
        activeBranchName: 'Cabang Pusat',
        businesses: [
          {
            'id': 10,
            'name': 'SewaKasir Rental',
            'role': 'owner',
            'branches': [
              {'id': 1, 'name': 'Cabang Pusat', 'is_central': true},
            ],
          },
        ],
      );
}

class _StubSpotlightNotificationNotifier extends NotificationNotifier {
  @override
  Future<void> fetchUnreadCountOnly() async {}

  @override
  Future<void> fetchNotifications({bool refresh = false}) async {}
}

class _FakeSpotlightDashboardRepo extends DashboardRepository {
  @override
  Future<Map<String, dynamic>> fetchKpi({int? branchId}) async => {
        'is_empty_tenant': false,
        'branch_id': 1,
        'kpi': {
          'today_revenue': 850000.0,
          'today_transactions_count': 3,
          'active_rentals': 2,
          'pending_pickup_count': 0,
          'due_today': 1,
          'overdue': 0,
          'units_ready': 8,
          'total_units_count': 10,
          'models_total': 2,
          'units_total': 10,
        },
        'overdue_alerts': [],
      };
}

class _FakeSpotlightBookingRepo extends BookingRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async =>
      [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final testOverrides = [
    authProvider.overrideWith(_TestSpotlightAuthNotifier.new),
    businessProvider.overrideWith(_TestSpotlightBusinessNotifier.new),
    notificationProvider.overrideWith(_StubSpotlightNotificationNotifier.new),
    dashboardRepositoryProvider.overrideWithValue(_FakeSpotlightDashboardRepo()),
    bookingRepositoryProvider.overrideWithValue(_FakeSpotlightBookingRepo()),
    readyAssetsProvider.overrideWith((ref) async => []),
    categoriesProvider.overrideWith((ref) async => []),
    productsProvider.overrideWith((ref) async => []),
    currentShiftByBranchProvider(1).overrideWith((ref) async => {
          'has_active_shift': true,
          'shift_enforcement_enabled': false,
        }),
  ];

  setUp(() {
    HomeSpotlightTour.controller.dismiss();
  });

  group('HomeSpotlightTour Interactive Coach-Mark Tests', () {
    testWidgets(
      '1. Spotlight tour renders step 1 dari 3 on first launch, advances through steps 2 and 3 via Lanjut, and dismisses via Selesai',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(
          ProviderScope(
            overrides: testOverrides,
            child: const MaterialApp(
              home: MainShellScreen(),
            ),
          ),
        );

        // Wait for 450ms settle delay + 250ms cutout animation
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        // Step 1 dari 3: Center + Action Button
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Lewati'), findsOneWidget);
        expect(find.text('Catat Transaksi Cepat'), findsOneWidget);
        expect(
          find.text(
            'Buat transaksi sewa langsung atau catat booking pelanggan baru dalam hitungan detik.',
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('spotlight_tour_next_button')),
            matching: find.text('Lanjut'),
          ),
          findsOneWidget,
        );

        // Advance to Step 2 dari 3: Inventaris Navigation Tab
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('2 dari 3'), findsOneWidget);
        expect(find.text('Kelola Barang & Harga Sewa'), findsOneWidget);
        expect(
          find.text(
            'Tambah jenis barang, atur tarif durasi, atau impor daftar stok dari WhatsApp & Excel.',
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('spotlight_tour_next_button')),
            matching: find.text('Lanjut'),
          ),
          findsOneWidget,
        );

        // Advance to Step 3 dari 3: Today's Summary Section
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('3 dari 3'), findsOneWidget);
        expect(find.text('Pantau Operasional Harian'), findsOneWidget);
        expect(
          find.text(
            'Lihat pendapatan hari ini, unit yang sedang disewa, dan jadwal jatuh tempo secara real-time.',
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

        // Tap Selesai -> Dismisses overlay and persists completion flag
        await tester.tap(find.byKey(const Key('spotlight_tour_next_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
        expect(await HomeSpotlightTour.hasCompleted(), isTrue);
      },
    );

    testWidgets(
      '2. Spotlight tour dismisses cleanly via Lewati and does not re-trigger automatically once completed',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});

        await tester.pumpWidget(
          ProviderScope(
            overrides: testOverrides,
            child: MaterialApp(
              home: HomeScreen(onNavigateTab: (_) {}),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Catat Transaksi Cepat'), findsOneWidget);

        // Dismiss via Lewati
        await tester.tap(find.byKey(const Key('spotlight_tour_skip_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
        expect(await HomeSpotlightTour.hasCompleted(), isTrue);

        // Re-mount HomeScreen -> verify it does NOT re-trigger automatically
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await tester.pumpWidget(
          ProviderScope(
            overrides: testOverrides,
            child: MaterialApp(
              home: HomeScreen(onNavigateTab: (_) {}),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
      },
    );

    testWidgets(
      '3. Replay action in Settings (Panduan Interaktif Layar Utama) triggers the spotlight tour again cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          HomeSpotlightTour.prefKeyCompleted: true,
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: testOverrides,
            child: const MaterialApp(
              home: StoreSettingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Bantuan & Panduan in Settings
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

        final replayRow = find.byKey(const Key('menu_home_spotlight_tour'));
        await tester.scrollUntilVisible(
          replayRow,
          200,
          scrollable: find.descendant(
            of: find.byKey(const Key('help_topics_list')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.ensureVisible(replayRow);
        await tester.pumpAndSettle();
        expect(replayRow, findsOneWidget);
        expect(find.text('Panduan Interaktif Layar Utama'), findsOneWidget);

        // Tap replay action
        await tester.tap(replayRow);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 300));

        // Verify tour opens at Step 1 dari 3
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsOneWidget);
        expect(find.text('1 dari 3'), findsOneWidget);
        expect(find.text('Catat Transaksi Cepat'), findsOneWidget);

        // Clean up overlay
        await tester.tap(find.byKey(const Key('spotlight_tour_skip_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('home_spotlight_tour_overlay')), findsNothing);
      },
    );
  });
}
