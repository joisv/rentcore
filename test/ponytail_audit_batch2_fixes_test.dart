import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/services/printer_bluetooth_driver.dart';
import 'package:sewakasir/core/services/qris_service.dart';
import 'package:sewakasir/core/services/thermal_printer_service.dart';
import 'package:sewakasir/core/utils/currency_formatter.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/core/utils/inventory_text_parser.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/domain/return_late_fee_calculator.dart';
import 'package:sewakasir/features/bookings/presentation/widgets/direct_rental_helpers.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/pos_void_transaction_dialog.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';
import 'package:sewakasir/features/payments/presentation/widgets/payment_qris_sheet.dart';
import 'package:sewakasir/features/vouchers/data/voucher_repository.dart';

class _RecordingAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _RecordingAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class _SequencedBluetoothDriver implements PrinterBluetoothDriver {
  final List<String> events = [];
  int activeWrites = 0;
  int maxConcurrentWrites = 0;

  @override
  Future<bool> checkAndRequestPermissions() async => true;

  @override
  Future<bool> isBluetoothAvailable() async => true;

  @override
  Future<List<ThermalPrinterDevice>> getBondedDevices() async => const [];

  @override
  Future<List<ThermalPrinterDevice>> startDiscovery({
    Duration timeout = const Duration(seconds: 4),
  }) async => const [];

  @override
  Future<bool> connect(String address) async => true;

  @override
  Future<bool> disconnect() async => true;

  @override
  Future<bool> isConnected() async => true;

  @override
  Future<bool> writeBytes(Uint8List bytes) async {
    activeWrites++;
    if (activeWrites > maxConcurrentWrites) {
      maxConcurrentWrites = activeWrites;
    }
    final label = utf8.decode(bytes);
    events.add('start:$label');
    await Future<void>.delayed(const Duration(milliseconds: 25));
    events.add('end:$label');
    activeWrites--;
    return true;
  }
}

class _SpyVoidCashierRepo extends CashierRepository {
  int voidCalls = 0;
  String? lastPin;
  String? lastReason;
  bool failWithInvalidPin = false;

  @override
  Future<Map<String, dynamic>> voidTransaction({
    required int transactionId,
    required String reason,
    String? managerPin,
    String? idempotencyKey,
    int? branchId,
  }) async {
    voidCalls++;
    lastPin = managerPin;
    lastReason = reason;
    if (failWithInvalidPin) {
      throw DioException(
        requestOptions: RequestOptions(path: '/cashier/transactions/$transactionId/void'),
        response: Response(
          requestOptions: RequestOptions(path: '/cashier/transactions/$transactionId/void'),
          statusCode: 422,
          data: {'message': 'PIN Manager tidak valid.'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return {'status': 'void'};
  }
}

class _FakePaymentRepo extends PaymentRepository {
  final List<String?> capturedKeys = [];
  final List<double> capturedAmounts = [];
  bool failNext = false;

  @override
  Future<PaymentResult> executePayment({
    required PaymentContext context,
    int? paymentMethodId,
    required String paymentMethodCode,
    required String paymentMethodName,
    required double amountToPay,
    required double cashReceived,
    String? notes,
    String? idempotencyKey,
    String? externalReference,
  }) async {
    capturedKeys.add(idempotencyKey);
    capturedAmounts.add(amountToPay);
    if (failNext) {
      failNext = false;
      throw const ApiException(
        message: 'Pembayaran ditolak.',
        statusCode: 422,
      );
    }
    return PaymentResult(
      status: PaymentStatus.completed,
      transactionCode: 'TRX-99',
      amountPaid: amountToPay,
      cashReceived: cashReceived,
      cashChange: (cashReceived - amountToPay).clamp(0.0, double.infinity),
      paymentMethodName: paymentMethodName,
      paymentMethodCode: paymentMethodCode,
    );
  }
}

class _FakeCashierRepoForPayment extends CashierRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchPaymentMethods({int? branchId}) async => [
    {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
    {'id': 2, 'code': 'QRIS', 'name': 'QRIS', 'is_active': true},
  ];

  @override
  Future<Map<String, dynamic>> fetchPaymentSettings({int? branchId}) async => {
    'config': {
      'cash_enabled': true,
      'qris_statis_enabled': true,
      'is_qris_enabled': true,
      'is_dynamic_qris_enabled': false,
      'qris_raw_payload': _validStaticQrisPayload(),
    },
  };

  @override
  Future<Map<String, dynamic>> fetchCurrentShift({int? branchId}) async => {
    'shift_enforcement_enabled': false,
    'active_shift': {'id': 1, 'status': 'open'},
  };
}

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState initial;
  _TestBusinessNotifier(this.initial);

  @override
  BusinessState build() => initial;
}

String _validStaticQrisPayload({String merchantName = 'TOKO SEWA'}) {
  final nameBytes = utf8.encode(merchantName);
  final nameLen = nameBytes.length.toString().padLeft(2, '0');
  final body =
      '0002010102115204581253033605802ID59$nameLen${merchantName}6007JAKARTA6304';
  return '$body${QrisService.calculateCrc16(body)}';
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

  group('Money, QRIS & Receipt math fixes', () {
    test('CurrencyFormatter.parse handles negative Rupiah strings cleanly', () {
      expect(CurrencyFormatter.parse('-Rp 50.000'), -50000.0);
      expect(CurrencyFormatter.parse('-Rp50.000'), -50000.0);
      expect(CurrencyFormatter.parse('-Rp 1.250.000'), -1250000.0);
      expect(
        CurrencyFormatter.parse(CurrencyFormatter.format(-75000)),
        -75000.0,
      );
    });

    test('ReturnLateFeeCalculator half_hourly_ceil rounds fractional rupiah', () {
      final result = ReturnLateFeeCalculator.calculate(
        booking: {
          'end_at': '2026-12-26T10:00:00+07:00',
          'items': [
            {
              'item_type': 'primary',
              'status': 'active',
              'asset': {
                'model': {
                  'late_fee_per_hour': 12505,
                },
              },
            },
          ],
        },
        activeBusiness: {
          'late_fee_grace_minutes': 0,
          'late_fee_grace_mode': 'deductive',
          'late_fee_rounding': 'half_hourly_ceil',
        },
        now: DateTime.parse('2026-12-26T10:20:00+07:00'),
      );
      expect(result.billableHours, 0.5);
      expect(result.calculatedPenalty, 6253.0);
    });

    test('QrisService handles UTF-8 multi-byte merchant names in TLV and CRC16', () {
      final staticPayload = _validStaticQrisPayload(merchantName: 'Kafé Maju');
      expect(QrisService.isValidQrisPayload(staticPayload), isTrue);

      final dynamicPayload = QrisService.generateDynamicQris(staticPayload, 50000);
      expect(QrisService.hasValidCrc(dynamicPayload), isTrue);
      expect(dynamicPayload.contains('540550000'), isTrue);
      expect(dynamicPayload.contains('5910Kafé Maju'), isTrue);
    });

    test('ReceiptDocumentData skips voided payments when picking payment method', () {
      final doc = ReceiptDocumentData.fromTransaction(
        business: const BusinessState(activeBusinessName: 'SewaKasir'),
        booking: {
          'id': 1,
          'booking_code': 'RC-VOID-1',
          'total_bill': 100000,
          'payments': [
            {'status': 'paid', 'payment_method': {'name': 'Tunai'}, 'amount': 100000},
            {'status': 'voided', 'payment_method': {'name': 'QRIS'}, 'amount': 100000},
          ],
        },
      );
      expect(doc.paymentMethodLabel, 'Tunai');
    });
  });

  group('Role, Parser, Session Epoch & Printer Lock fixes', () {
    test('resolveBusinessRole fails closed to staff when role is absent', () {
      expect(resolveBusinessRole(null), 'staff');
      expect(resolveBusinessRole({'id': 1}), 'staff');
      expect(
        resolveBusinessRole({
          'id': 1,
          'membership': {'role': 'admin'},
        }),
        'admin',
      );
      expect(resolveBusinessRole({'id': 1, 'role': 'owner'}), 'owner');
    });

    test('InventoryTextParser deduplicates duration tiers and FileParser caps CSV columns', () {
      final parsed = InventoryTextParser.parse(
        'Sony A7 IV\n'
        '24 jam 350rb\n'
        '24 jam 400rb\n'
        '12 jam 250rb\n',
      );
      expect(parsed, isNotEmpty);
      final tiers = parsed.first.tiers;
      final hours = tiers.map((t) => t.durationHours).toList();
      expect(hours.toSet().length, hours.length);
      expect(tiers.firstWhere((t) => t.durationHours == 24).price, 400000.0);

      final tooManyCols = List.generate(102, (i) => 'col$i').join(',');
      expect(
        () => InventoryFileParser.parseCsv('$tooManyCols\n$tooManyCols'),
        throwsFormatException,
      );
    });

    test('ApiClient.bumpSessionEpoch aborts stale GET retry and late 401 hook', () async {
      var hits = 0;
      var unauthorizedCalls = 0;
      final testDio = ApiClient.createDioForTesting(
        maxRetries: 2,
        baseDelay: const Duration(milliseconds: 20),
        sleep: (delay) async {
          ApiClient.bumpSessionEpoch();
        },
        onUnauthorized: () => unauthorizedCalls++,
        adapter: _RecordingAdapter((options) async {
          options.extra['_session_epoch'] ??= ApiClient.sessionEpoch;
          hits++;
          return ResponseBody.fromString(
            jsonEncode({'message': 'Unavailable'}),
            503,
            headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
          );
        }),
      );

      await expectLater(
        () => testDio.get('/bookings'),
        throwsA(isA<DioException>()),
      );
      expect(hits, 1);
      expect(unauthorizedCalls, 0);
    });

    test('ThermalPrinterService.sendPrintJob serializes concurrent jobs', () async {
      final service = ThermalPrinterService();
      final driver = _SequencedBluetoothDriver();
      service.setDriver(driver);
      service.setConnectedDevice(
        const ThermalPrinterDevice(name: 'BT-58', address: 'AA:BB:CC:DD:EE:FF'),
      );

      final results = await Future.wait([
        service.sendPrintJob(Uint8List.fromList(utf8.encode('JOB1'))),
        service.sendPrintJob(Uint8List.fromList(utf8.encode('JOB2'))),
      ]);

      expect(results, [true, true]);
      expect(driver.maxConcurrentWrites, 1);
      expect(driver.events, ['start:JOB1', 'end:JOB1', 'start:JOB2', 'end:JOB2']);
    });

    test('VoucherRepository & CashierRepository send explicit X-Branch-Id headers', () async {
      final capturedHeaders = <String, Map<String, dynamic>>{};
      final originalAdapter = ApiClient().dio.httpClientAdapter;
      addTearDown(() => ApiClient().dio.httpClientAdapter = originalAdapter);

      ApiClient().dio.httpClientAdapter = _RecordingAdapter((options) async {
        capturedHeaders[options.path] = Map<String, dynamic>.from(options.headers);
        return ResponseBody.fromString(
          jsonEncode({'data': {}}),
          200,
          headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
        );
      });

      await VoucherRepository().validateVoucher('HEMAT10', 100000, branchId: 20);
      expect(capturedHeaders['/vouchers/validate']?['X-Branch-Id'], '20');

      await CashierRepository().fetchShiftSchedule(branchId: null);
      expect(capturedHeaders['/cashier/shift/schedule']?.containsKey('X-Branch-Id'), isFalse);
    });
  });

  group('Widget fixes: PaymentQrisSheet, PaymentPage & PosVoidTransactionDialog', () {
    testWidgets('PaymentQrisSheet renders real static QrImageView and never fake icon on error', (tester) async {
      final ctx = PaymentContext.booking(
        customerName: 'Budi',
        customerPhone: '081234567890',
        deviceName: 'Sony A7',
        totalAmount: 100000,
        branchId: 20,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _TestBusinessNotifier(
                const BusinessState(activeBusinessId: 1, activeBranchId: 10),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PaymentQrisSheet(
                ctx: ctx,
                amountDue: 100000,
                isDynamic: false,
                dynamicPayload: null,
                staticPayload: _validStaticQrisPayload(),
                selectedQrisImageUrl: null,
                isProcessing: false,
                nonCashReferenceSection: const SizedBox.shrink(),
                watchShiftForBranch: (_, _) => const AsyncData({'shift_enforcement_enabled': false}),
                requiresOpenShift: (_) => false,
                buildShiftWarningBanner: (_, _) => const SizedBox.shrink(),
                onProcessPayment: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('static_qris_qr_image')), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_2_rounded), findsNothing);

      // Without payload or image, shows unavailable state (not fake QR icon)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _TestBusinessNotifier(
                const BusinessState(activeBusinessId: 1, activeBranchId: 10),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PaymentQrisSheet(
                ctx: ctx,
                amountDue: 100000,
                isDynamic: false,
                dynamicPayload: null,
                staticPayload: null,
                selectedQrisImageUrl: null,
                isProcessing: false,
                nonCashReferenceSection: const SizedBox.shrink(),
                watchShiftForBranch: (_, _) => const AsyncData({'shift_enforcement_enabled': false}),
                requiresOpenShift: (_) => false,
                buildShiftWarningBanner: (_, _) => const SizedBox.shrink(),
                onProcessPayment: () {},
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('qris_image_unavailable_box')), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_2_rounded), findsNothing);
    });

    testWidgets('PaymentPage rounds exact-cash amountToPay and rotates idempotency key on method switch', (tester) async {
      final paymentRepo = _FakePaymentRepo()..failNext = true;
      final cashierRepo = _FakeCashierRepoForPayment();
      final ctx = PaymentContext.booking(
        customerName: 'Ani',
        customerPhone: '081234567890',
        deviceName: 'DJI Mini',
        totalAmount: 8333.33,
        branchId: 10,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _TestBusinessNotifier(
                const BusinessState(activeBusinessId: 1, activeBranchId: 10),
              ),
            ),
            cashierRepositoryProvider.overrideWithValue(cashierRepo),
            paymentRepositoryProvider.overrideWithValue(paymentRepo),
          ],
          child: MaterialApp(home: PaymentPage(paymentContext: ctx)),
        ),
      );
      await tester.pumpAndSettle();

      // 1st attempt: Cash (fails with 422), amountToPay must be rounded to 8333.0
      await tester.tap(find.text('Tunai'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PROSES PEMBAYARAN'));
      await tester.pumpAndSettle();

      expect(paymentRepo.capturedAmounts.first, 8333.0);
      expect(paymentRepo.capturedKeys.length, 1);

      // 2nd attempt: Switch to QRIS -> must rotate X-Idempotency-Key
      await tester.tap(find.byKey(const Key('payment_method_card_qris')));
      await tester.pumpAndSettle();
      final qrisBtn = find.byKey(const Key('qris_sheet_process_button'));
      await tester.ensureVisible(qrisBtn);
      await tester.pumpAndSettle();
      await tester.tap(qrisBtn);
      await tester.pumpAndSettle();

      expect(paymentRepo.capturedKeys.length, 2);
      expect(paymentRepo.capturedKeys[1], isNot(equals(paymentRepo.capturedKeys[0])));
    });

    testWidgets('PosVoidTransactionDialog enforces PIN lockout after 3 invalid attempts', (tester) async {
      final spyRepo = _SpyVoidCashierRepo()..failWithInvalidPin = true;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cashierRepositoryProvider.overrideWithValue(spyRepo),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => showDialog(
                    context: ctx,
                    builder: (_) => const PosVoidTransactionDialog(
                      payment: {'id': 77, 'amount': 50000, 'method': 'CASH'},
                      bookingId: 10,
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
      await tester.enterText(fields.at(0), 'Salah input nominal');
      await tester.enterText(fields.at(1), '123456');

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('Void Transaksi'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(spyRepo.voidCalls, 3);
      expect(find.textContaining('Terkunci'), findsWidgets);

      // Dismiss dialog so periodic lockout timer cleans up cleanly
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
    });
  });

  group('Extracted DirectRental payload & collateral builders', () {
    test('builds scheduled floating DP payload with branch, addon prices, and stable signature', () {
      const bizState = BusinessState(
        activeBusinessId: 1,
        activeBranchId: 10,
        businesses: [
          {
            'id': 1,
            'name': 'Toko Kamera',
            'role': 'owner',
            'enable_collateral': true,
            'require_collateral': false,
          },
        ],
      );

      final collateral = buildDirectRentalCollateralPayload(
        bizState: bizState,
        selectedCollateralTypeId: 'none',
        cashDepositText: '',
        noteText: '',
        vaultSlotText: '',
      );
      expect(collateral['collateral_type_id'], 'none');

      final start = DateTime(2026, 12, 27, 10, 0);
      final payload = buildDirectRentalBookingPayload(
        bizState: bizState,
        activeBranchId: 10,
        customerId: 42,
        customerName: ' Budi ',
        customerPhone: ' 08123456789 ',
        customerAddress: ' Jl. Merdeka ',
        isScheduledBooking: true,
        scheduledStartAt: start,
        scheduledPaymentOption: ScheduledPaymentOption.dp,
        dpAmount: 100000,
        isFloating: true,
        effectiveModelId: 7,
        selectedAssetId: 99,
        selectedAddons: const [
          {'id': 55},
        ],
        computeAddonPrice: (_) => 25000,
        totalHours: 24,
        durationUnit: 'day',
        totalDurationValue: 1,
        durationMultiplier: 1,
        selectedTierId: 3,
        basePrice: 250000,
        addonSubtotal: 25000,
        discountAmount: 15000,
        voucherCode: ' PROMO15 ',
        collateralPayload: collateral,
      );

      expect(payload['branch_id'], 10);
      expect(payload['affiliate_id'], 10);
      expect(payload['is_scheduled'], isTrue);
      expect(payload['asset_model_id'], 7);
      expect(payload.containsKey('asset_ids'), isFalse);
      expect(payload['paid_amount'], 100000);
      expect(payload['dp_amount'], 100000);
      expect(payload['voucher_code'], 'PROMO15');
      expect(payload['unit_prices'], {'model_7': 250000, '55': 25000});
      expect(
        buildScheduledSubmitSignature(payload),
        contains('10|42|08123456789|7|null|'),
      );
    });
  });
}
