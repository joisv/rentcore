import 'package:dio/dio.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/models/paginated_result.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/idempotency_helper.dart';

class AssetRepository {
  final Dio _dio;

  AssetRepository({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  Options? _branchOverrideOptions({int? branchId, bool allBranches = false}) {
    if (allBranches) {
      return Options(headers: {'X-Branch-Id': ''});
    }
    if (branchId != null) {
      return Options(headers: {'X-Branch-Id': branchId.toString()});
    }
    return null;
  }

  List<Map<String, dynamic>> _extractList(dynamic rawData) {
    if (rawData == null) return [];
    if (rawData is List) {
      return rawData
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (rawData is Map) {
      final inner = rawData['data'];
      if (inner is List) {
        return inner
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (inner is Map && inner['data'] is List) {
        return (inner['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    }
    return [];
  }

  List<Map<String, dynamic>> extractList(dynamic rawData) => _extractList(rawData);

  Future<List<Map<String, dynamic>>> fetchAssets({
    String? status,
    String? search,
    int? categoryId,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    final queryParams = <String, dynamic>{};
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (categoryId != null) queryParams['category_id'] = categoryId;
    if (allBranches) {
      queryParams['all_branches'] = 1;
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
    }

    try {
      final response = await _dio.get(
        ApiConstants.assets,
        queryParameters: queryParams,
        options: _branchOverrideOptions(
          branchId: branchId,
          allBranches: allBranches,
        ),
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data is Map && data.containsKey('data')) {
        final extracted = _extractList(data['data']);
        if (extracted.isNotEmpty || data['data'] is List || (data['data'] is Map && (data['data'] as Map)['data'] is List)) {
          final seenIds = <dynamic>{};
          return extracted.where((item) {
            final id = item['id'];
            return id == null || seenIds.add(id);
          }).toList();
        }
      }
      final extractedFallback = _extractList(data);
      final fallbackSeen = <dynamic>{};
      return extractedFallback.where((item) {
        final id = item['id'];
        return id == null || fallbackSeen.add(id);
      }).toList();
    } catch (_) {
      rethrow;
    }
  }

  /// Fetches every unit of a single model (unpaginated) so a card whose units
  /// fell off the global 20-per-page asset list can still be shown and managed.
  Future<List<Map<String, dynamic>>> fetchAssetsForModel(
    int modelId, {
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    final queryParams = <String, dynamic>{
      'model_id': modelId,
      'all': 1,
    };
    if (allBranches) {
      queryParams['all_branches'] = 1;
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
    }

    final response = await _dio.get(
      ApiConstants.assets,
      queryParameters: queryParams,
      options: _branchOverrideOptions(branchId: branchId, allBranches: allBranches),
      cancelToken: cancelToken,
    );
    final data = response.data;
    final items = _extractList(
      data is Map && data.containsKey('data') ? data['data'] : data,
    );
    final seenIds = <dynamic>{};
    return items.where((item) {
      final id = item['id'];
      return id == null || seenIds.add(id);
    }).toList();
  }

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
    final queryParams = <String, dynamic>{
      'page': page,
      'per_page': perPage.clamp(1, 50),
    };
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (categoryId != null) queryParams['category_id'] = categoryId;
    if (allBranches) {
      queryParams['all_branches'] = 1;
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
    }

    try {
      final response = await _dio.get(
        ApiConstants.assets,
        queryParameters: queryParams,
        options: _branchOverrideOptions(
          branchId: branchId,
          allBranches: allBranches,
        ),
        cancelToken: cancelToken,
      );

      final data = response.data;
      if (data is Map && data.containsKey('data')) {
        final inner = data['data'];
        if (inner is Map) {
          final items = _extractList(inner['data']);
          final seenIds = <dynamic>{};
          final uniqueItems = items.where((item) {
            final id = item['id'];
            return id == null || seenIds.add(id);
          }).toList();
          final currentPage = (inner['current_page'] as num?)?.toInt() ?? page;
          final lastPage = (inner['last_page'] as num?)?.toInt() ?? 1;
          final total = (inner['total'] as num?)?.toInt() ?? uniqueItems.length;
          final actualPerPage = (inner['per_page'] as num?)?.toInt() ?? perPage;
          return PaginatedResult(
            items: uniqueItems,
            currentPage: currentPage,
            lastPage: lastPage,
            total: total,
            perPage: actualPerPage,
            hasMore: currentPage < lastPage,
          );
        }
        final items = _extractList(inner);
        final seenIds = <dynamic>{};
        final uniqueItems = items.where((item) {
          final id = item['id'];
          return id == null || seenIds.add(id);
        }).toList();
        return PaginatedResult(
          items: uniqueItems,
          currentPage: 1,
          lastPage: 1,
          total: uniqueItems.length,
          perPage: uniqueItems.length,
          hasMore: false,
        );
      }
      final items = _extractList(data);
      final seenIds = <dynamic>{};
      final uniqueItems = items.where((item) {
        final id = item['id'];
        return id == null || seenIds.add(id);
      }).toList();
      return PaginatedResult(
        items: uniqueItems,
        currentPage: 1,
        lastPage: 1,
        total: uniqueItems.length,
        perPage: uniqueItems.length,
        hasMore: false,
      );
    } catch (e) {
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> fetchModels({
    int? categoryId,
    int? branchId,
    bool allBranches = false,
  }) async {
    final queryParams = <String, dynamic>{};
    if (categoryId != null) queryParams['category_id'] = categoryId;
    if (allBranches) {
      queryParams['all_branches'] = 1;
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
    }

    final response = await _dio.get(
      ApiConstants.assetModels,
      queryParameters: queryParams,
      options: _branchOverrideOptions(
        branchId: branchId,
        allBranches: allBranches,
      ),
    );
    final data = response.data;
    if (data is Map && data.containsKey('data')) {
      return _extractList(data['data']);
    }
    return _extractList(data);
  }

  Future<List<Map<String, dynamic>>> fetchCategories() async {
    final response = await _dio.get(
      ApiConstants.categories,
      queryParameters: {'all': true},
    );
    final data = response.data;
    if (data is Map && data.containsKey('data')) {
      return _extractList(data['data']);
    }
    return _extractList(data);
  }

  Future<List<Map<String, dynamic>>> fetchProducts({
    int? categoryId,
    String? search,
    int? branchId,
    bool allBranches = false,
    CancelToken? cancelToken,
  }) async {
    final queryParams = <String, dynamic>{'all': true};
    if (categoryId != null) queryParams['category_id'] = categoryId;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;
    if (allBranches) {
      queryParams['all_branches'] = 1;
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
    }

    final response = await _dio.get(
      ApiConstants.products,
      queryParameters: queryParams,
      options: _branchOverrideOptions(
        branchId: branchId,
        allBranches: allBranches,
      ),
      cancelToken: cancelToken,
    );
    final data = response.data;
    if (data is Map && data.containsKey('data')) {
      return _extractList(data['data']);
    }
    return _extractList(data);
  }

  Future<Map<String, dynamic>> calculatePrice({
    required int modelId,
    required String durationUnit,
    required int durationValue,
    String? startAt,
  }) async {
    final payload = <String, dynamic>{
      'model_id': modelId,
      'duration_unit': durationUnit,
      'duration_value': durationValue,
    };
    if (startAt != null) payload['start_at'] = startAt;

    final response = await _dio.post(
      ApiConstants.calculatePrice,
      data: payload,
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> checkAssetAvailability({
    required int assetId,
    required String startAt,
    required String endAt,
  }) async {
    final response = await _dio.get(
      ApiConstants.assetAvailability(assetId),
      queryParameters: {
        'start_at': startAt,
        'end_at': endAt,
      },
    );
    return response.data['data'];
  }

  int? _extractBranchIdFromPayload(dynamic payload) {
    if (payload is Map) {
      final raw = payload['branch_id'] ?? payload['affiliate_id'];
      if (raw is num) return raw.toInt();
      return int.tryParse(raw?.toString().trim() ?? '');
    }
    if (payload is FormData) {
      for (final entry in payload.fields) {
        if (entry.key == 'branch_id' || entry.key == 'affiliate_id') {
          final parsed = int.tryParse(entry.value.trim());
          if (parsed != null) return parsed;
        }
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> createAsset(Map<String, dynamic> payload) async {
    final branchId = _extractBranchIdFromPayload(payload);
    final response = await _dio.post(
      ApiConstants.assets,
      data: payload,
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> updateAsset(
    int id,
    Map<String, dynamic> payload, {
    int? branchId,
  }) async {
    final response = await _dio.put(
      ApiConstants.updateAsset(id),
      data: payload,
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> deleteAsset(int id, {int? branchId}) async {
    final response = await _dio.delete(
      ApiConstants.deleteAsset(id),
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data is Map ? Map<String, dynamic>.from(response.data) : {};
  }

  Future<Map<String, dynamic>> approveAsset(int id, {int? branchId}) async {
    final response = await _dio.post(
      ApiConstants.approveAsset(id),
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data is Map ? Map<String, dynamic>.from(response.data) : {};
  }

  Future<Map<String, dynamic>> rejectAsset(
    int id, {
    String? reason,
    int? branchId,
  }) async {
    final payload = <String, dynamic>{};
    if (reason != null && reason.trim().isNotEmpty) {
      payload['reason'] = reason.trim();
    }
    final response = await _dio.post(
      ApiConstants.rejectAsset(id),
      data: payload,
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data is Map ? Map<String, dynamic>.from(response.data) : {};
  }

  Future<Map<String, dynamic>> createCategory(Map<String, dynamic> payload) async {
    final response = await _dio.post(
      ApiConstants.categories,
      data: payload,
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> createProduct(Map<String, dynamic> payload) async {
    final branchId = _extractBranchIdFromPayload(payload);
    final response = await _dio.post(
      ApiConstants.products,
      data: payload,
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> createProductMultipart(FormData payload) async {
    final branchId = _extractBranchIdFromPayload(payload);
    final response = await _dio.post(
      ApiConstants.products,
      data: payload,
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> updateProduct(int id, Map<String, dynamic> payload) async {
    final branchId = _extractBranchIdFromPayload(payload);
    final response = await _dio.put(
      ApiConstants.updateProduct(id),
      data: payload,
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> updateProductMultipart(int id, FormData payload) async {
    final branchId = _extractBranchIdFromPayload(payload);
    final response = await _dio.post(
      ApiConstants.updateProduct(id),
      data: payload,
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> updateProductRates(
    int productId,
    List<Map<String, dynamic>> rates,
  ) async {
    final response = await _dio.put(
      ApiConstants.productRates(productId),
      data: {'rates': rates},
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> deleteProduct(int id, {int? branchId}) async {
    final response = await _dio.delete(
      ApiConstants.deleteProduct(id),
      options: _branchOverrideOptions(branchId: branchId),
    );
    return response.data is Map ? Map<String, dynamic>.from(response.data) : {};
  }

  Future<Map<String, dynamic>> bulkImportInventory({
    required List<Map<String, dynamic>> items,
    int? branchId,
    String? idempotencyKey,
  }) async {
    final trimmedKey = idempotencyKey?.trim();
    final effectiveKey = (trimmedKey != null && trimmedKey.isNotEmpty)
        ? trimmedKey
        : IdempotencyHelper.generateUuidV4();
    final payload = <String, dynamic>{
      'items': items,
      'branch_id': ?branchId,
      'idempotency_key': effectiveKey,
    };
    final headers = <String, dynamic>{
      'X-Idempotency-Key': effectiveKey,
    };
    if (branchId != null) {
      headers['X-Branch-Id'] = branchId.toString();
    }
    final response = await _dio.post(
      ApiConstants.inventoryBulkImport,
      data: payload,
      options: Options(
        headers: headers,
        sendTimeout: const Duration(seconds: 45),
        receiveTimeout: const Duration(seconds: 45),
      ),
    );
    final data = response.data;
    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<String> downloadInventoryImportTemplateCsv() async {
    final response = await _dio.get<dynamic>(
      ApiConstants.inventoryImportTemplate,
      options: Options(responseType: ResponseType.plain),
    );
    final body = response.data?.toString() ?? '';
    if (body.trim().isNotEmpty) {
      return body;
    }
    return defaultInventoryImportTemplateCsv;
  }

  static const String defaultInventoryImportTemplateCsv =
      'Nama Model,Kategori,Tarif Harian,Denda Per Jam,Kode Unit,Serial Number,Add-on (Ya/Tidak),Catatan\n'
      'Kamera Sony A7 III,Kamera & Multimedia,250000,25000,CAM-01,SN-A73-001,Tidak,Unit mulus fullset\n'
      'Motor Vario 160,Kendaraan,120000,15000,MTR-01,N-4521-AB,Tidak,Termasuk 2 helm & jas hujan\n'
      'Tenda Camping 4P,Outdoor & Camping,75000,10000,TND-01,KODE-TND-01,Tidak,Kapasitas 4 orang waterproof\n'
      'Baterai Cadangan,Kamera & Multimedia,25000,5000,BAT-01,,Ya,Baterai original NP-FZ100\n';
}
