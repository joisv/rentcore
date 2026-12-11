import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/help/presentation/help_support_screen.dart';
import 'package:sewakasir/features/organization/presentation/store_settings_screen.dart';
import 'package:sewakasir/features/organization/providers/organization_provider.dart';

class _MockAuthNotifier extends AuthNotifier {
  final AuthState _initial;

  _MockAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _MockBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;

  _MockBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;

  @override
  Future<void> refreshSilently() async {}
}

class _MockOrganizationNotifier extends OrganizationNotifier {
  @override
  OrganizationState build() => const OrganizationState();

  @override
  Future<void> ensureBusinessResignationsLoaded(
    int businessId, {
    String? businessName,
  }) async {}
}

BusinessState _businessState({String role = 'owner'}) {
  return BusinessState(
    activeBusinessId: 1,
    activeBusinessName: 'RentCore Pusat',
    activeBranchId: 10,
    activeBranchName: 'Cabang Utama',
    businesses: [
      {
        'id': 1,
        'name': 'RentCore Pusat',
        'role': role,
        'branches': [
          {'id': 10, 'name': 'Cabang Utama', 'is_central': true},
        ],
      },
    ],
  );
}

Widget _buildApp({Widget home = const HelpSupportScreen()}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(
        () => _MockAuthNotifier(
          const AuthState(
            user: {
              'id': 'usr-1',
              'name': 'Hadi Pratama',
              'email': 'hadi@rentcore.id',
              'role': 'owner',
            },
            isAuthenticated: true,
          ),
        ),
      ),
      businessProvider.overrideWith(
        () => _MockBusinessNotifier(_businessState()),
      ),
      organizationProvider.overrideWith(_MockOrganizationNotifier.new),
    ],
    child: MaterialApp(home: home),
  );
}

void _useLargeViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Settings opens Bantuan & Panduan and renders all 4 operational categories',
    (tester) async {
      _useLargeViewport(tester);

      await tester.pumpWidget(_buildApp(home: const StoreSettingsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('menu_help_support')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(HelpSupportScreen), findsOneWidget);
      expect(find.text('TRANSAKSI & SEWA'), findsOneWidget);
      expect(find.text('KASIR & SHIFT'), findsOneWidget);
      expect(find.text('INVENTARIS & IMPORT'), findsOneWidget);
      expect(find.text('MULTI-CABANG & AKSES'), findsOneWidget);
    },
  );

  testWidgets(
    'search filters topics in real time and shows a clean empty state',
    (tester) async {
      _useLargeViewport(tester);

      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();

      expect(find.text('Membuat Transaksi Sewa Baru'), findsOneWidget);
      expect(find.text('Pembayaran QRIS & Non-Tunai'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('help_search_field')),
        'qris',
      );
      await tester.pump();

      expect(find.text('KASIR & SHIFT'), findsOneWidget);
      expect(find.text('Pembayaran QRIS & Non-Tunai'), findsOneWidget);
      expect(find.text('Menambah Model & Unit'), findsNothing);
      expect(find.text('Perhitungan Denda Keterlambatan'), findsNothing);

      await tester.enterText(
        find.byKey(const Key('help_search_field')),
        'zzz-tidak-ada',
      );
      await tester.pump();

      expect(find.byKey(const Key('help_empty_state')), findsOneWidget);
      expect(find.text('Tidak ada panduan yang cocok'), findsOneWidget);
    },
  );

  testWidgets(
    'Salin Info Diagnostik copies business, branch, and role to the clipboard',
    (tester) async {
      _useLargeViewport(tester);

      String? captured;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          captured = (call.arguments as Map)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(_buildApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('help_copy_diagnostics_button')));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured, contains('RentCore Pusat'));
      expect(captured, contains('Cabang Utama'));
      expect(captured, contains('Owner'));
    },
  );
}
