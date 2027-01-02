import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewakasir/core/constants/navigation_keys.dart';
import 'package:sewakasir/core/models/thermal_printer_models.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/presentation/login_screen.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/domain/return_late_fee_calculator.dart';
import 'package:sewakasir/features/bookings/presentation/return_wizard_screen.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/cash_drawer_shift_modal.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/shift_history_view.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/onboarding/presentation/business_setup_wizard_screen.dart';
import 'package:sewakasir/main.dart';

class _StubBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _StubBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

class _StubAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _StubAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _RevokedStaffAuthRepository extends AuthRepository {
  Map<String, dynamic>? sessionData;
  List<dynamic> businessesPayload;
  int logoutCalled = 0;

  _RevokedStaffAuthRepository({
    required this.sessionData,
    required this.businessesPayload,
  });

  @override
  Future<Map<String, dynamic>?> checkSession() async => sessionData;

  @override
  Future<List<dynamic>> fetchBusinesses() async => businessesPayload;

  @override
  Future<void> logout() async {
    logoutCalled++;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('active_business_id');
    await prefs.remove('active_branch_id');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('ReturnWizardScreen unconfigured/zero late fee warning', () {
    test('ReturnLateFeeCalculator marks unconfigured and zero rates accurately', () {
      final overdueEndAt = DateTime.now().subtract(const Duration(hours: 3)).toIso8601String();
      final booking = <String, dynamic>{
        'id': 1,
        'booking_code': 'BK-ZERO-01',
        'status': 'rented',
        'end_at': overdueEndAt,
        'customer': {'name': 'Budi'},
        'items': [
          {
            'item_type': 'primary',
            'status': 'active',
            'asset': {'asset_code': 'CAM-01', 'model': {'name': 'Sony A7'}},
          },
        ],
      };

      final zeroBizRes = ReturnLateFeeCalculator.calculate(
        booking: booking,
        activeBusiness: {'late_fee_default_rate': 0, 'late_fee_grace_minutes': 15},
      );
      expect(zeroBizRes.isLateFeeRateUnconfigured, isTrue);
      expect(zeroBizRes.calculatedPenalty, 0);

      final serverNoneRes = ReturnLateFeeCalculator.calculate(
        booking: booking,
        activeBusiness: {'late_fee_default_rate': 0},
        liveBreakdown: {
          'raw_overdue_minutes': 180,
          'billable_minutes': 180,
          'billable_hours': 3,
          'applied_rate': 0,
          'rate_source': 'none',
          'calculated_fee': 0,
        },
      );
      expect(serverNoneRes.isLateFeeRateUnconfigured, isTrue);

      final configuredRes = ReturnLateFeeCalculator.calculate(
        booking: booking,
        activeBusiness: {'late_fee_default_rate': 25000, 'late_fee_grace_minutes': 15},
      );
      expect(configuredRes.isLateFeeRateUnconfigured, isFalse);
      expect(configuredRes.calculatedPenalty, greaterThan(0));
    });

    testWidgets(
      'ReturnWizardScreen displays amber warning when late fee rate is 0 and hides it when configured',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final booking = <String, dynamic>{
          'id': 42,
          'booking_code': 'BK-WARN-01',
          'status': 'rented',
          'end_at': DateTime.now().subtract(const Duration(hours: 2)).toIso8601String(),
          'customer': {'name': 'Siti'},
          'late_fee_preview': {
            'raw_overdue_minutes': 120,
            'grace_minutes': 15,
            'billable_minutes': 120,
            'billable_hours': 2,
            'applied_rate': 0,
            'rate_source': 'none',
            'calculated_fee': 0,
          },
          'items': [
            {
              'item_type': 'primary',
              'status': 'active',
              'asset': {
                'asset_code': 'GEN-01',
                'model': {'name': 'Tenda Dome 4P', 'category': {'name': 'Outdoor'}},
              },
            },
          ],
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _StubBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    businesses: [
                      {'id': 1, 'name': 'Toko Rental', 'late_fee_default_rate': 0},
                    ],
                  ),
                ),
              ),
            ],
            child: MaterialApp(home: ReturnWizardScreen(booking: booking)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('return_unconfigured_late_fee_warning')),
          findsOneWidget,
        );
        expect(find.text('Tarif Denda Belum Diatur (Rp 0/jam)'), findsOneWidget);

        // Now with configured late fee rate > 0: warning must disappear
        final configuredBooking = Map<String, dynamic>.from(booking)
          ..['late_fee_preview'] = {
            'raw_overdue_minutes': 120,
            'grace_minutes': 15,
            'billable_minutes': 120,
            'billable_hours': 2,
            'applied_rate': 20000,
            'rate_source': 'business_default',
            'calculated_fee': 40000,
          };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _StubBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    businesses: [
                      {'id': 1, 'name': 'Toko Rental', 'late_fee_default_rate': 20000},
                    ],
                  ),
                ),
              ),
            ],
            child: MaterialApp(home: ReturnWizardScreen(booking: configuredBooking)),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('return_unconfigured_late_fee_warning')),
          findsNothing,
        );
      },
    );
  });

  group('Resigned branch staff redirect to LoginScreen', () {
    testWidgets(
      'Previously active staff whose businesses become empty is logged out to LoginScreen (never BusinessSetupWizardScreen)',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'active_business_id': 77,
          'active_branch_id': 88,
          AuthRepository.introOnboardingSeenKey: true,
        });

        final repo = _RevokedStaffAuthRepository(
          sessionData: {
            'user': {
              'id': 'staff-resigned-1',
              'name': 'Agus Cabang',
              'email': 'agus@sewakasir.id',
              'role': 'staff',
              'is_platform_admin': false,
            },
            'businesses': [],
          },
          businessesPayload: [],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authRepositoryProvider.overrideWithValue(repo)],
            child: MaterialApp(
              navigatorKey: rootNavigatorKey,
              home: const AuthRoutingGate(),
              routes: {'/login': (_) => const AuthRoutingGate()},
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        expect(repo.logoutCalled, 1);
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(BusinessSetupWizardScreen), findsNothing);
      },
    );
  });

  group('Shift closing & shift history payment method breakdown', () {
    final sampleClosedShift = <String, dynamic>{
      'id': 91,
      'shift_number': 'SHF-MTR-270102-01',
      'branch_name': 'Cabang Mataram',
      'opened_by_name': 'Kasir Budi',
      'closed_by_name': 'Kasir Budi',
      'opened_at': '2027-01-02T01:00:00Z',
      'closed_at': '2027-01-02T10:00:00Z',
      'status': 'closed',
      'opening_cash_float': 250000.0,
      'total_transactions': 6,
      'total_revenue': 700000.0,
      'cash_inflow': 350000.0,
      'cash_outflow': 0.0,
      'non_cash_inflow': 350000.0,
      'cash_expenses': 50000.0,
      'expected_cash_total': 550000.0,
      'actual_cash_counted': 550000.0,
      'cash_difference': 0.0,
      'payment_breakdown': [
        {
          'code': 'CASH',
          'label': 'Tunai',
          'is_cash': true,
          'inflow': 350000.0,
          'outflow': 0.0,
          'net': 350000.0,
          'transaction_count': 3,
        },
        {
          'code': 'QRIS',
          'label': 'QRIS',
          'is_cash': false,
          'inflow': 200000.0,
          'outflow': 0.0,
          'net': 200000.0,
          'transaction_count': 2,
        },
        {
          'code': 'TRANSFER',
          'label': 'Transfer Bank',
          'is_cash': false,
          'inflow': 150000.0,
          'outflow': 0.0,
          'net': 150000.0,
          'transaction_count': 1,
        },
      ],
    };

    test('ESC/POS closing shift slip includes Total Omset and each payment method', () {
      final bytes = buildUnifiedClosingShiftSlipBytes(
        shiftData: sampleClosedShift,
        printerSettings: const ReceiptCustomizationSettings(),
      );
      final text = latin1.decode(bytes, allowInvalid: true);
      expect(text, contains('700.000'));
      expect(text, contains('Tunai'));
      expect(text, contains('350.000'));
      expect(text, contains('QRIS'));
      expect(text, contains('200.000'));
      expect(text, contains('Transfer Bank'));
      expect(text, contains('150.000'));
    });

    testWidgets(
      'ShiftHistoryView card and Audit Rekap Shift modal display Total Pendapatan and Tunai/QRIS/Transfer Bank',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                () => _StubAuthNotifier(
                  const AuthState(
                    isAuthenticated: true,
                    user: {'id': 'u1', 'name': 'Owner', 'role': 'owner'},
                  ),
                ),
              ),
              businessProvider.overrideWith(
                () => _StubBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    activeBranchId: 10,
                    activeBranchName: 'Cabang Mataram',
                    businesses: [
                      {'id': 1, 'name': 'Toko Rental', 'role': 'owner'},
                    ],
                  ),
                ),
              ),
              shiftHistoryProvider.overrideWith(
                (ref) async => [sampleClosedShift],
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: ShiftHistoryView()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Total Pendapatan'), findsOneWidget);
        expect(find.text('Rp 700.000'), findsOneWidget);
        expect(
          find.byKey(const Key('shift_history_payment_breakdown_91')),
          findsOneWidget,
        );
        expect(find.text('Tunai (3x)'), findsOneWidget);
        expect(find.text('Rp 350.000'), findsOneWidget);
        expect(find.text('QRIS (2x)'), findsOneWidget);
        expect(find.text('Rp 200.000'), findsOneWidget);
        expect(find.text('Transfer Bank (1x)'), findsOneWidget);
        expect(find.text('Rp 150.000'), findsOneWidget);

        // Open Audit Rekap Shift modal
        await tester.tap(find.text('Lihat Rekap'));
        await tester.pumpAndSettle();

        expect(find.text('Total Pendapatan Shift'), findsOneWidget);
        expect(find.text('Kas Masuk Tunai'), findsOneWidget);
        expect(find.text('  QRIS (2x)'), findsOneWidget);
        expect(find.text('  Transfer Bank (1x)'), findsOneWidget);

        // Close Audit Rekap modal and verify Reprint preview also shows breakdown
        await tester.tap(find.text('Cetak Ulang Struk Closing'));
        await tester.pumpAndSettle();

        expect(find.text('Total Pendapatan:'), findsOneWidget);
        expect(find.text('  QRIS (2x):'), findsOneWidget);
        expect(find.text('  Transfer Bank (1x):'), findsOneWidget);
      },
    );
  });
}
