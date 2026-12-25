import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/features/auth/presentation/login_screen.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/bulk_inventory_import_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/organization/presentation/store_settings_screen.dart';
import 'package:sewakasir/shared/widgets/dock_aware_scaffold.dart';
import 'package:sewakasir/shared/widgets/floating_capsule_dock.dart';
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
    testWidgets('LoginScreen renders split onboarding showcase on 1180x1024',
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
        findsOneWidget,
      );
      expect(find.byKey(const Key('login_email_field')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'StoreSettingsScreen renders master-detail split view on 1180x1024',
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
      await tester.pump();

      expect(
        find.byKey(const Key('settings_tablet_split_view')),
        findsOneWidget,
      );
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
      expect(previewRect.left, greaterThan(inputRect.right));
      expect(tester.takeException(), isNull);
    });
  });
}
