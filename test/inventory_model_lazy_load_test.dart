import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewakasir/core/models/paginated_result.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';

Map<String, dynamic> _model2() => {
      'id': 2,
      'name': 'Anker Slim QRC',
      'is_active': true,
      'assets_count': 1,
      'ready_units_count': 1,
    };

Map<String, dynamic> _unit11() => {
      'id': 11,
      'model_id': 2,
      'asset_code': 'AST-014059',
      'status': 'ready',
      'model': {'id': 2, 'name': 'Anker Slim QRC', 'is_active': true},
    };

class _OwnerNotifier extends BusinessNotifier {
  @override
  BusinessState build() => const BusinessState(
        activeBusinessId: 1,
        activeBusinessName: 'SewaKasir HQ',
        activeBranchId: 2,
        activeBranchName: 'Siliragung',
        businesses: [
          {
            'id': 1,
            'name': 'SewaKasir HQ',
            'role': 'owner',
            'branches': [
              {'id': 1, 'name': 'AwanRental Pusat', 'is_central': true},
              {'id': 2, 'name': 'Siliragung', 'is_central': false},
            ],
          },
        ],
      );
}

class _MutableRepo extends AssetRepository {
  List<Map<String, dynamic>> products;
  List<Map<String, dynamic>> units;
  Completer<void>? gate;
  int modelFetchCalls = 0;
  int? lastModelId;
  int deleteAssetCalls = 0;
  int deleteProductCalls = 0;

  _MutableRepo({required this.products, required this.units});

  @override
  Future<List<Map<String, dynamic>>> fetchCategories() async => [];

  @override
  Future<List<Map<String, dynamic>>> fetchModels({
    int? categoryId,
    int? branchId,
    bool allBranches = false,
  }) async =>
      products;

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => products;

  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> fetchAssetsForModel(
    int modelId, {
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    modelFetchCalls++;
    lastModelId = modelId;
    if (gate != null && modelFetchCalls == 1) await gate!.future;
    return units;
  }

  @override
  Future<PaginatedResult<Map<String, dynamic>>> fetchAssetsPaginated({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 20,
    CancelToken? cancelToken,
  }) async => PaginatedResult(
        items: const [],
        currentPage: page,
        lastPage: 1,
        total: 0,
        perPage: perPage,
        hasMore: false,
      );

  @override
  Future<Map<String, dynamic>> deleteAsset(int id, {int? branchId}) async {
    deleteAssetCalls++;
    units = units.where((u) => u['id'] != id).toList();
    if (units.isEmpty) {
      products = products
          .map((p) => p['id'] == 2
              ? {...p, 'assets_count': 0, 'ready_units_count': 0}
              : p)
          .toList();
    }
    return {'message': 'Unit berhasil dihapus.'};
  }

  @override
  Future<Map<String, dynamic>> deleteProduct(int id, {int? branchId}) async {
    deleteProductCalls++;
    products = products.where((p) => p['id'] != id).toList();
    return {'message': 'Model berhasil dihapus.'};
  }
}

class _RecordingAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions) handler;
  _RecordingAdapter(this.handler);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

Dio _dioFor(List<RequestOptions> captured, Map<String, dynamic> payload) {
  final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
  dio.httpClientAdapter = _RecordingAdapter((options) async {
    captured.add(options);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {Headers.contentTypeHeader: ['application/json']},
    );
  });
  return dio;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('unloaded unit loads on demand and can be deleted', (tester) async {
    final repo = _MutableRepo(products: [_model2()], units: [_unit11()]);
    repo.gate = Completer<void>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          businessProvider.overrideWith(() => _OwnerNotifier()),
          assetRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: InventoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('1 Total'), findsOneWidget);
    expect(find.text('1 unit terdaftar — belum dimuat'), findsOneWidget);
    expect(find.text('AST-014059'), findsNothing);

    await tester.tap(find.byKey(const Key('load_units_btn_2')));
    await tester.pump();
    expect(find.text('Muat unit'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsWidgets);

    repo.gate!.complete();
    await tester.pumpAndSettle();

    expect(repo.lastModelId, 2);
    expect(find.text('AST-014059'), findsOneWidget);
    expect(find.text('1 unit terdaftar — belum dimuat'), findsNothing);

    await tester.tap(find.byKey(const Key('inventory_unit_row_11')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Pindahkan ke Sampah'));
    await tester.tap(find.text('Pindahkan ke Sampah'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_delete_unit_sheet_button')));
    await tester.pumpAndSettle();
    expect(repo.deleteAssetCalls, 1);
    expect(find.text('AST-014059'), findsNothing);

    // With 0 units left on this sub-branch, the model collapses under the shared catalog section.
    expect(find.byKey(const Key('inventory_zero_unit_catalog_toggle')), findsOneWidget);
    await tester.tap(find.byKey(const Key('inventory_zero_unit_catalog_toggle')));
    await tester.pumpAndSettle();

    // Dismiss the undo SnackBar before tapping the card menu near the bottom of the 600px viewport.
    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold).first),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('model_menu_btn_2')));
    await tester.tap(find.byKey(const Key('model_menu_btn_2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus Model'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_delete_model_button')));
    await tester.pumpAndSettle();
    expect(repo.deleteProductCalls, 1);
    expect(find.text('Anker Slim QRC'), findsNothing);
  });

  testWidgets('fully loaded model does not render the Muat unit affordance', (
    tester,
  ) async {
    final repo = _MutableRepo(products: [_model2()], units: const []);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          businessProvider.overrideWith(() => _OwnerNotifier()),
          assetRepositoryProvider.overrideWithValue(repo),
          inventoryListProvider.overrideWith((_) async => [_unit11()]),
        ],
        child: const MaterialApp(home: InventoryScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AST-014059'), findsOneWidget);
    expect(find.text('Muat unit'), findsNothing);
    expect(find.byKey(const Key('load_units_btn_2')), findsNothing);
  });

  test('fetchAssetsForModel sends model_id and all=1 with X-Branch-Id', () async {
    final captured = <RequestOptions>[];
    final repo = AssetRepository(dio: _dioFor(captured, {'data': <Object>[]}));

    await repo.fetchAssetsForModel(2, branchId: 2);

    final request = captured.last;
    expect(request.queryParameters['model_id'], 2);
    expect(request.queryParameters['all'], 1);
    expect(request.queryParameters['branch_id'], 2);
    expect(request.headers['X-Branch-Id'], '2');
  });
}
