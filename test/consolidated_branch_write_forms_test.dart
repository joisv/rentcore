import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/features/auth/providers/auth_provider.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/bookings/data/booking_repository.dart';
import 'package:sewakasir/features/bookings/presentation/direct_rental_screen.dart';
import 'package:sewakasir/features/bookings/providers/booking_provider.dart';
import 'package:sewakasir/features/cashier/data/cashier_repository.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/add_branch_expense_modal.dart';
import 'package:sewakasir/features/cashier/presentation/widgets/cash_drawer_shift_modal.dart';
import 'package:sewakasir/features/cashier/providers/cashier_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/add_product_sheet.dart';
import 'package:sewakasir/features/inventory/presentation/bulk_inventory_import_screen.dart';
import 'package:sewakasir/features/inventory/presentation/widgets/add_asset_sheet.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';

class _CapturedRequest {
  final String method;
  final String path;
  final Map<String, dynamic> headers;
  final dynamic data;

  const _CapturedRequest({
    required this.method,
    required this.path,
    required this.headers,
    required this.data,
  });
}

class _MockHttpAdapter implements HttpClientAdapter {
  final List<_CapturedRequest> requests = [];
  final ResponseBody Function(RequestOptions options) responder;

  _MockHttpAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(
      _CapturedRequest(
        method: options.method,
        path: options.path,
        headers: Map<String, dynamic>.from(options.headers),
        data: options.data,
      ),
    );
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  Map<String, dynamic> body, {
  int statusCode = 200,
}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

class _TestBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _TestBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

class _TestAuthNotifier extends AuthNotifier {
  final AuthState _initial;
  _TestAuthNotifier(this._initial);

  @override
  AuthState build() => _initial;
}

BusinessState _consolidatedBusinessState() {
  return const BusinessState(
    activeBusinessId: 1,
    activeBusinessName: 'RentCore Multi',
    activeBranchId: null,
    activeBranchName: null,
    businesses: [
      {
        'id': 1,
        'name': 'RentCore Multi',
        'role': 'owner',
        'expense_pin_threshold': 100000,
        'branches': [
          {
            'id': 10,
            'name': 'Cabang Pusat',
            'code': 'PST',
            'is_central': true,
            'is_active': true,
            'allow_floating_unit_booking': true,
          },
          {
            'id': 20,
            'name': 'Cabang Bandung',
            'code': 'BDG',
            'is_central': false,
            'is_active': true,
            'allow_floating_unit_booking': true,
          },
        ],
      },
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  group('ApiClient 403 BRANCH_ACCESS_DENIED handling', () {
    test(
      '403 BRANCH_ACCESS_DENIED never triggers onUnauthorized and extracts Indonesian message',
      () async {
        var unauthorizedCalled = false;
        final adapter = _MockHttpAdapter(
          (_) => _jsonResponse(
            {
              'success': false,
              'error_code': 'BRANCH_ACCESS_DENIED',
              'message': 'Anda tidak memiliki akses ke cabang Bandung.',
            },
            statusCode: 403,
          ),
        );
        final dio = ApiClient.createDioForTesting(
          adapter: adapter,
          onUnauthorized: () => unauthorizedCalled = true,
        );

        Object? caught;
        try {
          await dio.post('/assets', data: {'branch_id': 99});
        } catch (e) {
          caught = e;
        }

        expect(unauthorizedCalled, isFalse);
        expect(caught, isA<DioException>());
        final apiErr = (caught as DioException).error;
        expect(apiErr, isA<ApiException>());
        final ex = apiErr as ApiException;
        expect(ex.statusCode, 403);
        expect(ex.errorCode, 'BRANCH_ACCESS_DENIED');
        expect(ex.message, 'Anda tidak memiliki akses ke cabang Bandung.');
        expect(
          ApiClient.extractErrorMessage(caught),
          'Anda tidak memiliki akses ke cabang Bandung.',
        );
      },
    );

    test(
      '403 BRANCH_ACCESS_DENIED falls back to localized Indonesian message when server returns generic Forbidden',
      () async {
        var unauthorizedCalled = false;
        final adapter = _MockHttpAdapter(
          (_) => _jsonResponse(
            {
              'success': false,
              'code': 'BRANCH_ACCESS_DENIED',
              'message': 'Forbidden',
            },
            statusCode: 403,
          ),
        );
        final dio = ApiClient.createDioForTesting(
          adapter: adapter,
          onUnauthorized: () => unauthorizedCalled = true,
        );

        Object? caught;
        try {
          await dio.get('/bookings');
        } catch (e) {
          caught = e;
        }

        expect(unauthorizedCalled, isFalse);
        expect(caught, isA<DioException>());
        final ex = (caught as DioException).error as ApiException;
        expect(ex.statusCode, 403);
        expect(ex.errorCode, 'BRANCH_ACCESS_DENIED');
        expect(ex.message, ApiException.branchAccessDeniedMessage);
      },
    );
  });

  group('Consolidated-mode required branch selectors on write forms', () {
    testWidgets(
      'AddProductSheet requires Cabang Tujuan and sends branch_id + X-Branch-Id in consolidated mode',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final adapter = _MockHttpAdapter((options) {
          if (options.method == 'POST' && options.path.contains('/products')) {
            return _jsonResponse({'success': true, 'data': {'id': 77}});
          }
          return _jsonResponse({'success': true, 'data': []});
        });
        final dio = ApiClient.createDioForTesting(adapter: adapter);
        final assetRepo = AssetRepository(dio: dio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(_consolidatedBusinessState()),
              ),
              assetRepositoryProvider.overrideWithValue(assetRepo),
              categoriesProvider.overrideWith(
                (ref) async => [
                  {'id': 1, 'name': 'Kamera', 'slug': 'kamera'},
                ],
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: AddProductSheet(onSuccess: () {}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final branchDropdown = find.byKey(
          const Key('add_product_branch_dropdown'),
        );
        expect(branchDropdown, findsOneWidget);
        expect(find.text('Cabang Tujuan *'), findsOneWidget);

        // Select category, brand, name, and price WITHOUT selecting branch -> blocked
        await tester.tap(find.byType(DropdownButtonFormField<int>).at(1));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kamera').last);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Misal: Sony, Apple, Bosch, Honda, Yamaha'),
          'Sony',
        );
        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Contoh: Kamera Sony A7 III, Motor Vario, atau Tenda Camping',
          ),
          'Sony FX30',
        );
        await tester.enterText(
          find.byKey(const Key('rate_tier_price_0')),
          '350000',
        );

        await tester.tap(find.text('Simpan Produk & Tarif ke Katalog'));
        await tester.pumpAndSettle();

        expect(
          adapter.requests.where((r) => r.method == 'POST'),
          isEmpty,
        );
        expect(find.text('Pilih cabang tujuan terlebih dahulu.'), findsOneWidget);

        // Now select Cabang Bandung (id: 20) and submit
        await tester.ensureVisible(branchDropdown);
        await tester.tap(branchDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabang Bandung (BDG)').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Simpan Produk & Tarif ke Katalog'));
        await tester.pumpAndSettle();

        final postReq = adapter.requests.firstWhere((r) => r.method == 'POST');
        expect((postReq.data as Map)['branch_id'], 20);
        expect(postReq.headers['X-Branch-Id'], '20');
      },
    );

    testWidgets(
      'AddAssetSheet requires Cabang Tujuan and sends branch_id + X-Branch-Id in consolidated mode',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final adapter = _MockHttpAdapter((options) {
          if (options.method == 'POST' && options.path.contains('/assets')) {
            return _jsonResponse({
              'success': true,
              'data': {'id': 88, 'status': 'ready'},
            });
          }
          return _jsonResponse({'success': true, 'data': []});
        });
        final dio = ApiClient.createDioForTesting(adapter: adapter);
        final assetRepo = AssetRepository(dio: dio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(_consolidatedBusinessState()),
              ),
              assetRepositoryProvider.overrideWithValue(assetRepo),
              allCatalogModelsProvider.overrideWith(
                (ref) async => [
                  {
                    'id': 5,
                    'name': 'Sony A7 IV',
                    'brand': 'Sony',
                    'has_serial_number': false,
                    'category': {'id': 1, 'name': 'Kamera'},
                  },
                ],
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: AddAssetSheet(initialModelId: 5, onSuccess: () {}),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final branchDropdown = find.byKey(const Key('add_asset_branch_dropdown'));
        expect(branchDropdown, findsOneWidget);
        expect(find.text('Cabang Tujuan *'), findsOneWidget);

        // Submit without selecting branch -> blocked
        await tester.tap(find.text('Simpan & Daftarkan Unit'));
        await tester.pumpAndSettle();
        expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
        expect(find.text('Pilih cabang tujuan terlebih dahulu.'), findsOneWidget);

        // Select Cabang Bandung (id: 20) and submit
        await tester.tap(branchDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabang Bandung (BDG)').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Simpan & Daftarkan Unit'));
        await tester.pumpAndSettle();

        final postReq = adapter.requests.firstWhere((r) => r.method == 'POST');
        final payload = postReq.data as Map;
        expect(payload['branch_id'], 20);
        expect(payload['affiliate_id'], 20);
        expect(postReq.headers['X-Branch-Id'], '20');
      },
    );

    testWidgets(
      'BulkInventoryImportScreen requires Cabang Tujuan and sends branch_id + X-Branch-Id in consolidated mode',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final adapter = _MockHttpAdapter((options) {
          if (options.method == 'POST' &&
              options.path.contains('/inventory/bulk-import')) {
            return _jsonResponse({
              'success': true,
              'created_models_count': 1,
              'created_units_count': 2,
              'status': 'ready',
              'data': {
                'created_models_count': 1,
                'created_units_count': 2,
                'status': 'ready',
              },
            });
          }
          return _jsonResponse({'success': true, 'data': []});
        });
        final dio = ApiClient.createDioForTesting(adapter: adapter);
        final assetRepo = AssetRepository(dio: dio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(_consolidatedBusinessState()),
              ),
              assetRepositoryProvider.overrideWithValue(assetRepo),
            ],
            child: const MaterialApp(home: BulkInventoryImportScreen()),
          ),
        );
        await tester.pumpAndSettle();

        final branchDropdown = find.byKey(
          const Key('bulk_import_branch_dropdown'),
        );
        expect(branchDropdown, findsOneWidget);
        expect(find.text('Cabang Tujuan Impor *'), findsOneWidget);

        // Parse sample text into draft rows
        await tester.enterText(
          find.byKey(const Key('bulk_import_wa_text_field')),
          'Kamera Sony A7 III - 250rb - 2 unit',
        );
        await tester.tap(find.byKey(const Key('bulk_import_process_text_button')));
        await tester.pumpAndSettle();

        // Try submitting without branch -> blocked with inline error
        await tester.tap(find.byKey(const Key('bulk_import_submit_button')));
        await tester.pumpAndSettle();
        expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
        expect(
          find.text('Pilih cabang tujuan impor terlebih dahulu.'),
          findsWidgets,
        );

        // Dismiss validation snackbar so it does not cover the sticky bottom submit button
        ScaffoldMessenger.of(
          tester.element(find.byKey(const Key('bulk_import_submit_button'))),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        // Select Cabang Bandung (id: 20) and submit
        await tester.tap(branchDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabang Bandung (BDG)').last);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('bulk_import_submit_button')));
        await tester.pumpAndSettle();

        final postReq = adapter.requests.firstWhere((r) => r.method == 'POST');
        expect((postReq.data as Map)['branch_id'], 20);
        expect(postReq.headers['X-Branch-Id'], '20');
      },
    );

    testWidgets(
      'DirectRentalScreen renders Cabang Tujuan dropdown in consolidated mode and attaches selected branch_id + X-Branch-Id',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final adapter = _MockHttpAdapter((options) {
          if (options.method == 'GET' && options.path.contains('/assets')) {
            final branchHeader = options.headers['X-Branch-Id']?.toString();
            if (branchHeader == '20') {
              return _jsonResponse({
                'success': true,
                'data': [
                  {
                    'id': 201,
                    'affiliate_id': 20,
                    'asset_code': 'BDG-CAM-01',
                    'serial_number': 'SN-BDG-01',
                    'status': 'ready',
                    'model_id': 60,
                    'model': {
                      'id': 60,
                      'name': 'Sony A7 Bandung',
                      'brand': 'Sony',
                      'category_id': 1,
                      'category': {'id': 1, 'name': 'Kamera'},
                      'pricing_tiers': [
                        {
                          'id': 601,
                          'duration_unit': 'day',
                          'duration_value': 1,
                          'duration_hours': 24,
                          'price': 0,
                        },
                      ],
                    },
                  },
                ],
              });
            }
            return _jsonResponse({
              'success': true,
              'data': [
                {
                  'id': 101,
                  'affiliate_id': 10,
                  'asset_code': 'PST-CAM-01',
                  'serial_number': 'SN-PST-01',
                  'status': 'ready',
                  'model_id': 50,
                  'model': {
                    'id': 50,
                    'name': 'Sony A7 Pusat',
                    'brand': 'Sony',
                    'category_id': 1,
                    'category': {'id': 1, 'name': 'Kamera'},
                    'pricing_tiers': [
                      {
                        'id': 501,
                        'duration_unit': 'day',
                        'duration_value': 1,
                        'duration_hours': 24,
                        'price': 0,
                      },
                    ],
                  },
                },
              ],
            });
          }
          if (options.method == 'GET' &&
              options.path.contains('/payment-methods')) {
            return _jsonResponse({
              'success': true,
              'data': [
                {'id': 1, 'code': 'cash', 'name': 'Tunai', 'is_active': true},
              ],
            });
          }
          if (options.method == 'GET' && options.path.contains('/shift')) {
            return _jsonResponse({
              'success': true,
              'data': {
                'has_active_shift': true,
                'shift': {'id': 1, 'status': 'open'},
              },
            });
          }
          if (options.method == 'POST' && options.path.contains('/bookings')) {
            return _jsonResponse({
              'success': true,
              'data': {'id': 500, 'booking_code': 'RC-BDG-500'},
            });
          }
          return _jsonResponse({'success': true, 'data': []});
        });

        final dio = ApiClient.createDioForTesting(adapter: adapter);
        final bookingRepo = BookingRepository(dio: dio);
        final cashierRepo = CashierRepository(dio: dio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(_consolidatedBusinessState()),
              ),
              authProvider.overrideWith(
                () => _TestAuthNotifier(
                  const AuthState(
                    isAuthenticated: true,
                    user: {'id': 1, 'name': 'Owner'},
                  ),
                ),
              ),
              bookingRepositoryProvider.overrideWithValue(bookingRepo),
              cashierRepositoryProvider.overrideWithValue(cashierRepo),
              categoriesProvider.overrideWith(
                (ref) async => [
                  {'id': 1, 'name': 'Kamera', 'is_addon': false},
                ],
              ),
            ],
            child: const MaterialApp(
              home: DirectRentalScreen(showAppBar: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final branchDropdown = find.byKey(
          const Key('booking_target_branch_dropdown'),
        );
        expect(branchDropdown, findsOneWidget);
        expect(find.text('Cabang Tujuan *'), findsOneWidget);

        // Select Cabang Bandung (id: 20) from dropdown
        await tester.tap(branchDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabang Bandung (BDG)').last);
        await tester.pumpAndSettle();

        expect(find.textContaining('BDG-CAM-01'), findsOneWidget);
        await tester.tap(find.textContaining('BDG-CAM-01').last);
        await tester.pumpAndSettle();

        // Step 1 -> Step 2 -> Step 3 -> Submit (0 Rp direct booking hits POST /bookings)
        await tester.tap(find.widgetWithText(ElevatedButton, 'Lanjut'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('step2_name_field')),
          'Dedi Bandung',
        );
        await tester.enterText(
          find.byKey(const Key('step2_phone_field')),
          '081299988877',
        );
        await tester.enterText(
          find.byKey(const Key('step2_address_field')),
          'Jl. Braga No. 20',
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Lanjut'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ElevatedButton, 'Buat Sewa'));
        await tester.pumpAndSettle();

        final postReq = adapter.requests.firstWhere(
          (r) => r.method == 'POST' && r.path.contains('/bookings'),
        );
        final payload = postReq.data as Map;
        expect(payload['branch_id'], 20);
        expect(payload['affiliate_id'], 20);
        expect(postReq.headers['X-Branch-Id'], '20');
      },
    );

    testWidgets(
      'AddBranchExpenseModal requires Cabang Tujuan and sends branch_id + X-Branch-Id in consolidated mode',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final adapter = _MockHttpAdapter((options) {
          if (options.method == 'POST' &&
              options.path.contains('/cashier/expenses')) {
            return _jsonResponse({'success': true, 'data': {'id': 33}});
          }
          return _jsonResponse({'success': true, 'data': {}});
        });
        final dio = ApiClient.createDioForTesting(adapter: adapter);
        final cashierRepo = CashierRepository(dio: dio);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(_consolidatedBusinessState()),
              ),
              cashierRepositoryProvider.overrideWithValue(cashierRepo),
            ],
            child: const MaterialApp(
              home: Scaffold(body: AddBranchExpenseModal()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final branchDropdown = find.byKey(const Key('expense_branch_dropdown'));
        expect(branchDropdown, findsOneWidget);
        expect(find.text('Cabang Tujuan *'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(
            TextFormField,
            'Contoh: Token Listrik PLN 100k, Kertas Struk, dll.',
          ),
          'Kertas Thermal',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, '0'),
          '50000',
        );

        // Submit without selecting branch -> blocked
        await tester.tap(find.text('Simpan Pengeluaran'));
        await tester.pumpAndSettle();
        expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
        expect(find.text('Pilih cabang tujuan terlebih dahulu.'), findsOneWidget);

        // Select Cabang Bandung (id: 20) and submit
        await tester.tap(branchDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabang Bandung (BDG)').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Simpan Pengeluaran'));
        await tester.pumpAndSettle();

        final postReq = adapter.requests.firstWhere((r) => r.method == 'POST');
        expect((postReq.data as Map)['branch_id'], 20);
        expect(postReq.headers['X-Branch-Id'], '20');
      },
    );

    testWidgets(
      'CashDrawerShiftModal requires Cabang Tujuan to open shift in consolidated mode and always sends shift_id when closing shift',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final adapter = _MockHttpAdapter((options) {
          if (options.method == 'POST' &&
              options.path.contains('/cashier/shift/open')) {
            return _jsonResponse({
              'success': true,
              'data': {'id': 42, 'status': 'open'},
            });
          }
          if (options.method == 'POST' &&
              options.path.contains('/cashier/shift/close')) {
            return _jsonResponse({
              'success': true,
              'data': {
                'id': 42,
                'shift_number': 'SHF-BDG-042',
                'status': 'closed',
                'opening_cash_float': 500000.0,
                'cash_inflow': 0.0,
                'cash_expenses': 0.0,
                'expected_cash_total': 500000.0,
                'actual_cash_counted': 500000.0,
                'cash_difference': 0.0,
              },
            });
          }
          return _jsonResponse({'success': true, 'data': {}});
        });
        final dio = ApiClient.createDioForTesting(adapter: adapter);
        final cashierRepo = CashierRepository(dio: dio);

        // 1. Open shift in consolidated mode
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(_consolidatedBusinessState()),
              ),
              cashierRepositoryProvider.overrideWithValue(cashierRepo),
            ],
            child: const MaterialApp(
              home: Scaffold(body: CashDrawerShiftModal(activeShift: null)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final branchDropdown = find.byKey(
          const Key('shift_open_branch_dropdown'),
        );
        expect(branchDropdown, findsOneWidget);
        expect(find.text('Cabang Tujuan *'), findsOneWidget);

        // Submit without selecting branch -> blocked
        await tester.tap(find.text('Buka Shift Kasir Sekarang'));
        await tester.pumpAndSettle();
        expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
        expect(find.text('Pilih cabang tujuan terlebih dahulu.'), findsOneWidget);

        // Select Cabang Bandung (id: 20) and open shift
        await tester.tap(branchDropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cabang Bandung (BDG)').last);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Buka Shift Kasir Sekarang'));
        await tester.pumpAndSettle();

        final openReq = adapter.requests.firstWhere(
          (r) => r.path.contains('/cashier/shift/open'),
        );
        expect((openReq.data as Map)['branch_id'], 20);
        expect(openReq.headers['X-Branch-Id'], '20');

        // 2. Close shift in consolidated mode with string shift id -> sends shift_id + branch_id + X-Branch-Id
        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('close_shift_scope'),
            overrides: [
              businessProvider.overrideWith(
                () => _TestBusinessNotifier(_consolidatedBusinessState()),
              ),
              cashierRepositoryProvider.overrideWithValue(cashierRepo),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: CashDrawerShiftModal(
                  activeShift: {
                    'id': '42',
                    'affiliate_id': 20,
                    'shift_number': 'SHF-BDG-042',
                    'status': 'open',
                    'opening_cash_float': 500000.0,
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Input Total Langsung'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextFormField, '0'),
          '500000',
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Tutup Shift & Rekapitulasi Kasir'));
        await tester.pumpAndSettle();

        final closeReq = adapter.requests.firstWhere(
          (r) => r.path.contains('/cashier/shift/close'),
        );
        final closePayload = closeReq.data as Map;
        expect(closePayload['shift_id'], 42);
        expect(closePayload['branch_id'], 20);
        expect(closeReq.headers['X-Branch-Id'], '20');
      },
    );
  });
}
