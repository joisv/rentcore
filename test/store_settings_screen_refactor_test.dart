import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/features/auth/presentation/user_profile_screen.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/customers/presentation/customer_directory_screen.dart';
import 'package:sewakasir/features/onboarding/presentation/feature_walkthrough_screen.dart';
import 'package:sewakasir/features/organization/presentation/manage_organization_screen.dart';
import 'package:sewakasir/features/organization/presentation/payment_method_settings_screen.dart';
import 'package:sewakasir/features/organization/presentation/shift_schedule_screen.dart';
import 'package:sewakasir/features/organization/presentation/store_profile_screen.dart';
import 'package:sewakasir/features/organization/presentation/store_settings_screen.dart';
import 'package:sewakasir/features/organization/presentation/web_catalog_settings_screen.dart';
import 'package:sewakasir/features/organization/providers/organization_provider.dart';
import 'package:sewakasir/features/printer/presentation/printer_settings_screen.dart';
import 'package:sewakasir/features/vouchers/presentation/voucher_screen.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';
import 'package:sewakasir/shared/widgets/business_selector_sheet.dart';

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

class _MockVoucherNotifier extends VoucherNotifier {
  @override
  VoucherState build() => const VoucherState(isLoading: false, vouchers: []);

  @override
  Future<void> loadVouchers() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Widget buildSettingsWidget({
    Key? scopeKey,
    String role = 'owner',
    bool multiBranch = false,
    bool? shiftEnforcementEnabled,
  }) {
    final branches = <Map<String, dynamic>>[
      {'id': 10, 'name': 'Cabang Utama', 'is_central': true},
      if (multiBranch)
        {'id': 11, 'name': 'Cabang Selatan', 'is_central': false},
    ];
    return ProviderScope(
      key: scopeKey,
      overrides: [
        authProvider.overrideWith(
          () => _MockAuthNotifier(
            AuthState(
              user: {
                'id': 'usr-1',
                'name': 'Hadi Pratama',
                'email': 'hadi@rentcore.id',
                'role': role,
              },
              isAuthenticated: true,
            ),
          ),
        ),
        businessProvider.overrideWith(
          () => _MockBusinessNotifier(
            BusinessState(
              activeBusinessId: 1,
              activeBusinessName: 'RentCore Pusat',
              activeBranchId: 10,
              activeBranchName: 'Cabang Utama',
              businesses: [
                {
                  'id': 1,
                  'name': 'RentCore Pusat',
                  'role': role,
                  'shift_enforcement_enabled': ?shiftEnforcementEnabled,
                  'branches': branches,
                },
              ],
            ),
          ),
        ),
        organizationProvider.overrideWith(_MockOrganizationNotifier.new),
        voucherProvider.overrideWith(_MockVoucherNotifier.new),
        shiftScheduleProvider.overrideWith((ref, branchId) async => {}),
      ],
      child: const MaterialApp(home: StoreSettingsScreen()),
    );
  }

  group('StoreSettingsScreen Airy Minimalist Layout & Typography Tests', () {
    testWidgets('renders pure white borderless list, bare icons, compact header, and clean titles', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildSettingsWidget());
      await tester.pumpAndSettle();

      // White canvas & minimalist header
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, const Color(0xFFFFFFFF));

      final headerText = tester.widget<Text>(find.text('Pengaturan'));
      expect(headerText.style?.fontSize, 22);
      expect(headerText.style?.fontWeight, FontWeight.w700);
      expect(headerText.style?.color, const Color(0xFF0F172A));

      // Top account & active store header
      expect(find.byKey(const Key('settings_account_header')), findsOneWidget);
      expect(find.text('Hadi Pratama'), findsOneWidget);
      expect(find.text('hadi@rentcore.id • Owner'), findsOneWidget);
      expect(find.text('RentCore Pusat • Cabang Utama'), findsOneWidget);

      // Duplicate profile rows are gone; the header owns profile navigation.
      expect(find.text('Profil Pengguna'), findsNothing);
      expect(find.text('Status Kepegawaian'), findsNothing);

      // Section 1: TOKO & OPERASIONAL (4 items)
      expect(find.text('TOKO & OPERASIONAL'), findsOneWidget);
      expect(find.text('Profil Usaha & Katalog'), findsOneWidget);
      expect(find.text('Metode Pembayaran'), findsOneWidget);
      expect(find.text('QRIS, Tunai, Bank & E-Wallet'), findsOneWidget);
      expect(find.text('Aturan Sewa'), findsOneWidget);
      expect(find.text('Kelola Tim & Staf'), findsOneWidget);

      // Section 2: PERANGKAT, DATA & AKUN (4 items)
      expect(find.text('PERANGKAT, DATA & AKUN'), findsOneWidget);
      expect(find.text('Printer Thermal'), findsOneWidget);
      expect(find.text('Pelanggan, Promo & Data'), findsOneWidget);
      expect(find.text('Bantuan & Panduan'), findsOneWidget);
      expect(find.byKey(const Key('footer_logout_button')), findsOneWidget);

      // Single-location store hides Ganti button and branch-only Mutasi Unit;
      // Hapus Akun stays inside UserProfileScreen.
      expect(find.byKey(const Key('footer_switch_business_button')), findsNothing);
      expect(find.text('Mutasi Unit'), findsNothing);
      expect(find.byKey(const Key('menu_delete_account')), findsNothing);

      // Inline policy cards were moved out of main scroll body
      expect(find.byKey(const Key('late_pickup_policy_card')), findsNothing);
      expect(find.byKey(const Key('late_fee_policy_card')), findsNothing);

      expect(find.text('SewaKasir • Versi 1.0.0'), findsOneWidget);

      // Chevrons & compact bottom clearance (16-20px above the bottom dock)
      expect(find.byIcon(Icons.chevron_right_rounded), findsWidgets);
      final listView = tester.widget<ListView>(find.byType(ListView));
      expect(listView.padding, const EdgeInsets.only(top: 4, bottom: 20));
    });

    testWidgets('staff role hides team management and keeps employment status inside the profile view', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildSettingsWidget(role: 'staff'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('hadi@rentcore.id • Staff'), findsOneWidget);
      expect(find.text('Status Kepegawaian'), findsNothing);
      expect(find.text('Kelola Tim & Staf'), findsNothing);
      expect(find.text('Aturan Sewa'), findsOneWidget);
      expect(find.text('Lihat saja'), findsWidgets);
      // Old loud pills removed
      expect(find.text('Lihat Saja'), findsNothing);
      expect(find.text('Kepegawaian'), findsNothing);

      // Profile view carries the employment/resign status for non-owners.
      await tester.tap(find.byKey(const Key('settings_account_header')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('user_profile_resign_tile')), findsOneWidget);
      expect(find.text('Status Kepegawaian & Resign'), findsOneWidget);
    });

    testWidgets(
      'renders properly without RenderFlex overflow on small 320px screen',
      (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget(role: 'staff'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('TOKO & OPERASIONAL'), findsOneWidget);
        expect(find.text('Profil Usaha & Katalog'), findsOneWidget);
      },
    );

    testWidgets(
      'does not render redundant Cashier & Shift or Revenue Report links in Settings',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget());
        await tester.pumpAndSettle();

        expect(find.text('Kasir & Tutup Buku Shift'), findsNothing);
        expect(find.text('Shift Kasir & Jam Operasional'), findsNothing);
        expect(find.text('Laporan Pendapatan'), findsNothing);
        expect(find.text('Aturan Sewa'), findsOneWidget);
      },
    );

    testWidgets('shows Ganti button only on multi-branch stores and opens BusinessSelectorSheet', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // Single-location: Ganti hidden
      await tester.pumpWidget(buildSettingsWidget(multiBranch: false));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('footer_switch_business_button')), findsNothing);

      // Multi-branch: Ganti visible and opens BusinessSelectorSheet
      await tester.pumpWidget(
        buildSettingsWidget(
          scopeKey: const ValueKey('multi_branch_switch'),
          multiBranch: true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('footer_switch_business_button')));
      await tester.pumpAndSettle();

      expect(find.byType(BusinessSelectorSheet), findsOneWidget);
    });

    testWidgets('tapping Keluar Akun opens confirmation dialog', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildSettingsWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('footer_logout_button')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Apakah Anda yakin ingin keluar dari akun ini? Sesi Anda pada perangkat ini akan diakhiri.',
        ),
        findsOneWidget,
      );
      expect(find.text('Batal'), findsOneWidget);
      expect(find.text('Keluar'), findsOneWidget);

      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(find.text('Batal'), findsNothing);
    });
  });

  group('StoreSettingsScreen Navigation Targets & Sub-Sheets Tests', () {
    testWidgets('navigates to UserProfileScreen from the account header', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildSettingsWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings_account_header')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(UserProfileScreen), findsOneWidget);
    });

    testWidgets(
      'navigates to StoreProfileScreen & WebCatalogSettingsScreen via Profil Usaha & Katalog hub',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget());
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('menu_store_profile_catalog')));
        await tester.pumpAndSettle();
        expect(find.byType(TabBar), findsNothing);

        await tester.tap(find.byKey(const Key('tab_store_profile')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(StoreProfileScreen), findsOneWidget);

        Navigator.of(
          tester.element(find.byType(StoreProfileScreen)),
        ).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('menu_web_catalog')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(WebCatalogSettingsScreen), findsOneWidget);
      },
    );

    testWidgets(
      'navigates to PaymentMethodSettingsScreen when tapping Metode Pembayaran',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Metode Pembayaran'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(PaymentMethodSettingsScreen), findsOneWidget);
      },
    );

    testWidgets('navigates to CustomerDirectoryScreen & VoucherScreen via Pelanggan, Promo & Data hub', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildSettingsWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('menu_customers_promo_data')));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsNothing);

      await tester.tap(find.byKey(const Key('tab_customers')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CustomerDirectoryScreen), findsOneWidget);

      Navigator.of(
        tester.element(find.byType(CustomerDirectoryScreen)),
      ).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('tab_vouchers')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.byType(VoucherScreen), findsOneWidget);
    });

    testWidgets(
      'navigates to PrinterSettingsScreen when tapping Printer Thermal',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Printer Thermal'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(PrinterSettingsScreen), findsOneWidget);
      },
    );

    testWidgets(
      'single-location store defaults shift enforcement off and honors explicit opt-in',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget(multiBranch: false));
        await tester.pumpAndSettle();
        final singleState = ProviderScope.containerOf(
          tester.element(find.byType(StoreSettingsScreen)),
        ).read(businessProvider);
        expect(singleState.hasMultipleBranches, isFalse);
        expect(singleState.shiftEnforcementEnabled, isFalse);
        expect(find.text('Mutasi Unit'), findsNothing);
        expect(find.byKey(const Key('footer_switch_business_button')), findsNothing);

        await tester.pumpWidget(
          buildSettingsWidget(
            scopeKey: const ValueKey('single_opt_in'),
            multiBranch: false,
            shiftEnforcementEnabled: true,
          ),
        );
        await tester.pumpAndSettle();
        final optInState = ProviderScope.containerOf(
          tester.element(find.byType(StoreSettingsScreen)),
        ).read(businessProvider);
        expect(optInState.shiftEnforcementEnabled, isTrue);
      },
    );

    testWidgets(
      'navigates to ManageOrganizationScreen when tapping Kelola Tim & Staf',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget());
        await tester.pumpAndSettle();

        await tester.tap(find.text('Kelola Tim & Staf'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(ManageOrganizationScreen), findsOneWidget);
      },
    );

    testWidgets('navigates to ShiftScheduleScreen via Aturan Sewa hub Shift tab', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildSettingsWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('menu_rental_rules')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('menu_shift_schedule')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(find.byType(ShiftScheduleScreen), findsOneWidget);
    });

    testWidgets(
      'Bantuan & Panduan consolidates the 3 guide actions and Kebijakan Privasi',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(buildSettingsWidget());
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('menu_help_support')));
        await tester.pumpAndSettle();

        final appGuide = find.byKey(const Key('menu_app_guide'));
        await tester.scrollUntilVisible(
          appGuide,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byKey(const Key('menu_home_spotlight_tour')), findsOneWidget);
        expect(
          find.byKey(const Key('menu_reset_all_screen_tours')),
          findsOneWidget,
        );
        expect(appGuide, findsOneWidget);
        expect(find.byKey(const Key('menu_privacy_policy')), findsOneWidget);

        await tester.tap(appGuide);
        await tester.pumpAndSettle();
        expect(find.byType(FeatureWalkthroughScreen), findsOneWidget);
      },
    );
  });

  group('Airy Minimalist Settings Sub-Screen Design Tokens', () {
    testWidgets(
      'UserProfileScreen uses pure #FFFFFF canvas and Obsidian #0F172A primary CTA for password creation',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                () => _MockAuthNotifier(
                  AuthState(
                    user: {
                      'id': 'usr-g1',
                      'name': 'Dina',
                      'email': 'dina@rentcore.id',
                      'role': 'owner',
                      'has_password': false,
                      'auth_provider': 'google',
                    },
                    isAuthenticated: true,
                  ),
                ),
              ),
              businessProvider.overrideWith(
                () => _MockBusinessNotifier(
                  const BusinessState(activeBusinessId: 1),
                ),
              ),
            ],
            child: const MaterialApp(home: UserProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, const Color(0xFFFFFFFF));

        final createPwdBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Buat Kata Sandi Sekarang'),
        );
        final bg = createPwdBtn.style?.backgroundColor?.resolve({});
        expect(bg, const Color(0xFF0F172A));
      },
    );

    testWidgets(
      'StoreProfileScreen renders #FFFFFF canvas, uppercase header, and sticky Simpan Profil Toko CTA',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                () => _MockAuthNotifier(
                  AuthState(
                    user: {'id': 'usr-1', 'name': 'Hadi', 'role': 'owner'},
                    isAuthenticated: true,
                  ),
                ),
              ),
              businessProvider.overrideWith(
                () => _MockBusinessNotifier(
                  BusinessState(
                    activeBusinessId: 1,
                    activeBusinessName: 'RentCore Pusat',
                    businesses: [
                      {
                        'id': 1,
                        'name': 'RentCore Pusat',
                        'role': 'owner',
                      },
                    ],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: StoreProfileScreen()),
          ),
        );
        await tester.pumpAndSettle();

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
        expect(scaffold.backgroundColor, const Color(0xFFFFFFFF));
        expect(find.text('IDENTITAS TOKO & HEADER STRUK'), findsOneWidget);
        expect(find.text('Simpan Profil Toko'), findsOneWidget);
      },
    );
  });
}
