import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/core/services/secure_token_storage.dart';
import 'package:sewakasir/core/services/thermal_printer_service.dart';
import 'package:sewakasir/core/utils/currency_formatter.dart';
import 'package:sewakasir/core/utils/inventory_file_parser.dart';
import 'package:sewakasir/features/auth/data/auth_repository.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/utils/duration_adjustment_calculator.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/customers/data/customer_repository.dart';
import 'package:sewakasir/features/customers/providers/customer_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/organization/providers/organization_provider.dart';
import 'package:sewakasir/features/vouchers/data/voucher_repository.dart';
import 'package:sewakasir/features/vouchers/providers/voucher_provider.dart';

class _StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _StubAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _CountingCustomerRepository extends CustomerRepository {
  int fetchCalls = 0;

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchCustomersPaginated({
    String? search,
    bool? isBlacklisted,
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    fetchCalls++;
    return const PaginatedResult(
      items: [],
      currentPage: 1,
      lastPage: 1,
      total: 0,
      perPage: 20,
      hasMore: false,
    );
  }
}

class _CountingVoucherRepository extends VoucherRepository {
  final List<String?> searchQueries = [];

  @override
  Future<List<Map<String, dynamic>>> fetchVouchers({
    String? status,
    String? search,
    dynamic branchId,
  }) async {
    searchQueries.add(search);
    return const [];
  }
}

class _PartialFailureOrgAuthRepository extends AuthRepository {
  @override
  Future<List<dynamic>> fetchBranches(int businessId) async => [
    {'id': 10, 'name': 'Cabang Utama', 'code': 'UTM'},
  ];

  @override
  Future<List<dynamic>> fetchMembers(int businessId) async => [
    {'id': 1, 'name': 'Owner', 'role': 'owner'},
  ];

  @override
  Future<List<dynamic>> fetchResignationRequests(
    int businessId, {
    String? status,
  }) async {
    throw Exception('Resign endpoint timeout');
  }

  @override
  Future<Map<String, dynamic>> fetchRentalRules(int businessId) async {
    throw Exception('Rules endpoint unavailable');
  }
}

class _FixedBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;

  _FixedBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('Batch 7 #16: InventoryFileParser.parseXlsxBytes', () {
    test('parses valid XLSX bytes built with buildSimpleXlsxBytes', () {
      final bytes = InventoryFileParser.buildSimpleXlsxBytes(const [
        ['Nama Model', 'Kategori', 'Tarif Harian', 'Kode Unit', 'Serial Number', 'Add-on'],
        ['Kamera Sony A7 III', 'Kamera', '250000', 'CAM-01', 'SN-001', 'Tidak'],
        ['Baterai Cadangan', 'Aksesoris', '25000', 'BAT-01', '', 'Ya'],
      ]);

      final items = InventoryFileParser.parseXlsxBytes(bytes);
      expect(items, hasLength(2));
      expect(items[0].modelName, 'Kamera Sony A7 III');
      expect(items[0].dailyRate, 250000);
      expect(items[0].unitCode, 'CAM-01');
      expect(items[0].serialNumber, 'SN-001');
      expect(items[0].isAddon, isFalse);

      expect(items[1].modelName, 'Baterai Cadangan');
      expect(items[1].dailyRate, 25000);
      expect(items[1].isAddon, isTrue);
    });

    test('handles corrupt non-ZIP bytes safely without crashing', () {
      final corrupt = Uint8List.fromList(utf8.encode('not-a-valid-zip-file'));
      expect(InventoryFileParser.parseXlsxBytes(corrupt), isEmpty);
    });

    test('rejects oversized XLSX payloads over 10 MB before unzipping', () {
      final oversized = Uint8List(InventoryFileParser.maxXlsxFileBytes + 1);
      expect(
        () => InventoryFileParser.parseXlsxBytes(oversized),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Batch 7 #16: DurationAdjustmentCalculator.calculateAlreadyPaidNet', () {
    test('sums dp, settlement, extension, exchange; excludes penalty/void; subtracts refund', () {
      final booking = <String, dynamic>{
        'paid_amount': 999999, // ignored when payments list is present
        'payments': [
          {'type': 'dp', 'amount': 100000, 'status': 'paid'},
          {'type': 'settlement', 'amount': 150000, 'status': 'paid'},
          {'type': 'extension', 'amount': 50000, 'status': 'paid'},
          {'type': 'exchange', 'amount': 25000, 'status': 'paid'},
          {'type': 'penalty', 'amount': 80000, 'status': 'paid'},
          {'type': 'settlement', 'amount': 40000, 'status': 'void'},
          {'type': 'refund', 'amount': 75000, 'status': 'paid'},
        ],
      };

      // (100k + 150k + 50k + 25k) - 75k = 250k
      expect(
        DurationAdjustmentCalculator.calculateAlreadyPaidNet(booking),
        250000.0,
      );
    });

    test('clamps net paid to 0 when refunds exceed rental inflows', () {
      final booking = <String, dynamic>{
        'payments': [
          {'type': 'dp', 'amount': 50000, 'status': 'paid'},
          {'type': 'refund', 'amount': 90000, 'status': 'paid'},
        ],
      };

      expect(
        DurationAdjustmentCalculator.calculateAlreadyPaidNet(booking),
        0.0,
      );
    });
  });

  group('Batch 7 #13: CurrencyFormatter.formatNumber & negative thermal receipts', () {
    test('formats positive, zero, and negative numbers cleanly', () {
      expect(CurrencyFormatter.formatNumber(0), '0');
      expect(CurrencyFormatter.formatNumber(250000), '250.000');
      expect(CurrencyFormatter.formatNumber(-100000), '-100.000');
      expect(CurrencyFormatter.formatNumber(-1500000), '-1.500.000');
    });

    test('thermal shift closing slip never renders "Rp -.100.000"', () {
      final bytes = ThermalPrinterService().buildClosingShiftSlipBytes(
        shopName: 'SewaKamera',
        branchName: 'Cabang Pusat',
        date: '01/12/2026',
        openedAt: '01/12/2026 08:00',
        cashierName: 'Kasir A',
        totalTransactions: 3,
        totalRevenue: 200000,
        paymentBreakdown: const {'Tunai': -100000},
        openingCashFloat: 500000,
        netCashRevenue: -100000,
        expectedCashInDrawer: 400000,
      );
      final text = latin1.decode(bytes, allowInvalid: true);
      expect(text, contains('Rp -100.000'));
      expect(text, isNot(contains('-.100.000')));
    });
  });

  group('Batch 7 #14: Owner-priority store selection preserved by checkSession', () {
    test('checkSession does not write staff first-business into SharedPreferences', () async {
      await SecureTokenStorage().saveToken('test-token');
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        return _jsonResponse({
          'data': {
            'user': {'id': 1, 'name': 'MultiRole'},
            'businesses': [
              {
                'id': 10,
                'name': 'Staff Store',
                'role': 'staff',
                'branches': [
                  {'id': 101, 'name': 'Staff Branch'},
                ],
              },
              {
                'id': 20,
                'name': 'Owner Store',
                'role': 'owner',
                'branches': [
                  {'id': 201, 'name': 'Owner Branch'},
                ],
              },
            ],
          },
        });
      });

      final repo = AuthRepository(dio: dio);
      final session = await repo.checkSession();
      expect(session, isNotNull);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('active_business_id'), isNull);

      final container = ProviderContainer(
        overrides: [authRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(businessProvider.notifier).loadInitialContext(
        preloadedBusinesses: session!['businesses'] as List,
      );
      expect(container.read(businessProvider).activeBusinessId, 20);
      expect(container.read(businessProvider).activeBusinessName, 'Owner Store');
    });
  });

  group('Batch 7 #15: Surface shift history & organization load errors', () {
    test('fetchShiftHistory falls back to /cashier/shifts only on HTTP 404', () async {
      final requestedPaths = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        requestedPaths.add(options.path);
        if (options.path.contains('/shift/history')) {
          return _jsonResponse({'message': 'Not Found'}, statusCode: 404);
        }
        return _jsonResponse({
          'data': [
            {'id': 1, 'status': 'closed'},
          ],
        });
      });

      final repo = CashierRepository(dio: dio);
      final shifts = await repo.fetchShiftHistory(branchId: 5);
      expect(shifts, hasLength(1));
      expect(requestedPaths.length, 2);
      expect(requestedPaths.last, contains('/shifts'));
    });

    test('fetchShiftHistory rethrows HTTP 500 instead of silently returning empty', () async {
      final requestedPaths = <String>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        requestedPaths.add(options.path);
        return _jsonResponse({'message': 'Server Error'}, statusCode: 500);
      });

      final repo = CashierRepository(dio: dio);
      await expectLater(
        repo.fetchShiftHistory(branchId: 5),
        throwsA(isA<DioException>()),
      );
      expect(requestedPaths, hasLength(1));
    });

    test('OrganizationNotifier records partial errors for resignations and rental rules', () async {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(_PartialFailureOrgAuthRepository()),
          businessProvider.overrideWith(
            () => _FixedBusinessNotifier(
              const BusinessState(
                activeBusinessId: 5,
                businesses: [
                  {'id': 5, 'name': 'Toko A', 'role': 'owner'},
                ],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(organizationProvider.notifier).loadOrganization(5);
      final org = container.read(organizationProvider);
      expect(org.isLoading, isFalse);
      expect(org.branches, hasLength(1));
      expect(org.members, hasLength(1));
      expect(org.error, isNotNull);
      expect(org.error, contains('Resign endpoint timeout'));
      expect(org.error, contains('Rules endpoint unavailable'));
    });
  });

  group('Batch 7 #12 & #20: Timeouts, X-Branch-Id headers & provider guards/debounce', () {
    test('AssetRepository sends 45s timeout on bulkImportInventory and X-Branch-Id on fetchAssets', () async {
      final captured = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        captured.add(options);
        return _jsonResponse({'data': []});
      });

      final repo = AssetRepository(dio: dio);
      await repo.fetchAssets(branchId: 7);
      await repo.fetchAssets(allBranches: true);
      await repo.bulkImportInventory(items: const [], branchId: 7);

      expect(captured[0].headers['X-Branch-Id'], '7');
      expect(captured[1].headers['X-Branch-Id'], '');
      expect(captured[2].sendTimeout, const Duration(seconds: 45));
      expect(captured[2].receiveTimeout, const Duration(seconds: 45));
    });

    test('BookingRepository sends X-Branch-Id headers for branchId and allBranches', () async {
      final captured = <RequestOptions>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test/api'));
      dio.httpClientAdapter = _StubAdapter((options) async {
        captured.add(options);
        return _jsonResponse({'data': []});
      });

      final repo = BookingRepository(dio: dio);
      await repo.fetchBookings(branchId: 12);
      await repo.fetchBookings(allBranches: true);
      await repo.fetchBookingsPaginated(branchId: 12);
      await repo.fetchBookingsPaginated(allBranches: true);

      expect(captured[0].headers['X-Branch-Id'], '12');
      expect(captured[1].headers['X-Branch-Id'], '');
      expect(captured[2].headers['X-Branch-Id'], '12');
      expect(captured[3].headers['X-Branch-Id'], '');
    });

    test('CustomerNotifier and VoucherNotifier skip auto-fetch when activeBusinessId is null', () async {
      final customerRepo = _CountingCustomerRepository();
      final voucherRepo = _CountingVoucherRepository();
      final container = ProviderContainer(
        overrides: [
          customerRepositoryProvider.overrideWithValue(customerRepo),
          voucherRepositoryProvider.overrideWithValue(voucherRepo),
          businessProvider.overrideWith(
            () => _FixedBusinessNotifier(const BusinessState()),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(customerProvider);
      container.read(voucherProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(customerRepo.fetchCalls, 0);
      expect(voucherRepo.searchQueries, isEmpty);
    });

    test('VoucherNotifier.setSearchQuery debounces rapid typing into one request', () async {
      final voucherRepo = _CountingVoucherRepository();
      final container = ProviderContainer(
        overrides: [
          voucherRepositoryProvider.overrideWithValue(voucherRepo),
          businessProvider.overrideWith(
            () => _FixedBusinessNotifier(const BusinessState()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(voucherProvider.notifier);
      notifier.setSearchQuery('P');
      notifier.setSearchQuery('PR');
      notifier.setSearchQuery('PRO');
      notifier.setSearchQuery('PROMO');

      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(voucherRepo.searchQueries, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(voucherRepo.searchQueries, ['PROMO']);
    });
  });
}
