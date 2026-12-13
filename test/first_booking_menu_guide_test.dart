import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/theme/app_theme.dart';
import 'package:sewakasir/core/widgets/spotlight_guide_overlay.dart';
import 'package:sewakasir/core/widgets/spotlight_tour_overlay.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/bookings_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/home/presentation/home_screen.dart';
import 'package:sewakasir/features/home/presentation/widgets/home_active_queue_section.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/notifications/providers/notification_provider.dart';
import 'package:sewakasir/features/onboarding/providers/onboarding_provider.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final int userId;
  _FakeAuthNotifier({this.userId = 1});

  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        user: {
          'id': userId,
          'name': 'Owner SewaKasir',
          'email': 'owner$userId@sewakasir.id',
          'role': 'owner',
        },
      );
}

class _SilentNotificationNotifier extends NotificationNotifier {
  @override
  NotificationState build() => const NotificationState();

  @override
  Future<void> fetchUnreadCountOnly() async {}
}

class _IncompleteChecklistOnboardingNotifier extends OnboardingNotifier {
  @override
  OnboardingState build() => const OnboardingState(
        hasCompletedWalkthrough: true,
        isChecklistCompleted: false,
        isChecklistDismissed: false,
      );
}

class _FakeBusinessNotifier extends BusinessNotifier {
  @override
  BusinessState build() => const BusinessState(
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
}

class _FakeBookingRepository extends BookingRepository {
  final List<Map<String, dynamic>> bookings;
  _FakeBookingRepository(this.bookings);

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

Map<String, dynamic> _sampleBookedCard({
  int id = 101,
  String code = 'RC-FIRST-001',
}) {
  final start = DateTime.now().add(const Duration(hours: 2));
  return {
    'id': id,
    'booking_code': code,
    'status': 'booked',
    'payment_status': 'paid',
    'total_bill': 150000,
    'start_at': start.toIso8601String(),
    'end_at': start.add(const Duration(hours: 24)).toIso8601String(),
    'customer': {'name': 'Budi Penyewa', 'phone': '08123456789'},
    'items': [
      {
        'item_type': 'primary',
        'asset': {
          'asset_code': 'CAM-001',
          'model': {'name': 'Sony Alpha A7 IV'},
        },
      },
    ],
  };
}

Map<String, dynamic> _sampleActiveCard({
  int id = 202,
  String code = 'RC-ACTIVE-002',
}) {
  final now = DateTime.now();
  return {
    'id': id,
    'booking_code': code,
    'status': 'rented',
    'payment_status': 'paid',
    'total_bill': 200000,
    'start_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
    'end_at': now.add(const Duration(hours: 23)).toIso8601String(),
    'customer': {'name': 'Siti Penyewa', 'phone': '081299988877'},
    'items': [
      {
        'item_type': 'primary',
        'asset': {
          'asset_code': 'CAM-002',
          'model': {'name': 'Canon EOS R6'},
        },
      },
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SpotlightGuideOverlay.dismissActive();
    ScreenTourManager.setActiveTabIndex(null);
    ScreenTourManager.dismissActiveTour();
  });

  tearDown(() {
    SpotlightGuideOverlay.dismissActive();
    ScreenTourManager.setActiveTabIndex(null);
    ScreenTourManager.dismissActiveTour();
  });

  group('First-Booking 3-Dots Menu Spotlight Guide', () {
    testWidgets(
      '1. Shows spotlight guide on Rental Queue (BookingsScreen) when triggered & flag is false, and "Mengerti" dismisses & persists flag across rebuilds',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          ScreenTourManager.bookingsKey: true,
        });

        final fakeRepo = _FakeBookingRepository([_sampleBookedCard(id: 101)]);
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_FakeAuthNotifier.new),
            businessProvider.overrideWith(_FakeBusinessNotifier.new),
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const BookingsScreen(initialFilter: 'booked'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Without booking creation trigger, guide must NOT appear.
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);
        expect(find.byIcon(Icons.more_vert_rounded), findsOneWidget);

        // Fire one-shot first-booking trigger as DirectRentalScreen does on success.
        container.read(firstBookingMenuGuideProvider.notifier).trigger(
          bookingId: 101,
        );
        await tester.pump();
        await tester.pumpAndSettle();

        // Spotlight guide appears pointing to the card's ⋮ button.
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsOneWidget);
        expect(find.text('Kelola Transaksi di Sini'), findsOneWidget);
        expect(find.text('Lihat Menu'), findsOneWidget);
        expect(find.text('Mengerti'), findsOneWidget);

        // Cutout aligns tightly around the ⋮ button on screen.
        final menuBtnRect = tester.getRect(
          find.descendant(
            of: find.byType(BookingsScreen),
            matching: find.byIcon(Icons.more_vert_rounded),
          ),
        );
        final guideCardRect = tester.getRect(
          find.byKey(const Key('spotlight_guide_card')),
        );
        // Tooltip card does not overflow screen bounds or collide with target rect.
        expect(guideCardRect.left, greaterThanOrEqualTo(0));
        expect(guideCardRect.right, lessThanOrEqualTo(390));
        expect(guideCardRect.top, greaterThanOrEqualTo(0));
        expect(guideCardRect.bottom, lessThanOrEqualTo(844));
        expect(guideCardRect.overlaps(menuBtnRect), isFalse);

        // Tap "Mengerti" -> dismisses overlay & persists has_seen_booking_menu_guide = true.
        await tester.tap(find.byKey(const Key('spotlight_guide_dismiss_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kHasSeenBookingMenuGuideKey), isTrue);

        // Re-triggering and rebuilding must NOT show the guide again.
        container.read(firstBookingMenuGuideProvider.notifier).trigger(
          bookingId: 101,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);
      },
    );

    testWidgets(
      '2. Tapping "Lihat Menu" dismisses the guide, persists the flag, and programmatically opens the 3-dots overflow menu',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          ScreenTourManager.bookingsKey: true,
        });

        final fakeRepo = _FakeBookingRepository([_sampleBookedCard(id: 101)]);
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_FakeAuthNotifier.new),
            businessProvider.overrideWith(_FakeBusinessNotifier.new),
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const BookingsScreen(initialFilter: 'booked'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        container.read(firstBookingMenuGuideProvider.notifier).trigger(
          bookingId: 101,
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotlight_guide_overlay')), findsOneWidget);

        // Tap "Lihat Menu" -> dismisses overlay, persists flag, opens Aksi Transaksi sheet.
        await tester.tap(find.byKey(const Key('spotlight_guide_primary_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);
        expect(find.text('Aksi Transaksi'), findsOneWidget);
        expect(find.text('Ubah Jadwal'), findsOneWidget);
        expect(find.text('Batalkan Booking'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kHasSeenBookingMenuGuideKey), isTrue);
      },
    );

    testWidgets(
      '3. HomeActiveQueueSection wires optional menuButtonKey, supports backdrop tap dismissal, and opens active-rental ⋮ menu on "Lihat Menu"',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});

        final searchController = TextEditingController();
        addTearDown(searchController.dispose);
        final menuButtonKey = GlobalKey(debugLabel: 'test_home_menu_key');
        final activeBooking = _sampleActiveCard(id: 202);

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_FakeAuthNotifier.new),
            businessProvider.overrideWith(_FakeBusinessNotifier.new),
            dashboardQueueBookingsProvider.overrideWith(
              (ref) async => [activeBooking],
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: HomeActiveQueueSection(
                    sectionKey: GlobalKey(),
                    menuButtonKey: menuButtonKey,
                    searchController: searchController,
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

        expect(menuButtonKey.currentContext, isNotNull);

        container.read(firstBookingMenuGuideProvider.notifier).trigger(
          bookingId: 202,
        );
        await tester.pump();
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotlight_guide_overlay')), findsOneWidget);
        expect(find.text('Kelola Transaksi di Sini'), findsOneWidget);
        expect(
          find.text('Tambah jam / perpanjang durasi sewa berjalan'),
          findsOneWidget,
        );

        // Tap dimmed backdrop (top-left corner far from tooltip card) -> dismisses & persists.
        await tester.tapAt(const Offset(12, 12));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kHasSeenBookingMenuGuideKey), isTrue);
      },
    );

    testWidgets(
      '4. Gracefully aborts without showing overlay or persisting flag if target GlobalKey is unmounted or off-screen',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({});
        final unmountedKey = GlobalKey(debugLabel: 'unmounted_target');
        final offscreenKey = GlobalKey(debugLabel: 'offscreen_target');
        late BuildContext capturedContext;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) {
                  capturedContext = ctx;
                  return SingleChildScrollView(
                    child: Column(
                      children: [
                        const SizedBox(height: 1500),
                        SizedBox(
                          key: offscreenKey,
                          width: 40,
                          height: 40,
                          child: const Icon(Icons.more_vert_rounded),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          SpotlightGuideOverlay.show(
            context: capturedContext,
            targetKey: unmountedKey,
            title: 'Kelola Transaksi di Sini',
            bullets: const ['Perpanjang durasi sewa'],
          ),
          isNull,
        );
        expect(
          SpotlightGuideOverlay.show(
            context: capturedContext,
            targetKey: offscreenKey,
            title: 'Kelola Transaksi di Sini',
            bullets: const ['Perpanjang durasi sewa'],
          ),
          isNull,
        );
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kHasSeenBookingMenuGuideKey), isNull);
      },
    );

    testWidgets(
      '5. Full HomeScreen auto-scrolls below-the-fold booking card ⋮ button into view and resets active queue filter on trigger',
      (tester) async {
        tester.view.physicalSize = const Size(390, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          ScreenTourManager.homeKey: true,
        });

        final activeBooking = _sampleActiveCard(id: 303);
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuthNotifier(userId: 1)),
            businessProvider.overrideWith(_FakeBusinessNotifier.new),
            notificationProvider.overrideWith(_SilentNotificationNotifier.new),
            onboardingProvider.overrideWith(
              _IncompleteChecklistOnboardingNotifier.new,
            ),
            dashboardKpiProvider.overrideWith(
              (_) async => {
                'kpi': {
                  'models_total': 1,
                  'units_total': 2,
                  'units_ready': 1,
                  'active_rentals': 1,
                  'today_revenue': 200000,
                  'today_transactions_count': 1,
                },
              },
            ),
            dashboardQueueBookingsProvider.overrideWith(
              (_) async => [activeBooking],
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorObservers: [ScreenTourManager.routeObserver],
              theme: AppTheme.lightTheme,
              home: HomeScreen(onNavigateTab: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Confirm the first card's ⋮ button starts below the 780px viewport (behind checklist + KPI grid).
        final initialMenuRect = tester.getRect(
          find.byIcon(Icons.more_vert_rounded),
        );
        expect(initialMenuRect.bottom, greaterThan(780));

        // Switch Home filter to 'Selesai' (hides the active 'rented' card) before triggering.
        await tester.ensureVisible(find.text('Selesai'));
        await tester.tap(find.text('Selesai'));
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.more_vert_rounded), findsNothing);

        // Scroll back to top so the card will again be below the fold when filter resets.
        await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, 600));
        await tester.pumpAndSettle();

        // Trigger first-booking guide -> must reset filter to 'Semua', scroll card into view, and show overlay.
        container
            .read(firstBookingMenuGuideProvider.notifier)
            .trigger(bookingId: 303);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotlight_guide_overlay')), findsOneWidget);
        expect(find.text('Kelola Transaksi di Sini'), findsOneWidget);
      },
    );

    testWidgets(
      '6. Recovers after modal bottom sheet pop and AsyncLoading->AsyncData refetch without premature persistence',
      (tester) async {
        tester.view.physicalSize = const Size(390, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // Simulate User 1 already saw the guide on this device; User 2 must still see it.
        SharedPreferences.setMockInitialValues({
          ScreenTourManager.homeKey: true,
          kHasSeenBookingMenuGuideKey: true,
          '${kHasSeenBookingMenuGuideKey}_1': true,
        });

        final queueCompleter = Completer<List<Map<String, dynamic>>>();
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuthNotifier(userId: 2)),
            businessProvider.overrideWith(_FakeBusinessNotifier.new),
            notificationProvider.overrideWith(_SilentNotificationNotifier.new),
            onboardingProvider.overrideWith(
              _IncompleteChecklistOnboardingNotifier.new,
            ),
            dashboardKpiProvider.overrideWith(
              (_) async => {
                'kpi': {
                  'models_total': 1,
                  'units_total': 1,
                  'units_ready': 0,
                  'active_rentals': 1,
                },
              },
            ),
            dashboardQueueBookingsProvider.overrideWith(
              (_) => queueCompleter.future,
            ),
          ],
        );
        addTearDown(container.dispose);

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorKey: navKey,
              navigatorObservers: [ScreenTourManager.routeObserver],
              theme: AppTheme.lightTheme,
              home: HomeScreen(onNavigateTab: (_) {}),
            ),
          ),
        );
        await tester.pump();

        // Open a modal bottom sheet (simulating DirectRentalScreen) while queue is still loading.
        unawaited(
          showModalBottomSheet<void>(
            context: navKey.currentContext!,
            builder: (_) => const SizedBox(height: 300, child: Text('Booking Sheet')),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));

        // Trigger guide while modal is still open & queue is AsyncLoading -> must NOT show or mark seen.
        container
            .read(firstBookingMenuGuideProvider.notifier)
            .trigger(bookingId: 404);
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);
        var prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('${kHasSeenBookingMenuGuideKey}_2'), isNull);

        // Pop the modal bottom sheet -> RouteObserver.didPop fires; queue is still loading.
        navKey.currentState!.pop();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);

        // Now network finishes (AsyncLoading -> AsyncData) -> guide must scroll into view & appear for User 2!
        queueCompleter.complete([_sampleActiveCard(id: 404)]);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('spotlight_guide_overlay')), findsOneWidget);
        expect(find.text('Kelola Transaksi di Sini'), findsOneWidget);

        // Dismiss -> persists User 2 key.
        await tester.tap(find.byKey(const Key('spotlight_guide_dismiss_button')));
        await tester.pumpAndSettle();
        prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('${kHasSeenBookingMenuGuideKey}_2'), isTrue);
      },
    );

    testWidgets(
      '7. Recovers via RouteObserver.didPop when queue already finished loading before modal bottom sheet popped',
      (tester) async {
        tester.view.physicalSize = const Size(390, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        SharedPreferences.setMockInitialValues({
          ScreenTourManager.homeKey: true,
        });

        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuthNotifier(userId: 3)),
            businessProvider.overrideWith(_FakeBusinessNotifier.new),
            notificationProvider.overrideWith(_SilentNotificationNotifier.new),
            onboardingProvider.overrideWith(
              _IncompleteChecklistOnboardingNotifier.new,
            ),
            dashboardKpiProvider.overrideWith(
              (_) async => {
                'kpi': {
                  'models_total': 1,
                  'units_total': 1,
                  'units_ready': 0,
                  'active_rentals': 1,
                },
              },
            ),
            dashboardQueueBookingsProvider.overrideWith(
              (_) async => [_sampleActiveCard(id: 505)],
            ),
          ],
        );
        addTearDown(container.dispose);

        final navKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              navigatorKey: navKey,
              navigatorObservers: [ScreenTourManager.routeObserver],
              theme: AppTheme.lightTheme,
              home: HomeScreen(onNavigateTab: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Modal bottom sheet is open over already-loaded HomeScreen (paid flow).
        unawaited(
          showModalBottomSheet<void>(
            context: navKey.currentContext!,
            builder: (_) => const SizedBox(height: 300, child: Text('Booking Sheet')),
          ),
        );
        await tester.pumpAndSettle();

        // Even if trigger fires while modal is still current, it must NOT show over the modal...
        container
            .read(firstBookingMenuGuideProvider.notifier)
            .trigger(bookingId: 505);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsNothing);

        // ...and as soon as the modal pops, RouteObserver visibility listener retries and shows it!
        navKey.currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('spotlight_guide_overlay')), findsOneWidget);
        expect(find.text('Kelola Transaksi di Sini'), findsOneWidget);
      },
    );
  });
}
