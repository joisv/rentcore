import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/services/thermal_printer_service.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/check_in_handover_sheet.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/return_success_dialog.dart';
import 'package:sewakasir/features/bookings/utils/booking_priority.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/financial_activity_ledger_screen.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/pos_void_transaction_dialog.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/shift_detail_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/presentation/widgets/home_account_drawer.dart';
import 'package:sewakasir/features/printer/providers/printer_provider.dart';
import 'package:sewakasir/shared/widgets/thermal_receipt_preview_dialog.dart';

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState initial;
  _TestBusinessNotifier(this.initial);

  @override
  BusinessState build() => initial;
}

class _TestAuthNotifier extends AuthNotifier {
  final AuthState initial;
  _TestAuthNotifier(this.initial);

  @override
  AuthState build() => initial;
}

class _TestPrinterNotifier extends PrinterNotifier {
  final PrinterState initial;
  _TestPrinterNotifier(this.initial);

  @override
  PrinterState build() => initial;
}

class _ShiftRecoveryVoidCashierRepo extends CashierRepository {
  int voidCalls = 0;
  int openShiftCalls = 0;
  final List<String?> capturedVoidKeys = [];
  int? lastOpenedShiftBranchId;
  bool shiftOpen = false;

  @override
  Future<Map<String, dynamic>> voidTransaction({
    required int transactionId,
    required String reason,
    String? managerPin,
    String? idempotencyKey,
    int? branchId,
  }) async {
    voidCalls++;
    capturedVoidKeys.add(idempotencyKey);
    if (!shiftOpen) {
      throw DioException(
        requestOptions: RequestOptions(
          path: '/cashier/transactions/$transactionId/void',
        ),
        response: Response(
          requestOptions: RequestOptions(
            path: '/cashier/transactions/$transactionId/void',
          ),
          statusCode: 422,
          data: {
            'error_code': 'SHIFT_NOT_ACTIVE',
            'message': 'Shift kasir belum dibuka.',
          },
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return {'status': 'void'};
  }

  @override
  Future<Map<String, dynamic>> openShift({
    required double openingCashFloat,
    int? branchId,
    String? notes,
    String? idempotencyKey,
  }) async {
    openShiftCalls++;
    lastOpenedShiftBranchId = branchId;
    shiftOpen = true;
    return {
      'shift': {'id': 99, 'status': 'open', 'shift_number': 'SHF-99'},
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'active_business_id': 1,
      'active_branch_id': 10,
    });
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Shift enforcement & drawer regression fixes', () {
    test('isShiftEnforcementEnabledFromPayload returns null when absent', () {
      expect(isShiftEnforcementEnabledFromPayload(null), isNull);
      expect(isShiftEnforcementEnabledFromPayload({}), isNull);
      expect(
        isShiftEnforcementEnabledFromPayload({'shift_enforcement_enabled': null}),
        isNull,
      );
      expect(
        isShiftEnforcementEnabledFromPayload({'shift_enforcement_enabled': false}),
        isFalse,
      );
      expect(
        isShiftEnforcementEnabledFromPayload({
          'data': {'shift_enforcement_enabled': true},
        }),
        isTrue,
      );
    });

    testWidgets(
      'HomeAccountDrawer shows direct cashier mode when shift enforcement is off and caps width on tablet',
      (tester) async {
        tester.view.physicalSize = const Size(1180, 1024);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const bizState = BusinessState(
          activeBusinessId: 1,
          activeBranchId: 10,
          businesses: [
            {
              'id': 1,
              'name': 'Rental Tunggal',
              'role': 'owner',
              'shift_enforcement_enabled': false,
              'branches': [
                {'id': 10, 'name': 'Cabang Utama', 'is_active': true},
              ],
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(() => _TestBusinessNotifier(bizState)),
              currentShiftByBranchProvider(10).overrideWith(
                (ref) async => {'has_active_shift': false},
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: HomeAccountDrawer(
                  user: {'name': 'Owner', 'role': 'owner'},
                  businessState: bizState,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mode Kasir Langsung'), findsOneWidget);
        expect(find.text('Shift Kasir Belum Dibuka'), findsNothing);

        final drawerSize = tester.getSize(find.byType(Drawer));
        expect(drawerSize.width, lessThanOrEqualTo(360.0));
      },
    );
  });

  group('Cashbook summary, shift detail & void recovery fixes', () {
    testWidgets(
      'FinancialActivityLedgerScreen skips pending/rejected expenses and sums negative refunds as positive outflow',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              closingSummaryProvider.overrideWith(
                (ref) async => {
                  'recent_transactions': [
                    {
                      'id': 1,
                      'transaction_code': 'TX-100',
                      'type': 'rental_payment',
                      'direction': 'inflow',
                      'amount': 200000,
                      'status': 'completed',
                      'transacted_at': '2026-12-26T10:00:00+07:00',
                    },
                    {
                      'id': 2,
                      'transaction_code': 'TX-101',
                      'type': 'refund',
                      'direction': 'outflow',
                      'amount': -50000,
                      'status': 'completed',
                      'transacted_at': '2026-12-26T11:00:00+07:00',
                    },
                  ],
                },
              ),
              cashierExpensesProvider.overrideWith(
                (ref) async => {
                  'expenses': [
                    {
                      'id': 10,
                      'expense_number': 'EXP-01',
                      'description': 'Bensin',
                      'amount': 30000,
                      'status': 'approved',
                      'disbursed_at': '2026-12-26T12:00:00+07:00',
                    },
                    {
                      'id': 11,
                      'expense_number': 'EXP-02',
                      'description': 'Pending item',
                      'amount': 99000,
                      'status': 'pending_approval',
                      'disbursed_at': '2026-12-26T12:05:00+07:00',
                    },
                    {
                      'id': 12,
                      'expense_number': 'EXP-03',
                      'description': 'Rejected item',
                      'amount': 88000,
                      'status': 'rejected',
                      'disbursed_at': '2026-12-26T12:10:00+07:00',
                    },
                  ],
                },
              ),
            ],
            child: const MaterialApp(home: FinancialActivityLedgerScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Inflow = Rp 200.000, Outflow = |−50.000| + 30.000 = Rp 80.000 (pending/rejected excluded), Net = Rp 120.000
        expect(find.text('Rp 200.000'), findsOneWidget);
        expect(find.text('Rp 80.000'), findsOneWidget);
        expect(find.text('Rp 120.000'), findsOneWidget);
      },
    );

    testWidgets('showShiftDetailModal renders Refund / Kas Keluar when cash_outflow > 0', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => showShiftDetailModal(context, ref, {
                    'id': 5,
                    'shift_number': 'SHF-005',
                    'cashier_name': 'Budi',
                    'branch_name': 'Cabang Utama',
                    'opening_cash_float': 100000,
                    'total_sales': 250000,
                    'cash_outflow': 45000,
                    'cash_expenses': 20000,
                    'expected_cash_total': 285000,
                    'actual_cash_counted': 285000,
                    'cash_difference': 0,
                  }),
                  child: const Text('Open Shift Detail'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Shift Detail'));
      await tester.pumpAndSettle();

      expect(find.text('Refund / Kas Keluar'), findsOneWidget);
      expect(find.text('-Rp 45.000'), findsOneWidget);
    });

    testWidgets(
      'PosVoidTransactionDialog recovers from SHIFT_NOT_ACTIVE and retries with same idempotency key',
      (tester) async {
        final repo = _ShiftRecoveryVoidCashierRepo();
        const bizState = BusinessState(
          activeBusinessId: 1,
          activeBranchId: 10,
          businesses: [
            {
              'id': 1,
              'name': 'Toko A',
              'role': 'owner',
              'shift_enforcement_enabled': true,
              'branches': [
                {'id': 10, 'name': 'Cabang Utama', 'is_active': true},
              ],
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(() => _TestBusinessNotifier(bizState)),
              cashierRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => ElevatedButton(
                    onPressed: () => showDialog(
                      context: ctx,
                      builder: (_) => const PosVoidTransactionDialog(
                        payment: {'id': 88, 'amount': 50000, 'method': 'CASH'},
                        bookingId: 12,
                        branchId: 10,
                      ),
                    ),
                    child: const Text('Open Void'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Void'));
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Pembatalan pelanggan');
        await tester.tap(find.text('Void Transaksi'));
        await tester.pumpAndSettle();

        // Shift recovery modal should now be open
        expect(find.byKey(const Key('quick_open_shift_submit_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('quick_open_shift_submit_button')));
        await tester.pumpAndSettle();

        expect(repo.openShiftCalls, 1);
        expect(repo.lastOpenedShiftBranchId, 10);
        expect(repo.voidCalls, 2);
        expect(repo.capturedVoidKeys[0], isNotNull);
        expect(repo.capturedVoidKeys[1], repo.capturedVoidKeys[0]);
      },
    );
  });

  group('Receipt settings, priority sort & handover fixes', () {
    testWidgets(
      'showReturnSuccessDialog applies printer settings (customShopName, useRasterQr, footer) to preview document',
      (tester) async {
        const customSettings = ReceiptCustomizationSettings(
          customShopName: 'RENTAL CUSTOM HEADER',
          customFooterMessage: 'FOOTER KHUSUS PENGEMBALIAN',
          useRasterQr: true,
          maskCustomerPhone: true,
        );
        const bizState = BusinessState(
          activeBusinessId: 1,
          activeBranchId: 10,
          businesses: [
            {
              'id': 1,
              'name': 'Toko Default',
              'branches': [
                {'id': 10, 'name': 'Cabang Utama', 'is_active': true},
              ],
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(() => _TestBusinessNotifier(bizState)),
              authProvider.overrideWith(
                () => _TestAuthNotifier(
                  const AuthState(user: {'id': 1, 'name': 'Kasir A'}),
                ),
              ),
              printerProvider.overrideWith(
                () => _TestPrinterNotifier(
                  const PrinterState(settings: customSettings),
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () => showReturnSuccessDialog(
                      context: context,
                      ref: ref,
                      booking: {
                        'id': 55,
                        'booking_code': 'BK-55',
                        'customer': {'name': 'Andi', 'phone': '081234567890'},
                        'asset': {'name': 'PS5 Pro', 'asset_code': 'PS5-01'},
                      },
                      conditionGrade: 'A',
                      penaltyAmount: 0,
                      penaltyPaid: false,
                    ),
                    child: const Text('Show Return Dialog'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Show Return Dialog'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Cetak Bukti'));
        await tester.pumpAndSettle();

        final previewDialog = tester.widget<ThermalReceiptPreviewDialog>(
          find.byType(ThermalReceiptPreviewDialog),
        );
        expect(previewDialog.document, isNotNull);
        expect(previewDialog.document?.storeName, 'RENTAL CUSTOM HEADER');
        expect(previewDialog.document?.footerNote, 'FOOTER KHUSUS PENGEMBALIAN');
        expect(previewDialog.document?.useRasterQr, isTrue);
        expect(previewDialog.document?.maskCustomerPhone, isTrue);
      },
    );

    test('sortBookingsByPriority matches bookingPriorityComparator order', () {
      final now = DateTime(2026, 12, 26, 12, 0);
      final input = <Map<String, dynamic>>[
        {'id': 1, 'status': 'cancelled', 'end_at': '2026-12-26T09:00:00'},
        {'id': 2, 'status': 'active', 'end_at': '2026-12-27T18:00:00'},
        {'id': 3, 'status': 'returned', 'end_at': '2026-12-25T10:00:00'},
        {'id': 4, 'status': 'active', 'end_at': '2026-12-26T15:00:00'},
        {'id': 5, 'status': 'confirmed', 'end_at': '2026-12-26T14:00:00'},
        {'id': 6, 'status': 'active', 'end_at': '2026-12-26T08:00:00'},
        {'id': 7, 'status': 'active', 'end_at': '2026-12-26T07:00:00'},
        {'id': 8, 'status': 'no_show', 'end_at': '2026-12-26T06:00:00'},
      ];

      final expected = List<Map<String, dynamic>>.from(input)
        ..sort((a, b) => bookingPriorityComparator(a, b, now));
      final actual = sortBookingsByPriority(input, now);

      expect(
        actual.map((b) => b['id']).toList(),
        expected.map((b) => b['id']).toList(),
      );
      expect(actual.first['id'], 7); // earliest overdue
      expect(actual.last['id'], 1); // cancelled last
    });

    testWidgets(
      'CheckInHandoverSheet handles string duration_hours and uses calculateBookingRemainingBalance',
      (tester) async {
        final futureStart = DateTime.now().add(const Duration(hours: 2));
        final futureEnd = futureStart.add(const Duration(hours: 24));
        const bizState = BusinessState(
          activeBusinessId: 1,
          activeBranchId: 10,
          businesses: [
            {
              'id': 1,
              'name': 'Toko A',
              'collateral_enabled': false,
              'branches': [
                {'id': 10, 'name': 'Cabang Utama', 'is_active': true},
              ],
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(() => _TestBusinessNotifier(bizState)),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: CheckInHandoverSheet(
                  booking: {
                    'id': 90,
                    'booking_code': 'BK-90',
                    'asset_unit_id': 4,
                    'affiliate_id': 10,
                    'status': 'confirmed',
                    'duration_hours': '24',
                    'start_at': futureStart.toIso8601String(),
                    'end_at': futureEnd.toIso8601String(),
                    'total_price': 150000,
                    'paid_amount': 50000,
                    'remaining_balance': 100000,
                    'asset': {
                      'id': 4,
                      'name': 'PS5',
                      'model': {
                        'id': 2,
                        'name': 'PS5 Slim',
                        'pricing_tiers': [
                          {'duration_hours': '24', 'price': '150000'},
                        ],
                      },
                    },
                    'customer': {'name': 'Rudi'},
                  },
                  onCompleted: () {},
                  onProceedToHandoverPayment: ({
                    required remainingAmount,
                    assetUnitId,
                    collateralTypeId,
                    collateralTypeName,
                    collateralType,
                    required collateralStorageSlot,
                    collateralDepositAmount,
                    startNow = false,
                    keepOriginalEndAt = false,
                    adjustedContractTotal,
                  }) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Rp 100.000'), findsWidgets);
      },
    );
  });
}
