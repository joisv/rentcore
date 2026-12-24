import 'package:dio/dio.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/constants/navigation_keys.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/core/utils/inventory_text_parser.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/bulk_inventory_import_screen.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';

class _FakeBulkImportAssetRepository extends AssetRepository {
  List<Map<String, dynamic>>? lastSubmittedItems;
  int? lastBranchId;
  bool templateDownloaded = false;

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => [
        {'id': 1, 'name': 'Smartphone'},
        {'id': 2, 'name': 'Konsol Game'},
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async =>
      [
        {
          'id': 10,
          'name': 'iPhone 13 128GB',
          'brand': 'Apple',
          'category': {'id': 1, 'name': 'Smartphone'},
          'ready_units_count': 1,
          'assets_count': 1,
          'pricing_tiers': [
            {'duration_unit': 'day', 'duration_value': 1, 'price': 250000.0},
          ],
        },
      ];

  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async =>
      [
        {
          'id': 101,
          'model_id': 10,
          'asset_code': 'IP13-01',
          'status': 'ready',
          'condition_grade': 'A',
          'model': {
            'id': 10,
            'name': 'iPhone 13 128GB',
            'brand': 'Apple',
            'category': {'id': 1, 'name': 'Smartphone'},
          },
        },
      ];

  @override
  Future<Map<String, dynamic>> bulkImportInventory({
    required List<Map<String, dynamic>> items,
    int? branchId,
    String? idempotencyKey,
  }) async {
    lastSubmittedItems = items;
    lastBranchId = branchId;
    final uniqueModels = items
        .map((e) => (e['model_name']?.toString() ?? '').toLowerCase())
        .toSet()
        .length;
    return {
      'success': true,
      'created_models_count': uniqueModels,
      'created_units_count': items.length,
      'status': 'ready',
      'data': {
        'created_models_count': uniqueModels,
        'created_units_count': items.length,
        'status': 'ready',
      },
    };
  }

  @override
  Future<String> downloadInventoryImportTemplateCsv() async {
    templateDownloaded = true;
    return AssetRepository.defaultInventoryImportTemplateCsv;
  }
}

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _TestBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('InventoryTextParser Unit Tests', () {
    test(
      'Parses currency shorthands (150.000, 150,000, 150000, 150rb, 150k, Rp 150.000)',
      () {
        expect(InventoryTextParser.parseCurrencyValue('150.000'), 150000);
        expect(InventoryTextParser.parseCurrencyValue('150,000'), 150000);
        expect(InventoryTextParser.parseCurrencyValue('150000'), 150000);
        expect(InventoryTextParser.parseCurrencyValue('150rb'), 150000);
        expect(InventoryTextParser.parseCurrencyValue('150k'), 150000);
        expect(InventoryTextParser.parseCurrencyValue('Rp 150.000'), 150000);
        expect(InventoryTextParser.parseCurrencyValue('Rp 25rb/hari'), 25000);
      },
    );

    test(
      'Parses WhatsApp list with varied delimiters, quantities (3 unit, 5 pcs, x4), explicit unit codes (PS4-01, PS4-02), and add-on markers',
      () {
        const waText = '''
- iPhone 13 128GB - 150rb - 3 unit
• PlayStation 4 Slim | Rp 120.000 | PS4-01, PS4-02
* Power Bank Anker 10000mAh : 25.000 : 5 pcs (add-on)
Stik DualShock 4; 15k; x4; [aksesoris]
Tripod Kamera\t35,000\tadd-on: ya
''';

        final items = InventoryTextParser.parse(waText);

        // 3 (iPhone 13) + 2 (PS4) + 5 (Power Bank) + 4 (Stik) + 1 (Tripod) = 15 units
        expect(items.length, 15);

        // 1. iPhone 13 128GB (3 units, preserves 128GB in model name)
        final iphones = items
            .where((i) => i.modelName == 'iPhone 13 128GB')
            .toList();
        expect(iphones.length, 3);
        expect(iphones.first.dailyRate, 150000);
        expect(iphones.first.isAddon, isFalse);
        expect(iphones.first.unitCode, isNull);

        // 2. PlayStation 4 Slim (2 explicit unit codes: PS4-01, PS4-02)
        final ps4s = items
            .where((i) => i.modelName == 'PlayStation 4 Slim')
            .toList();
        expect(ps4s.length, 2);
        expect(ps4s[0].dailyRate, 120000);
        expect(ps4s[0].unitCode, 'PS4-01');
        expect(ps4s[1].unitCode, 'PS4-02');
        expect(ps4s[0].isAddon, isFalse);

        // 3. Power Bank Anker 10000mAh (5 pcs, add-on, preserves 10000mAh)
        final powerBanks = items
            .where((i) => i.modelName == 'Power Bank Anker 10000mAh')
            .toList();
        expect(powerBanks.length, 5);
        expect(powerBanks.first.dailyRate, 25000);
        expect(powerBanks.first.isAddon, isTrue);

        // 4. Stik DualShock 4 (x4, [aksesoris] -> isAddon = true)
        final stiks = items
            .where((i) => i.modelName == 'Stik DualShock 4')
            .toList();
        expect(stiks.length, 4);
        expect(stiks.first.dailyRate, 15000);
        expect(stiks.first.isAddon, isTrue);

        // 5. Tripod Kamera (tab-separated, add-on: ya)
        final tripods = items
            .where((i) => i.modelName == 'Tripod Kamera')
            .toList();
        expect(tripods.length, 1);
        expect(tripods.first.dailyRate, 35000);
        expect(tripods.first.isAddon, isTrue);
      },
    );

    test(
      'Classifies segments order-independently (quantity first, price last, unit codes first, standalone small integer quantity)',
      () {
        final variantA = InventoryTextParser.parse(
          'iPhone 13 128GB - 150rb - 3 unit',
        );
        final variantB = InventoryTextParser.parse(
          '3 unit - iPhone 13 128GB - 150rb',
        );
        final variantC = InventoryTextParser.parse(
          'iPhone 13 128GB - 3 unit - 150.000',
        );
        final variantD = InventoryTextParser.parse(
          '3 - 150000 - iPhone 13 128GB',
        );

        for (final parsed in [variantA, variantB, variantC, variantD]) {
          expect(parsed.length, 3);
          for (final item in parsed) {
            expect(item.modelName, 'iPhone 13 128GB');
            expect(item.dailyRate, 150000.0);
            expect(item.isAddon, isFalse);
            expect(item.unitCode, isNull);
          }
        }

        // Unit codes first vs unit codes last
        final codesFirst = InventoryTextParser.parse(
          'IP15-01, IP15-02 - iPhone 15 Pro - 250k',
        );
        final codesLast = InventoryTextParser.parse(
          'iPhone 15 Pro - 250k - IP15-01, IP15-02',
        );

        for (final parsed in [codesFirst, codesLast]) {
          expect(parsed.length, 2);
          expect(parsed[0].modelName, 'iPhone 15 Pro');
          expect(parsed[0].dailyRate, 250000.0);
          expect(parsed[0].unitCode, 'IP15-01');
          expect(parsed[1].modelName, 'iPhone 15 Pro');
          expect(parsed[1].dailyRate, 250000.0);
          expect(parsed[1].unitCode, 'IP15-02');
        }

        // Single unit code first
        final singleCodeFirst = InventoryTextParser.parse(
          'IP15-01 - 250k - iPhone 15 Pro (add-on)',
        );
        expect(singleCodeFirst.length, 1);
        expect(singleCodeFirst.first.modelName, 'iPhone 15 Pro');
        expect(singleCodeFirst.first.dailyRate, 250000.0);
        expect(singleCodeFirst.first.unitCode, 'IP15-01');
        expect(singleCodeFirst.first.isAddon, isTrue);
      },
    );

    test(
      'Parses multi-line emoji-heavy WhatsApp Business broadcast blocks and ignores marketing/terms noise lines',
      () {
        const broadcastText = '''
=== 🔥 KATALOG SEWA GADGET & KONSOL 🔥 ===
Ready Stok Hari Ini!

📱 *iPhone 13 128GB*
💰 150rb / 24 jam
📦 3 unit

🎮 *PlayStation 4 Slim*
▪ Harga: Rp 120.000 / 24 jam
▸ PS4-01, PS4-02

⚡ 1. Power Bank Anker 10000mAh (Add-on)
25rb / hari
2 pcs

---
📍 Lokasi: Kemang, Jakarta Selatan
✅ Syarat: KTP asli + ID kerja
📞 Booking WA: 0812-3456-7890
🚚 Free ongkir radius 5km
''';

        final items = InventoryTextParser.parse(broadcastText);

        // 3 (iPhone 13) + 2 (PS4) + 2 (Power Bank) = 7 units across 3 models
        expect(items.length, 7);

        final iphones = items
            .where((i) => i.modelName == 'iPhone 13 128GB')
            .toList();
        expect(iphones.length, 3);
        expect(iphones.first.dailyRate, 150000.0);
        expect(iphones.first.isAddon, isFalse);

        final ps4s = items
            .where((i) => i.modelName == 'PlayStation 4 Slim')
            .toList();
        expect(ps4s.length, 2);
        expect(ps4s[0].dailyRate, 120000.0);
        expect(ps4s[0].unitCode, 'PS4-01');
        expect(ps4s[1].unitCode, 'PS4-02');

        final powerBanks = items
            .where((i) => i.modelName == 'Power Bank Anker 10000mAh')
            .toList();
        expect(powerBanks.length, 2);
        expect(powerBanks.first.dailyRate, 25000.0);
        expect(powerBanks.first.isAddon, isTrue);
      },
    );

    test(
      'Parses multi-tier package lines (Ready PS4 Slim: 6 Jam 30rb, 12 Jam 50rb, 24 Jam 75rb and iPhone 13 (2 unit): 12 Jam 100k | 24 Jam 150k) into structured tiers',
      () {
        final ps4Items = InventoryTextParser.parse(
          'Ready PS4 Slim: 6 Jam 30rb, 12 Jam 50rb, 24 Jam 75rb',
        );

        expect(ps4Items.length, 1);
        final ps4 = ps4Items.first;
        expect(ps4.modelName, 'PS4 Slim');
        expect(ps4.dailyRate, 75000.0);
        expect(ps4.effectiveTiers.length, 3);
        expect(ps4.effectiveTiers[0].label, '6 Jam');
        expect(ps4.effectiveTiers[0].durationHours, 6);
        expect(ps4.effectiveTiers[0].price, 30000.0);
        expect(ps4.effectiveTiers[1].label, '12 Jam');
        expect(ps4.effectiveTiers[1].durationHours, 12);
        expect(ps4.effectiveTiers[1].price, 50000.0);
        expect(ps4.effectiveTiers[2].label, '24 Jam');
        expect(ps4.effectiveTiers[2].durationHours, 24);
        expect(ps4.effectiveTiers[2].price, 75000.0);

        final iphoneItems = InventoryTextParser.parse(
          'iPhone 13 (2 unit): 12 Jam 100k | 24 Jam 150k',
        );

        expect(iphoneItems.length, 2);
        for (final iphone in iphoneItems) {
          expect(iphone.modelName, 'iPhone 13');
          expect(iphone.dailyRate, 150000.0);
          expect(iphone.effectiveTiers.length, 2);
          expect(iphone.effectiveTiers[0].label, '12 Jam');
          expect(iphone.effectiveTiers[0].durationHours, 12);
          expect(iphone.effectiveTiers[0].price, 100000.0);
          expect(iphone.effectiveTiers[1].label, '24 Jam');
          expect(iphone.effectiveTiers[1].durationHours, 24);
          expect(iphone.effectiveTiers[1].price, 150000.0);
        }
      },
    );

    test(
      'Parses single-rate fallback, 6j/12j/24j shorthand tiers, and explicit unit codes alongside multi-tier rates',
      () {
        final single = InventoryTextParser.parse(
          'Lensa Sigma 35mm - 100rb - 2 unit',
        );
        expect(single.length, 2);
        for (final item in single) {
          expect(item.modelName, 'Lensa Sigma 35mm');
          expect(item.dailyRate, 100000.0);
          expect(item.effectiveTiers.length, 1);
          expect(item.effectiveTiers.single.label, '24 Jam');
          expect(item.effectiveTiers.single.durationHours, 24);
          expect(item.effectiveTiers.single.price, 100000.0);
        }

        final camera = InventoryTextParser.parse(
          'Kamera Sony A7 III - 6j: 100rb, 12j: 175rb, 24j: 250rb - 3 unit',
        );
        expect(camera.length, 3);
        for (final item in camera) {
          expect(item.modelName, 'Kamera Sony A7 III');
          expect(item.dailyRate, 250000.0);
          expect(
            item.effectiveTiers.map((t) => (t.durationHours, t.price)).toList(),
            [(6, 100000.0), (12, 175000.0), (24, 250000.0)],
          );
        }

        final ps5 = InventoryTextParser.parse(
          'PlayStation 5 - 12j: 90rb, 24j: 150rb - PS5-01, PS5-02',
        );
        expect(ps5.length, 2);
        expect(ps5[0].unitCode, 'PS5-01');
        expect(ps5[1].unitCode, 'PS5-02');
        for (final item in ps5) {
          expect(item.modelName, 'PlayStation 5');
          expect(item.dailyRate, 150000.0);
          expect(
            item.effectiveTiers.map((t) => (t.durationHours, t.price)).toList(),
            [(12, 90000.0), (24, 150000.0)],
          );
        }
      },
    );
  });

  group('InventoryFileParser Unit Tests (CSV & Excel .xlsx)', () {
    test('Parses Indonesian template CSV into BulkImportDraftItem list', () {
      final items = InventoryFileParser.parseCsv(
        AssetRepository.defaultInventoryImportTemplateCsv,
      );

      expect(items.length, 4);

      expect(items[0].modelName, 'Kamera Sony A7 III');
      expect(items[0].categoryName, 'Kamera & Multimedia');
      expect(items[0].dailyRate, 250000);
      expect(items[0].lateFeePerHour, 25000);
      expect(items[0].unitCode, 'CAM-01');
      expect(items[0].serialNumber, 'SN-A73-001');
      expect(items[0].isAddon, isFalse);
      expect(items[0].notes, 'Unit mulus fullset');

      expect(items[1].modelName, 'Motor Vario 160');
      expect(items[1].categoryName, 'Kendaraan');
      expect(items[1].dailyRate, 120000);
      expect(items[1].unitCode, 'MTR-01');
      expect(items[1].serialNumber, 'N-4521-AB');
      expect(items[1].isAddon, isFalse);

      expect(items[2].modelName, 'Tenda Camping 4P');
      expect(items[2].categoryName, 'Outdoor & Camping');
      expect(items[2].dailyRate, 75000);
      expect(items[2].unitCode, 'TND-01');
      expect(items[2].isAddon, isFalse);

      expect(items[3].modelName, 'Baterai Cadangan');
      expect(items[3].dailyRate, 25000);
      expect(items[3].unitCode, 'BAT-01');
      expect(items[3].isAddon, isTrue);
    });

    test('Parses Excel .xlsx binary file with English/Indonesian headers', () {
      final xlsxBytes = InventoryFileParser.buildSimpleXlsxBytes([
        [
          'Model',
          'Kategori',
          'Harga Sewa',
          'Denda',
          'Kode',
          'SN',
          'Add-on',
          'Catatan',
        ],
        [
          'Sony Alpha A7 IV',
          'Kamera',
          '350rb',
          '35000',
          'CAM-01',
          'SN-A74-01',
          'Tidak',
          'Body only',
        ],
        [
          'Baterai NP-FZ100',
          'Aksesoris',
          '35.000',
          '5000',
          'BAT-01, BAT-02',
          '',
          'Ya',
          'Baterai cadangan',
        ],
      ]);

      final items = InventoryFileParser.parseBytes(
        bytes: xlsxBytes,
        fileName: 'inventaris.xlsx',
      );

      expect(items.length, 3);
      expect(items[0].modelName, 'Sony Alpha A7 IV');
      expect(items[0].dailyRate, 350000);
      expect(items[0].unitCode, 'CAM-01');
      expect(items[0].isAddon, isFalse);

      expect(items[1].modelName, 'Baterai NP-FZ100');
      expect(items[1].dailyRate, 35000);
      expect(items[1].unitCode, 'BAT-01');
      expect(items[1].isAddon, isTrue);

      expect(items[2].modelName, 'Baterai NP-FZ100');
      expect(items[2].unitCode, 'BAT-02');
      expect(items[2].isAddon, isTrue);
    });
  });

  group('BulkInventoryImportScreen & InventoryScreen Widget Tests', () {
    testWidgets(
      'InventoryScreen shows Impor button when allowed and hides it for non-owner under owner_only policy',
      (tester) async {
        final repo = _FakeBulkImportAssetRepository();

        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 1,
          businesses: [
            {
              'id': 1,
              'name': 'SewaKasir Store',
              'role': 'owner',
              'branch_unit_registration_policy': 'owner_only',
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              navigatorKey: rootNavigatorKey,
              home: const InventoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('inventory_import_button')), findsOneWidget);
        expect(find.text('Impor'), findsOneWidget);

        // Now render as staff under owner_only policy -> Impor button must be hidden
        final staffOwnerOnlyBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 1,
          businesses: [
            {
              'id': 1,
              'name': 'SewaKasir Store',
              'role': 'staff',
              'branch_unit_registration_policy': 'owner_only',
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('staff_owner_only_scope'),
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(staffOwnerOnlyBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              navigatorKey: rootNavigatorKey,
              home: const InventoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('inventory_import_button')), findsNothing);
      },
    );

    testWidgets(
      'BulkInventoryImportScreen parses WhatsApp text, supports inline preview edits, row deletion, and submits payload',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _FakeBulkImportAssetRepository();
        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 5,
          businesses: [
            {'id': 1, 'name': 'SewaKasir Store', 'role': 'owner'},
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: BulkInventoryImportScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Impor Unit & Model'), findsOneWidget);
        expect(find.text('0 Model • 0 Unit Siap Diimpor'), findsOneWidget);

        // Enter WhatsApp list text
        await tester.enterText(
          find.byKey(const Key('bulk_import_wa_text_field')),
          'PlayStation 4 Slim | 120rb | PS4-01, PS4-02\n'
          'Power Bank Anker 10000mAh - 25.000 - 2 unit (add-on)',
        );
        await tester.tap(find.byKey(const Key('bulk_import_process_text_button')));
        await tester.pumpAndSettle();

        expect(find.text('2 Model • 4 Unit Siap Diimpor'), findsOneWidget);

        // Edit first group's model name and daily rate inline
        await tester.enterText(
          find.byKey(const Key('bulk_import_model_field_0')),
          'PS4 Slim 500GB',
        );
        await tester.enterText(
          find.byKey(const Key('bulk_import_rate_field_0')),
          '135000',
        );
        await tester.pumpAndSettle();

        // Edit first row's unit code inline
        await tester.enterText(
          find.byKey(const Key('bulk_import_unit_code_field_0')),
          'PS4-PRO-01',
        );
        await tester.pumpAndSettle();

        // Toggle Add-on on group 0 on and back off
        await tester.tap(find.byKey(const Key('bulk_import_addon_toggle_0')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('bulk_import_addon_toggle_0')));
        await tester.pumpAndSettle();

        // Delete the 4th row (index 3, one of the Power Bank rows)
        await tester.tap(find.byKey(const Key('bulk_import_delete_row_3')));
        await tester.pumpAndSettle();

        expect(find.text('2 Model • 3 Unit Siap Diimpor'), findsOneWidget);

        // Tap Impor Sekarang CTA
        await tester.tap(find.byKey(const Key('bulk_import_submit_button')));
        await tester.pumpAndSettle();

        expect(repo.lastSubmittedItems, isNotNull);
        expect(repo.lastBranchId, 5);
        expect(repo.lastSubmittedItems!.length, 3);

        expect(repo.lastSubmittedItems![0]['model_name'], 'PS4 Slim 500GB');
        expect(repo.lastSubmittedItems![0]['daily_rate'], 135000.0);
        expect(repo.lastSubmittedItems![0]['unit_code'], 'PS4-PRO-01');
        expect(repo.lastSubmittedItems![0]['is_addon'], isFalse);

        expect(repo.lastSubmittedItems![1]['model_name'], 'PS4 Slim 500GB');
        expect(repo.lastSubmittedItems![1]['unit_code'], 'PS4-02');

        expect(
          repo.lastSubmittedItems![2]['model_name'],
          'Power Bank Anker 10000mAh',
        );
        expect(repo.lastSubmittedItems![2]['daily_rate'], 25000.0);
        expect(repo.lastSubmittedItems![2]['is_addon'], isTrue);
      },
    );

    testWidgets(
      'BulkInventoryImportScreen File Excel / CSV tab loads spreadsheet and submits',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _FakeBulkImportAssetRepository();
        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 1,
          businesses: [
            {'id': 1, 'name': 'SewaKasir Store', 'role': 'owner'},
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              home: BulkInventoryImportScreen(
                onPickFileOverride: () async {
                  return (
                    fileName: 'template_sewakasir.csv',
                    bytes: Uint8List.fromList(
                      utf8.encode(
                        AssetRepository.defaultInventoryImportTemplateCsv,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to File Excel / CSV tab
        await tester.tap(find.byKey(const Key('bulk_import_tab_file')));
        await tester.pumpAndSettle();

        // Tap dropzone to pick CSV file
        await tester.tap(find.byKey(const Key('bulk_import_file_dropzone')));
        await tester.pumpAndSettle();

        expect(find.text('template_sewakasir.csv'), findsOneWidget);
        expect(find.text('4 Model • 4 Unit Siap Diimpor'), findsOneWidget);
      },
    );

    testWidgets(
      'BulkInventoryImportScreen displays format guide strip and Isi Contoh populates multi-tier and single-rate samples',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _FakeBulkImportAssetRepository();
        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 1,
          businesses: [
            {'id': 1, 'name': 'SewaKasir Store', 'role': 'owner'},
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: BulkInventoryImportScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('bulk_import_format_guide_strip')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Format: Nama Produk - Tarif (atau 6j: 100rb, 12j: 175rb, 24j: 250rb) - Jumlah/Kode Unit',
          ),
          findsOneWidget,
        );
        expect(find.text('Isi Contoh'), findsOneWidget);

        // Tap Isi Contoh chip -> populates multi-tier and single-rate sample lines
        await tester.tap(
          find.byKey(const Key('bulk_import_fill_sample_button')),
        );
        await tester.pumpAndSettle();

        final textField = tester.widget<TextField>(
          find.byKey(const Key('bulk_import_wa_text_field')),
        );
        final lines = (textField.controller?.text ?? '')
            .trim()
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .toList();
        expect(lines.length, 3);
        expect(lines[0], contains('6j: 100rb, 12j: 175rb, 24j: 250rb'));
        expect(lines[1], contains('PS5-01, PS5-02'));
        expect(lines[2], 'Lensa Sigma 35mm - 100rb - 2 unit');

        // Process the 3 sample lines -> 3 + 2 + 2 = 7 units across 3 models
        await tester.tap(
          find.byKey(const Key('bulk_import_process_text_button')),
        );
        await tester.pumpAndSettle();

        expect(find.text('3 Model • 7 Unit Siap Diimpor'), findsOneWidget);
        expect(find.text('6 Jam • Rp 100.000'), findsOneWidget);
        expect(find.text('12 Jam • Rp 175.000'), findsOneWidget);
        expect(find.text('24 Jam • Rp 250.000'), findsOneWidget);
        expect(find.text('12 Jam • Rp 90.000'), findsOneWidget);
        expect(find.text('24 Jam • Rp 150.000'), findsOneWidget);

        await tester.tap(find.byKey(const Key('bulk_import_submit_button')));
        await tester.pumpAndSettle();

        expect(repo.lastSubmittedItems, isNotNull);
        expect(repo.lastSubmittedItems!.length, 7);

        final cameraTiers =
            repo.lastSubmittedItems![0]['tiers'] as List<dynamic>;
        expect(cameraTiers.length, 3);
        expect(cameraTiers[0]['duration_hours'], 6);
        expect(cameraTiers[0]['price'], 100000.0);
        expect(cameraTiers[2]['duration_hours'], 24);
        expect(cameraTiers[2]['price'], 250000.0);

        expect(repo.lastSubmittedItems![3]['unit_code'], 'PS5-01');
        expect(repo.lastSubmittedItems![4]['unit_code'], 'PS5-02');
        expect(
          (repo.lastSubmittedItems![3]['tiers'] as List<dynamic>).length,
          2,
        );

        expect(repo.lastSubmittedItems![5]['model_name'], 'Lensa Sigma 35mm');
        expect(repo.lastSubmittedItems![5]['daily_rate'], 100000.0);
        expect(
          (repo.lastSubmittedItems![5]['tiers'] as List<dynamic>).single,
          {'label': '24 Jam', 'duration_hours': 24, 'price': 100000.0},
        );
      },
    );

    testWidgets(
      'Empty InventoryScreen hides AppBar buttons, displays single primary #0F172A CTA (+ Buat Jenis / Model Barang) + secondary Impor dari WhatsApp / Excel CTA, and routes to BulkInventoryImportScreen',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _FakeBulkImportAssetRepository();
        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 1,
          businesses: [
            {'id': 1, 'name': 'SewaKasir Store', 'role': 'owner'},
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
              inventoryListProvider.overrideWith((ref) => Future.value([])),
              productsProvider.overrideWith((ref) => Future.value([])),
            ],
            child: MaterialApp(
              navigatorKey: rootNavigatorKey,
              home: const InventoryScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. AppBar displays Daftar Aset title, and hides Impor & + Model Baru when empty
        expect(find.text('Daftar Aset'), findsOneWidget);
        expect(find.byKey(const Key('inventory_import_button')), findsNothing);
        expect(
          find.byKey(const Key('inventory_add_model_button')),
          findsNothing,
        );

        // 2. Unified centered empty state copy & compact inline 2-step strip
        expect(find.text('Belum Ada Barang Sewa'), findsOneWidget);
        expect(
          find.text(
            'Buat jenis barang & tarif sewa terlebih dahulu, atau pindahkan daftar stok dari WhatsApp / Excel.',
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('inventory_empty_steps_strip')),
          findsOneWidget,
        );
        expect(find.text('1. Model & Tarif'), findsOneWidget);
        expect(find.text('→'), findsOneWidget);
        expect(find.text('2. Unit Fisik'), findsOneWidget);

        // 3. Strictly 1 Primary (#0F172A ElevatedButton) CTA + 1 Secondary (OutlinedButton) CTA
        expect(find.byType(ElevatedButton), findsOneWidget);
        expect(
          find.byKey(const Key('inventory_empty_primary_cta')),
          findsOneWidget,
        );
        expect(find.text('+ Buat Jenis / Model Barang'), findsOneWidget);

        final ctaFinder = find.byKey(
          const Key('inventory_empty_whatsapp_import_cta'),
        );
        expect(ctaFinder, findsOneWidget);
        expect(find.text('Impor dari WhatsApp / Excel'), findsOneWidget);
        expect(
          find.text(
            'Salin daftar dari catatan WA atau file Excel untuk input massal dalam 30 detik.',
          ),
          findsOneWidget,
        );

        await tester.tap(ctaFinder);
        await tester.pumpAndSettle();

        expect(find.byType(BulkInventoryImportScreen), findsOneWidget);
        expect(find.text('Impor Unit & Model'), findsOneWidget);
      },
    );

    testWidgets(
      'Clipboard auto-detect banner, initial_status toggle (Siap Sewa vs Sedang Disewa), and 40x40dp model photo picker work end-to-end',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 1.0;

        // Mock system clipboard containing a multi-line WhatsApp inventory list
        String mockClipboardText =
            'Sony A7 IV - 350rb - CAM-01, CAM-02\n'
            'Baterai NP-FZ100 - 35rb - 1 unit (add-on)';
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': mockClipboardText};
          }
          if (call.method == 'Clipboard.setData') {
            mockClipboardText =
                (call.arguments as Map?)?['text']?.toString() ?? '';
            return null;
          }
          return null;
        });

        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        // 1x1 transparent PNG bytes for model photo picker test
        final samplePngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        );

        final repo = _FakeBulkImportAssetRepository();
        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 2,
          businesses: [
            {'id': 1, 'name': 'SewaKasir Store', 'role': 'owner'},
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              home: BulkInventoryImportScreen(
                onPickModelImageOverride: () async => samplePngBytes,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Auto-detected clipboard banner is displayed
        expect(
          find.byKey(const Key('bulk_import_clipboard_banner')),
          findsOneWidget,
        );
        expect(find.text('Daftar terdeteksi di Clipboard'), findsOneWidget);
        expect(find.text('Tempel & Proses'), findsOneWidget);

        // Tap Tempel & Proses -> populates and parses immediately
        await tester.tap(
          find.byKey(const Key('bulk_import_clipboard_paste_process_button')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('bulk_import_clipboard_banner')),
          findsNothing,
        );
        expect(find.text('2 Model • 3 Unit Siap Diimpor'), findsOneWidget);

        // 2. Toggle unit 0 (CAM-01) from 'Siap Sewa' ('ready') to 'Sedang Disewa' ('rented')
        await tester.tap(
          find.byKey(const Key('bulk_import_unit_status_rented_0')),
        );
        await tester.pumpAndSettle();

        // 3. Tap 40x40dp model photo picker on group 0 (Sony A7 IV)
        await tester.tap(
          find.byKey(const Key('bulk_import_model_photo_picker_0')),
        );
        await tester.pumpAndSettle();

        // 4. Submit and verify payload has initial_status='rented' on CAM-01 and image_base64 on Sony A7 IV
        await tester.tap(find.byKey(const Key('bulk_import_submit_button')));
        await tester.pumpAndSettle();

        expect(repo.lastSubmittedItems, isNotNull);
        expect(repo.lastSubmittedItems!.length, 3);
        expect(repo.lastSubmittedItems![0]['unit_code'], 'CAM-01');
        expect(repo.lastSubmittedItems![0]['initial_status'], 'rented');
        expect(
          repo.lastSubmittedItems![0]['image_base64']?.toString(),
          startsWith('data:image/jpeg;base64,'),
        );
        expect(repo.lastSubmittedItems![1]['unit_code'], 'CAM-02');
        expect(repo.lastSubmittedItems![1]['initial_status'], 'ready');
      },
    );

    testWidgets(
      '2-Tab BulkInventoryImportScreen renders multi-tier duration chips from Tempel Teks WA and submits tiers payload via Impor Sekarang',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _FakeBulkImportAssetRepository();
        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 1,
          businesses: [
            {'id': 1, 'name': 'SewaKasir Store', 'role': 'owner'},
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: BulkInventoryImportScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify strictly 2 tabs exist in segmented control
        expect(find.text('Teks WhatsApp'), findsOneWidget);
        expect(find.text('File Excel / CSV'), findsOneWidget);
        expect(find.text('Link Katalog WA'), findsNothing);
        expect(find.text('Screenshot Harga'), findsNothing);
        expect(find.text('Impor Sekarang'), findsOneWidget);

        // Enter multi-tier templates in Teks WhatsApp tab
        await tester.enterText(
          find.byKey(const Key('bulk_import_wa_text_field')),
          'Ready PS4 Slim: 6 Jam 30rb, 12 Jam 50rb, 24 Jam 75rb\n'
          'iPhone 13 (2 unit): 12 Jam 100k | 24 Jam 150k',
        );
        await tester.tap(find.byKey(const Key('bulk_import_process_text_button')));
        await tester.pumpAndSettle();

        expect(find.text('2 Model • 3 Unit Siap Diimpor'), findsOneWidget);
        expect(find.text('6 Jam • Rp 30.000'), findsOneWidget);
        expect(find.text('12 Jam • Rp 50.000'), findsOneWidget);
        expect(find.text('24 Jam • Rp 75.000'), findsOneWidget);
        expect(find.text('12 Jam • Rp 100.000'), findsOneWidget);
        expect(find.text('24 Jam • Rp 150.000'), findsOneWidget);

        // Submit via Impor Sekarang
        await tester.tap(find.byKey(const Key('bulk_import_submit_button')));
        await tester.pumpAndSettle();

        expect(repo.lastSubmittedItems, isNotNull);
        expect(repo.lastSubmittedItems!.length, 3);
        expect(repo.lastSubmittedItems![0]['model_name'], 'PS4 Slim');
        expect(repo.lastSubmittedItems![0]['daily_rate'], 75000.0);
        final ps4Tiers =
            repo.lastSubmittedItems![0]['tiers'] as List<dynamic>;
        expect(ps4Tiers.length, 3);

        expect(repo.lastSubmittedItems![1]['model_name'], 'iPhone 13');
        expect(repo.lastSubmittedItems![1]['daily_rate'], 150000.0);
        final iphoneTiers =
            repo.lastSubmittedItems![1]['tiers'] as List<dynamic>;
        expect(iphoneTiers.length, 2);
      },
    );

    testWidgets(
      'Single-tier items format daily rate with thousand separators (200.000), hide duplicate rate chips, and render spacious unit code input on 360px mobile width',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final repo = _FakeBulkImportAssetRepository();
        final ownerBiz = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'SewaKasir Store',
          activeBranchId: 1,
          businesses: [
            {'id': 1, 'name': 'SewaKasir Store', 'role': 'owner'},
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(ownerBiz),
              ),
              assetRepositoryProvider.overrideWithValue(repo),
            ],
            child: const MaterialApp(
              home: BulkInventoryImportScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Both Teks WhatsApp and File Excel / CSV tabs are accessible at top
        expect(find.text('Teks WhatsApp'), findsOneWidget);
        expect(find.text('File Excel / CSV'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('bulk_import_wa_text_field')),
          'Kamera Canon EOS R6 - 200rb - 1 unit',
        );
        await tester.tap(
          find.byKey(const Key('bulk_import_process_text_button')),
        );
        await tester.pumpAndSettle();

        // 1. Daily rate input is formatted with Indonesian thousand-separator dots ('200.000')
        final rateField = tester.widget<TextField>(
          find.byKey(const Key('bulk_import_rate_field_0')),
        );
        expect(rateField.controller?.text, '200.000');

        // 2. Single-tier item does NOT render duplicate duration tier chips below rate input
        expect(
          find.byKey(const Key('bulk_import_tier_chip_0_0')),
          findsNothing,
        );

        // 3. Unit code input renders with spacious readable width (>= 120px even in Ahem font on a 360px narrow screen) and full hint text
        final unitCodeFinder = find.byKey(
          const Key('bulk_import_unit_code_field_0'),
        );
        expect(unitCodeFinder, findsOneWidget);
        expect(
          find.text('Kode unit / plat (opsional)'),
          findsOneWidget,
        );
        final unitCodeRect = tester.getRect(unitCodeFinder);
        expect(unitCodeRect.width, greaterThanOrEqualTo(120.0));
      },
    );
  });
}
