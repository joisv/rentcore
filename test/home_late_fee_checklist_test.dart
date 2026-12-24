import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/home/presentation/home_screen.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/notifications/providers/notification_provider.dart';
import 'package:sewakasir/features/onboarding/providers/onboarding_provider.dart';

class _TestAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
    user: {'id': 'u-1', 'name': 'Owner Test', 'role': 'owner'},
    isAuthenticated: true,
  );
}

class _TestNotificationNotifier extends NotificationNotifier {
  @override
  NotificationState build() => const NotificationState();

  @override
  Future<void> fetchUnreadCountOnly() async {}
}

class _TestOnboardingNotifier extends OnboardingNotifier {
  @override
  OnboardingState build() => const OnboardingState(
    isChecklistCompleted: false,
    isChecklistDismissed: false,
    isLoading: false,
  );
}

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  final BusinessState? refreshed;
  int refreshCalls = 0;

  _TestBusinessNotifier(this._initial, {this.refreshed});

  @override
  BusinessState build() => _initial;

  @override
  Future<void> refresh() async {
    refreshCalls++;
    final refreshedState = refreshed;
    if (refreshedState != null) {
      state = refreshedState;
    }
  }
}

class _FakeAuthRepository extends AuthRepository {
  Map<String, dynamic>? lastPayload;

  @override
  Future<Map<String, dynamic>> updateBusiness(
    int businessId,
    Map<String, dynamic> payload,
  ) async {
    lastPayload = Map<String, dynamic>.from(payload);
    return {'id': businessId, ...payload};
  }
}

BusinessState _buildBusinessState({
  int businessId = 1,
  required String role,
  dynamic defaultHourlyLateFee,
  dynamic lateFeeDefaultRate,
}) {
  final biz = <String, dynamic>{
    'id': businessId,
    'name': 'Test Production',
    'role': role,
    'default_hourly_late_fee': defaultHourlyLateFee,
    'late_fee_default_rate': lateFeeDefaultRate,
    'branches': [
      {'id': 1, 'name': 'Pusat', 'is_central': true},
    ],
  };
  return BusinessState(
    activeBusinessId: businessId,
    activeBusinessName: 'Test Production',
    activeBranchId: 1,
    activeBranchName: 'Pusat',
    businesses: [biz],
  );
}

Widget _buildHomeHarness({
  Key? scopeKey,
  required _TestBusinessNotifier businessNotifier,
  _FakeAuthRepository? authRepo,
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: [
      authProvider.overrideWith(_TestAuthNotifier.new),
      if (authRepo != null) authRepositoryProvider.overrideWithValue(authRepo),
      businessProvider.overrideWith(() => businessNotifier),
      notificationProvider.overrideWith(_TestNotificationNotifier.new),
      onboardingProvider.overrideWith(_TestOnboardingNotifier.new),
      dashboardKpiProvider.overrideWith(
        (ref) async => {
          'kpi': {'units_total': 2, 'models_total': 1, 'units_available': 2},
          'summary': {'today_revenue': 0},
        },
      ),
      dashboardQueueBookingsProvider.overrideWith((ref) async => const []),
    ],
    child: MaterialApp(home: HomeScreen(onNavigateTab: (_) {})),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'has_completed_home_spotlight_tour': true,
    });
  });

  testWidgets(
    'HomeScreen renders 4-item setup checklist instead of standalone late-fee card and refreshes after saving',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final authRepo = _FakeAuthRepository();
      final ownerNotifier = _TestBusinessNotifier(
        _buildBusinessState(
          businessId: 7,
          role: 'owner',
          defaultHourlyLateFee: 0,
          lateFeeDefaultRate: 0,
        ),
        refreshed: _buildBusinessState(
          businessId: 7,
          role: 'owner',
          defaultHourlyLateFee: 15000,
          lateFeeDefaultRate: 15000,
        ),
      );

      await tester.pumpWidget(
        _buildHomeHarness(
          businessNotifier: ownerNotifier,
          authRepo: authRepo,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('late_fee_setup_card')), findsNothing);
      expect(find.text('Persiapan Toko'), findsNothing);

      expect(find.byKey(const Key('owner_setup_checklist_card')), findsOneWidget);
      expect(find.text('Panduan Persiapan Toko'), findsOneWidget);
      expect(find.text('2 dari 4 langkah selesai'), findsOneWidget);
      expect(find.text('Buat Model & Tarif Pertama'), findsOneWidget);
      expect(find.text('Daftarkan Unit Fisik Pertama'), findsOneWidget);
      expect(find.text('Atur Metode Pembayaran / QRIS'), findsOneWidget);
      expect(find.text('Atur Denda Keterlambatan'), findsOneWidget);
      expect(
        find.text(
          'Saat ini Rp 0/jam. Atur tarif agar denda unit telat terhitung otomatis.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.text('Atur Denda Keterlambatan')).style?.decoration,
        TextDecoration.none,
      );

      await tester.tap(find.byKey(const Key('checklist_step_late_fee')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('late_fee_policy_bottom_sheet')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const Key('late_fee_default_rate_input')),
        '15000',
      );
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(const Key('late_fee_save_button'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(authRepo.lastPayload?['default_hourly_late_fee'], 15000.0);
      expect(ownerNotifier.refreshCalls, greaterThanOrEqualTo(1));
      expect(find.text('3 dari 4 langkah selesai'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Atur Denda Keterlambatan')).style?.decoration,
        TextDecoration.lineThrough,
      );
    },
  );

  testWidgets('Staff does not see setup checklist or standalone late-fee card', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final staffNotifier = _TestBusinessNotifier(
      _buildBusinessState(
        businessId: 9,
        role: 'staff',
        defaultHourlyLateFee: 0,
      ),
    );

    await tester.pumpWidget(
      _buildHomeHarness(businessNotifier: staffNotifier),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('late_fee_setup_card')), findsNothing);
    expect(find.byKey(const Key('owner_setup_checklist_card')), findsNothing);
    expect(find.text('Panduan Persiapan Toko'), findsNothing);
    expect(find.text('Atur Denda Keterlambatan'), findsNothing);
  });

  testWidgets(
    'Owner with default_hourly_late_fee > 0 sees late-fee checklist item marked complete',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final configuredNotifier = _TestBusinessNotifier(
        _buildBusinessState(
          businessId: 10,
          role: 'owner',
          defaultHourlyLateFee: 15000,
          lateFeeDefaultRate: 15000,
        ),
      );

      await tester.pumpWidget(
        _buildHomeHarness(businessNotifier: configuredNotifier),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('late_fee_setup_card')), findsNothing);
      expect(find.text('3 dari 4 langkah selesai'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Atur Denda Keterlambatan')).style?.decoration,
        TextDecoration.lineThrough,
      );
    },
  );
}
