import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/utils/date_formatter.dart';
import 'package:sewakasir/features/cashier/presentation/financial_activity_ledger_screen.dart';
import 'package:sewakasir/features/cashier/presentation/pos_transaction_detail_sheet.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/cash_drawer_shift_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';

void main() {
  testWidgets(
    'FinancialActivityLedgerScreen renders ledger list and filter chips',
    (tester) async {
      final mockSummary = {
        'date': 'HARI INI',
        'recent_transactions': [
          {
            'id': 1,
            'transaction_code': 'TX-2026-0001',
            'amount': 250000.0,
            'payment_method': 'Tunai',
            'type': 'settlement',
            'status': 'completed',
            'direction': 'inflow',
            'customer_name': 'Ahmad Fauzi',
            'items_summary': 'iPhone 15 Pro Max',
            'transacted_at': '2026-10-20T10:00:00.000Z',
          },
          {
            'id': 2,
            'transaction_code': 'TX-2026-0002',
            'amount': 50000.0,
            'payment_method': 'Tunai',
            'type': 'refund',
            'status': 'completed',
            'direction': 'outflow',
            'customer_name': 'Siti Rahma',
            'items_summary': 'iPhone 13',
            'transacted_at': '2026-10-20T11:00:00.000Z',
          },
        ],
      };

      final mockExpenses = {
        'expenses': [
          {
            'id': 10,
            'expense_number': 'EXP-2026-001',
            'title': 'Beli Kertas Thermal Printer Kasir',
            'amount': 45000.0,
            'category': 'supplies',
            'payment_source': 'cash_drawer',
            'status': 'approved',
            'created_at': '2026-10-20T12:00:00.000Z',
          },
        ],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closingSummaryProvider.overrideWith(
              (ref) => Future.value(mockSummary),
            ),
            cashierExpensesProvider.overrideWith(
              (ref) => Future.value(mockExpenses),
            ),
          ],
          child: const MaterialApp(home: FinancialActivityLedgerScreen()),
        ),
      );

      await tester.pumpAndSettle();

      // Verify Screen Title
      expect(find.text('Buku Aktivitas Keuangan (Ledger)'), findsOneWidget);

      // Verify Filter Chips
      expect(find.text('Semua Aktivitas'), findsOneWidget);
      expect(find.text('Pemasukan (In)'), findsOneWidget);
      expect(find.text('Beban Cabang (Out)'), findsOneWidget);
      expect(find.text('Refund Deposit (Out)'), findsOneWidget);
      expect(find.text('Dibatalkan (Void)'), findsOneWidget);

      // Verify Ledger Items rendered
      expect(find.text('TX-2026-0001'), findsOneWidget);
      expect(find.text('Ahmad Fauzi • iPhone 15 Pro Max'), findsOneWidget);
      expect(find.text('Beli Kertas Thermal Printer Kasir'), findsOneWidget);
    },
  );

  testWidgets(
    'FinancialActivityLedgerScreen fits 360px width with long codes, long titles and UTC timestamps',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const longCode = 'TX-CBG001-261205-000123456789';
      const rawUtc = '2026-10-20T12:47:01+00:00';

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closingSummaryProvider.overrideWith(
              (ref) async => {
                'recent_transactions': [
                  {
                    'id': 1,
                    'transaction_code': longCode,
                    'amount': 250000.0,
                    'payment_method': 'Tunai',
                    'type': 'settlement',
                    'status': 'completed',
                    'direction': 'inflow',
                    'customer_name': 'ahmad ya',
                    'items_summary': 'iPhone XR Putih 128GB Garansi Resmi Lengkap Box Charger',
                    'transacted_at': rawUtc,
                  },
                  {
                    'id': 2,
                    'transaction_code': 'TX-REFUND-0002',
                    'amount': 50000.0,
                    'type': 'refund',
                    'status': 'completed',
                    'direction': 'outflow',
                    'customer_name': 'Siti',
                    'transacted_at': rawUtc,
                  },
                ],
              },
            ),
            cashierExpensesProvider.overrideWith(
              (ref) async => {
                'expenses': [
                  {
                    'id': 10,
                    'expense_number': 'EXP-SLR-261205-0001',
                    'title': 'Beli Kertas Thermal Printer Kasir',
                    'amount': 45000.0,
                    'category': 'supplies',
                    'payment_source': 'cash_drawer',
                    'status': 'approved',
                    'requested_by_name': 'Jois vvv',
                    'created_at': rawUtc,
                  },
                ],
              },
            ),
          ],
          child: const MaterialApp(home: FinancialActivityLedgerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      // Long code must truncate on one line, not overflow.
      final codeText = tester.widget<Text>(find.text(longCode));
      expect(codeText.maxLines, 1);
      expect(codeText.overflow, TextOverflow.ellipsis);

      // Primary title keeps up to two lines.
      final titleText = tester.widget<Text>(
        find.textContaining('ahmad ya • iPhone XR'),
      );
      expect(titleText.maxLines, 2);
      expect(titleText.overflow, TextOverflow.ellipsis);

      // Local WIB time via DateFormatter, never the raw UTC ISO string.
      final local = DateFormatter.parseLocal(rawUtc)!;
      expect(
        find.textContaining(DateFormatter.formatTime(local)),
        findsWidgets,
      );
      expect(find.textContaining('+00:00'), findsNothing);
      expect(find.textContaining('T12:47:01'), findsNothing);

      // Period summary strip totals.
      expect(find.text('Pemasukan'), findsOneWidget);
      expect(find.text('Pengeluaran'), findsOneWidget);
      expect(find.text('Selisih Bersih'), findsOneWidget);
      expect(find.text('Rp 250.000'), findsOneWidget);
      expect(find.text('Rp 95.000'), findsOneWidget);
      expect(find.text('Rp 155.000'), findsOneWidget);

      expect(find.textContaining('iPhone XR Putih'), findsOneWidget);
    },
  );

  testWidgets(
    'CashDrawerShiftModal renders open shift form and denomination counter',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // 1. Open Mode
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: CashDrawerShiftModal(activeShift: null)),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Buka Shift Kasir'), findsOneWidget);
      expect(
        find.text('Modal Awal Kas Laci (Opening Float) *'),
        findsOneWidget,
      );
      expect(find.text('Buka Shift Kasir Sekarang'), findsOneWidget);

      // 2. Close Mode with Active Shift
      final activeShift = {
        'id': 1,
        'shift_number': 'SHF-2026-001',
        'opening_cash_float': 500000.0,
        'status': 'open',
      };

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CashDrawerShiftModal(
                activeShift: activeShift,
                expectedDrawerCash: 1200000.0,
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Tutup Shift & Rekonsiliasi Kas'), findsOneWidget);
      expect(find.text('HITUNG FISIK UANG KAS (DENOMINASI)'), findsOneWidget);
      expect(find.textContaining('100.000'), findsOneWidget);
      expect(find.textContaining('50.000'), findsOneWidget);
      expect(find.text('Tutup Shift & Rekapitulasi Kasir'), findsOneWidget);
    },
  );

  testWidgets(
    'CashDrawerShiftModal enforces blind close without exposing expected_cash_now or shift inflow while open',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final multiDayActiveShift = {
        'id': 2,
        'shift_number': 'SHF-CBG001-261020-0002',
        'opening_cash_float': 500000.0,
        'current_cash_inflow': 15000.0,
        'current_cash_refund': 0.0,
        'current_cash_expenses': 0.0,
        'expected_cash_now': 515000.0,
        'status': 'open',
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CashDrawerShiftModal(
              activeShift: multiDayActiveShift,
              expectedDrawerCash: 500000.0,
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Tutup Shift & Rekonsiliasi Kas'), findsOneWidget);
      expect(find.text('Mode Blind Close Aktif'), findsOneWidget);
      expect(find.text('Fisik Kas Wajib Ada'), findsNothing);
      expect(find.text('Kas Masuk Shift (Penjualan/Denda)'), findsNothing);
      expect(find.text('+Rp 15.000'), findsNothing);
      expect(find.text('Rp 515.000'), findsNothing);
    },
  );

  testWidgets(
    'PosTransactionDetailSheet renders void action button and dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockBooking = {
        'id': 100,
        'booking_id': 100,
        'booking_code': 'BK-TEST-VOID',
        'total_bill': 350000.0,
        'subtotal_amount': 350000.0,
        'discount_amount': 0.0,
        'payment_status': 'paid',
        'status': 'confirmed',
        'customer': {'name': 'Bambang Sudirman', 'phone': '08123456789'},
        'payments': [
          {
            'id': 501,
            'transaction_code': 'TX-TEST-501',
            'amount': 350000.0,
            'payment_method': 'Tunai',
            'status': 'completed',
            'type': 'settlement',
          },
        ],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingDetailProvider(100)
                .overrideWith((ref) => Future.value(mockBooking)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PosTransactionDetailSheet(booking: mockBooking),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Verify transaction detail rendered
      expect(find.text('Rincian Transaksi'), findsOneWidget);
      expect(find.text('Riwayat Pembayaran'), findsOneWidget);

      // Verify Void Button is displayed on completed payment
      final voidIcon = find.byIcon(Icons.cancel_outlined);
      expect(voidIcon, findsOneWidget);

      // Tap Void Button
      await tester.tap(voidIcon);
      await tester.pumpAndSettle();

      // Verify Void Confirmation Dialog appears
      expect(find.text('Batalkan Transaksi (Void)'), findsOneWidget);
      expect(find.text('Alasan Pembatalan *'), findsOneWidget);
      expect(find.text('PIN Manager Cabang'), findsOneWidget);
      expect(find.text('Void Transaksi'), findsOneWidget);
    },
  );
}
