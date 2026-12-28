import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/config/app_config.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/utils/catalog_helper.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/onboarding/presentation/business_setup_wizard_screen.dart';
import 'package:sewakasir/features/organization/presentation/web_catalog_settings_screen.dart';

class _StaticAuthNotifier extends AuthNotifier {
  final AuthState _state;
  _StaticAuthNotifier(this._state);

  @override
  AuthState build() => _state;
}

class _FakeCatalogAuthRepository extends AuthRepository {
  Future<CatalogSlugCheckResult> Function(String slug, int? businessId)?
      onCheckSlug;
  Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)?
      onCreateBusiness;
  Future<Map<String, dynamic>> Function(
    int businessId,
    Map<String, dynamic> payload,
  )? onUpdateBusiness;

  final List<String> checkedSlugs = [];
  Map<String, dynamic>? lastCreatePayload;
  Map<String, dynamic>? lastUpdatePayload;
  int updateCalls = 0;

  @override
  Future<CatalogSlugCheckResult> checkCatalogSlug(
    String slug, {
    int? businessId,
  }) async {
    checkedSlugs.add(slug);
    if (onCheckSlug != null) return onCheckSlug!(slug, businessId);
    return CatalogSlugCheckResult(
      available: true,
      slug: slug,
      previewUrl: CatalogHelper.buildFallbackUrl(slug),
    );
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
    final payload = {
      'name': name,
      'slug': slug,
      'city': city,
      'phone': phone,
      'whatsapp_number': whatsappNumber,
      'is_catalog_enabled': isCatalogEnabled,
      'catalog_bio': catalogBio,
      'niche_preset': nichePreset,
      'branch_structure': branchStructure,
      'initial_branch_name': initialBranchName,
      'business_categories': businessCategories,
    };
    lastCreatePayload = payload;
    if (onCreateBusiness != null) return onCreateBusiness!(payload);
    return {
      'id': 901,
      ...payload,
      'role': 'owner',
      'catalog_url': CatalogHelper.buildFallbackUrl(slug ?? 'toko-rental'),
      'branches': [
        {
          'id': 902,
          'name': initialBranchName ?? '$name Pusat',
          'code': 'PST',
          'is_central': true,
        },
      ],
    };
  }

  @override
  Future<List<dynamic>> fetchBusinesses() async {
    if (lastCreatePayload != null) {
      return [
        {
          'id': 901,
          ...lastCreatePayload!,
          'role': 'owner',
          'branches': [
            {'id': 902, 'name': 'Pusat', 'is_central': true},
          ],
        },
      ];
    }
    return [];
  }

  @override
  Future<Map<String, dynamic>> updateBusiness(
    int businessId,
    Map<String, dynamic> payload,
  ) async {
    updateCalls++;
    lastUpdatePayload = Map<String, dynamic>.from(payload);
    if (onUpdateBusiness != null) return onUpdateBusiness!(businessId, payload);
    return {
      'id': businessId,
      'name': 'Lensa Nusantara',
      'slug': payload['slug'] ?? 'lensa-nusantara',
      'whatsapp_number': payload['whatsapp_number'],
      'is_catalog_enabled': payload['is_catalog_enabled'] ?? false,
      'catalog_bio': payload['catalog_bio'],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CatalogHelper & BusinessState catalog parsing', () {
    test('formats slugs matching backend rules and validates Indonesian WhatsApp numbers', () {
      expect(
        CatalogHelper.formatSlug('  Lensa Nusantara -- Jember!! '),
        'lensa-nusantara-jember',
      );
      expect(CatalogHelper.formatSlug('---abc---'), 'abc');
      expect(CatalogHelper.formatSlug('a' * 50).length, 40);
      expect(CatalogHelper.isValidSlugFormat('ab'), isFalse);
      expect(CatalogHelper.isValidSlugFormat('lensa-24'), isTrue);
      expect(CatalogHelper.isValidSlugFormat('lensa--24'), isFalse);

      expect(CatalogHelper.normalizeWhatsApp('0812-3456-7890'), '6281234567890');
      expect(CatalogHelper.normalizeWhatsApp('812 3456 7890'), '6281234567890');
      expect(CatalogHelper.normalizeWhatsApp('+62 812-3456-7890'), '6281234567890');
      expect(CatalogHelper.normalizeWhatsApp('6281234567890'), '6281234567890');
      expect(CatalogHelper.normalizeWhatsApp('0812abc'), isNull);
      expect(CatalogHelper.normalizeWhatsApp('08123'), isNull);
      expect(CatalogHelper.validateWhatsApp('', required: false), isNull);
      expect(CatalogHelper.validateWhatsApp('', required: true), isNotNull);
      expect(CatalogHelper.validateWhatsApp('081234567890', required: true), isNull);
    });

    test('BusinessState parses catalog fields and falls back safely when omitted', () {
      const fullState = BusinessState(
        activeBusinessId: 10,
        activeBusinessName: 'Lensa Nusantara',
        businesses: [
          {
            'id': 10,
            'name': 'Lensa Nusantara',
            'slug': 'lensa-nusantara',
            'catalog_url': 'https://sewakasir.online/katalog/lensa-nusantara',
            'is_catalog_enabled': true,
            'whatsapp_number': '6281234567890',
            'catalog_bio': 'Buka tiap hari 08.00-21.00',
            'role': 'owner',
          },
        ],
      );
      expect(fullState.activeBusinessSlug, 'lensa-nusantara');
      expect(
        fullState.catalogUrl,
        'https://sewakasir.online/katalog/lensa-nusantara',
      );
      expect(fullState.isCatalogEnabled, isTrue);
      expect(fullState.whatsappNumber, '6281234567890');
      expect(fullState.catalogBio, 'Buka tiap hari 08.00-21.00');

      const legacyState = BusinessState(
        activeBusinessId: 11,
        activeBusinessName: 'Legacy Shop',
        businesses: [
          {
            'id': 11,
            'name': 'Legacy Shop',
            'slug': 'legacy-shop',
            'role': 'owner',
          },
        ],
      );
      expect(
        legacyState.catalogUrl,
        'http://192.168.1.101:8000/katalog/legacy-shop',
      );
      expect(legacyState.isCatalogEnabled, isFalse);
      expect(legacyState.whatsappNumber, isNull);
      expect(legacyState.catalogBio, isNull);
    });

    test('CatalogHelper resolves local 192.168.1.101:8000 in dev and sewakasir.online in prod', () {
      addTearDown(() => AppConfig.debugEnvironmentOverride = null);

      AppConfig.debugEnvironmentOverride = AppEnvironment.development;
      expect(CatalogHelper.defaultBaseUrl, 'http://192.168.1.101:8000/katalog');
      expect(CatalogHelper.displayBasePrefix, '192.168.1.101:8000/katalog/');
      expect(
        CatalogHelper.buildFallbackUrl('toko-kamera'),
        'http://192.168.1.101:8000/katalog/toko-kamera',
      );
      expect(
        CatalogHelper.resolveCatalogUrl('http://localhost:8000/katalog/toko-kamera'),
        'http://192.168.1.101:8000/katalog/toko-kamera',
      );

      AppConfig.debugEnvironmentOverride = AppEnvironment.production;
      expect(CatalogHelper.defaultBaseUrl, 'https://sewakasir.online/katalog');
      expect(CatalogHelper.displayBasePrefix, 'sewakasir.online/katalog/');
      expect(
        CatalogHelper.buildFallbackUrl('toko-kamera'),
        'https://sewakasir.online/katalog/toko-kamera',
      );
      expect(
        CatalogHelper.resolveCatalogUrl('http://127.0.0.1:8000/katalog/toko-kamera'),
        'https://sewakasir.online/katalog/toko-kamera',
      );
    });
  });

  group('Onboarding Setup: debounced check-slug, stale guard, suggestion chip & submit', () {
    testWidgets(
      'guards against stale responses, applies suggestion chip, and submits slug + whatsapp_number + is_catalog_enabled',
      (tester) async {
        final slowFirstCompleter = Completer<CatalogSlugCheckResult>();
        final fakeRepo = _FakeCatalogAuthRepository()
          ..onCheckSlug = (slug, bizId) {
            if (slug == 'lensa-lama') {
              return slowFirstCompleter.future;
            }
            if (slug == 'lensa-baru') {
              return Future.value(
                const CatalogSlugCheckResult(
                  available: false,
                  slug: 'lensa-baru',
                  reason: 'Slug sudah digunakan oleh bisnis lain.',
                  suggestion: 'lensa-baru-2',
                  previewUrl: 'https://sewakasir.online/katalog/lensa-baru-2',
                ),
              );
            }
            return Future.value(
              CatalogSlugCheckResult(
                available: true,
                slug: slug,
                previewUrl: 'https://sewakasir.online/katalog/$slug',
              ),
            );
          };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
            child: const MaterialApp(home: BusinessSetupWizardScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Pre-checked catalog switch is ON by default
        final catalogSwitch = tester.widget<Switch>(
          find.byKey(const Key('wizard_catalog_enabled_switch')),
        );
        expect(catalogSwitch.value, isTrue);

        // Type first name -> debounce triggers slow check for 'lensa-lama'
        await tester.enterText(
          find.byKey(const Key('wizard_business_name_input')),
          'Lensa Lama',
        );
        await tester.pump(const Duration(milliseconds: 450));
        expect(fakeRepo.checkedSlugs, contains('lensa-lama'));

        // Quickly type second name before first completes -> triggers fast 'lensa-baru'
        await tester.enterText(
          find.byKey(const Key('wizard_business_name_input')),
          'Lensa Baru',
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();

        expect(
          find.text('Slug sudah digunakan oleh bisnis lain.'),
          findsOneWidget,
        );
        expect(find.text('Pakai: lensa-baru-2'), findsOneWidget);

        // Now complete the stale first response claiming 'available: true' — must be ignored!
        slowFirstCompleter.complete(
          const CatalogSlugCheckResult(
            available: true,
            slug: 'lensa-lama',
            previewUrl: 'https://sewakasir.online/katalog/lensa-lama',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('wizard_slug_status_available')), findsNothing);
        expect(find.text('Pakai: lensa-baru-2'), findsOneWidget);

        // Tap suggestion chip -> updates slug and checks immediately -> available
        await tester.ensureVisible(
          find.byKey(const Key('wizard_slug_suggestion_chip')),
        );
        await tester.tap(find.byKey(const Key('wizard_slug_suggestion_chip')));
        await tester.pumpAndSettle();

        expect(find.text('Tautan tersedia'), findsOneWidget);
        expect(
          find.textContaining('sewakasir.online/katalog/lensa-baru-2'),
          findsOneWidget,
        );

        // Fill WhatsApp and submit both steps
        await tester.enterText(
          find.byKey(const Key('wizard_whatsapp_input')),
          '0812-3456-7890',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('wizard_next_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('wizard_finish_button')));
        await tester.pumpAndSettle();

        expect(fakeRepo.lastCreatePayload?['slug'], 'lensa-baru-2');
        expect(fakeRepo.lastCreatePayload?['whatsapp_number'], '6281234567890');
        expect(fakeRepo.lastCreatePayload?['is_catalog_enabled'], isTrue);
      },
    );

    testWidgets(
      'maps 422 slug/whatsapp_number validation errors back to Step 1 fields',
      (tester) async {
        final fakeRepo = _FakeCatalogAuthRepository()
          ..onCreateBusiness = (_) async {
            throw const ApiException(
              statusCode: 422,
              message: 'Validasi gagal.',
              validationErrors: {
                'slug': ['Slug sudah dipakai bisnis lain.'],
                'whatsapp_number': ['Nomor WhatsApp tidak valid.'],
              },
            );
          };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(fakeRepo)],
            child: const MaterialApp(home: BusinessSetupWizardScreen()),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('wizard_business_name_input')),
          'Toko Kamera',
        );
        await tester.enterText(
          find.byKey(const Key('wizard_whatsapp_input')),
          '081234567890',
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('wizard_next_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('wizard_finish_button')));
        await tester.pumpAndSettle();

        // Returned to Step 1 with field-level errors visible
        expect(find.text('Slug sudah dipakai bisnis lain.'), findsOneWidget);
        expect(find.text('Nomor WhatsApp tidak valid.'), findsOneWidget);
      },
    );
  });

  group('WebCatalogSettingsScreen: RBAC, edit/save, link-break dialog, WA warning, copy & responsive', () {
    Widget buildCatalogApp({
      required ProviderContainer container,
      Future<bool> Function(Uri uri)? urlLauncher,
      Future<void> Function(String text)? shareHandler,
    }) {
      return UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: WebCatalogSettingsScreen(
            urlLauncher: urlLauncher,
            shareHandler: shareHandler,
          ),
        ),
      );
    }

    testWidgets(
      'Owner edits bio/WA/toggle -> calls PUT /businesses/{id} -> updates businessProvider immediately and copies exact catalog_url',
      (tester) async {
        String? copiedText;
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedText = (call.arguments as Map)['text']?.toString();
            }
            return null;
          },
        );
        addTearDown(() {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          );
        });

        final fakeRepo = _FakeCatalogAuthRepository();
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeRepo),
            authProvider.overrideWith(
              () => _StaticAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  user: {'id': 'u-1', 'name': 'Owner', 'role': 'owner'},
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(businessProvider.notifier).loadInitialContext(
          preloadedBusinesses: [
            {
              'id': 50,
              'name': 'Lensa Nusantara',
              'slug': 'lensa-nusantara',
              'catalog_url': 'https://sewakasir.online/katalog/lensa-nusantara',
              'is_catalog_enabled': false,
              'whatsapp_number': null,
              'catalog_bio': null,
              'role': 'owner',
              'branches': [
                {'id': 501, 'name': 'Pusat', 'is_central': true},
              ],
            },
          ],
        );

        await tester.pumpWidget(buildCatalogApp(container: container));
        await tester.pumpAndSettle();

        // Copy link copies exact catalog_url
        await tester.tap(find.byKey(const Key('catalog_copy_link_button')));
        await tester.pumpAndSettle();
        expect(copiedText, 'https://sewakasir.online/katalog/lensa-nusantara');

        // Enabling catalog without WA shows amber warning
        await tester.tap(find.byKey(const Key('catalog_enabled_switch')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('catalog_missing_wa_warning')),
          findsOneWidget,
        );

        // Enter WA & Bio -> warning disappears, Save calls PUT and updates businessProvider
        await tester.enterText(
          find.byKey(const Key('catalog_whatsapp_input')),
          '0812-3456-7890',
        );
        await tester.enterText(
          find.byKey(const Key('catalog_bio_input')),
          'Buka tiap hari 08.00–21.00. Syarat KTP/SIM.',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('catalog_missing_wa_warning')),
          findsNothing,
        );

        await tester.tap(find.byKey(const Key('catalog_save_button')));
        await tester.pumpAndSettle();

        expect(fakeRepo.updateCalls, 1);
        expect(fakeRepo.lastUpdatePayload?['is_catalog_enabled'], isTrue);
        expect(fakeRepo.lastUpdatePayload?['whatsapp_number'], '6281234567890');
        expect(
          fakeRepo.lastUpdatePayload?['catalog_bio'],
          'Buka tiap hari 08.00–21.00. Syarat KTP/SIM.',
        );
        expect(fakeRepo.lastUpdatePayload?.containsKey('slug'), isFalse);

        final updatedState = container.read(businessProvider);
        expect(updatedState.isCatalogEnabled, isTrue);
        expect(updatedState.whatsappNumber, '6281234567890');
        expect(
          updatedState.catalogBio,
          'Buka tiap hari 08.00–21.00. Syarat KTP/SIM.',
        );
      },
    );

    testWidgets(
      'Changing active slug shows confirmation dialog before saving and updates catalogUrl on confirm',
      (tester) async {
        final fakeRepo = _FakeCatalogAuthRepository();
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeRepo),
            authProvider.overrideWith(
              () => _StaticAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  user: {'id': 'u-1', 'name': 'Owner', 'role': 'owner'},
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(businessProvider.notifier).loadInitialContext(
          preloadedBusinesses: [
            {
              'id': 50,
              'name': 'Lensa Nusantara',
              'slug': 'lensa-lama',
              'catalog_url': 'https://sewakasir.online/katalog/lensa-lama',
              'is_catalog_enabled': true,
              'whatsapp_number': '6281234567890',
              'role': 'owner',
              'branches': [
                {'id': 501, 'name': 'Pusat', 'is_central': true},
              ],
            },
          ],
        );

        await tester.pumpWidget(buildCatalogApp(container: container));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('catalog_slug_input')),
          'lensa-baru',
        );
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(find.text('Tautan tersedia'), findsOneWidget);

        // Tap Save -> confirmation dialog appears; tapping Batal cancels save
        await tester.tap(find.byKey(const Key('catalog_save_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('catalog_slug_change_dialog')),
          findsOneWidget,
        );
        expect(
          find.text('Tautan katalog lama tidak akan bisa dibuka lagi setelah diubah.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();
        expect(fakeRepo.updateCalls, 0);

        // Tap Save again -> confirm -> PUT fires and updates catalogUrl immediately
        await tester.tap(find.byKey(const Key('catalog_save_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('catalog_confirm_slug_change_button')),
        );
        await tester.pumpAndSettle();

        expect(fakeRepo.updateCalls, 1);
        expect(fakeRepo.lastUpdatePayload?['slug'], 'lensa-baru');
        expect(
          container.read(businessProvider).catalogUrl,
          'http://192.168.1.101:8000/katalog/lensa-baru',
        );
      },
    );

    testWidgets(
      'Branch-restricted admin and cashier see read-only view with no editable fields or save button',
      (tester) async {
        final fakeRepo = _FakeCatalogAuthRepository();

        // 1. Branch-restricted admin (assigned 1 of 2 branches)
        final adminContainer = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeRepo),
            authProvider.overrideWith(
              () => _StaticAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  user: {
                    'id': 'u-admin',
                    'name': 'Branch Admin',
                    'role': 'admin',
                  },
                ),
              ),
            ),
          ],
        );
        addTearDown(adminContainer.dispose);

        await adminContainer.read(businessProvider.notifier).loadInitialContext(
          preloadedBusinesses: [
            {
              'id': 50,
              'name': 'Lensa Nusantara',
              'slug': 'lensa-nusantara',
              'catalog_url': 'https://sewakasir.online/katalog/lensa-nusantara',
              'is_catalog_enabled': true,
              'role': 'admin',
              'active_branch_count': 2,
              'branches': [
                {'id': 501, 'name': 'Cabang 1', 'is_central': false},
              ],
            },
          ],
        );

        await tester.pumpWidget(buildCatalogApp(container: adminContainer));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('catalog_readonly_notice')), findsOneWidget);
        expect(find.byKey(const Key('catalog_copy_link_button')), findsOneWidget);
        expect(find.byKey(const Key('catalog_open_preview_button')), findsOneWidget);
        expect(find.byKey(const Key('catalog_slug_input')), findsNothing);
        expect(find.byKey(const Key('catalog_save_button')), findsNothing);

        // 2. Cashier / staff
        final staffContainer = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeRepo),
            authProvider.overrideWith(
              () => _StaticAuthNotifier(
                const AuthState(
                  isAuthenticated: true,
                  user: {'id': 'u-staff', 'name': 'Kasir', 'role': 'staff'},
                ),
              ),
            ),
          ],
        );
        addTearDown(staffContainer.dispose);

        await staffContainer.read(businessProvider.notifier).loadInitialContext(
          preloadedBusinesses: [
            {
              'id': 50,
              'name': 'Lensa Nusantara',
              'slug': 'lensa-nusantara',
              'catalog_url': 'https://sewakasir.online/katalog/lensa-nusantara',
              'is_catalog_enabled': true,
              'role': 'staff',
              'branches': [
                {'id': 501, 'name': 'Pusat', 'is_central': true},
              ],
            },
          ],
        );

        await tester.pumpWidget(
          KeyedSubtree(
            key: const ValueKey('staff_view'),
            child: buildCatalogApp(container: staffContainer),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('catalog_readonly_notice')), findsOneWidget);
        expect(find.byKey(const Key('catalog_save_button')), findsNothing);
      },
    );

    testWidgets(
      'WebCatalogSettingsScreen renders without overflow on 360x800 and 768x1024',
      (tester) async {
        const viewports = [Size(360, 800), Size(768, 1024)];
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final size in viewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          final errors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) => errors.add(details);

          final fakeRepo = _FakeCatalogAuthRepository();
          final container = ProviderContainer(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
              authProvider.overrideWith(
                () => _StaticAuthNotifier(
                  const AuthState(
                    isAuthenticated: true,
                    user: {'id': 'u-1', 'name': 'Owner', 'role': 'owner'},
                  ),
                ),
              ),
            ],
          );

          try {
            await container.read(businessProvider.notifier).loadInitialContext(
              preloadedBusinesses: [
                {
                  'id': 50,
                  'name': 'Lensa Nusantara',
                  'slug': 'lensa-nusantara',
                  'catalog_url':
                      'https://sewakasir.online/katalog/lensa-nusantara',
                  'is_catalog_enabled': true,
                  'whatsapp_number': '',
                  'role': 'owner',
                  'branches': [
                    {'id': 501, 'name': 'Pusat', 'is_central': true},
                  ],
                },
              ],
            );

            await tester.pumpWidget(
              KeyedSubtree(
                key: ValueKey(size),
                child: buildCatalogApp(container: container),
              ),
            );
            await tester.pumpAndSettle();

            expect(find.byKey(const Key('catalog_save_button')), findsOneWidget);
            expect(
              find.byKey(const Key('catalog_missing_wa_warning')),
              findsOneWidget,
            );
          } finally {
            container.dispose();
            FlutterError.onError = prevOnError;
          }

          final overflows = errors
              .where((e) => e.toString().contains('overflowed'))
              .toList();
          expect(overflows, isEmpty, reason: 'Overflow on viewport $size');
        }
      },
    );
  });
}
