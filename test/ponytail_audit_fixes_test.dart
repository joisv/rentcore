import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/config/app_config.dart';
import 'package:sewakasir/core/constants/api_constants.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/services/thermal_printer_service.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/core/utils/inventory_text_parser.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/presentation/rental_queue_actions.dart';
import 'package:sewakasir/features/bookings/utils/duration_adjustment_calculator.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/home/presentation/widgets/home_active_queue_section.dart';
import 'package:sewakasir/features/home/providers/dashboard_provider.dart';
import 'package:sewakasir/features/organization/presentation/payment_method_settings_screen.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/printer/providers/printer_provider.dart';
import 'package:sewakasir/features/vouchers/presentation/voucher_detail_dialog.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';

class _MutableBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _MutableBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;

  void setStateForTest(BusinessState next) => state = next;
}

class _FixedAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _FixedAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _RecordingReceiptCashierRepo extends CashierRepository {
  final List<dynamic> fetchedReceiptIds = [];

  @override
  Future<Map<String, dynamic>> fetchReceipt(
    dynamic transactionId, {
    int? branchId,
  }) async {
    fetchedReceiptIds.add(transactionId);
    return {
      'receipt_number': 'RCP-$transactionId',
      'amount': 100000,
      'payment_method': 'Tunai',
    };
  }
}

class _FailingVoucherNotifier extends VoucherNotifier {
  @override
  VoucherState build() => const VoucherState();

  @override
  Future<bool> toggleStatus(int id) async {
    throw Exception('Server 500 error');
  }
}

Uint8List _buildRawXlsxWithSheetXml(String sheetXml) {
  final archive = Archive();
  void add(String name, String text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add(
    '[Content_Types].xml',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '</Types>',
  );
  add(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets>'
        '</workbook>',
  );
  add(
    'xl/_rels/workbook.xml.rels',
    '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '</Relationships>',
  );
  add('xl/worksheets/sheet1.xml', sheetXml);
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Ponytail audit regression fixes', () {
    test('ApiConstants.resolveMediaUrl strips stale dev port on production HTTPS origin', () {
      final resolved = ApiConstants.resolveMediaUrl(
        'http://127.0.0.1:8000/storage/models/camera.jpg',
        baseUrlOverride: 'https://api.rentcore.id/api/v1',
      );
      expect(resolved, 'https://api.rentcore.id/storage/models/camera.jpg');
    });

    test('ApiException preserves errorCode on 400/409/429 and server message on 429', () {
      for (final entry in [
        (429, 'PIN_RATE_LIMITED', 'PIN terkunci 5 menit'),
        (409, 'IDEMPOTENCY_IN_PROGRESS', 'Transaksi sedang diproses'),
        (400, 'BUSINESS_SELECTION_REQUIRED', 'Pilih bisnis terlebih dahulu'),
      ]) {
        final dioErr = DioException(
          requestOptions: RequestOptions(path: '/cashier/pay'),
          response: Response(
            requestOptions: RequestOptions(path: '/cashier/pay'),
            statusCode: entry.$1,
            data: {'success': false, 'code': entry.$2, 'message': entry.$3},
          ),
          type: DioExceptionType.badResponse,
        );
        final mapped = ApiException.fromDioException(dioErr);
        expect(mapped.errorCode, entry.$2);
        expect(mapped.message, entry.$3);
      }
    });

    test('AppConfig.resolveEnvironment always locks release builds to production', () {
      expect(
        AppConfig.resolveEnvironment(rawEnv: 'dev', isReleaseMode: true),
        AppEnvironment.production,
      );
    });

    test('resolveTotalPenaltyDue includes damage_fee and PaymentContext.penalty uses it', () {
      final booking = {
        'id': 77,
        'booking_code': 'RC-77',
        'return_inspection': {'late_fee': 0, 'damage_fee': 50000},
      };
      expect(resolveTotalPenaltyDue(booking), 50000.0);

      final ctx = PaymentContext.penalty(booking: booking, penaltyDue: 0);
      expect(ctx.remainingDue, 50000.0);
      expect(ctx.totalAmountDue, 50000.0);
    });

    test('calculateNetRentalPaid ignores stale paid_amount after void/refund and handles negative refund', () {
      final voidedBooking = {
        'paid_amount': 100000,
        'payments': [
          {'type': 'settlement', 'amount': 100000, 'status': 'void'},
        ],
      };
      expect(
        calculateNetRentalPaid(voidedBooking, fallbackToPaidAmount: true),
        0.0,
      );

      final negativeRefundBooking = {
        'paid_amount': 100000,
        'payments': [
          {'type': 'settlement', 'amount': 100000, 'status': 'completed'},
          {'type': 'refund', 'amount': -40000, 'status': 'completed'},
        ],
      };
      expect(
        calculateNetRentalPaid(negativeRefundBooking, fallbackToPaidAmount: true),
        60000.0,
      );
    });

    test('PrinterNotifier reloads business-scoped receipt branding on business switch', () async {
      SharedPreferences.setMockInitialValues({
        'rentcore_printer_settings_v1_b1': jsonEncode(
          const ReceiptCustomizationSettings(customShopName: 'Toko A').toJson(),
        ),
        'rentcore_printer_settings_v1_b2': jsonEncode(
          const ReceiptCustomizationSettings(customShopName: 'Toko B').toJson(),
        ),
      });

      final bizNotifier = _MutableBusinessNotifier(
        const BusinessState(activeBusinessId: 1, activeBusinessName: 'Toko A'),
      );
      final container = ProviderContainer(
        overrides: [
          businessProvider.overrideWith(() => bizNotifier),
          authProvider.overrideWith(
            () => _FixedAuthNotifier(
              const AuthState(isAuthenticated: true, user: {'id': 1}),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Initialize printer state on Business 1
      container.read(printerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(printerProvider).settings.customShopName, 'Toko A');

      // Switch to Business 2 without logging out
      bizNotifier.setStateForTest(
        const BusinessState(activeBusinessId: 2, activeBusinessName: 'Toko B'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(printerProvider).settings.customShopName, 'Toko B');
    });

    test('InventoryFileParser guards >3-letter Excel cell refs and quoted commas in CSV', () {
      // 1. Semicolon CSV with quoted commas in header
      const csv = '"Nama (Kamera, Lensa, Drone)";Tarif;Jumlah\nSony A7 IV;250000;2\n';
      final csvItems = InventoryFileParser.parseCsv(csv);
      expect(csvItems.length, 2);
      expect(csvItems.first.modelName, 'Sony A7 IV');
      expect(csvItems.first.dailyRate, 250000);

      // 2. Malicious 14-letter column ref must trigger column-cap FormatException instead of overflowing int64
      const sheetXml =
          '<?xml version="1.0" encoding="UTF-8"?>'
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<sheetData>'
          '<row r="1"><c r="A1" t="inlineStr"><is><t>Nama Model</t></is></c>'
          '<c r="B1" t="inlineStr"><is><t>Tarif</t></is></c>'
          '<c r="ZZZZZZZZZZZZZZ1" t="inlineStr"><is><t>Overflow</t></is></c></row>'
          '<row r="2"><c r="A2" t="inlineStr"><is><t>PS5 Slim</t></is></c>'
          '<c r="B2"><v>120000</v></c></row>'
          '</sheetData></worksheet>';
      final xlsxBytes = _buildRawXlsxWithSheetXml(sheetXml);
      expect(
        () => InventoryFileParser.parseXlsxBytes(xlsxBytes),
        throwsA(isA<FormatException>()),
      );
    });

    test('InventoryTextParser enforces maxImportUnits cap on massive pastes', () {
      final hugePaste = List.generate(
        20,
        (i) => 'Kamera Model $i 150rb 200 unit',
      ).join('\n');
      final items = InventoryTextParser.parse(hugePaste);
      expect(items.length, InventoryTextParser.maxImportUnits);
    });

    test('ThermalPrinterService builds valid GS v 0 raster QR bytes without package:image', () {
      final bytes = ThermalPrinterService().buildQrCodeBytes(
        '00020101021226610014COM.TEST.QRIS5802ID6304ABCD',
        paperWidth: ReceiptPaperWidth.mm58,
        useRasterQr: true,
      );
      // Must contain ESC/POS GS v 0 raster header: 0x1D 0x76 0x30 0x00
      var foundHeader = false;
      for (var i = 0; i <= bytes.length - 4; i++) {
        if (bytes[i] == 0x1D &&
            bytes[i + 1] == 0x76 &&
            bytes[i + 2] == 0x30 &&
            bytes[i + 3] == 0x00) {
          foundHeader = true;
          break;
        }
      }
      expect(foundHeader, isTrue);
      expect(bytes.length, greaterThan(100));
    });

    testWidgets('PaymentMethodSettingsScreen hides Save CTA while settings are loading', (tester) async {
      final completer = Completer<Map<String, dynamic>>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              () => _FixedAuthNotifier(
                const AuthState(isAuthenticated: true, user: {'id': 1, 'role': 'owner'}),
              ),
            ),
            businessProvider.overrideWith(
              () => _MutableBusinessNotifier(
                const BusinessState(
                  activeBusinessId: 1,
                  activeBusinessName: 'Toko A',
                  businesses: [
                    {'id': 1, 'name': 'Toko A', 'role': 'owner', 'branches': []},
                  ],
                ),
              ),
            ),
            paymentSettingsProvider(null).overrideWith((_) => completer.future),
          ],
          child: const MaterialApp(home: PaymentMethodSettingsScreen()),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('save_payment_settings_button')), findsNothing);
    });

    testWidgets('VoucherDetailDialog hides Nonaktifkan Saja on inactive used voucher & catches toggle errors', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            voucherProvider.overrideWith(() => _FailingVoucherNotifier()),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: VoucherDetailDialog(
                voucher: const {
                  'id': 9,
                  'code': 'PROMO9',
                  'name': 'Promo Lama',
                  'discount_type': 'fixed',
                  'discount_value': 10000,
                  'is_active': false,
                  'usage_count': 3,
                },
                isOwner: true,
                branches: const [],
                onPrintThermal: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tapping Aktifkan with failing notifier must catch error and show SnackBar
      await tester.tap(find.text('Aktifkan'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Gagal mengubah status voucher'), findsOneWidget);

      // Tapping delete on inactive used voucher must NOT offer "Nonaktifkan Saja"
      await tester.tap(find.byTooltip('Hapus Voucher'));
      await tester.pumpAndSettle();
      expect(find.text('Tidak Dapat Dihapus'), findsOneWidget);
      expect(find.text('Nonaktifkan Saja'), findsNothing);
    });

    testWidgets('HomeActiveQueueSection renders cancelled as DIBATALKAN without Sisa Tagihan or Cetak Struk', (tester) async {
      final cancelledBooking = {
        'id': 501,
        'booking_code': 'RC-CANCEL-1',
        'status': 'cancelled',
        'payment_status': 'unpaid',
        'total_bill': 200000,
        'paid_amount': 0,
        'customer': {'name': 'Budi'},
        'items': [
          {
            'asset': {
              'asset_code': 'CAM-01',
              'model': {'name': 'Sony A7'},
            },
          },
        ],
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _MutableBusinessNotifier(
                const BusinessState(activeBusinessId: 1, activeBranchId: 1),
              ),
            ),
            dashboardQueueBookingsProvider.overrideWith(
              (_) async => [cancelledBooking],
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: HomeActiveQueueSection(
                  sectionKey: GlobalKey(),
                  searchController: TextEditingController(),
                  searchQuery: '',
                  selectedQueueFilter: 'Semua',
                  queueLimit: 10,
                  selectedDateRange: null,
                  onSearchChanged: (_) {},
                  onClearSearch: () {},
                  onPickDateRange: () {},
                  onResetDateRange: () {},
                  onSelectFilter: (_) {},
                  onResetFilters: () {},
                  onShowLimitSheet: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('DIBATALKAN'), findsOneWidget);
      expect(find.byKey(const Key('home_queue_remaining_balance_501')), findsNothing);
      expect(find.text('Cetak Struk'), findsNothing);
      expect(find.text('Rincian Batal'), findsOneWidget);
    });

    testWidgets('RentalQueueActions.printBookingReceipt skips void payments and avoids booking ID fallback', (tester) async {
      final repo = _RecordingReceiptCashierRepo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cashierRepositoryProvider.overrideWithValue(repo),
            businessProvider.overrideWith(
              () => _MutableBusinessNotifier(
                const BusinessState(activeBusinessId: 1, activeBranchId: 1),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Column(
                  children: [
                    ElevatedButton(
                      onPressed: () => RentalQueueActions.printBookingReceipt(
                        context,
                        ref,
                        {'id': 999, 'payments': []},
                      ),
                      child: const Text('EmptyPayments'),
                    ),
                    ElevatedButton(
                      onPressed: () => RentalQueueActions.printBookingReceipt(
                        context,
                        ref,
                        {
                          'id': 999,
                          'payments': [
                            {'id': 11, 'receipt_number': 'RCP-VALID', 'status': 'completed'},
                            {'id': 12, 'receipt_number': 'RCP-VOID', 'status': 'void'},
                          ],
                        },
                      ),
                      child: const Text('SkipVoid'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('EmptyPayments'));
      await tester.pumpAndSettle();
      expect(repo.fetchedReceiptIds, isEmpty);
      expect(find.text('Belum ada transaksi pembayaran untuk dicetak.'), findsOneWidget);

      await tester.tap(find.text('SkipVoid'));
      await tester.pumpAndSettle();
      expect(repo.fetchedReceiptIds, ['RCP-VALID']);
    });
  });
}
