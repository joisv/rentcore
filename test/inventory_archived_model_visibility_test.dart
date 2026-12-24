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

/// Repository whose data changes after a delete, mirroring the backend:
/// `/products` stops returning the archived model while `/assets` keeps
/// returning its retired units with `model.is_active == false`.
class _MutableAssetRepository extends AssetRepository {
  List<Map<String, dynamic>> products;
  List<Map<String, dynamic>> assets;

  _MutableAssetRepository({required this.products, required this.assets});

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
  }) async {
    if (status == null) return assets;
    return assets.where((a) => a['status'] == status).toList();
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
  }) async {
    return PaginatedResult(
      items: assets,
      currentPage: page,
      lastPage: 1,
      total: assets.length,
      perPage: perPage,
      hasMore: false,
    );
  }

  @override
  Future<Map<String, dynamic>> deleteProduct(int id, {int? branchId}) async {
    products = products.where((p) => p['id'] != id).toList();
    assets = assets
        .map(
          (a) => a['model_id'] == id
              ? {
                  ...a,
                  'model': {
                    ...(a['model'] as Map<String, dynamic>),
                    'is_active': false,
                  },
                }
              : a,
        )
        .toList();
    return {
      'success': true,
      'message': 'Model berhasil dihapus/diarsipkan.',
      'data': {'id': id, 'action': 'archived'},
    };
  }
}

class _OwnerBusinessNotifier extends BusinessNotifier {
  @override
  BusinessState build() => const BusinessState(
    activeBusinessId: 1,
    activeBusinessName: 'SewaKasir HQ',
    activeBranchId: 1,
    activeBranchName: 'Cabang Pusat',
    businesses: [
      {
        'id': 1,
        'name': 'SewaKasir HQ',
        'role': 'owner',
        'branches': [
          {'id': 1, 'name': 'Cabang Pusat', 'is_active': true},
        ],
      },
    ],
  );
}

Map<String, dynamic> _retiredUnit({
  required int modelId,
  required String name,
  required bool modelActive,
}) => {
  'id': 900 + modelId,
  'model_id': modelId,
  'asset_code': 'AST-$modelId',
  'status': 'retired',
  'model': {'id': modelId, 'name': name, 'is_active': modelActive},
};

Widget _buildScreen(_MutableAssetRepository repo) {
  return ProviderScope(
    overrides: [
      businessProvider.overrideWith(() => _OwnerBusinessNotifier()),
      assetRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(home: InventoryScreen()),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets('retired units alone do not resurrect an archived model', (
    tester,
  ) async {
    final repo = _MutableAssetRepository(
      products: const [],
      assets: [
        _retiredUnit(modelId: 77, name: 'Anker Slim QRC', modelActive: false),
      ],
    );

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    expect(find.text('Anker Slim QRC'), findsNothing);
  });

  testWidgets('an inactive product with zero units is not rendered', (
    tester,
  ) async {
    final repo = _MutableAssetRepository(
      products: const [
        {
          'id': 77,
          'name': 'Anker Slim QRC',
          'is_active': false,
          'assets_count': 0,
        },
      ],
      assets: const [],
    );

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    expect(find.text('Anker Slim QRC'), findsNothing);
  });

  testWidgets('an active model still renders its retired units', (tester) async {
    final repo = _MutableAssetRepository(
      products: const [
        {
          'id': 78,
          'name': 'iPhone 15',
          'is_active': true,
          'assets_count': 1,
          'ready_units_count': 0,
        },
      ],
      assets: [
        _retiredUnit(modelId: 78, name: 'iPhone 15', modelActive: true),
      ],
    );

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    expect(find.text('iPhone 15'), findsOneWidget);
  });

  testWidgets('an active model with zero units stays available for adding units', (
    tester,
  ) async {
    final repo = _MutableAssetRepository(
      products: const [
        {
          'id': 79,
          'name': 'Kamera A',
          'is_active': true,
          'assets_count': 0,
        },
      ],
      assets: const [],
    );

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();

    expect(find.text('Kamera A'), findsOneWidget);
    expect(find.byKey(const Key('add_unit_btn_79')), findsOneWidget);
  });

  testWidgets('deleting an archived model clears its card after refresh', (
    tester,
  ) async {
    final repo = _MutableAssetRepository(
      products: const [
        {
          'id': 77,
          'name': 'Anker Slim QRC',
          'is_active': true,
          'assets_count': 1,
          'ready_units_count': 0,
        },
      ],
      assets: [
        _retiredUnit(modelId: 77, name: 'Anker Slim QRC', modelActive: true),
      ],
    );

    await tester.pumpWidget(_buildScreen(repo));
    await tester.pumpAndSettle();
    expect(find.text('Anker Slim QRC'), findsOneWidget);

    await tester.tap(find.byKey(const Key('model_menu_btn_77')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hapus Model'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_delete_model_button')));
    await tester.pumpAndSettle();

    expect(find.text('Anker Slim QRC'), findsNothing);
    expect(find.textContaining('diarsipkan'), findsOneWidget);
  });
}
