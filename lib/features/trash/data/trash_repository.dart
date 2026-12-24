import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../bookings/presentation/rental_queue_actions.dart';
import '../../inventory/providers/asset_provider.dart';
import '../../vouchers/providers/voucher_provider.dart';

final trashRepositoryProvider = Provider<TrashRepository>((ref) {
  return TrashRepository();
});

class TrashRepository {
  final Dio _dio;

  TrashRepository({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  Options? _branchOptions({String? branchId, bool allBranches = false}) {
    final trimmed = branchId?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      return Options(headers: {'X-Branch-Id': trimmed});
    }
    if (allBranches) {
      // Consolidated Owner reads must strip auto-injected X-Branch-Id header.
      return Options(headers: {'X-Branch-Id': ''});
    }
    return null;
  }

  String _restoreEndpoint(String type, int id) {
    switch (type) {
      case 'assets':
        return ApiConstants.restoreAsset(id);
      case 'models':
      case 'products':
        return ApiConstants.restoreProduct(id);
      case 'categories':
        return ApiConstants.restoreCategory(id);
      case 'vouchers':
        return ApiConstants.restoreVoucher(id);
      case 'customers':
        return ApiConstants.restoreCustomer(id);
      default:
        throw ArgumentError('Tipe sampah tidak didukung: $type');
    }
  }

  String _forceDeleteEndpoint(String type, int id) {
    switch (type) {
      case 'assets':
        return ApiConstants.forceDeleteAsset(id);
      case 'models':
      case 'products':
        return ApiConstants.forceDeleteProduct(id);
      case 'categories':
        return ApiConstants.forceDeleteCategory(id);
      case 'vouchers':
        return ApiConstants.forceDeleteVoucher(id);
      default:
        throw ArgumentError('Hapus permanen tidak didukung untuk tipe: $type');
    }
  }

  Future<List<Map<String, dynamic>>> fetchTrash({
    required String type,
    String? branchId,
    bool allBranches = false,
    String? search,
    int perPage = 50,
  }) async {
    final normalizedBranch = branchId?.trim();
    final useAllBranches =
        allBranches && (normalizedBranch == null || normalizedBranch.isEmpty);
    final queryParams = <String, dynamic>{
      'type': type,
      'per_page': perPage,
      if (normalizedBranch != null && normalizedBranch.isNotEmpty)
        'branch_id': normalizedBranch,
      if (useAllBranches) 'all_branches': 1,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    };

    try {
      final response = await _dio.get(
        ApiConstants.trash,
        queryParameters: queryParams,
        options: _branchOptions(
          branchId: normalizedBranch,
          allBranches: useAllBranches,
        ),
      );
      final data = response.data is Map ? response.data['data'] : null;
      final rawItems = data is Map ? data['items'] : null;
      if (rawItems is List) {
        return rawItems
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      return const <Map<String, dynamic>>[];
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<Map<String, dynamic>> restoreItem({
    required String type,
    required int id,
    int? branchId,
    bool allBranches = false,
  }) async {
    try {
      final response = await _dio.post(
        _restoreEndpoint(type, id),
        options: _branchOptions(
          branchId: branchId?.toString(),
          allBranches: allBranches && branchId == null,
        ),
      );
      return response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : const <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  Future<Map<String, dynamic>> forceDeleteItem({
    required String type,
    required int id,
    int? branchId,
    bool allBranches = false,
  }) async {
    try {
      final response = await _dio.delete(
        _forceDeleteEndpoint(type, id),
        options: _branchOptions(
          branchId: branchId?.toString(),
          allBranches: allBranches && branchId == null,
        ),
      );
      return response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : const <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDioException(e);
    }
  }

  /// Invalidates inventory, catalog, dashboard, and voucher providers after restore/purge.
  static void invalidateAfterMutation(
    ProviderContainer container, {
    String? type,
  }) {
    RentalQueueActions.invalidatePostTransactionProvidersWithContainer(container);
    container.invalidate(categoriesProvider);
    container.invalidate(productsProvider);
    container.invalidate(catalogModelsProvider);
    container.invalidate(allCatalogModelsProvider);
    if (type == 'vouchers' || type == null) {
      container.invalidate(voucherProvider);
    }
  }
}
