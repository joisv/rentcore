import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/onboarding/presentation/business_setup_wizard_screen.dart';

class _FakeAuthRepository extends AuthRepository {
  Map<String, dynamic>? lastCreatedPayload;
  int createCalls = 0;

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
    createCalls++;
    lastCreatedPayload = {
      'id': pendingBusinessId ?? 777,
      'name': name,
      'slug': slug,
      'phone': phone,
      'whatsapp_number': whatsappNumber,
      'is_catalog_enabled': isCatalogEnabled,
      'catalog_bio': catalogBio,
      'city': city,
      'niche_preset': nichePreset,
      'branch_structure': branchStructure ?? 'single_location',
      'initial_branch_name': initialBranchName,
      'business_categories': businessCategories ?? [],
      'branches': [
        {
          'id': 888,
          'name': initialBranchName ?? '$name Pusat',
          'code': 'PST',
          'is_central': true,
        },
      ],
    };
    return lastCreatedPayload!;
  }

  @override
  Future<List<dynamic>> fetchBusinesses() async {
    if (lastCreatedPayload != null) {
      return [lastCreatedPayload!];
    }
    return [];
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'Wizard Step 1 validation requires >= 3 char store name and >= 8 digit WhatsApp, updates live slug preview',
    (tester) async {
      final fakeRepo = _FakeAuthRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: const MaterialApp(home: BusinessSetupWizardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ceritakan tentang toko rental Anda.'), findsOneWidget);

      final nextBtnFinder = find.byKey(const Key('wizard_next_button'));
      expect(tester.widget<ElevatedButton>(nextBtnFinder).onPressed, isNull);

      // Valid name alone (without WhatsApp) keeps button disabled
      await tester.enterText(
        find.byKey(const Key('wizard_business_name_input')),
        'Lensa Nusantara Jember',
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('192.168.1.101:8000/katalog/lensa-nusantara-jember'),
        findsOneWidget,
      );
      expect(tester.widget<ElevatedButton>(nextBtnFinder).onPressed, isNull);

      // Short WhatsApp keeps button disabled
      await tester.enterText(
        find.byKey(const Key('wizard_whatsapp_input')),
        '0812',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(nextBtnFinder).onPressed, isNull);

      // Valid WhatsApp enables Lanjut
      await tester.enterText(
        find.byKey(const Key('wizard_whatsapp_input')),
        '0812-3456-7890',
      );
      await tester.pumpAndSettle();
      expect(tester.widget<ElevatedButton>(nextBtnFinder).onPressed, isNotNull);
    },
  );

  testWidgets(
    'Wizard 2-step flow maps Stitch presets to valid backend preset keys and submits phone + city',
    (tester) async {
      final fakeRepo = _FakeAuthRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: const MaterialApp(home: BusinessSetupWizardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('wizard_business_name_input')),
        'Skyrental Jember',
      );
      await tester.enterText(
        find.byKey(const Key('wizard_whatsapp_input')),
        '0812-3456-7890',
      );
      await tester.enterText(
        find.byKey(const Key('wizard_city_input')),
        'Jember, Jawa Timur',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('wizard_next_button')));
      await tester.pumpAndSettle();

      expect(
        find.text('Jenis bisnis rental apa yang Anda jalankan?'),
        findsOneWidget,
      );
      expect(find.text('iPhone & Smartphone'), findsOneWidget);
      expect(find.text('Konsol Game (PS / Playbox)'), findsOneWidget);
      expect(find.text('Kamera & Multimedia'), findsOneWidget);
      expect(find.text('Kendaraan & Motor'), findsOneWidget);
      expect(find.text('Outdoor & Camping'), findsOneWidget);
      expect(find.text('Alat Pesta & Event'), findsOneWidget);
      expect(find.text('Pakaian & Kostum'), findsOneWidget);
      expect(find.text('Mulai Kosongan'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('wizard_preset_vehicle')),
      );
      await tester.tap(find.byKey(const Key('wizard_preset_vehicle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('wizard_finish_button')));
      await tester.pumpAndSettle();

      expect(fakeRepo.createCalls, 1);
      expect(fakeRepo.lastCreatedPayload?['name'], 'Skyrental Jember');
      expect(fakeRepo.lastCreatedPayload?['phone'], '0812-3456-7890');
      expect(fakeRepo.lastCreatedPayload?['city'], 'Jember, Jawa Timur');
      expect(
        fakeRepo.lastCreatedPayload?['initial_branch_name'],
        'Skyrental Jember Pusat',
      );
      expect(
        fakeRepo.lastCreatedPayload?['branch_structure'],
        'single_location',
      );
      expect(fakeRepo.lastCreatedPayload?['niche_preset'], 'vehicle');
      expect(
        fakeRepo.lastCreatedPayload?['business_categories'],
        contains('vehicle'),
      );
    },
  );

  testWidgets(
    'Wizard Step 2 "Lewati" action finishes setup with blank preset and empty categories',
    (tester) async {
      final fakeRepo = _FakeAuthRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
          child: const MaterialApp(home: BusinessSetupWizardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('wizard_business_name_input')),
        'Rental Express',
      );
      await tester.enterText(
        find.byKey(const Key('wizard_whatsapp_input')),
        '081234567890',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('wizard_next_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('wizard_skip_button')));
      await tester.pumpAndSettle();

      expect(fakeRepo.createCalls, 1);
      expect(fakeRepo.lastCreatedPayload?['name'], 'Rental Express');
      expect(fakeRepo.lastCreatedPayload?['niche_preset'], 'blank');
      expect(fakeRepo.lastCreatedPayload?['business_categories'], isEmpty);
    },
  );

  testWidgets(
    'Wizard renders both steps with zero overflow on 360x800, 390x844, and 768x1024 and maps outdoor -> outdoor_camping',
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

        final fakeRepo = _FakeAuthRepository();
        try {
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey(size),
              overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
              child: const MaterialApp(home: BusinessSetupWizardScreen()),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('wizard_business_name_input')),
            'Nusantara Rental',
          );
          await tester.enterText(
            find.byKey(const Key('wizard_whatsapp_input')),
            '081234567890',
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('wizard_next_button')));
          await tester.pumpAndSettle();

          final outdoorCard = find.byKey(const Key('wizard_preset_outdoor'));
          await tester.ensureVisible(outdoorCard);
          await tester.tap(outdoorCard);
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('wizard_finish_button')));
          await tester.pumpAndSettle();

          expect(fakeRepo.lastCreatedPayload?['niche_preset'], 'outdoor_camping');
        } finally {
          FlutterError.onError = prevOnError;
        }

        final overflowErrors = errors
            .where((e) => e.toString().contains('overflowed'))
            .toList();
        expect(overflowErrors, isEmpty, reason: 'Overflow on viewport $size');
      }
    },
  );
}
