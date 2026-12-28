import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/constants/app_colors.dart';
import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/models/receipt_document_data.dart';
import 'package:sewakasir/core/theme/app_theme.dart';
import 'package:sewakasir/core/widgets/spotlight_tour_overlay.dart';
import 'package:sewakasir/core/widgets/unified_thermal_receipt_preview.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/presentation/exchange_wizard_screen.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/financial_hub_screen.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/bulk_inventory_import_screen.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/shared/widgets/floating_capsule_dock.dart';

class _EmptyAssetRepo extends AssetRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async =>
      const [];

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
      items: const [],
      currentPage: 1,
      lastPage: 1,
      total: 0,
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
      const [];

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => const [
        {'id': 1, 'name': 'Kamera'},
      ];
}

class _AccentFakeCashierRepo extends CashierRepository {
  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async =>
      {
        'date': '2026-12-01 - 2026-12-01',
        'total_revenue': 1500000.0,
        'total_transactions': 3,
        'cash_drawer_expenses': 0.0,
        'breakdown_by_method': {
          'Tunai': {'total': 500000.0, 'count': 1},
          'QRIS': {'total': 1000000.0, 'count': 2},
        },
        'breakdown_by_type': {
          'rental': {'total': 1500000.0, 'count': 3},
        },
        'recent_transactions': [
          {
            'receipt_number': 'RC-001',
            'customer_name': 'Budi',
            'payment_method': 'QRIS',
            'amount': 500000.0,
            'type': 'rental',
          },
        ],
        'cash_reconciliation': {
          'opening_cash_float': 0.0,
          'expected_cash_in_drawer': 500000.0,
          'active_shift': null,
        },
      };

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async => {
        'data': {'has_active_shift': false, 'shift': null},
      };
}

class _OwnerAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        isAuthenticated: true,
        user: {'id': '1', 'name': 'Owner', 'role': 'owner'},
      );
}

class _OwnerBusinessNotifier extends BusinessNotifier {
  @override
  BusinessState build() => const BusinessState(
        activeBusinessId: 1,
        activeBusinessName: 'SewaKasir Demo',
        activeBranchId: 1,
        activeBranchName: 'AwanRental Pusat',
        businesses: [
          {
            'id': 1,
            'name': 'SewaKasir Demo',
            'shift_enforcement_enabled': true,
            'membership': {'role': 'owner'},
            'branches': [
              {'id': 1, 'name': 'AwanRental Pusat', 'is_central': true},
            ],
          },
        ],
      );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'tour_seen_inventory': true,
      'tour_seen_cashier': true,
      'tour_seen_home': true,
      'tour_seen_bookings': true,
    });
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('60-30-10 Cobalt Blue Brand Accent Tokens & ThemeData', () {
    test('AppColors exposes exact 60-30-10 canvas, obsidian, accent, and semantic tokens', () {
      // 60% Canvas & Surfaces
      expect(AppColors.canvas, const Color(0xFFFFFFFF));
      expect(AppColors.surface, const Color(0xFFF8FAFC));
      expect(AppColors.hairlineBorder, const Color(0xFFE2E8F0));

      // 30% Obsidian Typography & Structure
      expect(AppColors.inkPrimary, const Color(0xFF0F172A));
      expect(AppColors.inkSecondary, const Color(0xFF475569));
      expect(AppColors.inkMuted, const Color(0xFF64748B));

      // 10% Cobalt Blue Brand Accent
      expect(AppColors.accent, const Color(0xFF2563EB));
      expect(AppColors.accentPressed, const Color(0xFF1D4ED8));
      expect(AppColors.accentSoft, const Color(0xFFEFF6FF));
      expect(AppColors.accentBorder, const Color(0xFFBFDBFE));

      // Isolated Semantic Status Tokens
      expect(AppColors.success, const Color(0xFF059669));
      expect(AppColors.warning, const Color(0xFFD97706));
      expect(AppColors.danger, const Color(0xFFDC2626));
    });

    test('AppTheme.lightTheme wires #2563EB primary, focused input borders, and button themes', () {
      final theme = AppTheme.lightTheme;

      expect(theme.scaffoldBackgroundColor, const Color(0xFFFFFFFF));
      expect(theme.colorScheme.primary, const Color(0xFF2563EB));
      expect(theme.colorScheme.primaryContainer, const Color(0xFFEFF6FF));
      expect(theme.colorScheme.onPrimary, const Color(0xFFFFFFFF));

      // InputDecorationTheme: 1.5px #2563EB focusedBorder, 1px #E2E8F0 enabledBorder, radius 12
      final focused = theme.inputDecorationTheme.focusedBorder! as OutlineInputBorder;
      expect(focused.borderSide.color, const Color(0xFF2563EB));
      expect(focused.borderSide.width, 1.5);
      expect(focused.borderRadius, BorderRadius.circular(12));

      final enabled = theme.inputDecorationTheme.enabledBorder! as OutlineInputBorder;
      expect(enabled.borderSide.color, const Color(0xFFE2E8F0));
      expect(enabled.borderSide.width, 1.0);
      expect(enabled.borderRadius, BorderRadius.circular(12));

      // ElevatedButtonTheme & FilledButtonTheme: #2563EB fill, #FFFFFF text, height 48, radius 12
      final elevStyle = theme.elevatedButtonTheme.style!;
      expect(elevStyle.backgroundColor?.resolve({}), const Color(0xFF2563EB));
      expect(
        elevStyle.backgroundColor?.resolve({WidgetState.pressed}),
        const Color(0xFF1D4ED8),
      );
      expect(elevStyle.foregroundColor?.resolve({}), const Color(0xFFFFFFFF));
      expect(elevStyle.minimumSize?.resolve({})?.height, 48.0);
      final elevShape = elevStyle.shape?.resolve({}) as RoundedRectangleBorder?;
      expect(elevShape?.borderRadius, BorderRadius.circular(12));

      final filledStyle = theme.filledButtonTheme.style!;
      expect(filledStyle.backgroundColor?.resolve({}), const Color(0xFF2563EB));
      expect(filledStyle.foregroundColor?.resolve({}), const Color(0xFFFFFFFF));
      expect(filledStyle.minimumSize?.resolve({})?.height, 48.0);

      // OutlinedButtonTheme: #FFFFFF fill, 1px #E2E8F0 border, #0F172A text
      final outStyle = theme.outlinedButtonTheme.style!;
      expect(outStyle.backgroundColor?.resolve({}), const Color(0xFFFFFFFF));
      expect(outStyle.foregroundColor?.resolve({}), const Color(0xFF0F172A));
      expect(outStyle.side?.resolve({})?.color, const Color(0xFFE2E8F0));
      expect(outStyle.side?.resolve({})?.width, 1.0);
    });
  });

  group('Strategic 10% Cobalt Blue Placement Across Core UI', () {
    testWidgets('FloatingCapsuleDock renders #2563EB center + button and #0F172A active tab icon', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            bottomNavigationBar: FloatingCapsuleDock(
              currentIndex: 1,
              onTabSelected: (_) {},
              onAddTap: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Center + button: #2563EB fill with #FFFFFF plus icon
      final addSurface = tester.widget<Container>(
        find.byKey(const Key('nav_center_add_button_surface')),
      );
      final addDeco = addSurface.decoration! as BoxDecoration;
      expect(addDeco.color, const Color(0xFF2563EB));

      final addIcon = tester.widget<Icon>(find.byIcon(Icons.add_rounded));
      expect(addIcon.color, const Color(0xFFFFFFFF));

      // Active tab (index 1 -> receipt_long_rounded) is #0F172A; inactive tab (index 0 -> home_outlined) is #64748B
      final activeIcon = tester.widget<Icon>(find.byIcon(Icons.receipt_long_rounded));
      expect(activeIcon.color, const Color(0xFF0F172A));

      final inactiveIcon = tester.widget<Icon>(find.byIcon(Icons.home_outlined));
      expect(inactiveIcon.color, const Color(0xFF64748B));
    });

    testWidgets('SpotlightTourOverlay uses #EFF6FF/#2563EB step badge and #2563EB Lanjut/Selesai CTA', (tester) async {
      final targetKey = GlobalKey();
      final controller = SpotlightTourController();
      late BuildContext hostCtx;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostCtx = context;
                return Center(
                  child: SizedBox(
                    key: targetKey,
                    width: 120,
                    height: 48,
                    child: const Text('Target'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      controller.start(
        hostCtx,
        steps: [
          SpotlightTourStep(
            targetKey: targetKey,
            title: 'Langkah Pertama',
            description: 'Penjelasan singkat untuk uji warna aksen Cobalt Blue.',
          ),
        ],
      );
      await tester.pumpAndSettle();

      // Step badge uses #EFF6FF fill, #BFDBFE border, #2563EB text
      final badge = tester.widget<Container>(
        find.byKey(const Key('spotlight_tour_step_badge')),
      );
      final badgeDeco = badge.decoration! as BoxDecoration;
      expect(badgeDeco.color, const Color(0xFFEFF6FF));
      expect((badgeDeco.border! as Border).top.color, const Color(0xFFBFDBFE));

      final stepText = tester.widget<Text>(
        find.byKey(const Key('spotlight_tour_step_indicator')),
      );
      expect(stepText.style?.color, const Color(0xFF2563EB));

      // Primary Selesai CTA uses #2563EB fill
      final nextSurface = tester.widget<Material>(
        find.byKey(const Key('spotlight_tour_next_surface')),
      );
      expect(nextSurface.color, const Color(0xFF2563EB));
    });

    testWidgets('Inventory empty state, BulkImport, ExchangeWizard, and Laporan follow 1-primary Cobalt Blue CTA rule', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // 1. Inventory empty state: primary CTA #2563EB, secondary Impor stays #FFFFFF with #E2E8F0 border
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('accent_scope_inventory'),
          overrides: [
            assetRepositoryProvider.overrideWithValue(_EmptyAssetRepo()),
            authProvider.overrideWith(_OwnerAuthNotifier.new),
            businessProvider.overrideWith(_OwnerBusinessNotifier.new),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const InventoryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final invPrimary = tester.widget<ElevatedButton>(
        find.byKey(const Key('inventory_empty_primary_cta')),
      );
      expect(invPrimary.style?.backgroundColor?.resolve({}), const Color(0xFF2563EB));

      final invSecondary = tester.widget<OutlinedButton>(
        find.byKey(const Key('inventory_empty_whatsapp_import_cta')),
      );
      expect(invSecondary.style?.backgroundColor?.resolve({}), const Color(0xFFFFFFFF));
      expect(invSecondary.style?.side?.resolve({})?.color, const Color(0xFFE2E8F0));

      // 2. BulkInventoryImportScreen: Impor Sekarang #0F172A, Proses Daftar #FFFFFF, Isi Contoh link #1D4ED8
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('accent_scope_bulk_import'),
          overrides: [
            assetRepositoryProvider.overrideWithValue(_EmptyAssetRepo()),
            authProvider.overrideWith(_OwnerAuthNotifier.new),
            businessProvider.overrideWith(_OwnerBusinessNotifier.new),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const BulkInventoryImportScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final importBtn = tester.widget<ElevatedButton>(
        find.byKey(const Key('bulk_import_submit_button')),
      );
      expect(importBtn.style?.backgroundColor?.resolve({}), const Color(0xFF0F172A));

      final processBtn = tester.widget<OutlinedButton>(
        find.byKey(const Key('bulk_import_process_text_button')),
      );
      expect(processBtn.style?.backgroundColor?.resolve({}), const Color(0xFFFFFFFF));

      final isiContohText = tester.widget<Text>(find.text('Isi Contoh'));
      expect(isiContohText.style?.color, const Color(0xFF1D4ED8));

      // 3. ExchangeWizardScreen: primary Lanjut button is #2563EB
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('accent_scope_exchange'),
          overrides: [
            authProvider.overrideWith(_OwnerAuthNotifier.new),
            businessProvider.overrideWith(_OwnerBusinessNotifier.new),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const ExchangeWizardScreen(
              booking: {
                'id': 1,
                'booking_code': 'RC-EX-01',
                'customer': {'name': 'Andi'},
                'items': [],
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final lanjutBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Lanjut ➔'),
      );
      expect(lanjutBtn.style?.backgroundColor?.resolve({}), const Color(0xFF2563EB));

      // 4. FinancialHubScreen: active filter pill #EFF6FF/#2563EB, Buku Kas Lengkap link #2563EB, Buka Shift #2563EB
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('accent_scope_laporan'),
          overrides: [
            cashierRepositoryProvider.overrideWithValue(_AccentFakeCashierRepo()),
            authProvider.overrideWith(_OwnerAuthNotifier.new),
            businessProvider.overrideWith(_OwnerBusinessNotifier.new),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const FinancialHubScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final hariIniText = tester.widget<Text>(find.text('Hari Ini'));
      expect(hariIniText.style?.color, const Color(0xFF2563EB));

      final bukuKasText = tester.widget<Text>(find.text('Buku Kas Lengkap'));
      expect(bukuKasText.style?.color, const Color(0xFF2563EB));

      await tester.tap(find.text('Kasir'));
      await tester.pumpAndSettle();

      final bukaShiftBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Buka Shift'),
      );
      expect(bukaShiftBtn.style?.backgroundColor?.resolve({}), const Color(0xFF2563EB));
    });
  });

  group('Thermal Receipt Monochrome Isolation', () {
    testWidgets('UnifiedThermalReceiptPreview remains strictly monochrome with zero blue tinting', (tester) async {
      final doc = ReceiptDocumentData(
        storeName: 'AWAN RENTAL',
        branchName: 'Cabang Pusat',
        storeAddress: 'Jl. Merdeka No. 1',
        storePhone: '081234567890',
        title: 'STRUK SEWA',
        transactionCode: 'RC-261201-0001',
        printedAt: '1 Des 2026 12:00',
        cashierName: 'Nadia',
        customerName: 'Budi Santoso',
        customerPhone: '08123456789',
        rentalPeriodLabel: '1 Des - 2 Des 2026',
        items: const [
          ReceiptDocumentItem(
            name: 'iPhone 16 Pro',
            quantity: 1,
            unitPrice: 350000,
            totalPrice: 350000,
            durationLabel: '24 Jam',
          ),
        ],
        subtotal: 350000,
        totalAmount: 350000,
        paidAmount: 350000,
        paymentMethodLabel: 'QRIS',
        isReprint: true,
        footerNote: 'Terima kasih',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: UnifiedThermalReceiptPreview(
                data: doc,
                paperEdgeLabel: 'TEAR BAR MANUAL (58MM)',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final forbiddenBlueColors = <Color>{
        const Color(0xFF2563EB),
        const Color(0xFF1D4ED8),
        const Color(0xFFEFF6FF),
        const Color(0xFFBFDBFE),
      };

      final previewFinder = find.byType(UnifiedThermalReceiptPreview);
      expect(previewFinder, findsOneWidget);

      // Verify zero blue colors across every Text, Container, and Icon inside UnifiedThermalReceiptPreview
      for (final widget in tester.widgetList<Text>(
        find.descendant(of: previewFinder, matching: find.byType(Text)),
      )) {
        expect(forbiddenBlueColors.contains(widget.style?.color), isFalse);
      }

      for (final widget in tester.widgetList<Container>(
        find.descendant(of: previewFinder, matching: find.byType(Container)),
      )) {
        expect(forbiddenBlueColors.contains(widget.color), isFalse);
        final deco = widget.decoration;
        if (deco is BoxDecoration) {
          expect(forbiddenBlueColors.contains(deco.color), isFalse);
          if (deco.border is Border) {
            final b = deco.border! as Border;
            expect(forbiddenBlueColors.contains(b.top.color), isFalse);
            expect(forbiddenBlueColors.contains(b.bottom.color), isFalse);
          }
        }
      }

      for (final widget in tester.widgetList<Icon>(
        find.descendant(of: previewFinder, matching: find.byType(Icon)),
      )) {
        expect(forbiddenBlueColors.contains(widget.color), isFalse);
      }
    });
  });
}
