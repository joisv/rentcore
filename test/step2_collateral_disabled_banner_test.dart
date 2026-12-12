import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/theme/app_theme.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/direct_rental_step2_customer.dart';
import 'package:sewakasir/features/organization/presentation/collateral_settings_screen.dart';
import 'package:sewakasir/shared/widgets/collateral_picker_section.dart';

class _FakeAuthNotifier extends AuthNotifier {
  final String role;
  _FakeAuthNotifier(this.role);

  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        isLoading: false,
        user: {'id': 'u1', 'name': 'Test User', 'role': role},
      );
}

class _FakeCollateralAuthRepository extends AuthRepository {
  final String role;
  bool enableCollateral;
  bool requireCollateral = false;
  List<Map<String, dynamic>> collateralTypes;

  _FakeCollateralAuthRepository({
    required this.role,
    this.enableCollateral = false,
  }) : collateralTypes = [
          {
            'id': 'cash_deposit',
            'name': 'Deposit Tunai',
            'input_mode': 'cash_deposit',
            'is_active': true,
          },
          {
            'id': 'ektp',
            'name': 'e-KTP',
            'input_mode': 'vault_slot',
            'is_active': true,
          },
        ];

  @override
  Future<Map<String, dynamic>> getCollateralSettings(int businessId) async => {
        'enable_collateral': enableCollateral,
        'require_collateral': requireCollateral,
        'collateral_types': collateralTypes,
      };

  @override
  Future<Map<String, dynamic>> updateCollateralSettings(
    int businessId, {
    required bool enableCollateral,
    required bool requireCollateral,
    required List<Map<String, dynamic>> collateralTypes,
  }) async {
    this.enableCollateral = enableCollateral;
    this.requireCollateral = requireCollateral;
    this.collateralTypes = collateralTypes;
    return {
      'enable_collateral': enableCollateral,
      'require_collateral': requireCollateral,
      'collateral_types': collateralTypes,
    };
  }

  @override
  Future<List<dynamic>> fetchBusinesses() async => [
        {
          'id': 1,
          'name': 'SewaKasir Flagship',
          'role': role,
          'enable_collateral': enableCollateral,
          'require_collateral': requireCollateral,
          'collateral_types': collateralTypes,
          'branches': [
            {'id': 10, 'name': 'Pusat', 'code': 'PST', 'is_central': true},
          ],
        },
      ];
}

Widget _buildStep2Harness({
  required GlobalKey<FormState> formKey,
  required TextEditingController nameController,
  required TextEditingController phoneController,
  required TextEditingController addressController,
  required TextEditingController noteController,
  required TextEditingController depositController,
}) {
  return Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: DirectRentalStep2CustomerSection(
        formKey: formKey,
        nameController: nameController,
        phoneController: phoneController,
        addressController: addressController,
        collateralNoteController: noteController,
        collateralDepositController: depositController,
        isSearchingCustomer: false,
        onSearchCustomer: () {},
        resolveEffectiveCollateralTypeId: (_) => 'ektp',
        safeSlots: const ['Brankas A, Slot 01'],
        selectedSafeSlot: 'Brankas A, Slot 01',
        isScheduledBooking: false,
        onCollateralTypeSelected: (_) {},
        onVaultSlotChanged: (_) {},
        foundCustomer: null,
        customerLookupMessage: null,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DirectRentalStep2CustomerSection Collateral Disabled Info Banner', () {
    testWidgets(
      '1. Owner sees banner + "Buka Pengaturan" when disabled, navigates to CollateralSettingsScreen, and Step 2 updates live on return',
      (tester) async {
        final fakeRepo = _FakeCollateralAuthRepository(
          role: 'owner',
          enableCollateral: false,
        );
        final formKey = GlobalKey<FormState>();
        final nameC = TextEditingController();
        final phoneC = TextEditingController();
        final addressC = TextEditingController();
        final noteC = TextEditingController();
        final depositC = TextEditingController();
        addTearDown(() {
          nameC.dispose();
          phoneC.dispose();
          addressC.dispose();
          noteC.dispose();
          depositC.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
              authProvider.overrideWith(() => _FakeAuthNotifier('owner')),
              businessProvider.overrideWith(BusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: _buildStep2Harness(
                formKey: formKey,
                nameController: nameC,
                phoneController: phoneC,
                addressController: addressC,
                noteController: noteC,
                depositController: depositC,
              ),
            ),
          ),
        );

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DirectRentalStep2CustomerSection)),
        );
        await container.read(businessProvider.notifier).loadInitialContext();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('step2_collateral_disabled_banner')),
          findsOneWidget,
        );
        expect(find.text('Jaminan & deposit belum aktif'), findsOneWidget);
        expect(
          find.byKey(const Key('step2_open_collateral_settings_button')),
          findsOneWidget,
        );
        expect(find.text('Buka Pengaturan'), findsOneWidget);
        expect(find.byType(CollateralPickerSection), findsNothing);

        // Tap "Buka Pengaturan" -> navigates to editable CollateralSettingsScreen
        await tester.tap(
          find.byKey(const Key('step2_open_collateral_settings_button')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CollateralSettingsScreen), findsOneWidget);
        expect(find.byKey(const Key('save_collateral_settings_button')), findsOneWidget);

        // Enable collateral, save, and navigate back
        await tester.tap(find.byKey(const Key('switch_enable_collateral')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('save_collateral_settings_button')));
        await tester.pumpAndSettle();

        Navigator.of(
          tester.element(find.byType(CollateralSettingsScreen)),
        ).pop();
        await tester.pumpAndSettle();

        // Step 2 immediately hides the banner and shows CollateralPickerSection
        expect(
          find.byKey(const Key('step2_collateral_disabled_banner')),
          findsNothing,
        );
        expect(find.byType(CollateralPickerSection), findsOneWidget);
      },
    );

    testWidgets(
      '2. Admin sees inline info banner with "Buka Pengaturan" button when disabled',
      (tester) async {
        final fakeRepo = _FakeCollateralAuthRepository(
          role: 'admin',
          enableCollateral: false,
        );
        final formKey = GlobalKey<FormState>();
        final nameC = TextEditingController();
        final phoneC = TextEditingController();
        final addressC = TextEditingController();
        final noteC = TextEditingController();
        final depositC = TextEditingController();
        addTearDown(() {
          nameC.dispose();
          phoneC.dispose();
          addressC.dispose();
          noteC.dispose();
          depositC.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
              authProvider.overrideWith(() => _FakeAuthNotifier('admin')),
              businessProvider.overrideWith(BusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: _buildStep2Harness(
                formKey: formKey,
                nameController: nameC,
                phoneController: phoneC,
                addressController: addressC,
                noteController: noteC,
                depositController: depositC,
              ),
            ),
          ),
        );

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DirectRentalStep2CustomerSection)),
        );
        await container.read(businessProvider.notifier).loadInitialContext();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('step2_collateral_disabled_banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('step2_open_collateral_settings_button')),
          findsOneWidget,
        );
        expect(find.text('Buka Pengaturan'), findsOneWidget);
      },
    );

    testWidgets(
      '3. Staff sees info-only banner without "Buka Pengaturan" button when disabled',
      (tester) async {
        final fakeRepo = _FakeCollateralAuthRepository(
          role: 'staff',
          enableCollateral: false,
        );
        final formKey = GlobalKey<FormState>();
        final nameC = TextEditingController();
        final phoneC = TextEditingController();
        final addressC = TextEditingController();
        final noteC = TextEditingController();
        final depositC = TextEditingController();
        addTearDown(() {
          nameC.dispose();
          phoneC.dispose();
          addressC.dispose();
          noteC.dispose();
          depositC.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
              authProvider.overrideWith(() => _FakeAuthNotifier('staff')),
              businessProvider.overrideWith(BusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: _buildStep2Harness(
                formKey: formKey,
                nameController: nameC,
                phoneController: phoneC,
                addressController: addressC,
                noteController: noteC,
                depositController: depositC,
              ),
            ),
          ),
        );

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DirectRentalStep2CustomerSection)),
        );
        await container.read(businessProvider.notifier).loadInitialContext();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('step2_collateral_disabled_banner')),
          findsOneWidget,
        );
        expect(find.textContaining('Hubungi Owner atau Admin'), findsOneWidget);
        expect(
          find.byKey(const Key('step2_open_collateral_settings_button')),
          findsNothing,
        );
        expect(find.text('Buka Pengaturan'), findsNothing);
      },
    );

    testWidgets(
      '4. Banner is hidden and CollateralPickerSection renders when enable_collateral is true',
      (tester) async {
        final fakeRepo = _FakeCollateralAuthRepository(
          role: 'owner',
          enableCollateral: true,
        );
        final formKey = GlobalKey<FormState>();
        final nameC = TextEditingController();
        final phoneC = TextEditingController();
        final addressC = TextEditingController();
        final noteC = TextEditingController();
        final depositC = TextEditingController();
        addTearDown(() {
          nameC.dispose();
          phoneC.dispose();
          addressC.dispose();
          noteC.dispose();
          depositC.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeRepo),
              authProvider.overrideWith(() => _FakeAuthNotifier('owner')),
              businessProvider.overrideWith(BusinessNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: _buildStep2Harness(
                formKey: formKey,
                nameController: nameC,
                phoneController: phoneC,
                addressController: addressC,
                noteController: noteC,
                depositController: depositC,
              ),
            ),
          ),
        );

        final container = ProviderScope.containerOf(
          tester.element(find.byType(DirectRentalStep2CustomerSection)),
        );
        await container.read(businessProvider.notifier).loadInitialContext();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('step2_collateral_disabled_banner')),
          findsNothing,
        );
        expect(find.byType(CollateralPickerSection), findsOneWidget);
      },
    );
  });
}
