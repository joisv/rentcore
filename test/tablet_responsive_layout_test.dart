import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/features/auth/presentation/login_screen.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/presentation/direct_rental_screen.dart';
import 'package:sewakasir/features/bookings/presentation/return_wizard_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/presentation/financial_hub_screen.dart';
import 'package:sewakasir/features/cashier/presentation/pos_transaction_detail_sheet.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/presentation/home_screen.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/add_product_sheet.dart';
import 'package:sewakasir/features/inventory/presentation/bulk_inventory_import_screen.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/organization/presentation/store_settings_screen.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';
import 'package:sewakasir/features/payments/presentation/widgets/payment_cash_sheet.dart';
import 'package:sewakasir/main.dart';
import 'package:sewakasir/shared/widgets/dock_aware_scaffold.dart';
import 'package:sewakasir/shared/widgets/floating_capsule_dock.dart';
import 'package:sewakasir/shared/widgets/rentcore_app_bar.dart';
import 'package:sewakasir/shared/widgets/responsive_layout.dart';

class _TestAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
        isAuthenticated: true,
        user: {
          'id': 1,
          'name': 'Owner Tablet',
          'email': 'owner@sewakasir.id',
          'role': 'owner',
        },
      );
}

class _TestBusinessNotifier extends BusinessNotifier {
  @override
  BusinessState build() => const BusinessState(
        activeBusinessId: 1,
        activeBranchId: 10,
        businesses: [
          {
            'id': 1,
            'name': 'SewaKamera Pro',
            'role': 'owner',
            'branches': [
              {'id': 10, 'name': 'Cabang Pusat', 'is_central': true},
            ],
          },
        ],
      );
}

class _StubAssetRepository extends AssetRepository {}

void _setLogicalSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  group('Shared Tablet Responsive Primitives', () {
    testWidgets('ResponsiveSplitView stacks on mobile and splits on wide tablet',
        (tester) async {
      _setLogicalSize(tester, const Size(390, 844));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ResponsiveSplitView(
              left: Text('LEFT_PANE'),
              right: Text('RIGHT_PANE'),
            ),
          ),
        ),
      );

      final mobileLeft = tester.getTopLeft(find.text('LEFT_PANE'));
      final mobileRight = tester.getTopLeft(find.text('RIGHT_PANE'));
      expect(mobileRight.dy, greaterThan(mobileLeft.dy));

      tester.view.physicalSize = const Size(1180, 1024);
      await tester.pumpAndSettle();

      final tabletLeft = tester.getTopLeft(find.text('LEFT_PANE'));
      final tabletRight = tester.getTopLeft(find.text('RIGHT_PANE'));
      expect(tabletRight.dx, greaterThan(tabletLeft.dx));
      expect(tabletRight.dy, equals(tabletLeft.dy));
    });

    testWidgets('ResponsiveWrapGrid arranges multi-column cards cleanly',
        (tester) async {
      _setLogicalSize(tester, const Size(1180, 800));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ResponsiveWrapGrid(
              columns: 3,
              spacing: 12,
              children: [
                Text('CARD_1'),
                Text('CARD_2'),
                Text('CARD_3'),
                Text('CARD_4'),
              ],
            ),
          ),
        ),
      );

      final c1 = tester.getTopLeft(find.text('CARD_1'));
      final c2 = tester.getTopLeft(find.text('CARD_2'));
      final c3 = tester.getTopLeft(find.text('CARD_3'));
      final c4 = tester.getTopLeft(find.text('CARD_4'));

      expect(c2.dx, greaterThan(c1.dx));
      expect(c3.dx, greaterThan(c2.dx));
      expect(c1.dy, equals(c2.dy));
      expect(c4.dy, greaterThan(c1.dy));
    });

    testWidgets(
        'ResponsiveNavigationScope collapses DockClearance when side rail is active',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ResponsiveNavigationScope(
            hasBottomDock: false,
            child: Scaffold(
              body: Column(children: [DockClearance()]),
            ),
          ),
        ),
      );

      final box = tester.renderObject<RenderBox>(find.byType(DockClearance));
      expect(box.size.height, equals(16.0));
    });

    testWidgets(
        'TabletNavigationRail preserves core nav keys and triggers callbacks',
        (tester) async {
      int selectedTab = 0;
      bool addTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                TabletNavigationRail(
                  currentIndex: selectedTab,
                  onTabSelected: (i) => selectedTab = i,
                  onAddTap: () => addTapped = true,
                ),
                const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('tablet_navigation_rail')), findsOneWidget);
      expect(find.byKey(const Key('nav_center_add_button')), findsOneWidget);
      expect(find.byKey(const Key('nav_inventory_tab')), findsOneWidget);

      await tester.tap(find.byKey(const Key('nav_center_add_button')));
      expect(addTapped, isTrue);

      await tester.tap(find.byKey(const Key('nav_inventory_tab')));
      expect(selectedTab, equals(2));
    });
  });

  group('Screen Tablet Viewport Rendering', () {
    testWidgets(
        'LoginScreen renders centered form without onboarding showcase on 1180x1024',
        (tester) async {
      _setLogicalSize(tester, const Size(1180, 1024));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: LoginScreen()),
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('login_tablet_showcase_pane')),
        findsNothing,
      );
      final emailRect =
          tester.getRect(find.byKey(const Key('login_email_field')));
      expect(emailRect.width, lessThanOrEqualTo(400));
      expect((emailRect.center.dx - 590).abs(), lessThan(2));

      await tester.tap(find.byKey(const Key('login_register_button')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Daftar Akun Usaha Gratis'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'StoreSettingsScreen renders Stitch master-detail split view and inline policies on 1180x1024',
        (tester) async {
      _setLogicalSize(tester, const Size(1180, 1024));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_TestAuthNotifier.new),
            businessProvider.overrideWith(_TestBusinessNotifier.new),
          ],
          child: const MaterialApp(home: StoreSettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('settings_tablet_split_view')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('settings_screen_list')), findsOneWidget);
      expect(
        find.byKey(const Key('settings_tablet_version_tag')),
        findsOneWidget,
      );
      // Stitch tablet layout renders white bordered hub card in right detail pane
      expect(find.byKey(const Key('settings_hub_list_card')), findsOneWidget);
      // Right detail pane suppresses redundant back buttons inside split view.
      expect(find.byType(RentCoreBackButton), findsNothing);

      // Booking & Late-fee policies open inside the right pane while keeping the left menu visible.
      await tester.tap(find.byKey(const Key('menu_rental_rules')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('menu_booking_policy')), findsOneWidget);
      await tester.tap(find.byKey(const Key('menu_booking_policy')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('booking_policy_bottom_sheet')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('settings_screen_list')), findsOneWidget);
      expect(
        tester
            .getRect(find.byKey(const Key('booking_policy_bottom_sheet')))
            .left,
        greaterThan(
          tester.getRect(find.byKey(const Key('settings_screen_list'))).right -
              1,
        ),
      );
      expect(find.byType(BottomSheet), findsNothing);

      // Back button inside right pane returns to Aturan Sewa submenu list without closing Settings.
      await tester.tap(find.byType(RentCoreBackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings_screen_list')), findsOneWidget);
      await tester.tap(find.byKey(const Key('menu_late_fee_policy')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('late_fee_policy_bottom_sheet')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('settings_screen_list')), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);

      // Tapping another left-pane menu item cleanly replaces the right pane.
      await tester.tap(find.byKey(const Key('menu_store_profile_catalog')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tab_store_profile')), findsOneWidget);
      expect(find.byKey(const Key('settings_screen_list')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('BulkInventoryImportScreen renders 2-col split on 1280x1112',
        (tester) async {
      _setLogicalSize(tester, const Size(1280, 1112));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_TestAuthNotifier.new),
            businessProvider.overrideWith(_TestBusinessNotifier.new),
            assetRepositoryProvider.overrideWithValue(_StubAssetRepository()),
          ],
          child: const MaterialApp(home: BulkInventoryImportScreen()),
        ),
      );
      await tester.pump();

      final inputRect =
          tester.getRect(find.byKey(const Key('bulk_import_wa_text_field')));
      final previewRect = tester.getRect(
        find.text('Pratinjau & Edit Daftar Impor'),
      );
      final submitCardRect = tester.getRect(
        find.byKey(const Key('bulk_import_tablet_submit_card')),
      );
      expect(
        find.byKey(const Key('bulk_import_tablet_subtitle')),
        findsOneWidget,
      );
      expect(previewRect.left, greaterThan(inputRect.right));
      expect(submitCardRect.left, greaterThan(inputRect.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'ResponsiveSplitView still splits on 920px tablet beside 84px TabletNavigationRail',
        (tester) async {
      _setLogicalSize(tester, const Size(920, 720));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                TabletNavigationRail(
                  currentIndex: 1,
                  onTabSelected: (_) {},
                ),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 28),
                    child: ResponsiveSplitView(
                      left: Text('KASIR_LEFT'),
                      right: Text('KASIR_RIGHT'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final leftRect = tester.getRect(find.text('KASIR_LEFT'));
      final rightRect = tester.getRect(find.text('KASIR_RIGHT'));
      expect(rightRect.left, greaterThan(leftRect.right));
      expect(rightRect.top, equals(leftRect.top));
    });

    testWidgets(
        'InventoryScreen renders Stitch tablet filter toolbar and 2-col cards on 1180x1024',
        (tester) async {
      _setLogicalSize(tester, const Size(1180, 1024));

      final fakeModels = [
        {
          'id': 1,
          'name': 'Sony A7 IV Body',
          'brand': 'Sony',
          'daily_rate': 350000,
          'category': {'id': 1, 'name': 'Kamera'},
        },
        {
          'id': 2,
          'name': 'DJI Mavic 3 Pro',
          'brand': 'DJI',
          'daily_rate': 650000,
          'category': {'id': 2, 'name': 'Drone'},
        },
      ];
      final fakeAssets = [
        {
          'id': 101,
          'model_id': 1,
          'asset_code': 'SN-A74-001',
          'status': 'ready',
          'model': fakeModels[0],
        },
        {
          'id': 103,
          'model_id': 1,
          'asset_code': 'SN-A74-002',
          'status': 'ready',
          'model': fakeModels[0],
        },
        {
          'id': 104,
          'model_id': 1,
          'asset_code': 'SN-A74-003',
          'status': 'maintenance',
          'model': fakeModels[0],
        },
        {
          'id': 102,
          'model_id': 2,
          'asset_code': 'SN-MV3-001',
          'status': 'rented',
          'model': fakeModels[1],
        },
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_TestAuthNotifier.new),
            businessProvider.overrideWith(_TestBusinessNotifier.new),
            assetRepositoryProvider.overrideWithValue(_StubAssetRepository()),
            productsProvider.overrideWith((_) async => fakeModels),
            inventoryListProvider.overrideWith((_) async => fakeAssets),
            categoriesProvider.overrideWith(
              (_) async => [
                {'id': 1, 'name': 'Kamera'},
                {'id': 2, 'name': 'Drone'},
              ],
            ),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Stitch InventoryTablet header: Inventaris + model/unit subtitle + Import Massal & Tambah Model
      expect(find.text('Inventaris'), findsOneWidget);
      expect(
        find.text('2 model katalog • 4 unit fisik terdaftar'),
        findsOneWidget,
      );
      expect(find.text('Import Massal'), findsOneWidget);
      expect(find.text('Tambah Model'), findsOneWidget);

      expect(
        find.byKey(const Key('inventory_tablet_filter_toolbar')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('inventory_tablet_status_ready')),
        findsOneWidget,
      );
      // Status chips must stay compact side-by-side on one row (not stretched full-width).
      final allChip = tester.getRect(
        find.byKey(const Key('inventory_tablet_status_all')),
      );
      final readyChip = tester.getRect(
        find.byKey(const Key('inventory_tablet_status_ready')),
      );
      final toolbarRect = tester.getRect(
        find.byKey(const Key('inventory_tablet_filter_toolbar')),
      );
      expect((allChip.top - readyChip.top).abs(), lessThan(4));
      expect(readyChip.left, greaterThan(allChip.right));
      expect(toolbarRect.height, lessThanOrEqualTo(135));

      final card1 = tester.getRect(find.text('Sony A7 IV Body'));
      final card2 = tester.getRect(find.text('DJI Mavic 3 Pro'));
      expect((card1.top - card2.top).abs(), lessThan(4));
      expect((card1.left - card2.left).abs(), greaterThan(400));

      // Stitch model card: inline stock pill + compact + Unit button, 2 collapsed unit rows, chevron rows
      expect(find.text('2 Tersedia / 3 Total'), findsOneWidget);
      expect(find.text('+ Unit'), findsNWidgets(2));
      expect(find.text('+ Tambah Unit'), findsNothing);
      expect(find.text('Lihat semua (3 unit)'), findsOneWidget);
      expect(find.byKey(const Key('edit_unit_btn_104')), findsNothing);
      expect(find.byKey(const Key('delete_unit_btn_104')), findsNothing);
      expect(find.byKey(const Key('inventory_unit_row_104')), findsOneWidget);
      expect(find.byKey(const Key('inventory_unit_row_101')), findsNothing);

      // Expanding reveals the 3rd unit row
      await tester.tap(find.text('Lihat semua (3 unit)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('inventory_unit_row_101')), findsOneWidget);

      // Tapping a unit row opens Edit Unit in a centered Dialog on tablet
      await tester.tap(find.byKey(const Key('inventory_unit_row_101')));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Edit Unit Inventaris'), findsOneWidget);
      Navigator.of(tester.element(find.byType(Dialog))).pop();
      await tester.pumpAndSettle();

      // Header actions must be flush to the right edge (28px tablet titleSpacing)
      final addBtnRect = tester.getRect(
        find.byKey(const Key('inventory_add_model_button')),
      );
      expect(addBtnRect.right, greaterThan(1180 - 40));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'FinancialHubScreen renders Stitch inline tabs and aligned 2-col Omset & Kasir on 1180x1024',
        (tester) async {
      _setLogicalSize(tester, const Size(1180, 1024));

      final fakeShift = {
        'id': 1,
        'shift_number': 'SHF-01',
        'status': 'open',
        'cashier_name': 'Andi Pratama',
      };
      final fakeClosing = <String, dynamic>{
        'total_revenue': 4500000,
        'total_transactions': 7,
        'breakdown_by_method': {
          'Tunai': {'total': 1850000, 'count': 3},
          'QRIS': {'total': 1250000, 'count': 2},
        },
        'recent_transactions': [
          {
            'id': 1,
            'receipt_number': 'INV-001',
            'customer_name': 'Budi Santoso',
            'amount': 700000,
            'payment_method': 'QRIS',
          },
        ],
        'cash_reconciliation': {
          'opening_cash_float': 500000,
          'net_cash_revenue': 1850000,
          'cash_drawer_expenses': 125000,
          'expected_cash_in_drawer': 2225000,
          'active_shift': fakeShift,
        },
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_TestAuthNotifier.new),
            businessProvider.overrideWith(_TestBusinessNotifier.new),
            closingSummaryProvider.overrideWith((_) async => fakeClosing),
            cashierShiftSummaryProvider.overrideWith((_, _) async => fakeClosing),
            currentShiftProvider.overrideWith((_) async => {'shift': fakeShift}),
            currentShiftByBranchProvider.overrideWith((_, _) async => {'shift': fakeShift}),
            shiftHistoryProvider.overrideWith((_) async => []),
          ],
          child: const MaterialApp(home: FinancialHubScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Inline compact segmented tabs in single-row AppBar, flush right
      final tabBarRect =
          tester.getRect(find.byKey(const Key('financial_hub_tablet_tabs')));
      expect(tabBarRect.width, lessThan(450));
      expect(tabBarRect.right, greaterThan(1180 - 40));

      // Omset 2-col split: Rincian Metode Pembayaran (left) vs Transaksi Terbaru (right)
      final methodsRect =
          tester.getRect(find.text('Rincian Metode Pembayaran'));
      final txRect = tester.getRect(find.text('Transaksi Terbaru'));
      expect(txRect.left, greaterThan(methodsRect.right));

      // Switch to Kasir tab -> 2-col split: Sesi Kasir Berjalan (left) vs Rekonsiliasi (right)
      await tester.tap(find.text('Kasir'));
      await tester.pumpAndSettle();

      final shiftRect = tester.getRect(find.text('Sesi Kasir Berjalan'));
      final reconRect =
          tester.getRect(find.text('Rekonsiliasi Kas Laci & Beban'));
      expect(reconRect.left, greaterThan(shiftRect.right));
      expect((reconRect.top - shiftRect.top).abs(), lessThan(24));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'MainShellScreen opens DirectRentalScreen as a separate full page on tablet (not bottom sheet)',
      (tester) async {
        _setLogicalSize(tester, const Size(1180, 1024));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              dashboardKpiProvider.overrideWith((_) async => {
                    'active_rentals': 0,
                    'today_revenue': 0,
                    'ready_assets': 0,
                    'overdue_rentals': 0,
                    'recent_bookings': [],
                  }),
              readyAssetsProvider.overrideWith((_) async => []),
              categoriesProvider.overrideWith((_) async => []),
            ],
            child: const MaterialApp(home: MainShellScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        await tester.tap(find.byKey(const Key('nav_center_add_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.byType(DirectRentalScreen), findsOneWidget);
        expect(find.byType(RentCoreAppBar), findsOneWidget);
        expect(find.byKey(const Key('new_booking_modal_close_button')), findsNothing);
        expect(find.byType(BottomSheet), findsNothing);

        await tester.tap(find.byType(RentCoreBackButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(find.byType(DirectRentalScreen), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DirectRentalScreen renders Stitch tablet header mode tabs, 2-col customer fields, and Ringkasan card on 1180x1024',
      (tester) async {
        _setLogicalSize(tester, const Size(1180, 1024));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              readyAssetsProvider.overrideWith((_) async => []),
              categoriesProvider.overrideWith((_) async => []),
            ],
            child: const MaterialApp(home: DirectRentalScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        // Stitch header title + segmented mode tabs
        expect(find.text('Sewa Baru'), findsOneWidget);
        expect(
          find.byKey(const Key('booking_tablet_mode_tabs')),
          findsOneWidget,
        );
        expect(find.text('Sewa Langsung'), findsOneWidget);
        expect(find.text('Booking Terjadwal'), findsOneWidget);

        // 2-column split: Ringkasan submit CTA sits to the right of Unit & Customer forms
        final unitSearchRect = tester.getRect(
          find.byKey(const Key('booking_unit_search_field')),
        );
        final summaryRect = tester.getRect(find.text('Ringkasan'));
        final submitRect = tester.getRect(
          find.byKey(const Key('direct_rental_tablet_submit_button')),
        );
        expect(summaryRect.left, greaterThan(unitSearchRect.right));
        expect(submitRect.left, greaterThan(unitSearchRect.right));
        expect(find.text('Buat Transaksi Sewa'), findsOneWidget);

        // Voucher input renders once inside the right Ringkasan column
        expect(find.text('Terapkan'), findsOneWidget);
        final voucherRect = tester.getRect(find.text('Terapkan'));
        expect(voucherRect.left, greaterThan(unitSearchRect.right));

        // 2-column customer form row: Nama Penyewa and Nomor WhatsApp side-by-side
        final nameRect = tester.getRect(
          find.byKey(const Key('step2_name_field')),
        );
        final phoneRect = tester.getRect(
          find.byKey(const Key('step2_phone_field')),
        );
        expect((nameRect.top - phoneRect.top).abs(), lessThan(4));
        expect(phoneRect.left, greaterThan(nameRect.right));

        // Switching mode tab to Booking Terjadwal updates subtitle & CTA label
        await tester.tap(find.byKey(const Key('booking_mode_scheduled_tab')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.textContaining('Booking terjadwal'), findsOneWidget);
        expect(find.text('Simpan Booking'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PosTransactionDetailSheet.show opens a full page on tablet and a BottomSheet on mobile',
      (tester) async {
        final fakeBooking = <String, dynamic>{
          'id': 901,
          'booking_code': 'RC-TBL-901',
          'status': 'rented',
          'payment_status': 'paid',
          'total_bill': 250000,
          'subtotal_amount': 250000,
          'discount_amount': 0,
          'customer': {'name': 'Budi Santoso', 'phone': '081234567890'},
          'items': [],
          'payments': [],
        };

        // 1. Tablet (1180x1024) -> standalone page with RentCoreAppBar, no BottomSheet
        _setLogicalSize(tester, const Size(1180, 1024));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              bookingDetailProvider.overrideWith((_, _) async => fakeBooking),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => PosTransactionDetailSheet.show(
                        ctx,
                        booking: fakeBooking,
                      ),
                      child: const Text('Buka Rincian'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka Rincian'));
        await tester.pumpAndSettle();

        expect(find.byType(PosTransactionDetailSheet), findsOneWidget);
        expect(find.byType(RentCoreAppBar), findsOneWidget);
        expect(find.text('Rincian Transaksi'), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        // Stitch tablet layout: single-row top bar, 2-col party cards, 2-col split, horizontal sticky footer
        expect(
          find.byKey(const Key('pos_detail_tablet_top_bar')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_detail_tablet_party_grid')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('pos_detail_tablet_sticky_footer')),
          findsOneWidget,
        );
        final leftPartyRect = tester.getRect(find.text('PIHAK TERKAIT'));
        final rightBillRect = tester.getRect(
          find.text('RINCIAN TAGIHAN & PEMBAYARAN'),
        );
        expect(rightBillRect.left, greaterThan(leftPartyRect.right));

        await tester.tap(find.byType(RentCoreBackButton));
        await tester.pumpAndSettle();
        expect(find.byType(PosTransactionDetailSheet), findsNothing);

        // 2. Mobile (390x844) -> BottomSheet modal
        _setLogicalSize(tester, const Size(390, 844));
        await tester.pump();
        await tester.tap(find.text('Buka Rincian'));
        await tester.pumpAndSettle();

        expect(find.byType(PosTransactionDetailSheet), findsOneWidget);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.byType(RentCoreAppBar), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'ReturnWizardScreen renders Stitch tablet subtitle, 2-col summary grid, left notes, and right submit card on 1180x1024',
      (tester) async {
        _setLogicalSize(tester, const Size(1180, 1024));
        final now = DateTime.now();
        final fakeBooking = <String, dynamic>{
          'id': 88,
          'booking_code': 'RC-RET-088',
          'status': 'rented',
          'end_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
          'customer': {'name': 'Bima Pratama'},
          'affiliate': {'name': 'Cabang Kemang'},
          'items': [
            {
              'id': 1,
              'asset': {
                'asset_code': 'CAM-014',
                'model': {'name': 'Sony A7 IV Body', 'daily_rate': 650000},
              },
            },
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
            ],
            child: MaterialApp(home: ReturnWizardScreen(booking: fakeBooking)),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(
          find.byKey(const Key('return_tablet_header_subtitle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('return_tablet_summary_kv_grid')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('return_tablet_submit_card')),
          findsOneWidget,
        );

        // 2-column summary KV grid: Penyewa and Unit sit on the same row
        final penyewaRect = tester.getRect(find.text('Penyewa'));
        final unitRect = tester.getRect(find.text('Unit'));
        expect((penyewaRect.top - unitRect.top).abs(), lessThan(4));
        expect(unitRect.left, greaterThan(penyewaRect.right));

        // Catatan Staf in left column; submit card in right column
        final summaryRect = tester.getRect(find.text('RINGKASAN SEWA'));
        final notesRect = tester.getRect(find.text('Catatan Staf (Opsional)'));
        final submitCardRect = tester.getRect(
          find.byKey(const Key('return_tablet_submit_card')),
        );
        expect((notesRect.left - summaryRect.left).abs(), lessThan(8));
        expect(submitCardRect.left, greaterThan(summaryRect.right));
        expect(find.text('Selesaikan Pengembalian'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PaymentPage renders Stitch tablet outlined back button and opens centered Dialog modals on 1180x1024',
      (tester) async {
        _setLogicalSize(tester, const Size(1180, 1024));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              currentShiftProvider.overrideWith(
                (_) async => {'has_active_shift': true},
              ),
              currentShiftByBranchProvider.overrideWith(
                (_, _) async => {'has_active_shift': true},
              ),
              paymentMethodsForBranchProvider.overrideWith(
                (_, _) async => const [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                  {'id': 2, 'code': 'QRIS', 'name': 'QRIS', 'is_active': true},
                ],
              ),
              paymentSettingsProvider.overrideWith(
                (_, _) async => const {
                  'config': {'cash_enabled': true},
                },
              ),
            ],
            child: MaterialApp(
              home: PaymentPage(
                paymentContext: PaymentContext(
                  transactionType: PaymentTransactionType.booking,
                  customerName: 'Budi Santoso',
                  customerPhone: '081234567890',
                  deviceName: 'Sony A7 IV',
                  totalAmountDue: 500000,
                  remainingDue: 500000,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('payment_tablet_back_button')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();

        expect(find.byType(Dialog), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        final cardRect = tester.getRect(find.byType(PaymentCashSheet));
        expect(cardRect.width, lessThanOrEqualTo(460));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'HomeScreen renders 4-col KPI and equal-height 3-col queue cards on 1180x1024',
      (tester) async {
        _setLogicalSize(tester, const Size(1180, 1024));
        final now = DateTime.now();
        final queue = [
          {
            'id': 1,
            'booking_code': 'RC-EQ-001',
            'status': 'rented',
            'payment_status': 'partial',
            'total_bill': 850000,
            'end_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
            'customer': {'name': 'Bima', 'phone': '08120001'},
            'items': [
              {
                'item_type': 'asset',
                'asset': {
                  'asset_code': 'CAM-01',
                  'model': {'name': 'Sony A7 IV'},
                },
              },
            ],
            'payments': [
              {'amount': 500000, 'status': 'paid', 'type': 'payment'},
            ],
            'addons': [
              {'name': 'Baterai NP-FZ100', 'quantity': 2},
            ],
          },
          {
            'id': 2,
            'booking_code': 'RC-EQ-002',
            'status': 'booked',
            'payment_status': 'paid',
            'total_bill': 600000,
            'start_at': now.add(const Duration(hours: 2)).toIso8601String(),
            'end_at': now.add(const Duration(days: 1)).toIso8601String(),
            'customer': {'name': 'Rania', 'phone': '08120002'},
            'items': [
              {
                'item_type': 'asset',
                'asset': {
                  'asset_code': 'DRN-01',
                  'model': {'name': 'DJI Mavic 3'},
                },
              },
            ],
            'payments': [
              {'amount': 600000, 'status': 'paid', 'type': 'payment'},
            ],
          },
          {
            'id': 3,
            'booking_code': 'RC-EQ-003',
            'status': 'rented',
            'payment_status': 'paid',
            'total_bill': 320000,
            'end_at': now.add(const Duration(days: 2)).toIso8601String(),
            'customer': {'name': 'Dimas', 'phone': '08120003'},
            'items': [
              {
                'item_type': 'asset',
                'asset': {
                  'asset_code': 'LGT-01',
                  'model': {'name': 'Godox SL-60W'},
                },
              },
            ],
            'payments': [
              {'amount': 320000, 'status': 'paid', 'type': 'payment'},
            ],
          },
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              dashboardKpiProvider.overrideWith(
                (_) async => {
                  'kpi': {
                    'today_revenue': 4850000,
                    'today_transactions_count': 7,
                    'active_rentals': 12,
                    'due_today_count': 4,
                    'units_ready': 18,
                    'total_units_count': 32,
                  },
                },
              ),
              dashboardQueueBookingsProvider.overrideWith((_) async => queue),
            ],
            child: MaterialApp(home: HomeScreen(onNavigateTab: (_) {})),
          ),
        );
        await tester.pumpAndSettle();

        final c1 = tester.getRect(find.text('RC-EQ-001'));
        final c2 = tester.getRect(find.text('RC-EQ-002'));
        final c3 = tester.getRect(find.text('RC-EQ-003'));
        expect((c1.top - c2.top).abs(), lessThan(4));
        expect((c2.top - c3.top).abs(), lessThan(4));
        expect(c2.left, greaterThan(c1.right));
        expect(c3.left, greaterThan(c2.right));

        // Bottom action rows align across all 3 cards in the equal-height row
        final rincianBtns = find.text('Rincian');
        expect(rincianBtns, findsNWidgets(3));
        final r1 = tester.getRect(rincianBtns.at(0));
        final r3 = tester.getRect(rincianBtns.at(2));
        expect((r1.bottom - r3.bottom).abs(), lessThan(2));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'AddProductSheet.show opens Stitch 2-col full page on tablet and BottomSheet on mobile',
      (tester) async {
        // 1. Tablet (1180x1024) -> standalone full page, 2-col Stitch cards, no BottomSheet
        _setLogicalSize(tester, const Size(1180, 1024));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              categoriesProvider.overrideWith(
                (_) async => [
                  {'id': 1, 'name': 'Kamera', 'slug': 'kamera'},
                ],
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => AddProductSheet.show(ctx, onSuccess: () {}),
                    child: const Text('Buka Tambah Model'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Buka Tambah Model'));
        await tester.pumpAndSettle();

        expect(find.byType(AddProductSheet), findsOneWidget);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byKey(const Key('add_product_tablet_header')), findsOneWidget);
        expect(find.byKey(const Key('add_product_tablet_cancel_button')), findsOneWidget);

        final infoRect = tester.getRect(
          find.byKey(const Key('add_product_tablet_info_card')),
        );
        final ratesRect = tester.getRect(
          find.byKey(const Key('add_product_tablet_rates_card')),
        );
        final summaryRect = tester.getRect(
          find.byKey(const Key('add_product_tablet_summary_card')),
        );
        expect(ratesRect.left, greaterThan(infoRect.right));
        expect(summaryRect.left, greaterThan(infoRect.right));
        expect(summaryRect.top, greaterThan(ratesRect.bottom));

        // Live summary reflects typed model & brand without requiring submit
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Misal: Sony, Apple, Bosch, Honda, Yamaha',
          ),
          'Sony',
        );
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Contoh: Kamera Sony A7 III, Motor Vario, atau Tenda Camping',
          ),
          'Sony A7 IV',
        );
        await tester.pump();
        expect(
          find.descendant(
            of: find.byKey(const Key('add_product_tablet_summary_card')),
            matching: find.text('Sony A7 IV'),
          ),
          findsOneWidget,
        );

        // Close via Batal button
        await tester.tap(find.byKey(const Key('add_product_tablet_cancel_button')));
        await tester.pumpAndSettle();
        expect(find.byType(AddProductSheet), findsNothing);

        // 2. Mobile (390x844) -> BottomSheet modal
        _setLogicalSize(tester, const Size(390, 844));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Buka Tambah Model'));
        await tester.pumpAndSettle();

        expect(find.byType(AddProductSheet), findsOneWidget);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(find.byKey(const Key('add_product_tablet_header')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Physical QA fixes: dark status bar on RentCoreAppBar, no null Jam, no duplicate Pusat, and Back closes Home drawer',
      (tester) async {
        // 1. RentCoreAppBar emits SystemUiOverlayStyle.dark on light surfaces
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              appBar: RentCoreAppBar(title: 'Aturan Sewa'),
              body: SizedBox.shrink(),
            ),
          ),
        );
        final innerAppBar = tester.widget<AppBar>(find.byType(AppBar));
        expect(innerAppBar.systemOverlayStyle, SystemUiOverlayStyle.dark);

        // 2. DirectRentalScreen on tablet never displays literal "null Jam" before unit selection
        _setLogicalSize(tester, const Size(1180, 1024));
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              readyAssetsProvider.overrideWith((_) async => const []),
              categoriesProvider.overrideWith((_) async => const []),
            ],
            child: const MaterialApp(home: DirectRentalScreen()),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.textContaining('null Jam'), findsNothing);
        expect(find.text('Belum ada unit dipilih'), findsOneWidget);

        // 3. PosTransactionDetailSheet avoids duplicate "Pusat" prefix when name already contains "Pusat"
        _setLogicalSize(tester, const Size(384, 832));
        final duplicatePusatBooking = <String, dynamic>{
          'id': 88,
          'booking_code': 'RC-QA-01',
          'status': 'rented',
          'payment_status': 'paid',
          'total_bill': 100000,
          'subtotal_amount': 100000,
          'discount_amount': 0,
          'affiliate': {'id': 10, 'name': 'jumroatus Pusat', 'is_central': true},
          'customer': {'name': 'Test1', 'phone': '08123456789'},
          'items': const [],
          'payments': const [],
        };
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              bookingDetailProvider.overrideWith(
                (_, _) async => duplicatePusatBooking,
              ),
              bookingDetailByBranchProvider.overrideWith(
                (_, _) async => duplicatePusatBooking,
              ),
            ],
            child: MaterialApp(
              home: PosTransactionDetailSheet(
                booking: duplicatePusatBooking,
                isFullPage: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Pusat jumroatus Pusat'), findsNothing);
        expect(find.textContaining('Pusat Jumroatus Pusat'), findsNothing);
        expect(find.text('jumroatus Pusat'), findsOneWidget);

        // 4. HomeScreen PopScope closes open Left Drawer on Back instead of popping route
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              authProvider.overrideWith(_TestAuthNotifier.new),
              businessProvider.overrideWith(_TestBusinessNotifier.new),
              dashboardKpiProvider.overrideWith(
                (_) async => {
                  'kpi': {
                    'total_revenue': 0,
                    'active_rentals': 0,
                    'overdue_rentals': 0,
                    'units_total': 1,
                    'models_total': 1,
                  },
                },
              ),
              dashboardQueueBookingsProvider.overrideWith((_) async => const []),
            ],
            child: MaterialApp(
              home: HomeScreen(onNavigateTab: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scaffoldState = tester.state<ScaffoldState>(
          find.byType(Scaffold).first,
        );
        scaffoldState.openDrawer();
        await tester.pumpAndSettle();
        expect(scaffoldState.isDrawerOpen, isTrue);

        // Simulate Android system Back press
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(scaffoldState.isDrawerOpen, isFalse);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
