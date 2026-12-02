import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/providers/app_config_provider.dart';
import 'package:sewakasir/core/services/app_config_service.dart';
import 'package:sewakasir/core/services/thermal_printer_service.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/core/utils/inventory_text_parser.dart';
import 'package:sewakasir/features/bookings/presentation/rental_queue_actions.dart';
import 'package:sewakasir/features/cashier/presentation/financial_activity_ledger_screen.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/cash_drawer_shift_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';

class _ScriptedAppConfigService extends AppConfigService {
  final List<AppConfigData?> responses;
  int calls = 0;

  _ScriptedAppConfigService(this.responses);

  @override
  Future<AppConfigData?> fetchAppConfig() async {
    final idx = calls < responses.length ? calls : responses.length - 1;
    calls++;
    return responses[idx];
  }
}

class _RetryScriptAdapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> seenHeaders = [];
  final Future<void> Function(int callIndex)? onAttempt;

  _RetryScriptAdapter({this.onAttempt});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final idx = seenHeaders.length;
    seenHeaders.add(Map<String, dynamic>.from(options.headers));
    if (onAttempt != null) {
      await onAttempt!(idx);
    }
    if (idx == 0) {
      return ResponseBody.fromString(
        jsonEncode({'message': 'Service Unavailable'}),
        503,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode({'success': true, 'data': []}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Batch 12 #3: AppConfig gate offline bypass prevention', () {
    test('preserves forceUpdate lock when offline retry returns null, while cold boot fails open', () async {
      // Cold boot offline -> fails open to ok
      final coldContainer = ProviderContainer(
        overrides: [
          appConfigServiceProvider.overrideWithValue(
            _ScriptedAppConfigService([null]),
          ),
          packageVersionLoaderProvider.overrideWithValue(() async => '1.0.0'),
        ],
      );
      addTearDown(coldContainer.dispose);
      await coldContainer.read(appConfigProvider.notifier).checkGate();
      expect(coldContainer.read(appConfigProvider).gateStatus, AppGateStatus.ok);

      // Online forceUpdate -> then offline retry (null) must stay forceUpdate
      final lockService = _ScriptedAppConfigService([
        const AppConfigData(
          minAndroidVersion: '2.0.0',
          latestAndroidVersion: '2.0.0',
          maintenanceMode: false,
          maintenanceMessage: '',
          forceUpdateMessage: 'Update now',
          playStoreUrl: 'https://play.google.com/store/apps/details?id=id.sewakasir.mobile',
        ),
        null,
      ]);
      final lockContainer = ProviderContainer(
        overrides: [
          appConfigServiceProvider.overrideWithValue(lockService),
          packageVersionLoaderProvider.overrideWithValue(() async => '1.0.0'),
        ],
      );
      addTearDown(lockContainer.dispose);
      await lockContainer.read(appConfigProvider.notifier).checkGate();
      expect(
        lockContainer.read(appConfigProvider).gateStatus,
        AppGateStatus.forceUpdate,
      );

      await lockContainer.read(appConfigProvider.notifier).checkGate();
      expect(
        lockContainer.read(appConfigProvider).gateStatus,
        AppGateStatus.forceUpdate,
      );
    });
  });

  group('Batch 12 #9: Spreadsheet parser currency, float qty, inch quotes, SN & byte caps', () {
    test('parseCurrencyValue handles Indonesian and English decimal formats', () {
      expect(InventoryTextParser.parseCurrencyValue('Rp 150.000,00'), 150000.0);
      expect(InventoryTextParser.parseCurrencyValue('150,000.00'), 150000.0);
      expect(InventoryTextParser.parseCurrencyValue('150000,50'), 150000.5);
      expect(InventoryTextParser.parseCurrencyValue('Kamera Sony'), isNull);
    });

    test('CSV handles unquoted inch quotes, float quantities, multi-code SN clearing, and 10MB cap', () {
      const csv =
          'Nama Model,Tarif Harian,Jumlah,Kode Unit,Serial Number\n'
          'TV 32" Samsung,"Rp 150.000,00",2.0,,\n'
          'Kamera Sony A7 III,"150,000.00",1,"CAM-01, CAM-02",SN-SHARED\n';

      final items = InventoryFileParser.parseCsv(csv);
      expect(items.length, 4);
      // 2 units of TV 32" Samsung (not 20!) with Rp 150.000 (not Rp 0!)
      final tvs = items.where((i) => i.modelName == 'TV 32" Samsung').toList();
      expect(tvs.length, 2);
      expect(tvs.first.dailyRate, 150000.0);

      // 2 multi-code units with cleared shared serial number
      final cams = items.where((i) => i.modelName == 'Kamera Sony A7 III').toList();
      expect(cams.length, 2);
      expect(cams.map((c) => c.unitCode).toList(), ['CAM-01', 'CAM-02']);
      expect(cams.every((c) => c.serialNumber == null), isTrue);

      // Oversized CSV rejected (> 10 MB)
      final oversized = Uint8List(InventoryFileParser.maxImportFileBytes + 1);
      expect(
        () => InventoryFileParser.parseBytes(bytes: oversized, fileName: 'big.csv'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Batch 12 #2 & #7: Unified closing shift slip includes cash refunds & real sales revenue', () {
    test('buildUnifiedClosingShiftSlipBytes combines cash_outflow + cash_expenses and uses sales revenue', () {
      final bytes = buildUnifiedClosingShiftSlipBytes(
        shiftData: {
          'shift_number': 'SHF-100',
          'opening_cash_float': 500000.0,
          'cash_inflow': 200000.0,
          'cash_outflow': 100000.0,
          'cash_expenses': 50000.0,
          'non_cash_inflow': 300000.0,
          'expected_cash_total': 550000.0,
          'actual_cash_counted': 550000.0,
          'cash_difference': 0.0,
          'total_transactions': 5,
        },
        printerSettings: const ReceiptCustomizationSettings(
          paperWidth: ReceiptPaperWidth.mm58,
        ),
        dateOverride: '2026-12-02 18:00',
      );
      final text = utf8.decode(bytes, allowMalformed: true);
      // Real sales revenue = 200k + 300k = 500.000 (NOT actual_cash_counted 550.000)
      expect(text, contains('500.000'));
      // Combined cash outflow + cash expenses = 150.000
      expect(text, contains('150.000'));
    });
  });

  group('Batch 12 #6: ApiClient retry refreshes injected branch & clears auth after logout', () {
    test('recomputes injected X-Branch-Id after branch switch during GET retry', () async {
      SharedPreferences.setMockInitialValues({
        'active_business_id': 1,
        'active_branch_id': 10,
      });
      FlutterSecureStorage.setMockInitialValues({'auth_token': 'tok-1'});

      final client = ApiClient();
      final prevAdapter = client.dio.httpClientAdapter;
      final retryIdx = client.dio.interceptors.indexWhere(
        (i) => i is IdempotentGetRetryInterceptor,
      );
      final prevRetry = client.dio.interceptors[retryIdx];

      final adapter = _RetryScriptAdapter(
        onAttempt: (attempt) async {
          if (attempt == 0) {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setInt('active_branch_id', 20);
          }
        },
      );
      client.dio.httpClientAdapter = adapter;
      client.dio.interceptors[retryIdx] = IdempotentGetRetryInterceptor(
        dio: client.dio,
        sleep: (_) async {},
      );
      addTearDown(() {
        client.dio.httpClientAdapter = prevAdapter;
        client.dio.interceptors[retryIdx] = prevRetry;
      });

      await client.dio.get('/bookings');
      expect(adapter.seenHeaders.length, 2);
      expect(adapter.seenHeaders[0]['X-Branch-Id'], '10');
      expect(adapter.seenHeaders[1]['X-Branch-Id'], '20');
    });
  });

  group('Batch 12 #10: Already-paid guard & voided status in ledger', () {
    testWidgets('openPosPaymentModal shows already-paid snackbar instead of re-billing totalBill', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () {
                    RentalQueueActions.openPosPaymentModal(context, ref, {
                      'id': 1,
                      'booking_code': 'RC-PAID-1',
                      'total_bill': 150000,
                      'payments': [
                        {'amount': 150000, 'status': 'completed', 'type': 'rental'},
                      ],
                    });
                  },
                  child: const Text('Pay'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Pay'));
      await tester.pumpAndSettle();

      expect(find.text('Transaksi ini sudah lunas.'), findsOneWidget);
    });

    testWidgets('FinancialActivityLedgerScreen excludes voided from inflow and shows under void filter', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closingSummaryProvider.overrideWith(
              (ref) async => {
                'recent_transactions': [
                  {
                    'id': 1,
                    'transaction_code': 'TX-VOIDED-1',
                    'amount': 50000,
                    'status': 'voided',
                    'type': 'rental',
                    'direction': 'inflow',
                    'customer_name': 'Budi',
                    'transacted_at': '2026-12-02T10:00:00Z',
                  },
                ],
              },
            ),
            cashierExpensesProvider.overrideWith(
              (ref) async => {'expenses': []},
            ),
          ],
          child: const MaterialApp(home: FinancialActivityLedgerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Pemasukan (In): voided tx must NOT appear
      await tester.tap(find.text('Pemasukan (In)'));
      await tester.pumpAndSettle();
      expect(find.text('TX-VOIDED-1'), findsNothing);

      // Switch to Dibatalkan (Void): voided tx MUST appear
      await tester.ensureVisible(find.text('Dibatalkan (Void)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dibatalkan (Void)'));
      await tester.pumpAndSettle();
      expect(find.text('TX-VOIDED-1'), findsOneWidget);
    });
  });
}
