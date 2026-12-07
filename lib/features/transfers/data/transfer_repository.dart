import 'package:dio/dio.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/models/paginated_result.dart';
import '../../../core/network/api_client.dart';
import '../../../core/utils/idempotency_helper.dart';

class TransferRepository {
  final Dio _dio;
  TransferRepository({Dio? dio}) : _dio = dio ?? ApiClient().dio;

  String _resolveKey(String? idempotencyKey) {
    final trimmed = idempotencyKey?.trim();
    return (trimmed != null && trimmed.isNotEmpty)
        ? trimmed
        : IdempotencyHelper.generateUuidV4();
  }

  Options _mutationOptions(String key, int? branchId) => Options(
    headers: {
      'X-Idempotency-Key': key,
      if (branchId != null) 'X-Branch-Id': branchId.toString(),
    },
  );

  Future<List<Map<String, dynamic>>> fetchTransfers({
    String? direction,
    String? status,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
  }) async {
    final res = await fetchTransfersPaginated(
      direction: direction,
      status: status,
      branchId: branchId,
      allBranches: allBranches,
      page: page,
      perPage: perPage,
    );
    return res.items;
  }

  Future<PaginatedResult<Map<String, dynamic>>> fetchTransfersPaginated({
    String? direction,
    String? status,
    int? branchId,
    bool allBranches = false,
    int page = 1,
    int perPage = 50,
  }) async {
    final cappedPerPage = perPage.clamp(1, 50);
    final queryParams = <String, dynamic>{
      'page': page,
      'per_page': cappedPerPage,
    };
    final headers = <String, dynamic>{};
    if (direction != null && direction.isNotEmpty) queryParams['direction'] = direction;
    if (status != null && status.isNotEmpty) queryParams['status'] = status;
    if (allBranches) {
      queryParams['all_branches'] = 1;
      headers['X-Branch-Id'] = '';
    } else if (branchId != null) {
      queryParams['branch_id'] = branchId;
      headers['X-Branch-Id'] = branchId.toString();
    }

    final response = await _dio.get(
      ApiConstants.transfers,
      queryParameters: queryParams,
      options: headers.isNotEmpty ? Options(headers: headers) : null,
    );
    final rawData = response.data is Map ? response.data['data'] : null;
    if (rawData is Map && rawData['data'] is List) {
      final items = (rawData['data'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final currentPage = (rawData['current_page'] as num?)?.toInt() ?? page;
      final lastPage = (rawData['last_page'] as num?)?.toInt() ?? currentPage;
      final total = (rawData['total'] as num?)?.toInt() ?? items.length;
      final actualPerPage =
          (rawData['per_page'] as num?)?.toInt() ?? cappedPerPage;
      return PaginatedResult(
        items: items,
        currentPage: currentPage,
        lastPage: lastPage,
        total: total,
        perPage: actualPerPage,
        hasMore: currentPage < lastPage,
      );
    }
    if (rawData is List) {
      final items = rawData
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      return PaginatedResult(
        items: items,
        currentPage: page,
        lastPage: items.length >= cappedPerPage ? page + 1 : page,
        total: items.length,
        perPage: cappedPerPage,
        hasMore: items.length >= cappedPerPage,
      );
    }
    return PaginatedResult.empty();
  }

  Future<List<Map<String, dynamic>>> fetchDestinationAffiliates() async {
    final response = await _dio.get(ApiConstants.transferDestinations);
    final data = response.data['data'] as List;
    return data.map((e) => e as Map<String, dynamic>).toList();
  }

  Future<List<Map<String, dynamic>>> fetchRecipients(int branchId) async {
    final response = await _dio.get(ApiConstants.transferRecipients(branchId));
    final data = response.data['data'] as List;
    return data.map((e) => e as Map<String, dynamic>).toList();
  }

  Future<Map<String, dynamic>> createTransfer({
    required int assetId,
    int? fromBranchId,
    required int toAffiliateId,
    required String recipientId,
    String? notes,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final headers = <String, dynamic>{'X-Idempotency-Key': key};
    if (fromBranchId != null) {
      headers['X-Branch-Id'] = fromBranchId.toString();
    }
    final response = await _dio.post(
      ApiConstants.transfers,
      data: {
        'asset_id': assetId,
        if (fromBranchId != null) ...{
          'branch_id': fromBranchId,
          'from_affiliate_id': fromBranchId,
          'from_branch_id': fromBranchId,
        },
        'to_affiliate_id': toAffiliateId,
        'recipient_id': recipientId,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
        'idempotency_key': key,
      },
      options: Options(headers: headers),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> approveTransfer(
    int transferId, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _dio.post(
      ApiConstants.approveTransfer(transferId),
      data: {'idempotency_key': key},
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> rejectTransfer(
    int transferId,
    String reason, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _dio.post(
      ApiConstants.rejectTransfer(transferId),
      data: {
        'rejection_reason': reason,
        'idempotency_key': key,
      },
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> receiveTransfer(
    int transferId, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _dio.post(
      ApiConstants.receiveTransfer(transferId),
      data: {'idempotency_key': key},
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> cancelTransfer(
    int transferId, {
    int? branchId,
    String? idempotencyKey,
  }) async {
    final key = _resolveKey(idempotencyKey);
    final response = await _dio.post(
      ApiConstants.cancelTransfer(transferId),
      data: {'idempotency_key': key},
      options: _mutationOptions(key, branchId),
    );
    return response.data['data'];
  }
}
