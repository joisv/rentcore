import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/theme/app_theme.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_repository_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/financial_activity_ledger_screen.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/cashier_shift_view.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/quick_open_shift_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/cashier/utils/shift_recovery_helper.dart';
import 'package:sewakasir/features/organization/presentation/widgets/organization_branches_section.dart';
import 'package:sewakasir/features/organization/providers/organization_provider.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

DioException _shiftNotActiveError() {
  final req = RequestOptions(path: '/cashier/pay');
  final resp = Response<dynamic>(
    requestOptions: req,
    statusCode: 422,
    data: {
      'success': false,
      'code': 'SHIFT_NOT_ACTIVE',
      'message':
          'Shift belum dibuka. Buka shift kasir terlebih dahulu sebelum memproses transaksi.',
      'errors': {
        'shift': [
          'Shift belum dibuka. Buka shift kasir terlebih dahulu sebelum memproses transaksi.',
        ],
        'code': ['SHIFT_NOT_ACTIVE'],
      },
    },
  );
  return DioException(
    requestOptions: req,
    response: resp,
    type: DioExceptionType.badResponse,
    error: ApiException.fromDioException(
      DioException(
        requestOptions: req,
        response: resp,
        type: DioExceptionType.badResponse,
      ),
    ),
  );
}

class _StaticBusinessNotifier extends BusinessNotifier {
  final BusinessState initialState;
  _StaticBusinessNotifier(this.initialState);

  @override
  BusinessState build() => initialState;

  @override
  Future<void> refreshSilently() async {}
}

class _RecoveryFakeCashierRepo extends CashierRepository {
  bool hasActiveShift;
  bool shiftEnforcementEnabled;
  int openShiftCalls = 0;
  double? lastOpenedFloat;
  String? lastOpenKey;
  int approveExpenseCalls = 0;
  final List<String?> seenApproveKeys = [];
  Completer<void>? approveFirstAttemptGate;

  _RecoveryFakeCashierRepo({
    this.hasActiveShift = false,
    this.shiftEnforcementEnabled = true,
  });

  @override
  Future<Map<String, dynamic>> fetchExpenses({
    int? branchId,
    bool allBranches = false,
    String? startDate,
    String? endDate,
  }) async {
    return {
      'expenses': [
        {
          'id': 501,
          'expense_number': 'EXP-PEND-01',
          'branch_id': branchId ?? 1,
          'title': 'Perbaikan AC Toko',
          'amount': 350000.0,
          'payment_source': 'cash_drawer',
          'status': 'pending_approval',
          'requested_by_name': 'Kasir Budi',
          'created_at': '2026-12-24T10:00:00+07:00',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> approveExpense({
    required int expenseId,
    int? branchId,
    String? idempotencyKey,
  }) async {
    approveExpenseCalls++;
    seenApproveKeys.add(idempotencyKey);
    if (approveExpenseCalls == 1 && approveFirstAttemptGate != null) {
      await approveFirstAttemptGate!.future;
    }
    if (!hasActiveShift && shiftEnforcementEnabled) {
      throw _shiftNotActiveError();
    }
    return {'id': expenseId, 'status': 'disbursed'};
  }

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async {
    return {
      'has_active_shift': hasActiveShift,
      'shift_enforcement_enabled': shiftEnforcementEnabled,
      'shift': hasActiveShift
          ? {
              'id': 77,
              'shift_number': 'SHF-REC-01',
              'status': 'open',
              'opening_cash_float': lastOpenedFloat ?? 0.0,
            }
          : null,
    };
  }

  @override
  Future<Map<String, dynamic>> openShift({
    required double openingCashFloat,
    int? branchId,
    String? notes,
    String? idempotencyKey,
  }) async {
    openShiftCalls++;
    lastOpenedFloat = openingCashFloat;
    lastOpenKey = idempotencyKey;
    hasActiveShift = true;
    return {
      'id': 77,
      'shift_number': 'SHF-REC-01',
      'status': 'open',
      'opening_cash_float': openingCashFloat,
    };
  }

  @override
  Future<Map<String, dynamic>> fetchClosingSummary({
    int? branchId,
    bool allBranches = false,
    String? date,
    String? startDate,
    String? endDate,
  }) async {
    return {
      'total_revenue': 175000.0,
      'breakdown_by_method': {
        'Tunai': {'count': 2, 'total': 175000.0},
      },
      'cash_drawer_expenses': 20000.0,
      'cash_reconciliation': {
        'is_blind_close': false,
        'opening_cash_float': 100000.0,
        'net_cash_revenue': 250000.0,
        'cash_drawer_expenses': 20000.0,
        'non_shift_net_cash': 75000.0,
        'non_shift_cash_expenses': 10000.0,
        'expected_cash_in_drawer': 330000.0,
      },
    };
  }
}

class _RecoveryFakePaymentRepo extends PaymentRepository {
  final _RecoveryFakeCashierRepo cashierRepo;
  final List<String?> seenIdempotencyKeys = [];
  int executeCalls = 0;

  _RecoveryFakePaymentRepo(this.cashierRepo);

  @override
  Future<PaymentResult> executePayment({
    required PaymentContext context,
    int? paymentMethodId,
    required String paymentMethodCode,
    required String paymentMethodName,
    required double amountToPay,
    double? cashReceived,
    String? notes,
    String? idempotencyKey,
    String? externalReference,
  }) async {
    executeCalls++;
    seenIdempotencyKeys.add(idempotencyKey);
    if (!cashierRepo.hasActiveShift && cashierRepo.shiftEnforcementEnabled) {
      throw _shiftNotActiveError();
    }
    return PaymentResult(
      status: PaymentStatus.completed,
      transactionCode: 'TX-REC-001',
      receiptNumber: 'REC-REC-001',
      amountPaid: amountToPay,
      cashReceived: cashReceived ?? amountToPay,
      cashChange: 0,
      paymentMethodCode: paymentMethodCode,
      paymentMethodName: paymentMethodName,
    );
  }
}

class _FakeAddBranchAuthRepo extends AuthRepository {
  bool? capturedShiftEnforcementEnabled;
  String? capturedName;
  String? capturedCode;

  @override
  Future<Map<String, dynamic>> createBranch(
    int businessId, {
    required String name,
    required String code,
    String? city,
    String? address,
    String? phone,
    bool? shiftEnforcementEnabled,
  }) async {
    capturedName = name;
    capturedCode = code;
    capturedShiftEnforcementEnabled = shiftEnforcementEnabled;
    return {'id': 2, 'name': name, 'code': code, 'is_active': true};
  }

  @override
  Future<List<dynamic>> fetchBranches(int businessId) async => [
    {'id': 1, 'name': 'Cabang Pusat', 'code': 'PST', 'is_active': true},
    {'id': 2, 'name': capturedName ?? 'Cabang 2', 'code': capturedCode ?? 'CB2', 'is_active': true},
  ];
}

class _StaticOrgNotifier extends OrganizationNotifier {
  final OrganizationState initialState;
  _StaticOrgNotifier(this.initialState);

  @override
  OrganizationState build() => initialState;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('runWithShiftRecovery unit & widget behavior', () {
    testWidgets('normal success executes action once without opening modal', (
      tester,
    ) async {
      int actionCalls = 0;
      int modalCalls = 0;
      String? result;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () async {
                    result = await runWithShiftRecovery<String>(
                      context: context,
                      ref: ref,
                      branchId: 1,
                      action: () async {
                        actionCalls++;
                        return 'ok';
                      },
                      openShiftModal: (_, _, _) async {
                        modalCalls++;
                        return true;
                      },
                    );
                  },
                  child: const Text('Run'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Run'));
      await tester.pumpAndSettle();

      expect(result, 'ok');
      expect(actionCalls, 1);
      expect(modalCalls, 0);
    });

    testWidgets(
      '422 SHIFT_NOT_ACTIVE opens QuickOpenShiftModal, opens shift once, and retries action once with identical idempotency key',
      (tester) async {
        final fakeCashierRepo = _RecoveryFakeCashierRepo(hasActiveShift: false);
        final keys = <String>[];
        const stickyKey = 'sticky-uuid-1234';
        String? result;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(fakeCashierRepo),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    activeBranchId: 1,
                    activeBranchName: 'Cabang Pusat',
                    businesses: [
                      {
                        'id': 1,
                        'name': 'Toko Uji',
                        'role': 'owner',
                        'shift_enforcement_enabled': true,
                        'active_branch_count': 2,
                        'branches': [
                          {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
                        ],
                      },
                    ],
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () async {
                      result = await runWithShiftRecovery<String>(
                        context: context,
                        ref: ref,
                        branchId: 1,
                        action: () async {
                          keys.add(stickyKey);
                          if (!fakeCashierRepo.hasActiveShift) {
                            throw _shiftNotActiveError();
                          }
                          return 'retried-ok';
                        },
                      );
                    },
                    child: const Text('Trigger'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        // Modal opened with title, branch badge, default Rp 0, chips, and CTA
        expect(find.byType(QuickOpenShiftModal), findsOneWidget);
        expect(find.text('Shift Kasir Belum Dibuka'), findsOneWidget);
        expect(find.text('Cabang Pusat'), findsOneWidget);
        expect(find.text('Rp 0'), findsOneWidget);
        expect(find.text('Rp 100.000'), findsOneWidget);
        expect(find.text('Rp 200.000'), findsOneWidget);
        expect(find.text('Buka Shift & Lanjut'), findsOneWidget);

        await tester.tap(find.byKey(const Key('quick_open_shift_submit_button')));
        await tester.pumpAndSettle();

        expect(find.byType(QuickOpenShiftModal), findsNothing);
        expect(fakeCashierRepo.openShiftCalls, 1);
        expect(fakeCashierRepo.lastOpenedFloat, 0.0);
        expect(keys, [stickyKey, stickyKey]);
        expect(result, 'retried-ok');
      },
    );

    testWidgets(
      'user cancel aborts with ShiftRecoveryCancelledException and does not retry action',
      (tester) async {
        int actionCalls = 0;
        bool cancelled = false;

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () async {
                      try {
                        await runWithShiftRecovery<void>(
                          context: context,
                          ref: ref,
                          branchId: 1,
                          action: () async {
                            actionCalls++;
                            throw _shiftNotActiveError();
                          },
                          openShiftModal: (_, _, _) async => false,
                        );
                      } on ShiftRecoveryCancelledException {
                        cancelled = true;
                      }
                    },
                    child: const Text('Trigger'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        expect(cancelled, isTrue);
        expect(actionCalls, 1);
      },
    );

    testWidgets(
      'retry failure surfaces error directly and NEVER reopens QuickOpenShiftModal (no loop)',
      (tester) async {
        int actionCalls = 0;
        int modalCalls = 0;
        Object? caughtError;

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () async {
                      try {
                        await runWithShiftRecovery<void>(
                          context: context,
                          ref: ref,
                          branchId: 1,
                          action: () async {
                            actionCalls++;
                            // Even if retry throws SHIFT_NOT_ACTIVE again, it must NOT loop!
                            throw _shiftNotActiveError();
                          },
                          openShiftModal: (_, _, _) async {
                            modalCalls++;
                            return true;
                          },
                        );
                      } catch (e) {
                        caughtError = e;
                      }
                    },
                    child: const Text('Trigger'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Trigger'));
        await tester.pumpAndSettle();

        expect(modalCalls, 1);
        expect(actionCalls, 2);
        expect(caughtError, isNotNull);
        expect(ApiClient.extractErrorCode(caughtError!), 'SHIFT_NOT_ACTIVE');
      },
    );
  });

  group('Payment sheets 1-tap recovery, solo mode, closing summary & add branch', () {
    testWidgets(
      'Payment sheet submit stays tappable when shift is closed, launches QuickOpenShiftModal, and auto-completes payment with same idempotency key',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeCashierRepo = _RecoveryFakeCashierRepo(
          hasActiveShift: false,
          shiftEnforcementEnabled: true,
        );
        final fakePaymentRepo = _RecoveryFakePaymentRepo(fakeCashierRepo);

        final ctx = PaymentContext.booking(
          customerName: 'Siti',
          deviceName: 'iPhone 15',
          totalAmount: 150000.0,
          branchId: 1,
          branchName: 'Cabang Pusat',
          idempotencyKey: 'pay-sticky-key-99',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(fakeCashierRepo),
              paymentRepositoryProvider.overrideWithValue(fakePaymentRepo),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    activeBranchId: 1,
                    activeBranchName: 'Cabang Pusat',
                    businesses: [
                      {
                        'id': 1,
                        'name': 'Toko Sewa',
                        'role': 'owner',
                        'shift_enforcement_enabled': true,
                        'active_branch_count': 2,
                        'branches': [
                          {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
                        ],
                      },
                    ],
                  ),
                ),
              ),
              paymentMethodsForBranchProvider(1).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(1).overrideWith(
                (ref) async => {
                  'config': {'cash_enabled': true},
                },
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: PaymentPage(paymentContext: ctx),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Cash sheet and tap PROSES PEMBAYARAN directly (button must NOT be disabled)
        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();

        final processBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('cash_sheet_process_button')),
        );
        expect(processBtn.onPressed, isNotNull);

        await tester.tap(find.byKey(const Key('cash_sheet_process_button')));
        await tester.pumpAndSettle();

        // 422 SHIFT_NOT_ACTIVE triggers QuickOpenShiftModal
        expect(find.byType(QuickOpenShiftModal), findsOneWidget);
        expect(find.text('Buka Shift & Lanjut'), findsOneWidget);

        // Tap "Buka Shift & Lanjut" -> opens shift and auto-retries payment with same key
        await tester.tap(find.byKey(const Key('quick_open_shift_submit_button')));
        await tester.pumpAndSettle();

        expect(fakeCashierRepo.openShiftCalls, 1);
        expect(fakePaymentRepo.executeCalls, 2);
        expect(fakePaymentRepo.seenIdempotencyKeys, [
          'pay-sticky-key-99',
          'pay-sticky-key-99',
        ]);
        expect(find.text('Pembayaran Sukses'), findsOneWidget);
      },
    );

    testWidgets(
      'Solo mode (shift_enforcement_enabled == false) hides amber banner on PaymentPage and parses activeBranchCount',
      (tester) async {
        const soloState = BusinessState(
          activeBusinessId: 1,
          activeBranchId: 1,
          activeBranchName: 'Outlet Utama',
          businesses: [
            {
              'id': 1,
              'name': 'Solo Rental',
              'role': 'staff',
              'shift_enforcement_enabled': false,
              'active_branch_count': 3,
              'branches': [
                {'id': 1, 'name': 'Outlet Utama', 'is_active': true},
              ],
            },
          ],
        );

        expect(soloState.shiftEnforcementEnabled, isFalse);
        expect(soloState.activeBranchCount, 3);

        final fakeCashierRepo = _RecoveryFakeCashierRepo(
          hasActiveShift: false,
          shiftEnforcementEnabled: false,
        );

        final ctx = PaymentContext.booking(
          customerName: 'Budi',
          deviceName: 'Sony A7',
          totalAmount: 100000.0,
          branchId: 1,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(soloState),
              ),
              cashierRepositoryProvider.overrideWithValue(fakeCashierRepo),
              paymentMethodsForBranchProvider(1).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(1).overrideWith(
                (ref) async => {
                  'config': {'cash_enabled': true},
                },
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: PaymentPage(paymentContext: ctx),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('shift_activation_warning_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'CashierShiftView shows subtle Buka Shift (Opsional) in solo mode and Tanpa Shift (Langsung) row in closing summary',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeCashierRepo = _RecoveryFakeCashierRepo(
          hasActiveShift: false,
          shiftEnforcementEnabled: false,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(fakeCashierRepo),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    activeBranchId: 1,
                    activeBranchName: 'Outlet Utama',
                    businesses: [
                      {
                        'id': 1,
                        'name': 'Solo Rental',
                        'role': 'owner',
                        'shift_enforcement_enabled': false,
                        'active_branch_count': 1,
                        'branches': [
                          {'id': 1, 'name': 'Outlet Utama', 'is_active': true},
                        ],
                      },
                    ],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: CashierShiftView(embedded: true)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('cashier_optional_open_shift_button')),
          findsOneWidget,
        );
        expect(find.text('Buka Shift (Opsional)'), findsOneWidget);
        expect(
          find.byKey(const Key('closing_summary_non_shift_row')),
          findsOneWidget,
        );
        expect(find.text('Tanpa Shift (Langsung)'), findsOneWidget);
        expect(
          find.textContaining('Termasuk dalam total kas di atas'),
          findsOneWidget,
        );
        // Uses cash_reconciliation.net_cash_revenue (250k), not today-only breakdown cashTotal (175k)
        expect(find.text('Rp 250.000'), findsOneWidget);
        expect(find.text('Rp 175.000'), findsNothing);
      },
    );

    testWidgets(
      'FinancialActivityLedgerScreen shows MENUNGGU badge for pending expense, spins only Setujui, and recovers from 422 SHIFT_NOT_ACTIVE with same idempotency key',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeCashierRepo = _RecoveryFakeCashierRepo(
          hasActiveShift: false,
          shiftEnforcementEnabled: true,
        );
        final approveGate = Completer<void>();
        fakeCashierRepo.approveFirstAttemptGate = approveGate;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(fakeCashierRepo),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    activeBranchId: 1,
                    activeBranchName: 'Cabang Pusat',
                    businesses: [
                      {
                        'id': 1,
                        'name': 'Toko Sewa',
                        'role': 'owner',
                        'shift_enforcement_enabled': true,
                        'active_branch_count': 2,
                        'branches': [
                          {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
                        ],
                      },
                    ],
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const FinancialActivityLedgerScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Pending expense tile must show MENUNGGU (not DISETUJUI)
        expect(find.text('EXP-PEND-01'), findsOneWidget);
        expect(find.text('MENUNGGU'), findsOneWidget);
        expect(find.text('DISETUJUI'), findsNothing);

        // Tap pending expense to open options dialog
        await tester.tap(find.text('EXP-PEND-01'));
        await tester.pumpAndSettle();

        final approveBtnFinder = find.byKey(const Key('approve_expense_button'));
        final voidBtnFinder = find.byKey(const Key('void_expense_button'));
        expect(approveBtnFinder, findsOneWidget);
        expect(voidBtnFinder, findsOneWidget);

        // Tap Setujui and verify spinner shows ONLY on Setujui while both buttons are disabled
        await tester.tap(approveBtnFinder);
        await tester.pump();

        expect(find.byKey(const Key('approve_expense_spinner')), findsOneWidget);
        expect(find.byKey(const Key('void_expense_spinner')), findsNothing);
        expect(
          tester.widget<ElevatedButton>(approveBtnFinder).onPressed,
          isNull,
        );
        expect(
          tester.widget<ElevatedButton>(voidBtnFinder).onPressed,
          isNull,
        );

        // Release first attempt -> throws 422 SHIFT_NOT_ACTIVE -> opens QuickOpenShiftModal cleanly
        approveGate.complete();
        await tester.pumpAndSettle();

        expect(find.byType(QuickOpenShiftModal), findsOneWidget);
        expect(find.text('Buka Shift & Lanjut'), findsOneWidget);

        // Open shift -> retries approveExpense with identical sticky X-Idempotency-Key
        await tester.tap(find.byKey(const Key('quick_open_shift_submit_button')));
        await tester.pumpAndSettle();

        expect(fakeCashierRepo.openShiftCalls, 1);
        expect(fakeCashierRepo.approveExpenseCalls, 2);
        expect(fakeCashierRepo.seenApproveKeys[0], isNotNull);
        expect(
          fakeCashierRepo.seenApproveKeys[1],
          fakeCashierRepo.seenApproveKeys[0],
        );
        expect(find.text('Pengeluaran EXP-PEND-01 berhasil disetujui.'), findsOneWidget);
      },
    );

    test(
      'OrganizationNotifier.createBranch updates businessProvider.activeBranchCount in memory even when shiftEnforcementEnabled is null',
      () async {
        final fakeAuthRepo = _FakeAddBranchAuthRepo();
        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuthRepo),
            businessProvider.overrideWith(
              () => _StaticBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBranchId: 1,
                  activeBranchName: 'Cabang Pusat',
                  businesses: [
                    {
                      'id': 1,
                      'name': 'Rental Solo',
                      'role': 'owner',
                      'shift_enforcement_enabled': true,
                      'active_branch_count': 1,
                      'branches': [
                        {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
                      ],
                    },
                  ],
                ),
              ),
            ),
            organizationProvider.overrideWith(
              () => _StaticOrgNotifier(
                const OrganizationState(
                  businessId: 1,
                  userRole: 'owner',
                  branches: [
                    {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
                  ],
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        expect(container.read(businessProvider).activeBranchCount, 1);

        final ok = await container
            .read(organizationProvider.notifier)
            .createBranch(
              businessId: 1,
              name: 'Cabang Kedua',
              code: 'CB2',
            );

        expect(ok, isTrue);
        expect(fakeAuthRepo.capturedShiftEnforcementEnabled, isNull);
        expect(container.read(businessProvider).activeBranchCount, 2);
        expect(container.read(businessProvider).shiftEnforcementEnabled, isTrue);
      },
    );

    testWidgets(
      'AddBranchBottomSheet shows pre-checked shift enforcement toggle when crossing 1 -> 2 branches and sends shift_enforcement_enabled',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeAuthRepo = _FakeAddBranchAuthRepo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeAuthRepo),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  const BusinessState(
                    activeBusinessId: 1,
                    activeBranchId: 1,
                    activeBranchName: 'Cabang Pusat',
                    businesses: [
                      {
                        'id': 1,
                        'name': 'Rental Solo',
                        'role': 'owner',
                        'shift_enforcement_enabled': false,
                        'active_branch_count': 1,
                        'branches': [
                          {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
                        ],
                      },
                    ],
                  ),
                ),
              ),
              organizationProvider.overrideWith(
                () => _StaticOrgNotifier(
                  const OrganizationState(
                    businessId: 1,
                    userRole: 'owner',
                    branches: [
                      {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
                    ],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: AddBranchBottomSheet(businessId: 1)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggleFinder = find.byKey(
          const Key('add_branch_shift_enforcement_toggle'),
        );
        expect(toggleFinder, findsOneWidget);
        expect(
          find.text('Aktifkan Wajib Buka Shift untuk kontrol kas antar cabang'),
          findsOneWidget,
        );
        final checkbox = tester.widget<CheckboxListTile>(toggleFinder);
        expect(checkbox.value, isTrue);

        // Fill required fields and submit
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Nama Cabang *'),
          'Cabang Canggu',
        );
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Kode Cabang (Singkatan 2-10 Karakter) *',
          ),
          'CGU',
        );
        await tester.ensureVisible(find.text('Simpan Cabang Baru'));
        await tester.tap(find.text('Simpan Cabang Baru'));
        await tester.pumpAndSettle();

        expect(fakeAuthRepo.capturedName, 'Cabang Canggu');
        expect(fakeAuthRepo.capturedCode, 'CGU');
        expect(fakeAuthRepo.capturedShiftEnforcementEnabled, isTrue);
      },
    );
  });
}
