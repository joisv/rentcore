import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/constants/navigation_keys.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/presentation/login_screen.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/notifications/providers/notification_provider.dart';
import 'package:sewakasir/features/onboarding/presentation/business_setup_wizard_screen.dart';
import 'package:sewakasir/features/onboarding/presentation/feature_walkthrough_screen.dart';
import 'package:sewakasir/features/onboarding/presentation/intro_onboarding_screen.dart';
import 'package:sewakasir/main.dart';

class _StubGateNotificationNotifier extends NotificationNotifier {
  @override
  Future<void> fetchUnreadCountOnly() async {}

  @override
  Future<void> fetchNotifications({bool refresh = false}) async {}
}

class _FakeGateAuthRepository extends AuthRepository {
  Map<String, dynamic>? mockSessionData;
  final List<Map<String, dynamic>> createdBusinesses = [];

  _FakeGateAuthRepository({this.mockSessionData});

  @override
  Future<Map<String, dynamic>?> checkSession() async => mockSessionData;

  @override
  Future<List<dynamic>> fetchBusinesses() async {
    if (createdBusinesses.isNotEmpty) return createdBusinesses;
    final list = mockSessionData?['businesses'];
    if (list is List) return list;
    return [];
  }

  @override
  Future<Map<String, dynamic>> createBusiness({
    required String name,
    required String city,
    String? slug,
    String? address,
    String? phone,
    String? whatsappNumber,
    bool? isCatalogEnabled,
    String? catalogBio,
    String? nichePreset,
    List<String>? businessCategories,
    String? branchStructure,
    String? initialBranchName,
    String? initialBranchCode,
    int? pendingBusinessId,
  }) async {
    final created = {
      'id': 555,
      'name': name,
      'city': city,
      'phone': phone,
      'role': 'owner',
      'branches': [
        {
          'id': 666,
          'name': initialBranchName ?? '$name Pusat',
          'code': 'PST',
          'is_central': true,
        },
      ],
    };
    createdBusinesses
      ..clear()
      ..add(created);
    return created;
  }
}

class _FakeGateBookingRepository extends BookingRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchReadyAssets({int? branchId}) async =>
      [];
}

class _FakeGateAssetRepository extends AssetRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    int? branchId,
    String? status,
    int? categoryId,
    String? search,
    int page = 1,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => [];
}

List<dynamic> _dashboardOverrides(AuthRepository repo) => [
  authRepositoryProvider.overrideWithValue(repo),
  bookingRepositoryProvider.overrideWithValue(_FakeGateBookingRepository()),
  assetRepositoryProvider.overrideWithValue(_FakeGateAssetRepository()),
  dashboardKpiProvider.overrideWith((ref) => Future.value(<String, dynamic>{})),
  dashboardQueueBookingsProvider.overrideWith((ref) => Future.value([])),
  notificationProvider.overrideWith(_StubGateNotificationNotifier.new),
  closingSummaryProvider.overrideWith(
    (ref) => Future.value(<String, dynamic>{}),
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets(
    'Fresh install starts at IntroOnboardingScreen -> navigates to LoginScreen and remembers seen flag',
    (tester) async {
      final repo = _FakeGateAuthRepository(mockSessionData: null);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: AuthRoutingGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(IntroOnboardingScreen), findsOneWidget);
      expect(find.text('Katalog Mandiri'), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);

      // Step through slides 1 -> 4 then finish
      await tester.tap(find.byKey(const Key('intro_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Anti Bentrok'), findsOneWidget);

      await tester.tap(find.byKey(const Key('intro_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Keamanan Aset'), findsOneWidget);

      await tester.tap(find.byKey(const Key('intro_next_button')));
      await tester.pumpAndSettle();
      expect(find.text('Struk & Omzet'), findsOneWidget);

      await tester.tap(find.byKey(const Key('intro_email_cta_button')));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(IntroOnboardingScreen), findsNothing);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AuthRepository.introOnboardingSeenKey), isTrue);

      // Fresh app mount with persisted flag skips IntroOnboardingScreen straight to LoginScreen
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: AuthRoutingGate()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(IntroOnboardingScreen), findsNothing);
    },
  );

  testWidgets(
    'Logged-in user with incomplete setup (0 businesses) routes to BusinessSetupWizardScreen -> MainShellScreen on completion',
    (tester) async {
      final repo = _FakeGateAuthRepository(
        mockSessionData: {
          'user': {
            'id': 'owner-uuid-1',
            'name': 'Budi Owner',
            'email': 'owner@rentcore.id',
            'role': 'staff',
            'is_platform_admin': false,
          },
          'businesses': [],
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [..._dashboardOverrides(repo)],
          child: const MaterialApp(home: AuthRoutingGate()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(BusinessSetupWizardScreen), findsOneWidget);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(MainShellScreen), findsNothing);

      // Complete 2-step Onboarding Setup -> lands straight on MainShellScreen
      await tester.enterText(
        find.byKey(const Key('wizard_business_name_input')),
        'Lensa Nusantara Jember',
      );
      await tester.enterText(
        find.byKey(const Key('wizard_whatsapp_input')),
        '0812-3456-7890',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('wizard_next_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('wizard_finish_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(MainShellScreen), findsOneWidget);
      expect(find.byType(BusinessSetupWizardScreen), findsNothing);
      expect(find.byType(FeatureWalkthroughScreen), findsNothing);
    },
  );

  testWidgets(
    'Existing Closed Testing user (logged in with business, no intro/walkthrough flag) bypasses both onboarding screens straight to MainShellScreen',
    (tester) async {
      // Simulate Play Store update: neither intro nor walkthrough flag is set locally
      SharedPreferences.setMockInitialValues({});
      final repo = _FakeGateAuthRepository(
        mockSessionData: {
          'user': {
            'id': 'owner-uuid-3',
            'name': 'Ahmad Owner',
            'email': 'ahmad@rentcore.id',
            'role': 'owner',
            'is_platform_admin': false,
          },
          'businesses': [
            {
              'id': 101,
              'name': 'Skyrental Jember',
              'role': 'owner',
              'branches': [
                {
                  'id': 201,
                  'name': 'Cabang Utama',
                  'code': 'JBR',
                  'is_central': true,
                },
              ],
            },
          ],
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [..._dashboardOverrides(repo)],
          child: const MaterialApp(home: AuthRoutingGate()),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(MainShellScreen), findsOneWidget);
      expect(find.byType(IntroOnboardingScreen), findsNothing);
      expect(find.byType(BusinessSetupWizardScreen), findsNothing);
      expect(find.byType(FeatureWalkthroughScreen), findsNothing);
    },
  );

  testWidgets(
    'Logout goes straight to LoginScreen (never back to IntroOnboardingScreen)',
    (tester) async {
      final repo = _FakeGateAuthRepository(
        mockSessionData: {
          'user': {
            'id': 'owner-uuid-4',
            'name': 'Dina Owner',
            'email': 'dina@rentcore.id',
            'role': 'owner',
            'is_platform_admin': false,
          },
          'businesses': [
            {
              'id': 101,
              'name': 'Skyrental Jember',
              'role': 'owner',
              'branches': [
                {
                  'id': 201,
                  'name': 'Cabang Utama',
                  'code': 'JBR',
                  'is_central': true,
                },
              ],
            },
          ],
        },
      );

      final container = ProviderContainer(
        overrides: [..._dashboardOverrides(repo)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            home: const AuthRoutingGate(),
            routes: {'/login': (_) => const AuthRoutingGate()},
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(MainShellScreen), findsOneWidget);

      await container.read(authProvider.notifier).logout();
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(IntroOnboardingScreen), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(AuthRepository.introOnboardingSeenKey), isTrue);
    },
  );

  testWidgets(
    'IntroOnboardingScreen renders without overflow on 360x800, 390x844, and 768x1024',
    (tester) async {
      const viewports = [Size(360, 800), Size(390, 844), Size(768, 1024)];
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final size in viewports) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = (details) => errors.add(details);

        try {
          final repo = _FakeGateAuthRepository(mockSessionData: null);
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey(size),
              overrides: [authRepositoryProvider.overrideWithValue(repo)],
              child: const MaterialApp(home: IntroOnboardingScreen()),
            ),
          );
          await tester.pumpAndSettle();

          // Advance to final slide to also check Slide 4 CTA stack
          for (var i = 0; i < 3; i++) {
            await tester.tap(find.byKey(const Key('intro_next_button')));
            await tester.pumpAndSettle();
          }
          expect(find.text('Masuk dengan Google'), findsOneWidget);
          expect(find.text('Atau masuk dengan Email'), findsOneWidget);
        } finally {
          FlutterError.onError = prevOnError;
        }

        final overflows = errors
            .where((e) => e.toString().contains('overflowed'))
            .toList();
        expect(overflows, isEmpty, reason: 'Overflow on viewport $size');
      }
    },
  );
}
