import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/models/receipt_document_data.dart';
import 'package:sewakasir/core/providers/app_config_provider.dart';
import 'package:sewakasir/core/services/app_config_service.dart';
import 'package:sewakasir/core/services/thermal_receipt_escpos_builder.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/direct_rental_screen.dart';
import 'package:sewakasir/features/bookings/presentation/rental_queue_actions.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/bookings/utils/duration_adjustment_calculator.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/add_product_sheet.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/organization/presentation/shift_schedule_screen.dart';
import 'package:sewakasir/features/payments/data/payment_repository.dart';
import 'package:sewakasir/features/payments/models/payment_context.dart';
import 'package:sewakasir/features/payments/presentation/payment_page.dart';
import 'package:sewakasir/shared/widgets/app_gate_overlay.dart';
import 'package:sewakasir/shared/widgets/thermal_receipt_preview_dialog.dart';

class _StaticAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _StaticAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

class _StaticBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _StaticBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;

  void switchBranch(int branchId, String branchName) {
    state = state.copyWith(
      activeBranchId: branchId,
      activeBranchName: branchName,
    );
  }
}

class _ConcurrentScheduledBookingRepo extends BookingRepository {
  Completer<List<Map<String, dynamic>>>? pendingModelCompleter;
  CancelToken? lastModelCancelToken;
  int paginatedUnitCalls = 0;

  @override
  bool get supportsPaginatedReadyAssets => true;

  @override
  Future<List<Map<String, dynamic>>> fetchReadyAssets({int? branchId}) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> fetchAllReadyAssets() async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchAssetsForWindow({
    required int branchId,
    required DateTime startAt,
    required DateTime endAt,
  }) async =>
      const [];

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchReadyAssetsPaginated({
    int? branchId,
    bool allBranches = false,
    String? search,
    int? categoryId,
    DateTime? startAt,
    DateTime? endAt,
    int? turnaroundBufferMinutes,
    int page = 1,
    int perPage = 30,
    CancelToken? cancelToken,
  }) async {
    paginatedUnitCalls++;
    return PaginatedResult<Map<String, dynamic>>.empty();
  }

  @override
  Future<List<Map<String, dynamic>>> fetchModelAvailability({
    required DateTime startAt,
    required DateTime endAt,
    int? branchId,
    int? categoryId,
    String? search,
    int? turnaroundBufferMinutes,
    CancelToken? cancelToken,
  }) async {
    lastModelCancelToken = cancelToken;
    if (pendingModelCompleter != null) {
      final list = await pendingModelCompleter!.future;
      if (cancelToken?.isCancelled ?? false) {
        throw DioException(
          requestOptions: RequestOptions(path: '/bookings/availability'),
          type: DioExceptionType.cancel,
        );
      }
      return list;
    }
    return [
      {
        'id': 98,
        'name': 'Initial Model',
        'brand': 'Sony',
        'total_units': 1,
        'booked_units': 0,
        'available_slots': 1,
        'available_asset_ids': [101],
        'pricing_tiers': [
          {
            'id': 1,
            'duration_unit': 'day',
            'duration_value': 1,
            'duration_hours': 24,
            'price': 200000,
            'is_active': true,
          },
        ],
      },
    ];
  }
}

class _RecordingShiftScheduleCashierRepo extends CashierRepository {
  Map<String, dynamic>? savedPayload;

  @override
  Future<Map<String, dynamic>> fetchShiftSchedule({int? branchId}) async {
    if (branchId == 5) {
      return {
        'shift_enforcement_enabled': true,
        'shift_opening_time': '10:00',
        'shift_closing_time': '20:00',
        'shift_grace_period_minutes': 15,
        'is_branch_override': true,
        'timezone': 'Asia/Jakarta',
        'operational_state': 'active',
        'status_message': 'Override Cabang 5',
      };
    }
    return {
      'shift_enforcement_enabled': true,
      'shift_opening_time': '08:00',
      'shift_closing_time': '22:00',
      'shift_grace_period_minutes': 30,
      'is_branch_override': false,
      'timezone': 'Asia/Jakarta',
      'operational_state': 'active',
      'status_message': 'Default Bisnis',
    };
  }

  @override
  Future<Map<String, dynamic>> updateShiftSchedule(
    Map<String, dynamic> payload, {
    int? branchId,
  }) async {
    savedPayload = Map<String, dynamic>.from(payload);
    return payload;
  }
}

class _ControlledPaymentRepo extends PaymentRepository {
  int executeCount = 0;
  Completer<PaymentResult>? completer;

  @override
  Future<PaymentResult> executePayment({
    required PaymentContext context,
    required int? paymentMethodId,
    required String paymentMethodCode,
    required String paymentMethodName,
    required double amountToPay,
    required double cashReceived,
    String? notes,
    String? externalReference,
    String? idempotencyKey,
  }) async {
    executeCount++;
    if (completer != null) {
      return completer!.future;
    }
    return PaymentResult(
      status: PaymentStatus.completed,
      transactionCode: 'TX-001',
      receiptNumber: 'RCP-001',
      amountPaid: amountToPay,
      cashReceived: cashReceived,
      paymentMethodCode: paymentMethodCode,
      paymentMethodName: paymentMethodName,
    );
  }
}

class _FakeAssetRepo extends AssetRepository {
  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => [
    {'id': 1, 'name': 'Kamera'},
  ];
}

class _FakeAppConfigService extends AppConfigService {
  final List<AppConfigData?> responses;
  int _index = 0;

  _FakeAppConfigService(this.responses);

  @override
  Future<AppConfigData?> fetchAppConfig() async {
    final item =
        responses[_index < responses.length ? _index : responses.length - 1];
    _index++;
    return item;
  }
}

Uint8List _buildRawXlsxWithSheetXml(String sheetXml) {
  final archive = Archive();
  void add(String name, String content) {
    final bytes = utf8.encode(content);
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
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"/></sheets>'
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
  group('Must Fix #1: Scheduled booking CancelToken isolation', () {
    testWidgets(
      'concurrent _loadModelAvailability and _loadServerUnitsPage clears loading state',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakeBookingRepo = _ConcurrentScheduledBookingRepo();
        final bizState = BusinessState(
          activeBusinessId: 1,
          activeBusinessName: 'Sewa Demo',
          activeBranchId: 10,
          activeBranchName: 'Cabang A',
          businesses: [
            {
              'id': 1,
              'name': 'Sewa Demo',
              'role': 'owner',
              'branches': [
                {'id': 10, 'name': 'Cabang A', 'is_active': true},
                {'id': 20, 'name': 'Cabang B', 'is_active': true},
              ],
            },
          ],
        );

        final bizNotifier = _StaticBusinessNotifier(bizState);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                () => _StaticAuthNotifier(
                  const AuthState(
                    isAuthenticated: true,
                    user: {'id': 1, 'name': 'Owner', 'role': 'owner'},
                  ),
                ),
              ),
              businessProvider.overrideWith(() => bizNotifier),
              bookingRepositoryProvider.overrideWithValue(fakeBookingRepo),
              assetRepositoryProvider.overrideWithValue(_FakeAssetRepo()),
              categoriesProvider.overrideWith((ref) async => const []),
              readyAssetsProvider.overrideWith((ref) async => const []),
              readyAssetsByBranchProvider(
                10,
              ).overrideWith((ref) async => const []),
              readyAssetsByBranchProvider(
                20,
              ).overrideWith((ref) async => const []),
            ],
            child: const MaterialApp(home: DirectRentalScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Enter scheduled mode via inline schedule picker
        final scheduleTrigger = find.byKey(const Key('inline_schedule_action'));
        await tester.ensureVisible(scheduleTrigger);
        await tester.tap(scheduleTrigger);
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();

        // Hold next model availability call while switching branch (calls BOTH
        // _loadModelAvailability and _loadServerUnitsPage(reset: true) back-to-back)
        final switchCompleter = Completer<List<Map<String, dynamic>>>();
        fakeBookingRepo.pendingModelCompleter = switchCompleter;
        final callsBeforeSwitch = fakeBookingRepo.paginatedUnitCalls;

        bizNotifier.switchBranch(20, 'Cabang B');
        await tester.pump();

        expect(
          fakeBookingRepo.paginatedUnitCalls,
          greaterThan(callsBeforeSwitch),
        );
        expect(fakeBookingRepo.lastModelCancelToken, isNotNull);
        expect(fakeBookingRepo.lastModelCancelToken!.isCancelled, isFalse);

        // Resolve availability response and confirm loading indicator clears
        switchCompleter.complete([
          {
            'id': 99,
            'name': 'Sony A7 III',
            'brand': 'Sony',
            'total_units': 2,
            'booked_units': 0,
            'available_slots': 2,
            'available_asset_ids': [201, 202],
            'pricing_tiers': [
              {
                'id': 1,
                'duration_unit': 'day',
                'duration_value': 1,
                'duration_hours': 24,
                'price': 250000,
                'is_active': true,
              },
            ],
          },
        ]);
        await tester.pumpAndSettle();

        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.byKey(const Key('floating_model_card_99')), findsOneWidget);
      },
    );
  });

  group('Must Fix #2 & #11: PaymentPage system back & double-tap guard', () {
    testWidgets(
      'system back on PaymentPage success screen returns completed PaymentResult',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        PaymentResult? poppedResult;
        const completed = PaymentResult(
          status: PaymentStatus.completed,
          transactionCode: 'TX-DONE',
          amountPaid: 100000,
          paymentMethodCode: 'CASH',
          paymentMethodName: 'Tunai',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentMethodsForBranchProvider(null).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(null).overrideWith(
                (ref) async => {
                  'config': {'cash_enabled': true},
                },
              ),
              currentShiftProvider.overrideWith(
                (ref) async => {'has_active_shift': true},
              ),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () async {
                      poppedResult = await Navigator.push<PaymentResult>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PaymentPage(
                            paymentContext: PaymentContext.booking(
                              customerName: 'Budi',
                              deviceName: 'PS5',
                              totalAmount: 100000,
                            ),
                            initialResult: completed,
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Payment'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Payment'));
        await tester.pumpAndSettle();
        expect(find.text('Pembayaran Sukses'), findsOneWidget);

        // Simulate Android hardware/system back gesture
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(poppedResult, isNotNull);
        expect(poppedResult!.isSuccess, isTrue);
        expect(poppedResult!.transactionCode, equals('TX-DONE'));
      },
    );

    testWidgets(
      'rapid double-tap on cash confirm button pops sheet once and keeps PaymentPage mounted',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        final fakePaymentRepo = _ControlledPaymentRepo()
          ..completer = Completer<PaymentResult>();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentRepositoryProvider.overrideWithValue(fakePaymentRepo),
              paymentMethodsForBranchProvider(null).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(null).overrideWith(
                (ref) async => {
                  'config': {'cash_enabled': true},
                },
              ),
              currentShiftProvider.overrideWith(
                (ref) async => {'has_active_shift': true},
              ),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => PaymentPage(
                            paymentContext: PaymentContext.booking(
                              customerName: 'Budi',
                              deviceName: 'PS5',
                              totalAmount: 12500.50,
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Text('Launch Pay'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Launch Pay'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('payment_method_card_cash')));
        await tester.pumpAndSettle();

        // Must Fix #9: fractional 12500.50 is normalized to whole integer "12501"
        expect(find.text('12501'), findsOneWidget);

        final confirmBtn = find.byKey(const Key('cash_sheet_process_button'));
        // Fire two taps back-to-back before the sheet pop animation completes
        await tester.tap(confirmBtn);
        await tester.tap(confirmBtn, warnIfMissed: false);
        await tester.pump();

        expect(fakePaymentRepo.executeCount, equals(1));
        expect(find.byType(PaymentPage), findsOneWidget);

        fakePaymentRepo.completer!.complete(
          const PaymentResult(
            status: PaymentStatus.completed,
            transactionCode: 'TX-ONCE',
            amountPaid: 12500.50,
            cashReceived: 12501,
            paymentMethodCode: 'CASH',
            paymentMethodName: 'Tunai',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pembayaran Sukses'), findsOneWidget);
      },
    );
  });

  group('Must Fix #3: ShiftScheduleScreen business-wide default isolation', () {
    testWidgets(
      'loads business default schedule when _selectedBranchId is null despite active branch',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final repo = _RecordingShiftScheduleCashierRepo();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              cashierRepositoryProvider.overrideWithValue(repo),
              authProvider.overrideWith(
                () => _StaticAuthNotifier(
                  const AuthState(
                    isAuthenticated: true,
                    user: {'id': 1, 'name': 'Owner', 'role': 'owner'},
                  ),
                ),
              ),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  BusinessState(
                    activeBusinessId: 3,
                    activeBusinessName: 'Sewa Demo',
                    activeBranchId: 5,
                    businesses: [
                      {
                        'id': 3,
                        'name': 'Sewa Demo',
                        'role': 'owner',
                        'branches': [
                          {'id': 5, 'name': 'Cabang 5', 'is_central': false},
                        ],
                      },
                    ],
                  ),
                ),
              ),
            ],
            child: const MaterialApp(home: ShiftScheduleScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Must show business default (08:00 - 22:00), NOT Branch 5 override (10:00 - 20:00)
        expect(find.text('08:00'), findsWidgets);
        expect(find.text('22:00'), findsWidgets);
        expect(find.text('10:00'), findsNothing);

        await tester.tap(find.text('Simpan Jadwal Operasional'));
        await tester.pumpAndSettle();

        expect(repo.savedPayload, isNotNull);
        expect(repo.savedPayload!['branch_id'], isNull);
        expect(repo.savedPayload!['shift_opening_time'], equals('08:00'));
        expect(repo.savedPayload!['shift_closing_time'], equals('22:00'));
      },
    );
  });

  group('Must Fix #4: POS remaining balance fallback', () {
    test(
      'calculateBookingRemainingBalance respects paid_amount and total_amount',
      () {
        expect(
          calculateBookingRemainingBalance({
            'total_amount': 300000,
            'paid_amount': 150000,
            'payments': [],
          }),
          equals(150000),
        );
        expect(
          calculateBookingRemainingBalance({
            'total_bill': 300000,
            'remaining_balance': 75000,
            'payments': [],
          }),
          equals(75000),
        );
      },
    );

    testWidgets(
      'openPosPaymentModal charges remaining balance instead of full total_amount when paid_amount exists',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              paymentMethodsForBranchProvider(null).overrideWith(
                (ref) async => [
                  {'id': 1, 'code': 'CASH', 'name': 'Tunai', 'is_active': true},
                ],
              ),
              paymentSettingsProvider(null).overrideWith(
                (ref) async => {
                  'config': {'cash_enabled': true},
                },
              ),
              currentShiftProvider.overrideWith(
                (ref) async => {'has_active_shift': true},
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () => RentalQueueActions.openPosPaymentModal(
                      context,
                      ref,
                      {
                        'id': 42,
                        'booking_code': 'RC-DP-42',
                        'total_amount': 300000,
                        'paid_amount': 150000,
                        'payments': [],
                        'customer': {'name': 'Siti'},
                      },
                    ),
                    child: const Text('Pay DP'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Pay DP'));
        await tester.pumpAndSettle();

        expect(find.text('Rp150.000'), findsOneWidget);
        expect(find.text('Rp300.000'), findsNothing);
      },
    );
  });

  group('Must Fix #5: Thermal receipt non-Latin1 sanitization', () {
    test(
      'encodes emojis and Unicode symbols without ArgumentError and builds preview dialog safely',
      () {
        expect(
          ThermalReceiptEscPosBuilder.sanitizeText('Terima kasih 🙏 → … • “OK”'),
          equals('Terima kasih ? -> ... - "OK"'),
        );

        const doc = ReceiptDocumentData(
          storeName: 'Toko Kamera™ 🙏',
          branchName: 'Cabang Pusat → Selatan',
          transactionCode: 'TX-EMOJI-1',
          printedAt: '7 Des 2026, 15:00',
          cashierName: 'Kasir 😊',
          customerName: 'Pelanggan…',
          items: [
            ReceiptDocumentItem(
              name: 'Sony A7 III → Fullset 🎉',
              unitPrice: 250000,
            ),
          ],
          subtotal: 250000,
          totalAmount: 250000,
          paidAmount: 250000,
          paymentMethodLabel: 'Tunai',
          footerNote: 'Terima kasih 🙏',
        );

        final bytes = ThermalReceiptEscPosBuilder.build(doc);
        expect(bytes, isNotEmpty);

        final dialog = ThermalReceiptPreviewDialog.fromDocument(
          title: 'Struk',
          document: doc,
        );
        expect(dialog.escposBytes, isNotEmpty);
      },
    );
  });

  group('Must Fix #9: AddProductSheet decimal price prefill normalization', () {
    testWidgets(
      'normalizes Laravel decimal string price to integer string before digitsOnly edits',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              assetRepositoryProvider.overrideWithValue(_FakeAssetRepo()),
              categoriesProvider.overrideWith(
                (ref) async => [
                  {'id': 1, 'name': 'Kamera'},
                ],
              ),
              businessProvider.overrideWith(
                () => _StaticBusinessNotifier(
                  const BusinessState(activeBusinessId: 1, activeBranchId: 1),
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: AddProductSheet(
                  onSuccess: () {},
                  initialProduct: const {
                    'id': 10,
                    'category_id': 1,
                    'name': 'Sony A7 III',
                    'pricing_tiers': [
                      {
                        'id': 1,
                        'duration_unit': 'day',
                        'duration_value': 1,
                        'price': '150000.00',
                      },
                    ],
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final priceField = tester.widget<TextField>(
          find.byKey(const Key('rate_tier_price_0')),
        );
        expect(priceField.controller?.text, equals('150000'));
      },
    );
  });

  group('Must Fix #10: InventoryFileParser XLSX OOM & stream cap protection', () {
    test('rejects XLSX cell references beyond 100 columns', () {
      const maliciousSheet =
          '<?xml version="1.0" encoding="UTF-8"?>'
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<sheetData><row r="1">'
          '<c r="ZZZZZZ1" t="inlineStr"><is><t>Boom</t></is></c>'
          '</row></sheetData></worksheet>';
      final bytes = _buildRawXlsxWithSheetXml(maliciousSheet);

      expect(
        () => InventoryFileParser.parseXlsxBytes(bytes),
        throwsA(isA<FormatException>()),
      );
    });

    test('aborts streaming decompression when entry exceeds 25 MB cap', () {
      // 26 MB of highly compressible XML whitespace (<30 KB compressed)
      final oversizedXml =
          '<?xml version="1.0" encoding="UTF-8"?>'
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<sheetData>${' ' * (26 * 1024 * 1024)}</sheetData></worksheet>';
      final bytes = _buildRawXlsxWithSheetXml(oversizedXml);
      expect(bytes.length, lessThan(InventoryFileParser.maxImportFileBytes));

      expect(
        () => InventoryFileParser.parseXlsxBytes(bytes),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Must Fix #12: AppConfigGateObserver blocks pushed routes', () {
    testWidgets(
      'maintenance overlay mounted in MaterialApp.builder covers pushed routes',
      (tester) async {
        final fakeService = _FakeAppConfigService([
          const AppConfigData(
            minAndroidVersion: '1.0.0',
            latestAndroidVersion: '1.0.0',
            playStoreUrl:
                'https://play.google.com/store/apps/details?id=id.sewakasir.mobile',
            maintenanceMode: false,
          ),
          const AppConfigData(
            minAndroidVersion: '1.0.0',
            latestAndroidVersion: '1.0.0',
            playStoreUrl:
                'https://play.google.com/store/apps/details?id=id.sewakasir.mobile',
            maintenanceMode: true,
            maintenanceMessage: 'Server sedang maintenance darurat.',
          ),
        ]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appConfigServiceProvider.overrideWithValue(fakeService),
              packageVersionLoaderProvider.overrideWithValue(() async => '1.0.0'),
            ],
            child: MaterialApp(
              builder: (context, child) => AppConfigGateObserver(
                resumeCooldown: Duration.zero,
                child: child ?? const SizedBox.shrink(),
              ),
              home: Builder(
                builder: (context) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const Scaffold(
                            body: Center(child: Text('Pushed Checkout Screen')),
                          ),
                        ),
                      );
                    },
                    child: const Text('Push Route'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Push Route'));
        await tester.pumpAndSettle();
        expect(find.text('Pushed Checkout Screen'), findsOneWidget);

        // Resume triggers maintenance mode -> must block even above pushed route
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(find.text('Sistem Sedang Pemeliharaan'), findsOneWidget);
        expect(find.text('Server sedang maintenance darurat.'), findsOneWidget);
        // Pushed screen is covered by the blocking gate overlay
        final hit = tester.hitTestOnBinding(
          tester.getCenter(find.text('Pushed Checkout Screen')),
        );
        expect(
          hit.path.any(
            (entry) =>
                entry.target is RenderObject &&
                find
                    .text('Sistem Sedang Pemeliharaan')
                    .evaluate()
                    .isNotEmpty,
          ),
          isTrue,
        );
      },
    );
  });
}
