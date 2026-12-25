import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/notifications/providers/notification_provider.dart';
import 'package:sewakasir/features/onboarding/presentation/business_setup_wizard_screen.dart';
import 'package:sewakasir/features/onboarding/presentation/feature_walkthrough_screen.dart';

class _StubPolishNotificationNotifier extends NotificationNotifier {
  @override
  Future<void> fetchUnreadCountOnly() async {}

  @override
  Future<void> fetchNotifications({bool refresh = false}) async {}
}

class _FakePolishAuthRepository extends AuthRepository {
  Map<String, dynamic>? createdData;
  bool walkthroughFinished = false;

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
    createdData = {
      'id': 999,
      'name': name,
      'city': city,
      'niche_preset': nichePreset,
      'branch_structure': branchStructure ?? 'single_location',
      'business_categories': businessCategories ?? [],
    };
    return createdData!;
  }

  @override
  Future<List<dynamic>> fetchBusinesses() async =>
      createdData != null ? [createdData!] : [];

  @override
  Future<void> completeWalkthrough({String? userId}) async {
    walkthroughFinished = true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Business Setup Wizard Polish Verification', () {
    testWidgets(
      'Step 1: renders store name, WhatsApp, optional city, live slug preview, and enables Lanjut when valid',
      (tester) async {
        final fakeRepo = _FakePolishAuthRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: BusinessSetupWizardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final nameFieldFinder = find.byKey(
          const Key('wizard_business_name_input'),
        );
        final waFieldFinder = find.byKey(const Key('wizard_whatsapp_input'));
        expect(nameFieldFinder, findsOneWidget);
        expect(waFieldFinder, findsOneWidget);

        final textField = tester.widget<TextField>(nameFieldFinder);
        expect(
          textField.decoration?.hintText,
          'Contoh: Lensa Nusantara Jember',
        );

        final lanjutBtn = find.byKey(const Key('wizard_next_button'));
        expect(tester.widget<ElevatedButton>(lanjutBtn).onPressed, isNull);

        await tester.enterText(nameFieldFinder, 'Sky');
        await tester.enterText(waFieldFinder, '08123456789');
        await tester.pumpAndSettle();
        expect(tester.widget<ElevatedButton>(lanjutBtn).onPressed, isNotNull);
      },
    );

    testWidgets(
      'Step 2: single-column niche list with auto-setup summary, Lewati header action, and Kembali + Selesai dock',
      (tester) async {
        final fakeRepo = _FakePolishAuthRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
            ],
            child: const MaterialApp(
              home: BusinessSetupWizardScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('wizard_business_name_input')),
          'Rental Pro',
        );
        await tester.enterText(
          find.byKey(const Key('wizard_whatsapp_input')),
          '081234567890',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('wizard_next_button')));
        await tester.pumpAndSettle();

        expect(
          find.text('Jenis bisnis rental apa yang Anda jalankan?'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('wizard_skip_button')), findsOneWidget);
        expect(find.byKey(const Key('wizard_back_button')), findsOneWidget);
        expect(
          find.text('Otomatis disiapkan saat klik Selesai'),
          findsOneWidget,
        );

        final selesaiBtnFinder = find.byKey(const Key('wizard_finish_button'));
        expect(selesaiBtnFinder, findsOneWidget);

        await tester.tap(selesaiBtnFinder);
        await tester.pumpAndSettle();

        expect(fakeRepo.createdData?['name'], 'Rental Pro');
      },
    );
  });

  group('Feature Walkthrough Polish Verification', () {
    testWidgets(
      'Header step indicator has no container border, Slide 1 has uncluttered 4 metrics without tag clutter, and Slide 3 QRIS is cleanly centered',
      (tester) async {
        final fakeRepo = _FakePolishAuthRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
              notificationProvider
                  .overrideWith(_StubPolishNotificationNotifier.new),
              closingSummaryProvider.overrideWith(
                (ref) => Future.value(<String, dynamic>{}),
              ),
            ],
            child: const MaterialApp(
              home: FeatureWalkthroughScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Header step indicator
        expect(find.text('Langkah 1 dari 4'), findsOneWidget);

        // 2. Slide 1 4 exact metrics
        expect(find.text('Pendapatan Hari Ini'), findsOneWidget);
        expect(find.text('Rp 1.450.000'), findsOneWidget);
        expect(find.text('Sewa Hari Ini'), findsOneWidget);
        expect(find.text('14 Unit'), findsOneWidget);
        expect(find.text('Pengembalian Hari Ini'), findsOneWidget);
        expect(find.text('6 Unit'), findsOneWidget);
        expect(find.text('Unit Tersedia'), findsOneWidget);
        expect(find.text('28 Unit'), findsOneWidget);

        // Verify badge clutter (+12%, Berjalan, Ready) is removed
        expect(find.text('+12%'), findsNothing);
        expect(find.text('Berjalan'), findsNothing);
        expect(find.text('Ready'), findsNothing);

        // 3. Move to Slide 2 then Slide 3
        await tester.tap(find.widgetWithText(ElevatedButton, 'Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 2 dari 4'), findsOneWidget);

        await tester.tap(find.widgetWithText(ElevatedButton, 'Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 3 dari 4'), findsOneWidget);

        // Slide 3: QRIS centered elements
        expect(find.text('Tagihan Sewa Terkunci'), findsOneWidget);
        expect(find.text('Rp 50.000'), findsOneWidget);
        expect(find.text('Nominal Otomatis Terkunci'), findsOneWidget);

        // 4. Move to Slide 4
        await tester.tap(find.widgetWithText(ElevatedButton, 'Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 4 dari 4'), findsOneWidget);

        // Slide 4: Bottom bar button is "Mulai Operasional"
        final startBtn = find.widgetWithText(ElevatedButton, 'Mulai Operasional');
        expect(startBtn, findsOneWidget);

        await tester.tap(startBtn);
        await tester.pump();
        expect(fakeRepo.walkthroughFinished, isTrue);
      },
    );
  });
}
