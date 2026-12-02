import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/constants/api_constants.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/core/network/network_status_provider.dart';
import 'package:sewakasir/core/providers/app_config_provider.dart';
import 'package:sewakasir/core/services/app_config_service.dart';
import 'package:sewakasir/core/services/printer_bluetooth_driver.dart';
import 'package:sewakasir/core/services/thermal_printer_service.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/bookings_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/presentation/financial_activity_ledger_screen.dart';
import 'package:sewakasir/features/cashier/presentation/pos_transaction_detail_sheet.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/inventory/presentation/widgets/edit_asset_sheet.dart';
import 'package:sewakasir/features/notifications/models/notification_item.dart';
import 'package:sewakasir/features/printer/providers/printer_provider.dart';
import 'package:sewakasir/features/transfers/data/transfer_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ScriptedConfigService extends AppConfigService {
  final List<AppConfigData?> responses;
  int index = 0;

  _ScriptedConfigService(this.responses);

  @override
  Future<AppConfigData?> fetchAppConfig() async {
    final res = responses[index < responses.length ? index : responses.length - 1];
    index++;
    return res;
  }
}

class _MutableBusinessNotifier extends BusinessNotifier {
  BusinessState _initial;
  _MutableBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;

  void switchTo(BusinessState next) {
    _initial = next;
    state = next;
  }
}

class _StubAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
    isAuthenticated: true,
    user: {'id': 1, 'name': 'Owner', 'role': 'owner'},
  );
}

class _FakeBookingRepo extends BookingRepository {
  final Map<int, List<Map<String, dynamic>>> byBranch;
  final List<int> requestedPages = [];

  _FakeBookingRepo(this.byBranch);

  @override
  Future<List<Map<String, dynamic>>> fetchBookings({
    String? status,
    String? search,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
    CancelToken? cancelToken,
  }) async {
    requestedPages.add(page);
    if (page > 1) return [];
    return byBranch[branchId ?? 0] ?? [];
  }

  @override
  Future<List<Map<String, dynamic>>> fetchReadyAssets({
    int? branchId,
    bool allBranches = false,
  }) async => [];
}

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

class _FakePrinterDriver implements PrinterBluetoothDriver {
  @override
  Future<bool> checkAndRequestPermissions() async => true;
  @override
  Future<bool> connect(String address) async => true;
  @override
  Future<bool> disconnect() async => true;
  @override
  Future<List<ThermalPrinterDevice>> getBondedDevices() async => [];
  @override
  Future<bool> isBluetoothAvailable() async => true;
  @override
  Future<bool> isConnected() async => false;
  @override
  Future<List<ThermalPrinterDevice>> startDiscovery({
    Duration timeout = const Duration(seconds: 4),
  }) async => [];
  @override
  Future<bool> writeBytes(Uint8List bytes) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    const secureChannel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureChannel, (call) async {
      if (call.method == 'read') return 'test-token';
      return null;
    });
  });

  group('Batch 13 #17: Focused Regression Tests', () {
    test('1. AppConfigNotifier preserves maintenance lock across offline retry', () async {
      final service = _ScriptedConfigService([
        const AppConfigData(
          minAndroidVersion: '1.0.0',
          latestAndroidVersion: '1.0.0',
          playStoreUrl: 'https://play.google.com/store/apps/details?id=id.sewakasir.mobile',
          maintenanceMode: true,
          maintenanceMessage: 'Server maintenance',
        ),
        null, // offline retry
      ]);
      final container = ProviderContainer(
        overrides: [
          appConfigServiceProvider.overrideWithValue(service),
          packageVersionLoaderProvider.overrideWithValue(() async => '1.0.0'),
        ],
      );
      addTearDown(container.dispose);

      await container.read(appConfigProvider.notifier).checkGate();
      expect(container.read(appConfigProvider).gateStatus, AppGateStatus.maintenance);

      await container.read(appConfigProvider.notifier).checkGate();
      expect(container.read(appConfigProvider).gateStatus, AppGateStatus.maintenance);
    });

    test('2. NetworkStatusNotifier.checkConnectivity probes appConfig with _no_retry and handles 4xx/5xx', () async {
      final originalAdapter = ApiClient().dio.httpClientAdapter;
      final calls = <RequestOptions>[];
      var nextStatus = 404;
      ApiClient().dio.httpClientAdapter = _RecordingAdapter((options) async {
        calls.add(options);
        return ResponseBody.fromString(
          '{}',
          nextStatus,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      });
      addTearDown(() => ApiClient().dio.httpClientAdapter = originalAdapter);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final online = await container.read(networkStatusProvider.notifier).checkConnectivity();
      expect(online, isTrue);
      expect(container.read(networkStatusProvider), NetworkStatus.online);
      expect(calls.length, 1);
      expect(calls.first.path, ApiConstants.appConfig);
      expect(calls.first.extra['_no_retry'], isTrue);
      expect(calls.first.receiveTimeout, const Duration(seconds: 4));

      nextStatus = 503;
      final offline = await container.read(networkStatusProvider.notifier).checkConnectivity();
      expect(offline, isFalse);
      expect(container.read(networkStatusProvider), NetworkStatus.offline);
      // Must NOT retry even on 503 because _no_retry == true
      expect(calls.length, 2);
    });

    test('3. TransferRepository sends per_page=50 and sticky idempotency keys on all mutations', () async {
      final originalAdapter = ApiClient().dio.httpClientAdapter;
      final captured = <RequestOptions>[];
      ApiClient().dio.httpClientAdapter = _RecordingAdapter((options) async {
        captured.add(options);
        final payload = options.method == 'GET'
            ? {'data': {'data': [{'id': 1, 'transfer_code': 'TRF-1'}]}}
            : {'data': {'id': 1, 'status': 'ok'}};
        return ResponseBody.fromString(
          jsonEncode(payload),
          200,
          headers: {Headers.contentTypeHeader: ['application/json']},
        );
      });
      addTearDown(() => ApiClient().dio.httpClientAdapter = originalAdapter);

      final repo = TransferRepository();
      final list = await repo.fetchTransfers(direction: 'outgoing');
      expect(list.length, 1);
      expect(captured.last.queryParameters['per_page'], 50);

      await repo.createTransfer(assetId: 5, toAffiliateId: 2, recipientId: 'u9', idempotencyKey: 'key-create');
      expect(captured.last.headers['X-Idempotency-Key'], 'key-create');
      expect((captured.last.data as Map)['idempotency_key'], 'key-create');

      await repo.approveTransfer(1, idempotencyKey: 'key-approve');
      expect(captured.last.headers['X-Idempotency-Key'], 'key-approve');
      expect((captured.last.data as Map)['idempotency_key'], 'key-approve');

      await repo.rejectTransfer(1, 'unit dipakai', idempotencyKey: 'key-reject');
      expect(captured.last.headers['X-Idempotency-Key'], 'key-reject');
      expect((captured.last.data as Map)['rejection_reason'], 'unit dipakai');

      await repo.receiveTransfer(1, idempotencyKey: 'key-receive');
      expect(captured.last.headers['X-Idempotency-Key'], 'key-receive');

      await repo.cancelTransfer(1, idempotencyKey: 'key-cancel');
      expect(captured.last.headers['X-Idempotency-Key'], 'key-cancel');
    });

    testWidgets('4. FinancialActivityLedgerScreen excludes voided from inflow and shows under Dibatalkan (Void)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            closingSummaryProvider.overrideWith(
              (ref) async => {
                'recent_transactions': [
                  {
                    'id': 9,
                    'transaction_code': 'TX-VOIDED-99',
                    'amount': 75000,
                    'status': 'voided',
                    'type': 'rental',
                    'direction': 'inflow',
                    'customer_name': 'Siti',
                    'transacted_at': '2026-12-02T09:00:00Z',
                  },
                ],
              },
            ),
            cashierExpensesProvider.overrideWith((ref) async => {'expenses': []}),
          ],
          child: const MaterialApp(home: FinancialActivityLedgerScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pemasukan (In)'));
      await tester.pumpAndSettle();
      expect(find.text('TX-VOIDED-99'), findsNothing);

      await tester.ensureVisible(find.text('Dibatalkan (Void)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dibatalkan (Void)'));
      await tester.pumpAndSettle();
      expect(find.text('TX-VOIDED-99'), findsOneWidget);
    });

    testWidgets('5. PosTransactionDetailSheet post-pop Tukar Unit opens ExchangeWizard without disposed-ref crash', (tester) async {
      final booking = <String, dynamic>{
        'id': 42,
        'booking_id': 42,
        'booking_code': 'BK-42',
        'status': 'rented',
        'customer': {'name': 'Andi'},
        'customer_name': 'Andi',
        'total_bill': 100000,
        'paid_amount': 100000,
        'affiliate_id': 1,
        'payments': [
          {'id': 1, 'type': 'rental', 'status': 'completed', 'amount': 100000},
        ],
        'items': [
          {
            'id': 11,
            'status': 'active',
            'asset': {
              'id': 7,
              'asset_code': 'CAM-01',
              'model': {'id': 3, 'name': 'Sony A7'},
            },
          },
        ],
        'active_asset': {
          'id': 7,
          'asset_code': 'CAM-01',
          'model': {'id': 3, 'name': 'Sony A7'},
        },
      };

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuthNotifier.new),
            businessProvider.overrideWith(
              () => _MutableBusinessNotifier(
                const BusinessState(activeBusinessId: 1, activeBranchId: 1),
              ),
            ),
            bookingDetailProvider(42).overrideWith((ref) async => booking),
            bookingRepositoryProvider.overrideWithValue(_FakeBookingRepo({1: [booking]})),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    showModalBottomSheet(
                      context: ctx,
                      isScrollControlled: true,
                      builder: (_) => PosTransactionDetailSheet(booking: booking),
                    );
                  },
                  child: const Text('Open Detail'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Detail'));
      await tester.pumpAndSettle();

      final tukarBtn = find.text('Tukar Unit');
      expect(tukarBtn, findsOneWidget);
      await tester.ensureVisible(tukarBtn);
      await tester.pumpAndSettle();
      await tester.tap(tukarBtn);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('6. BookingsScreen branch switch resets pagination and shows only new branch rows', (tester) async {
      final bizNotifier = _MutableBusinessNotifier(
        const BusinessState(
          activeBusinessId: 1,
          activeBranchId: 10,
          activeBranchName: 'Cabang A',
          businesses: [
            {
              'id': 1,
              'name': 'Toko',
              'role': 'owner',
              'branches': [
                {'id': 10, 'name': 'Cabang A'},
                {'id': 20, 'name': 'Cabang B'},
              ],
            },
          ],
        ),
      );
      final fakeRepo = _FakeBookingRepo({
        10: [
          {
            'id': 101,
            'booking_code': 'BK-BRANCH-A',
            'status': 'rented',
            'customer': {'name': 'Pelanggan A'},
            'customer_name': 'Pelanggan A',
            'total_bill': 50000,
            'paid_amount': 50000,
            'start_at': '2026-12-02T08:00:00Z',
            'end_at': '2026-12-03T08:00:00Z',
          },
        ],
        20: [
          {
            'id': 202,
            'booking_code': 'BK-BRANCH-B',
            'status': 'rented',
            'customer': {'name': 'Pelanggan B'},
            'customer_name': 'Pelanggan B',
            'total_bill': 60000,
            'paid_amount': 60000,
            'start_at': '2026-12-02T08:00:00Z',
            'end_at': '2026-12-03T08:00:00Z',
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuthNotifier.new),
            businessProvider.overrideWith(() => bizNotifier),
            bookingRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: const MaterialApp(home: BookingsScreen(initialFilter: 'rented')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Pelanggan A'), findsOneWidget);

      bizNotifier.switchTo(
        const BusinessState(
          activeBusinessId: 1,
          activeBranchId: 20,
          activeBranchName: 'Cabang B',
          businesses: [
            {
              'id': 1,
              'name': 'Toko',
              'role': 'owner',
              'branches': [
                {'id': 10, 'name': 'Cabang A'},
                {'id': 20, 'name': 'Cabang B'},
              ],
            },
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Pelanggan A'), findsNothing);
      expect(find.textContaining('Pelanggan B'), findsOneWidget);
    });

    test('7. CSV & XLSX parser handles decimal currencies, unquoted inch quotes, and float qty', () {
      const csv = 'Nama Model,Tarif Harian,Jumlah\nTV 32" Samsung,"Rp 150.000,00",2.0\nMic Rode,"150,000.50",1.0\n';
      final csvRows = InventoryFileParser.parseBytes(
        bytes: Uint8List.fromList(utf8.encode(csv)),
        fileName: 'stok.csv',
      );
      expect(csvRows.length, 3);
      expect(csvRows[0].modelName, 'TV 32" Samsung');
      expect(csvRows[0].dailyRate, 150000);
      expect(csvRows[2].dailyRate, 150000.5);

      final xlsxBytes = InventoryFileParser.buildSimpleXlsxBytes(const [
        ['Nama Model', 'Tarif Harian', 'Jumlah'],
        ['Lensa 50mm', 'Rp 75.000,00', '2.0'],
      ]);
      final xlsxRows = InventoryFileParser.parseBytes(
        bytes: xlsxBytes,
        fileName: 'stok.xlsx',
      );
      expect(xlsxRows.length, 2);
      expect(xlsxRows.first.modelName, 'Lensa 50mm');
      expect(xlsxRows.first.dailyRate, 75000);
    });

    test('8. ThermalReceiptEscPosBuilder.formatTwoColumn wraps mid-line long words within 32 cols', () {
      final formatted = ThermalReceiptEscPosBuilder.formatTwoColumn(
        'Item SUPERLONGUNBROKENPRODUCTIDENTIFIER1234567890',
        'Rp 10.000',
        32,
      );
      for (final line in formatted.split('\n')) {
        expect(line.length, lessThanOrEqualTo(32), reason: 'Line exceeded 32 chars: "$line"');
      }
    });

    test('9. NotificationItem.formatTimeAgo detects calendar-day yesterday across midnight', () {
      final item = NotificationItem(
        id: 1,
        businessId: 1,
        category: 'booking',
        type: 'created',
        title: 'Test',
        body: 'Body',
        createdAt: DateTime(2026, 12, 1, 23, 30),
      );
      final result = item.formatTimeAgo(now: DateTime(2026, 12, 2, 8, 0));
      expect(result.startsWith('Kemarin, 23:30 '), isTrue);
    });

    testWidgets('10. EditAssetSheet unlocked status dropdown hides rented/in_transit & PrinterNotifier disconnect purges legacy keys', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _MutableBusinessNotifier(const BusinessState(activeBusinessId: 1)),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: EditAssetSheet(
                asset: const {
                  'id': 1,
                  'asset_code': 'CAM-01',
                  'serial_number': 'SN-1',
                  'status': 'ready',
                  'condition_grade': 'A',
                  'model': {'id': 1, 'name': 'Sony A7'},
                },
                onSuccess: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Siap Sewa (Ready)'));
      await tester.pumpAndSettle();
      expect(find.text('Dalam Perawatan (Maintenance)'), findsOneWidget);
      expect(find.text('Sedang Sewa (Rented)'), findsNothing);
      expect(find.text('Dalam Mutasi / Transfer'), findsNothing);

      SharedPreferences.setMockInitialValues({
        'last_connected_printer_mac': 'AA:BB:CC',
        'last_connected_printer_name': 'Legacy BT',
        'selected_printer_device': 'AA:BB:CC',
      });
      final service = ThermalPrinterService();
      final originalDriver = service.driver;
      service.setDriver(_FakePrinterDriver());
      addTearDown(() => service.setDriver(originalDriver));
      service.setConnectedDevice(
        const ThermalPrinterDevice(name: 'Legacy BT', address: 'AA:BB:CC'),
      );
      final container = ProviderContainer(
        overrides: [thermalPrinterServiceProvider.overrideWithValue(service)],
      );
      addTearDown(container.dispose);

      // Allow PrinterNotifier._init() microtask to complete before testing disconnect
      container.read(printerProvider);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));

      await container.read(printerProvider.notifier).disconnect();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('last_connected_printer_mac'), isNull);
      expect(prefs.getString('last_connected_printer_name'), isNull);
      expect(prefs.getString('selected_printer_device'), isNull);
      expect(service.connectedDevice, isNull);

      service.setConnectedDevice(
        const ThermalPrinterDevice(name: 'After', address: '11:22:33'),
      );
      container.read(printerProvider.notifier).reset();
      expect(service.connectedDevice, isNull);
    });
  });
}
