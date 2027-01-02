import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewakasir/core/network/api_client.dart';
import 'package:sewakasir/features/auth/providers/business_provider.dart';
import 'package:sewakasir/features/inventory/data/asset_repository.dart';
import 'package:sewakasir/features/inventory/presentation/inventory_screen.dart';
import 'package:sewakasir/features/inventory/providers/asset_provider.dart';
import 'package:sewakasir/features/trash/data/trash_repository.dart';
import 'package:sewakasir/features/trash/presentation/trash_screen.dart';
import 'package:sewakasir/features/vouchers/presentation/voucher_detail_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CapturedCall {
  final String method;
  final String path;
  final Map<String, dynamic> query;
  final Map<String, dynamic> headers;

  _CapturedCall(this.method, this.path, this.query, this.headers);
}

class _StubAdapter implements HttpClientAdapter {
  final List<_CapturedCall> calls = [];
  int statusCode = 200;
  Map<String, dynamic> responseBody = const {'success': true, 'data': {}};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(
      _CapturedCall(
        options.method,
        options.path,
        Map<String, dynamic>.from(options.queryParameters),
        Map<String, dynamic>.from(options.headers),
      ),
    );
    return ResponseBody.fromString(
      jsonEncode(responseBody),
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeBusinessNotifier extends BusinessNotifier {
  final BusinessState _initial;
  _FakeBusinessNotifier(this._initial);

  @override
  BusinessState build() => _initial;
}

class _FakeTrashRepository extends TrashRepository {
  final Map<String, List<Map<String, dynamic>>> itemsByType;
  final List<String> restoreCalls = [];
  final List<String> forceDeleteCalls = [];
  Completer<Map<String, dynamic>>? pendingRestore;
  Object? nextRestoreError;

  _FakeTrashRepository({
    this.itemsByType = const {},
  }) : super(dio: Dio());

  @override
  Future<List<Map<String, dynamic>>> fetchTrash({
    required String type,
    String? branchId,
    bool allBranches = false,
    String? search,
    int perPage = 50,
  }) async {
    return List<Map<String, dynamic>>.from(itemsByType[type] ?? const []);
  }

  @override
  Future<Map<String, dynamic>> restoreItem({
    required String type,
    required int id,
    int? branchId,
    bool allBranches = false,
  }) async {
    restoreCalls.add('$type:$id');
    if (nextRestoreError != null) {
      final err = nextRestoreError!;
      nextRestoreError = null;
      throw err;
    }
    if (pendingRestore != null) {
      return pendingRestore!.future;
    }
    return {'success': true, 'message': 'Item berhasil dipulihkan.'};
  }

  @override
  Future<Map<String, dynamic>> forceDeleteItem({
    required String type,
    required int id,
    int? branchId,
    bool allBranches = false,
  }) async {
    forceDeleteCalls.add('$type:$id');
    return {'success': true, 'message': 'Item dihapus permanen.'};
  }
}

class _FakeInventoryRepo extends AssetRepository {
  int deleteAssetCalls = 0;
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> units;

  _FakeInventoryRepo({required this.products, required this.units});

  @override
  Future<List<Map<String, dynamic>>> fetchCategories({bool? isAddon}) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    bool? isAddon,
    bool allBranches = false,
    int? branchId,
    CancelToken? cancelToken,
  }) async => products;

  @override
  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    int? categoryId,
    int? modelId,
    String? search,
    bool? isAddon,
    bool allBranches = false,
    int? branchId,
    int page = 1,
    int perPage = 50,
    CancelToken? cancelToken,
  }) async => units;

  @override
  Future<Map<String, dynamic>> deleteAsset(int id, {int? branchId}) async {
    deleteAssetCalls++;
    return {
      'success': true,
      'message': 'Unit inventaris dipindahkan ke Sampah.',
      'data': {'id': id, 'action': 'trashed'},
    };
  }
}

BusinessState _bizState({required String role, int? branchId = 1}) {
  return BusinessState(
    activeBusinessId: 1,
    activeBusinessName: 'SewaKasir Test',
    activeBranchId: branchId,
    activeBranchName: branchId == null ? null : 'Cabang Pusat',
    businesses: [
      {
        'id': 1,
        'name': 'SewaKasir Test',
        'role': role,
        'branches': [
          {'id': 1, 'name': 'Cabang Pusat', 'is_active': true, 'is_central': true},
        ],
      },
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('TrashRepository contract & error parsing', () {
    test('fetchTrash sends consolidated all_branches=1 and empty X-Branch-Id', () async {
      final adapter = _StubAdapter()
        ..responseBody = {
          'success': true,
          'data': {
            'type': 'assets',
            'items': [
              {'id': 10, 'title': 'IP15-01', 'can_force_delete': true},
            ],
          },
        };
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = TrashRepository(dio: dio);

      final items = await repo.fetchTrash(type: 'assets', allBranches: true);
      expect(items, hasLength(1));
      expect(items.first['title'], 'IP15-01');
      expect(adapter.calls.last.method, 'GET');
      expect(adapter.calls.last.path, '/trash');
      expect(adapter.calls.last.query['type'], 'assets');
      expect(adapter.calls.last.query['all_branches'], 1);
      expect(adapter.calls.last.headers['X-Branch-Id'], '');
    });

    test('restoreItem and forceDeleteItem hit exact Phase 2A endpoints', () async {
      final adapter = _StubAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = TrashRepository(dio: dio);

      await repo.restoreItem(type: 'assets', id: 10, branchId: 2);
      await repo.restoreItem(type: 'models', id: 5);
      await repo.restoreItem(type: 'categories', id: 3);
      await repo.restoreItem(type: 'vouchers', id: 7);
      await repo.forceDeleteItem(type: 'assets', id: 10, branchId: 2);
      await repo.forceDeleteItem(type: 'models', id: 5);
      await repo.forceDeleteItem(type: 'categories', id: 3);
      await repo.forceDeleteItem(type: 'vouchers', id: 7);

      expect(
        adapter.calls.map((c) => '${c.method} ${c.path}').toList(),
        [
          'POST /assets/10/restore',
          'POST /products/5/restore',
          'POST /categories/3/restore',
          'POST /vouchers/7/restore',
          'DELETE /assets/10/force',
          'DELETE /products/5/force',
          'DELETE /categories/3/force',
          'DELETE /vouchers/7/force',
        ],
      );
      expect(adapter.calls.first.headers['X-Branch-Id'], '2');
    });

    test('409 RESTORE_CONFLICT and 422 PARENT_TRASHED parse into ApiException', () async {
      final adapter = _StubAdapter()
        ..statusCode = 409
        ..responseBody = {
          'success': false,
          'code': 'RESTORE_CONFLICT',
          'message': 'Kode unit "IP15-01" sudah digunakan oleh unit aktif.',
        };
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = TrashRepository(dio: dio);

      await expectLater(
        () => repo.restoreItem(type: 'assets', id: 10),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 409)
              .having((e) => e.errorCode, 'errorCode', 'RESTORE_CONFLICT')
              .having(
                (e) => e.message,
                'message',
                contains('Kode unit "IP15-01" sudah digunakan'),
              ),
        ),
      );

      adapter
        ..statusCode = 422
        ..responseBody = {
          'success': false,
          'code': 'PARENT_TRASHED',
          'message': 'Model produk masih berada di Sampah. Pulihkan model terlebih dahulu.',
        };

      await expectLater(
        () => repo.restoreItem(type: 'assets', id: 10),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 422)
              .having((e) => e.errorCode, 'errorCode', 'PARENT_TRASHED')
              .having(
                (e) => e.message,
                'message',
                contains('Pulihkan model terlebih dahulu'),
              ),
        ),
      );
    });
  });

  group('Delete dialogs & TrashScreen UX', () {
    testWidgets('Inventory unit delete shows Pindahkan ke Sampah copy and Undo SnackBar restores', (
      tester,
    ) async {
      final invRepo = _FakeInventoryRepo(
        products: [
          {
            'id': 2,
            'name': 'iPhone 15 Pro',
            'brand': 'Apple',
            'assets_count': 1,
            'ready_units_count': 1,
            'is_active': true,
          },
        ],
        units: [
          {
            'id': 11,
            'model_id': 2,
            'affiliate_id': 1,
            'asset_code': 'IP15-01',
            'serial_number': 'SN-001',
            'status': 'ready',
            'model': {'id': 2, 'name': 'iPhone 15 Pro', 'brand': 'Apple'},
          },
        ],
      );
      final trashRepo = _FakeTrashRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _FakeBusinessNotifier(_bizState(role: 'owner')),
            ),
            assetRepositoryProvider.overrideWithValue(invRepo),
            trashRepositoryProvider.overrideWithValue(trashRepo),
          ],
          child: const MaterialApp(home: InventoryScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('inventory_unit_row_11')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Pindahkan ke Sampah'));
      await tester.tap(find.text('Pindahkan ke Sampah'));
      await tester.pumpAndSettle();

      expect(find.text('Pindahkan Unit ke Sampah?'), findsOneWidget);
      expect(
        find.textContaining('Item dapat dipulihkan kapan saja dari menu Sampah'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('confirm_delete_unit_sheet_button')), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirm_delete_unit_sheet_button')));
      await tester.pumpAndSettle();

      expect(invRepo.deleteAssetCalls, 1);
      expect(find.text('Pulihkan'), findsOneWidget);

      await tester.tap(find.text('Pulihkan'));
      await tester.pumpAndSettle();
      expect(trashRepo.restoreCalls, ['assets:11']);
    });

    testWidgets('VoucherDetailDialog shows Pindahkan ke Sampah copy instead of Hapus Permanen', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _FakeBusinessNotifier(_bizState(role: 'owner')),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: VoucherDetailDialog(
                voucher: const {
                  'id': 7,
                  'code': 'PROMO10',
                  'name': 'Promo 10%',
                  'discount_percentage': 10,
                  'min_transaction_amount': 0,
                  'usage_count': 0,
                  'is_active': true,
                  'start_at': '2026-01-01T00:00:00Z',
                  'end_at': '2026-12-31T23:59:59Z',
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

      await tester.tap(find.byTooltip('Hapus Voucher'));
      await tester.pumpAndSettle();

      expect(find.text('Pindahkan Voucher ke Sampah?'), findsOneWidget);
      expect(find.text('Pindahkan ke Sampah'), findsOneWidget);
      expect(find.text('Hapus Permanen'), findsNothing);
    });

    testWidgets('TrashScreen guards double-tap on restore and shows force delete only for eligible Owner items', (
      tester,
    ) async {
      final completer = Completer<Map<String, dynamic>>();
      final trashRepo = _FakeTrashRepository(
        itemsByType: {
          'assets': [
            {
              'id': 10,
              'type': 'assets',
              'title': 'IP15-01',
              'subtitle': 'iPhone 15 Pro • Cabang Pusat',
              'branch_id': 1,
              'branch_name': 'Cabang Pusat',
              'deleted_at': '2026-12-20T10:00:00Z',
              'deleted_by_name': 'Budi Owner',
              'can_force_delete': true,
            },
            {
              'id': 11,
              'type': 'assets',
              'title': 'IP15-HIST',
              'subtitle': 'iPhone 15 Pro • Cabang Pusat',
              'branch_id': 1,
              'branch_name': 'Cabang Pusat',
              'deleted_at': '2026-12-20T10:05:00Z',
              'deleted_by_name': 'Budi Owner',
              'can_force_delete': false,
            },
          ],
        },
      )..pendingRestore = completer;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _FakeBusinessNotifier(_bizState(role: 'owner')),
            ),
            trashRepositoryProvider.overrideWithValue(trashRepo),
          ],
          child: const MaterialApp(home: TrashScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Eligible item shows Hapus Permanen; history-locked item does not
      expect(find.byKey(const Key('trash_force_delete_assets_10')), findsOneWidget);
      expect(find.byKey(const Key('trash_force_delete_assets_11')), findsNothing);
      expect(find.textContaining('oleh Budi Owner'), findsNWidgets(2));

      // Double-tap guard on Pulihkan
      await tester.tap(find.byKey(const Key('trash_restore_assets_10')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('trash_restore_assets_10')));
      await tester.pump();
      expect(trashRepo.restoreCalls, ['assets:10']);

      completer.complete({'success': true, 'message': 'Unit berhasil dipulihkan.'});
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('trash_item_assets_10')), findsNothing);
    });

    testWidgets('TrashScreen hides Hapus Permanen for Admin role', (tester) async {
      final trashRepo = _FakeTrashRepository(
        itemsByType: {
          'assets': [
            {
              'id': 10,
              'type': 'assets',
              'title': 'IP15-01',
              'subtitle': 'iPhone 15 Pro',
              'branch_id': 1,
              'branch_name': 'Cabang Pusat',
              'deleted_at': '2026-12-20T10:00:00Z',
              'deleted_by_name': 'Admin Cabang',
              'can_force_delete': true,
            },
          ],
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            businessProvider.overrideWith(
              () => _FakeBusinessNotifier(_bizState(role: 'admin')),
            ),
            trashRepositoryProvider.overrideWithValue(trashRepo),
          ],
          child: const MaterialApp(home: TrashScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('trash_restore_assets_10')), findsOneWidget);
      expect(find.byKey(const Key('trash_force_delete_assets_10')), findsNothing);
    });
  });
}
