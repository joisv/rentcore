import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sewakasir/core/models/receipt_document_data.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/exchange_wizard_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/report_shared_widgets.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';

class _FakeExchangeBookingRepo extends BookingRepository {
  @override
  Future<Map<String, dynamic>> fetchAvailableReplacements(
    dynamic bookingId, {
    dynamic assetId,
    int? branchId,
  }) async {
    return {
      'current_asset': {
        'asset_id': 10,
        'model_name': 'Sony A7 III',
        'asset_code': 'CAM-01',
      },
      'candidates': [
        {
          'asset_id': 20,
          'asset_code': 'CAM-02',
          'model_name': 'Sony A7 IV',
          'model': {'name': 'Sony A7 IV'},
          'tier_category': 'upgrade',
          'price_differential': 50000,
        },
      ],
    };
  }
}

class _FakeExchangePaymentRepo extends PaymentRepository {
  @override
  Future<PaymentResult> executePayment({
    required PaymentContext context,
    int? paymentMethodId,
    required String paymentMethodCode,
    String? paymentMethodName,
    required double amountToPay,
    double? cashReceived,
    String? notes,
    String? idempotencyKey,
    String? externalReference,
  }) async {
    return PaymentResult(
      status: PaymentStatus.completed,
      transactionCode: 'TX-EX-10',
      receiptNumber: 'RCP-EX-10',
      amountPaid: amountToPay,
      cashReceived: 100000.0,
      cashChange: 50000.0,
      paymentMethodCode: paymentMethodCode,
      paymentMethodName: 'Tunai',
      // Deliberately omit cash_received and cash_change from receipt_data
      responseData: {
        'receipt_data': {
          'booking_code': 'RC-EX-10',
          'old_asset_name': 'Sony A7 III',
          'new_asset_name': 'Sony A7 IV',
          'price_differential': 50000,
        },
      },
    );
  }
}

void main() {
  group('Batch 10 Minor Hardening & Deduplication Checks', () {
    test('buildSimpleXlsxBytes includes OpenXML [Content_Types].xml, _rels/.rels, and workbook.xml.rels', () {
      final bytes = InventoryFileParser.buildSimpleXlsxBytes(const [
        ['Nama Model', 'Tarif Harian'],
        ['Sony A7 IV', '250000'],
      ]);
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.files.map((f) => f.name).toSet();

      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('_rels/.rels'));
      expect(names, contains('xl/workbook.xml'));
      expect(names, contains('xl/_rels/workbook.xml.rels'));
      expect(names, contains('xl/worksheets/sheet1.xml'));

      final parsed = InventoryFileParser.parseXlsxBytes(bytes);
      expect(parsed.length, 1);
      expect(parsed.first.modelName, 'Sony A7 IV');
      expect(parsed.first.dailyRate, 250000.0);
    });

    test('formatReceiptCurrency delegates cleanly and handles negative/positive values', () {
      expect(formatReceiptCurrency(0), 'Rp 0');
      expect(formatReceiptCurrency(300000), 'Rp 300.000');
      expect(formatReceiptCurrency(-15000), '-Rp 15.000');
    });

    test('shared breakdown totals sum cash and non-cash methods consistently', () {
      final breakdown = <String, dynamic>{
        'Tunai': {'total': 120000},
        'cash': {'total_amount': 30000},
        'QRIS': {'total': 200000},
        'GoPay': {'total_amount': 75000},
      };
      expect(calculateCashBreakdownTotal(breakdown), 150000.0);
      expect(calculateNonCashBreakdownTotal(breakdown), 275000.0);
    });

    testWidgets('PaymentPage detail sheet shows notice snackbar when Cash is disabled', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final ctx = PaymentContext(
        transactionType: PaymentTransactionType.settlement,
        bookingId: 50,
        bookingCode: 'RC-NOCASH-50',
        customerName: 'Ayu',
        deviceName: 'Sony A7',
        totalAmountDue: 100000,
        remainingDue: 100000,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            paymentMethodsForBranchProvider(null).overrideWith(
              (ref) async => [
                {'id': 2, 'code': 'TRANSFER', 'name': 'Transfer Bank', 'is_active': true},
              ],
            ),
            paymentSettingsProvider(null).overrideWith(
              (ref) async => {
                'config': {
                  'cash_enabled': false,
                  'qris_statis_enabled': false,
                  'ewallet_enabled': false,
                  'bank_transfer_enabled': true,
                },
              },
            ),
            currentShiftProvider.overrideWith(
              (ref) async => {'has_active_shift': true},
            ),
          ],
          child: MaterialApp(home: PaymentPage(paymentContext: ctx)),
        ),
      );
      await tester.pumpAndSettle();

      // Open Detail Sewa sheet & tap Konfirmasi Pembayaran while Cash is disabled
      await tester.tap(find.text(ctx.detailLinkText));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('detail_sheet_confirm_button')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Pembayaran Tunai dinonaktifkan'),
        findsOneWidget,
      );
    });

    testWidgets('ExchangeWizardScreen receipt falls back to _lastPaymentResult cash/change when receipt_data omits them', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final booking = {
        'id': 10,
        'booking_code': 'RC-EX-10',
        'status': 'rented',
        'customer': {'name': 'Budi'},
        'items': [
          {
            'id': 1,
            'status': 'active',
            'asset_id': 10,
            'asset': {
              'id': 10,
              'asset_code': 'CAM-01',
              'model': {'name': 'Sony A7 III'},
            },
          },
        ],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bookingRepositoryProvider.overrideWithValue(_FakeExchangeBookingRepo()),
            paymentRepositoryProvider.overrideWithValue(_FakeExchangePaymentRepo()),
            paymentMethodsForBranchProvider(null).overrideWith(
              (ref) async => [
                {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
              ],
            ),
            paymentSettingsProvider(null).overrideWith(
              (ref) async => {
                'config': {
                  'cash_enabled': true,
                  'qris_statis_enabled': false,
                  'ewallet_enabled': false,
                  'bank_transfer_enabled': false,
                },
              },
            ),
            currentShiftProvider.overrideWith(
              (ref) async => {'has_active_shift': true},
            ),
          ],
          child: MaterialApp(home: ExchangeWizardScreen(booking: booking)),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1 -> Step 2 -> Step 3 -> PaymentPage
      await tester.enterText(find.byType(TextField).first, 'Upgrade body kamera');
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('CAM-02').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjut ➔'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ElevatedButton).last);
      await tester.pumpAndSettle();

      // Pay via Tunai on PaymentPage
      await tester.tap(find.byKey(const Key('payment_method_card_cash')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cash_sheet_process_button')));
      await tester.pumpAndSettle();

      // Step 4: Open Exchange Receipt preview -> must show cashReceived 100.000 & cashChange 50.000 from _lastPaymentResult
      await tester.tap(find.text('Cetak Struk Penggantian Unit'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Rp 100.000'), findsWidgets);
      expect(find.textContaining('Rp 50.000'), findsWidgets);
    });
  });
}
